import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/runtime/plugin_http.dart';

const _tlsFixtures = 'test/features/plugins/fixtures';

Future<SecureServerSocket> _startTlsServer() async {
  final certificate = File(
    '$_tlsFixtures/localhost-test-cert.pem',
  ).readAsBytesSync();
  // The certificate only identifies localhost and is trusted in this test isolate.
  SecurityContext.defaultContext.setTrustedCertificatesBytes(certificate);
  final context = SecurityContext()
    ..useCertificateChainBytes(certificate)
    ..usePrivateKey('$_tlsFixtures/localhost-test-key.pem');
  final server = await SecureServerSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  addTearDown(server.close);
  return server;
}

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
  for (final lengthHeader in ['Content-Length: 5\r\n', '']) {
    test(
      'reads the full TLS response with ${lengthHeader.isEmpty ? 'EOF' : 'Content-Length'} framing',
      () async {
        final server = await _startTlsServer();
        final subscription = server.listen((socket) {
          addTearDown(socket.destroy);
          final request = StringBuffer();
          socket.listen((bytes) {
            request.write(ascii.decode(bytes));
            if (!request.toString().contains('\r\n\r\n')) return;
            socket.write(
              'HTTP/1.1 200 OK\r\n'
              'Connection: close\r\n$lengthHeader\r\nhello',
            );
            unawaited(socket.close());
          });
        });
        addTearDown(subscription.cancel);
        final client = HttpClient()
          ..connectionFactory = (uri, _, _) async => startPinnedHttpsConnection(
            InternetAddress.loopbackIPv4,
            uri.host,
            port: server.port,
          );
        addTearDown(() => client.close(force: true));
        final request = await client.getUrl(
          Uri.parse('https://localhost:${server.port}/'),
        );
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        expect(
          await utf8.decoder
              .bind(response)
              .join()
              .timeout(const Duration(seconds: 3)),
          'hello',
        );
      },
    );
  }

  test('stalled TLS writes report timeout and close the connection', () async {
    final server = await _startTlsServer();
    final accepted = Completer<SecureSocket>();
    final subscription = server.listen(accepted.complete);
    addTearDown(subscription.cancel);
    final client = await startPinnedHttpsConnection(
      InternetAddress.loopbackIPv4,
      'localhost',
      port: server.port,
    ).socket;
    addTearDown(client.destroy);
    final peer = await accepted.future;
    addTearDown(peer.destroy);

    // Keep the peer idle so its receive window fills.
    client.add(Uint8List(8 * 1024 * 1024));
    await expectLater(client.flush(), throwsA(isA<TimeoutException>()));
    await client.done.timeout(const Duration(seconds: 2));
  });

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
