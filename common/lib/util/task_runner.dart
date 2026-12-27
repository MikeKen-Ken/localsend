import 'dart:async';
import 'dart:collection';

typedef FutureFunction<T> = Future<T> Function();

class TaskRunner<T> {
  final StreamController<T> _streamController = StreamController();
  final Queue<FutureFunction<T>> _queue;

  final int concurrency;
  int _runnerCount = 0;
  bool _stopped = false;
  bool _finishedCalled = false;

  /// If [true], then the stream will be closed as soon as every task has been finished.
  /// By default, it is [false] when [initialTasks] is provided with a non-empty list.
  final bool _stayAlive;

  final void Function()? onFinish;

  TaskRunner({
    required this.concurrency,
    List<FutureFunction<T>>? initialTasks,
    bool? stayAlive,
    this.onFinish,
  })  : _queue = Queue()..addAll(initialTasks ?? []),
        _stayAlive = stayAlive ?? initialTasks == null || initialTasks.isEmpty {
    _fireRunners();
  }

  void addAll(Iterable<FutureFunction<T>> iterable) {
    if (_stopped || _streamController.isClosed) {
      return;
    }
    _queue.addAll(iterable);
    _fireRunners();
  }

  void stop() {
    _stopped = true;
    _queue.clear();
    _finishOnce();
  }

  Stream<T> get stream => _streamController.stream;

  void _finishOnce() {
    if (_finishedCalled) {
      return;
    }
    _finishedCalled = true;
    if (!_streamController.isClosed) {
      // ignore: discarded_futures
      _streamController.close();
    }
    onFinish?.call();
  }

  /// Starts multiple runners until [concurrency].
  void _fireRunners() {
    if (_stopped || _streamController.isClosed) {
      return;
    }
    while (!_stopped && _queue.isNotEmpty && _runnerCount < concurrency && !_streamController.isClosed) {
      _runnerCount++;

      unawaited(
        _runner(
          onFinish: () {
            _runnerCount--;
            if (_stopped || (_runnerCount == 0 && !_stayAlive)) {
              _finishOnce();
            }
          },
        ),
      );
    }
  }

  /// Processes the queue one by one.
  Future<void> _runner({required void Function() onFinish}) async {
    while (!_stopped && !_streamController.isClosed && _queue.isNotEmpty) {
      final task = _queue.removeFirst();
      final result = await task();
      if (_stopped || _streamController.isClosed) {
        break;
      }
      _streamController.add(result);
    }
    onFinish();
  }
}
