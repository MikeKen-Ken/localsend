import 'dart:async';

import 'package:common/model/device.dart';
import 'package:common/model/file_type.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';

const _maxHistoryEntries = 200;
const _historyPersistDebounce = Duration(milliseconds: 250);

/// This provider stores the history of received files.
/// It automatically saves the history to the device's storage.
final receiveHistoryProvider = ReduxProvider<ReceiveHistoryService, List<ReceiveHistoryEntry>>((ref) {
  return ReceiveHistoryService(ref.read(persistenceProvider));
});

class ReceiveHistoryService extends ReduxNotifier<List<ReceiveHistoryEntry>> {
  final PersistenceService _persistence;
  Timer? _debounceTimer;
  bool _dirty = false;
  Future<void> _persistTail = Future<void>.value();

  ReceiveHistoryService(this._persistence);

  @override
  List<ReceiveHistoryEntry> init() => _persistence.getReceiveHistory();

  Future<void> _enqueuePersist(List<ReceiveHistoryEntry> snapshot) {
    final next = _persistTail.then((_) => _persistence.setReceiveHistory(snapshot));
    _persistTail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void _scheduleCoalescedPersist() {
    _dirty = true;
    if (_debounceTimer?.isActive ?? false) {
      return;
    }
    _debounceTimer = Timer(_historyPersistDebounce, () {
      _debounceTimer = null;
      if (_dirty) {
        _dirty = false;
        unawaited(_enqueuePersist(state).then<void>((_) {}, onError: (Object _, StackTrace _) {}));
      }
    });
  }

  Future<void> _flushPendingPersist(List<ReceiveHistoryEntry> snapshot) {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _dirty = false;
    return _enqueuePersist(snapshot);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    if (_dirty) {
      _dirty = false;
      // Flush pending history entries on service teardown so abrupt exit doesn't drop records
      unawaited(_enqueuePersist(state).then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    }
    super.dispose();
  }
}

/// Adds a history entry.
/// When [persistImmediately] is false (used in high-concurrency batch file transfers),
/// in-memory state updates immediately while disk writes are coalesced off the HTTP critical path.
class AddHistoryEntryAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  final String entryId;
  final String fileName;
  final FileType fileType;
  final String? path;
  final bool savedToGallery;
  final bool isMessage;
  final int fileSize;
  final String senderAlias;
  final String? senderFingerprint;
  final String? senderAvatarUrl;
  final DeviceType? senderDeviceType;
  final bool isOutgoing;
  final String? sha256;
  final DateTime timestamp;
  final bool persistImmediately;

  AddHistoryEntryAction({
    required this.entryId,
    required this.fileName,
    required this.fileType,
    required this.path,
    required this.savedToGallery,
    required this.isMessage,
    required this.fileSize,
    required this.senderAlias,
    this.senderFingerprint,
    this.senderAvatarUrl,
    this.senderDeviceType,
    this.isOutgoing = false,
    this.sha256,
    required this.timestamp,
    this.persistImmediately = true,
  });

  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    if (!notifier._persistence.isSaveToHistory()) {
      return state;
    }

    final updated = [
      ReceiveHistoryEntry(
        id: entryId,
        fileName: fileName,
        fileType: fileType,
        path: path,
        savedToGallery: savedToGallery,
        isMessage: isMessage,
        fileSize: fileSize,
        senderAlias: senderAlias,
        senderFingerprint: senderFingerprint,
        senderAvatarUrl: senderAvatarUrl,
        senderDeviceType: senderDeviceType,
        isOutgoing: isOutgoing,
        sha256: sha256,
        timestamp: timestamp,
      ),
      ...state,
    ].take(_maxHistoryEntries).toList();

    if (persistImmediately) {
      await notifier._flushPendingPersist(updated);
    } else {
      notifier._scheduleCoalescedPersist();
    }
    return updated;
  }
}

/// Flushes any coalesced history entries to persistent storage immediately.
class FlushReceiveHistoryAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    if (notifier._dirty) {
      await notifier._flushPendingPersist(state);
    }
    return state;
  }
}

/// Removes a history entry.
class RemoveHistoryEntryAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  final String entryId;

  RemoveHistoryEntryAction(this.entryId);

  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    final index = state.indexWhere((e) => e.id == entryId);
    if (index == -1) {
      return state;
    }
    final updated = [...state]..removeAt(index);
    await notifier._flushPendingPersist(updated);
    return updated;
  }
}

/// Removes all history entries.
class RemoveAllHistoryEntriesAction extends AsyncReduxAction<ReceiveHistoryService, List<ReceiveHistoryEntry>> {
  @override
  Future<List<ReceiveHistoryEntry>> reduce() async {
    await notifier._flushPendingPersist([]);
    return [];
  }
}
