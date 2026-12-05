import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/runtime/plugin_http.dart';

/// Accepts TCP connections but never answers the TLS handshake, so the
/// client-side handshake stays pending until the caller gives up.
Future<void> _withSilentTlsServer(
  Future<void> Function(
    ServerSocket server,
    Future<Socket> accepted,
    Future<void> closed,
  )
  body,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = Completer<Socket>();
  final closed = Completer<void>();
  void markClosed() {
    if (!closed.isCompleted) closed.complete();
  }

  final subscription = server.listen((socket) {
    if (!accepted.isCompleted) accepted.complete(socket);
    socket.listen(
      (_) {},
      onDone: markClosed,
      onError: (Object _) => markClosed(),
    );
  });
  try {
    await body(server, accepted.future, closed.future);
  } finally {
    await subscription.cancel();
    await server.close();
  }
}

void main() {
  test('cancelling a pending TLS handshake closes the connection', () async {
    await _withSilentTlsServer((server, accepted, closed) async {
      final task = startPinnedHttpsConnection(
        InternetAddress.loopbackIPv4,
        'example.com',
        port: server.port,
        timeout: const Duration(seconds: 5),
      );
      final socket = await accepted.timeout(const Duration(seconds: 2));
      expect(socket.port, server.port);
      final settled = expectLater(
        task.socket.timeout(const Duration(seconds: 2)),
        throwsA(anything),
      );
      task.cancel();
      await closed.timeout(const Duration(seconds: 2));
      await settled;
    });
  });

  test('a TLS handshake timeout closes the connection', () async {
    await _withSilentTlsServer((server, accepted, closed) async {
      final task = startPinnedHttpsConnection(
        InternetAddress.loopbackIPv4,
        'example.com',
        port: server.port,
        timeout: const Duration(milliseconds: 250),
      );
      await expectLater(task.socket, throwsA(isA<TimeoutException>()));
      await accepted.timeout(const Duration(seconds: 2));
      await closed.timeout(const Duration(seconds: 2));
    });
  });
}
