import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/web_receive_client.dart';

void main() {
  test('prepareUpload returns canceled immediately when abort callback is invoked', () async {
    final requestReceived = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final serverSub = server.listen((request) async {
      await request.drain<void>();
      if (!requestReceived.isCompleted) {
        requestReceived.complete();
      }
      // Intentionally hold response open to simulate waiting for receiver confirmation.
    });
    addTearDown(() async {
      await serverSub.cancel();
      await server.close(force: true);
    });

    final client = WebReceiveClient();
    void Function()? abortPrepare;
    final prepareFuture = client.prepareUpload(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      token: 'tok',
      senderName: 'Tester',
      messageText: 'hello',
      onAbortReady: (abort) => abortPrepare = abort,
    );

    await requestReceived.future;
    expect(abortPrepare, isNotNull);
    abortPrepare!();

    final result = await prepareFuture.timeout(const Duration(seconds: 3));
    expect(result.statusCode, 0);
    expect(result.reason, 'canceled');
  });
}
