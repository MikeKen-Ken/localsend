import 'dart:async';

import 'package:common/model/file_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';

import '../../mocks.mocks.dart';

void main() {
  late MockPersistenceService persistenceService;

  setUpAll(() async {
    await initializeDateFormatting();
  });

  setUp(() {
    persistenceService = MockPersistenceService();
    when(persistenceService.isSaveToHistory()).thenReturn(true);
  });

  test('Should add an entry', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
    );

    final entry = _createEntry('1');

    await service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: entry.id,
        fileName: entry.fileName,
        fileType: entry.fileType,
        path: entry.path,
        savedToGallery: entry.savedToGallery,
        isMessage: entry.isMessage,
        fileSize: entry.fileSize,
        senderAlias: entry.senderAlias,
        timestamp: entry.timestamp,
      ),
    );

    expect(service.state, [entry]);
    verify(persistenceService.setReceiveHistory([entry]));
  });

  test('Should not add an entry if disabled', () async {
    when(persistenceService.isSaveToHistory()).thenReturn(false);

    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
    );

    final entry = _createEntry('1');

    await service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: entry.id,
        fileName: entry.fileName,
        fileType: entry.fileType,
        path: entry.path,
        savedToGallery: entry.savedToGallery,
        isMessage: entry.isMessage,
        fileSize: entry.fileSize,
        senderAlias: entry.senderAlias,
        timestamp: entry.timestamp,
      ),
    );

    expect(service.state, []);
    verifyNever(persistenceService.setReceiveHistory(any));
  });

  test('Should remove the 200th entry when adding another', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
      initialState: List.generate(200, (index) => _createEntry(index.toString())),
    );

    expect(service.state.length, 200);
    expect(service.state.first, _createEntry('0'));
    expect(service.state.last, _createEntry('199'));

    final entry = _createEntry('AAA');

    await service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: entry.id,
        fileName: entry.fileName,
        fileType: entry.fileType,
        path: entry.path,
        savedToGallery: entry.savedToGallery,
        isMessage: entry.isMessage,
        fileSize: entry.fileSize,
        senderAlias: entry.senderAlias,
        timestamp: entry.timestamp,
      ),
    );

    expect(service.state.length, 200);
    expect(service.state.first, entry);
    expect(service.state.first, _createEntry('AAA'));
    expect(service.state[1], _createEntry('0'));
    expect(service.state.last, _createEntry('198'));
  });

  test('Should record and roundtrip outgoing history entry', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
    );

    await service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: 'out-1',
        fileName: 'notes.txt',
        fileType: FileType.text,
        path: null,
        savedToGallery: false,
        isMessage: true,
        fileSize: 12,
        senderAlias: 'TargetPhone',
        senderFingerprint: 'fp-target',
        isOutgoing: true,
        timestamp: DateTime.utc(2026, 12, 27, 10, 0),
      ),
    );

    expect(service.state.length, 1);
    expect(service.state.first.isOutgoing, isTrue);
    expect(service.state.first.senderAlias, 'TargetPhone');

    final decoded = ReceiveHistoryEntry.fromJson(service.state.first.toJson());
    expect(decoded.isOutgoing, isTrue);
    expect(decoded.senderFingerprint, 'fp-target');
  });

  test('Should remove an entry', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
      initialState: [
        _createEntry('1'),
        _createEntry('2'),
        _createEntry('3'),
      ],
    );

    expect(service.state.length, 3);

    await service.dispatchAsync(RemoveHistoryEntryAction('2'));

    expect(service.state.length, 2);
    expect(service.state, [
      _createEntry('1'),
      _createEntry('3'),
    ]);
    verify(
      persistenceService.setReceiveHistory([
        _createEntry('1'),
        _createEntry('3'),
      ]),
    );
  });

  test('Should not remove an entry if not found', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
      initialState: [
        _createEntry('1'),
        _createEntry('2'),
        _createEntry('3'),
      ],
    );

    expect(service.state.length, 3);

    await service.dispatchAsync(RemoveHistoryEntryAction('4'));

    expect(service.state.length, 3);
    expect(service.state, [
      _createEntry('1'),
      _createEntry('2'),
      _createEntry('3'),
    ]);
    verifyNever(persistenceService.setReceiveHistory(any));
  });

  test('Should remove all entries', () async {
    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
      initialState: [
        _createEntry('1'),
        _createEntry('2'),
        _createEntry('3'),
      ],
    );

    expect(service.state.length, 3);

    await service.dispatchAsync(RemoveAllHistoryEntriesAction());

    expect(service.state.length, 0);
    verify(persistenceService.setReceiveHistory([]));
  });

  test('Should serialize coalesced and immediate history writes in FIFO order', () async {
    final firstWriteStarted = Completer<void>();
    final releaseFirstWrite = Completer<void>();
    final secondWriteStarted = Completer<void>();
    final writeOrder = <List<String>>[];
    var callCount = 0;

    when(persistenceService.setReceiveHistory(any)).thenAnswer((invocation) async {
      final entries = invocation.positionalArguments.first as List<ReceiveHistoryEntry>;
      final ids = entries.map((e) => e.id).toList();
      callCount++;
      if (callCount == 1) {
        firstWriteStarted.complete();
        await releaseFirstWrite.future;
      } else if (callCount == 2) {
        secondWriteStarted.complete();
      }
      writeOrder.add(ids);
    });

    final service = ReduxNotifier.test(
      redux: ReceiveHistoryService(persistenceService),
    );

    final entry1 = _createEntry('1');
    final entry2 = _createEntry('2');

    await service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: entry1.id,
        fileName: entry1.fileName,
        fileType: entry1.fileType,
        path: entry1.path,
        savedToGallery: entry1.savedToGallery,
        isMessage: entry1.isMessage,
        fileSize: entry1.fileSize,
        senderAlias: entry1.senderAlias,
        timestamp: entry1.timestamp,
        persistImmediately: false,
      ),
    );

    // Wait for debounce timer to start write #1 and hold it open.
    await firstWriteStarted.future;

    // Trigger immediate flush write #2 while write #1 is still in flight.
    final flushFuture = service.dispatchAsync(
      AddHistoryEntryAction(
        entryId: entry2.id,
        fileName: entry2.fileName,
        fileType: entry2.fileType,
        path: entry2.path,
        savedToGallery: entry2.savedToGallery,
        isMessage: entry2.isMessage,
        fileSize: entry2.fileSize,
        senderAlias: entry2.senderAlias,
        timestamp: entry2.timestamp,
        persistImmediately: true,
      ),
    );

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(secondWriteStarted.isCompleted, isFalse, reason: 'Immediate write must wait behind in-flight coalesced write');

    releaseFirstWrite.complete();
    await flushFuture;
    expect(secondWriteStarted.isCompleted, isTrue);
    expect(writeOrder, [
      ['1'],
      ['2', '1'],
    ]);
  });
}

ReceiveHistoryEntry _createEntry(String id) {
  return ReceiveHistoryEntry(
    id: id,
    fileName: 'fileName',
    fileType: FileType.image,
    path: 'path',
    savedToGallery: true,
    isMessage: false,
    fileSize: 123,
    senderAlias: 'senderAlias',
    timestamp: DateTime(2021, 1, 1),
  );
}
