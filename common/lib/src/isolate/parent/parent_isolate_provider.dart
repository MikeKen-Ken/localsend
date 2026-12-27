import 'package:common/model/device.dart';
import 'package:common/src/isolate/child/http_scan_discovery_isolate.dart';
import 'package:common/src/isolate/child/main.dart';
import 'package:common/src/isolate/child/multicast_discovery_isolate.dart';
import 'package:common/src/isolate/child/sync_provider.dart';
import 'package:common/src/isolate/child/upload_isolate.dart';
import 'package:common/src/isolate/dto/isolate_task.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/dto/send_to_isolate_data.dart';
import 'package:common/src/util/isolate_helper.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:logging/logging.dart';
import 'package:refena/refena.dart';

part 'parent_isolate_provider.mapper.dart';

const _initialUploadIsolateCount = 1;
const maxUploadIsolateCount = 4;

/// Holds the state of the parent isolate that is visible in the main Flutter isolate.
/// The [ParentIsolateState.syncState] is synchronized with all child isolates.
/// Additionally, holds the objects to communicate with the child isolates.
@MappableClass()
class ParentIsolateState with ParentIsolateStateMappable {
  final SyncState syncState;
  final IsolateConnector<IsolateTaskStreamResult<Device>, SendToIsolateData<IsolateTask<HttpScanTask>>>? httpScanDiscovery;
  final IsolateConnector<Device, SendToIsolateData<MulticastTask>>? multicastDiscovery;
  final List<IsolateConnector<IsolateTaskStreamResult<double>, SendToIsolateData<IsolateTask<BaseHttpUploadTask>>>> httpUpload;
  int get uploadIsolateCount => httpUpload.length;

  ParentIsolateState({
    required this.syncState,
    required this.httpScanDiscovery,
    required this.multicastDiscovery,
    required this.httpUpload,
  });

  static ParentIsolateState initial(SyncState syncState) => ParentIsolateState(
        syncState: syncState,
        httpScanDiscovery: null,
        multicastDiscovery: null,
        httpUpload: [],
      );

  @override
  String toString() {
    return 'ParentIsolateState(syncState: $syncState)';
  }
}

final parentIsolateProvider = ReduxProvider<IsolateController, ParentIsolateState>((ref) {
  throw 'Not initialized';
});

class IsolateController extends ReduxNotifier<ParentIsolateState> {
  final ParentIsolateState initialState;
  UriContentStreamResolver? uriContentStreamResolver;

  IsolateController({
    required this.initialState,
  });

  @override
  ParentIsolateState init() => initialState;
}

/// Starts the required isolates.
/// Should be called by the main isolate.
class IsolateSetupAction extends AsyncReduxAction<IsolateController, ParentIsolateState> {
  /// If provided, file paths starting with "content://" will be resolved using this resolver.
  final UriContentStreamResolver? uriContentStreamResolver;

  IsolateSetupAction({
    required this.uriContentStreamResolver,
  });

  @override
  Future<ParentIsolateState> reduce() async {
    notifier.uriContentStreamResolver = uriContentStreamResolver;

    final httpScanDiscoveryFuture = startIsolate<IsolateTaskStreamResult<Device>, SendToIsolateData<IsolateTask<HttpScanTask>>, InitialData>(
      task: setupHttpScanDiscoveryIsolate,
      param: InitialData(
        syncState: state.syncState,
        logLevel: Logger.root.level,
      ),
    );

    final multicastDiscoveryFuture = startIsolate<Device, SendToIsolateData<MulticastTask>, InitialData>(
      task: setupMulticastDiscoveryIsolate,
      param: InitialData(
        syncState: state.syncState,
        logLevel: Logger.root.level,
      ),
    );

    final httpUploadFutures = List.generate(
      _initialUploadIsolateCount,
      (index) async {
        final httpUpload = await startIsolate<IsolateTaskStreamResult<double>, SendToIsolateData<IsolateTask<BaseHttpUploadTask>>, InitialData>(
          task: setupHttpUploadIsolate,
          param: InitialData(
            syncState: state.syncState,
            logLevel: Logger.root.level,
          ),
        );

        if (uriContentStreamResolver != null) {
          httpUpload.sendToIsolate(SendToIsolateData(
            syncState: null,
            data: IsolateTask(
              id: -1,
              data: HttpUploadSetContentStreamResolverTask(resolver: uriContentStreamResolver!),
            ),
          ));
        }

        return httpUpload;
      },
      growable: false,
    );

    final (httpScanDiscovery, multicastDiscovery, httpUpload) = await (
      httpScanDiscoveryFuture,
      multicastDiscoveryFuture,
      Future.wait(httpUploadFutures),
    ).wait;

    return state.copyWith(
      httpScanDiscovery: httpScanDiscovery,
      multicastDiscovery: multicastDiscovery,
      httpUpload: httpUpload,
    );
  }
}

/// Lazily scales the upload isolate pool up to [desiredCount] (clamped to [maxUploadIsolateCount]).
class EnsureUploadIsolatesAction extends AsyncReduxAction<IsolateController, ParentIsolateState> {
  final int desiredCount;

  EnsureUploadIsolatesAction(this.desiredCount);

  @override
  Future<ParentIsolateState> reduce() async {
    final target = desiredCount.clamp(1, maxUploadIsolateCount);
    final current = state.httpUpload;
    if (current.isEmpty || current.length >= target) {
      return state;
    }

    final toSpawn = target - current.length;
    final resolver = notifier.uriContentStreamResolver;
    final added = await Future.wait(
      List.generate(toSpawn, (_) async {
        final httpUpload = await startIsolate<IsolateTaskStreamResult<double>, SendToIsolateData<IsolateTask<BaseHttpUploadTask>>, InitialData>(
          task: setupHttpUploadIsolate,
          param: InitialData(
            syncState: state.syncState,
            logLevel: Logger.root.level,
          ),
        );
        if (resolver != null) {
          httpUpload.sendToIsolate(SendToIsolateData(
            syncState: null,
            data: IsolateTask(
              id: -1,
              data: HttpUploadSetContentStreamResolverTask(resolver: resolver),
            ),
          ));
        }
        return httpUpload;
      }),
    );

    return state.copyWith(
      httpUpload: [...current, ...added],
    );
  }
}

class IsolateDisposeAction extends ReduxAction<IsolateController, ParentIsolateState> {
  @override
  ParentIsolateState reduce() {
    state.httpScanDiscovery?.isolate.kill();
    state.multicastDiscovery?.isolate.kill();
    for (final httpUpload in state.httpUpload) {
      httpUpload.isolate.kill();
    }
    return state;
  }
}
