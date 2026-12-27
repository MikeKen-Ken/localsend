import 'dart:async';

import 'package:common/util/sleep.dart';
import 'package:common/util/task_runner.dart';
import 'package:test/test.dart';

void main() {
  group('TaskRunner', () {
    test('should run all tasks in parallel', () async {
      final results = TaskRunner<String?>(
        concurrency: 10,
        initialTasks: [
          for (final data in [
            [10, null],
            [30, 'a'],
            [20, 'b'],
            [40, 'c']
          ])
            () async {
              final delay = data[0] as int;
              final result = data[1] as String?;
              await sleepAsync(delay);
              return result;
            },
        ],
      ).stream;

      String? finalResult;

      await results.forEach((result) {
        if (finalResult == null && result != null) {
          finalResult = result;
        }
      });

      expect(finalResult, 'b');
    });

    test('stop() clears queued tasks, closes stream immediately, fires onFinish once, and ignores late completions', () async {
      var queuedExecuted = 0;
      var finishCalls = 0;
      final inFlightGate = Completer<void>();
      final emitted = <int>[];
      final streamDone = Completer<void>();

      final runner = TaskRunner<int>(
        concurrency: 1,
        onFinish: () {
          finishCalls++;
        },
        initialTasks: [
          () async {
            await inFlightGate.future;
            return 1;
          },
          () async {
            queuedExecuted++;
            return 2;
          },
          () async {
            queuedExecuted++;
            return 3;
          },
        ],
      );

      runner.stream.listen(
        emitted.add,
        onDone: streamDone.complete,
      );

      // Let the first task start awaiting inFlightGate.
      await Future<void>.delayed(Duration.zero);

      runner.stop();
      runner.stop(); // idempotent

      // Stream must close immediately without waiting for inFlightGate.
      await streamDone.future.timeout(const Duration(milliseconds: 200));
      expect(finishCalls, 1);

      // Late completion of in-flight task must not throw StateError or emit.
      inFlightGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Late addAll after stop must be ignored.
      runner.addAll([
        () async {
          queuedExecuted++;
          return 4;
        },
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(queuedExecuted, 0);
      expect(emitted, isEmpty);
      expect(finishCalls, 1);
    });
  });
}
