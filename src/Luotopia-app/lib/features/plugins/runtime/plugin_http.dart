import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../domain/plugin_manifest.dart';
import '../domain/plugin_error.dart';

bool isPublicPluginAddress(InternetAddress address) {
  final b = address.rawAddress;
  if (b.length == 4) {
    return !(b[0] == 0 ||
        b[0] == 10 ||
        b[0] == 127 ||
        b[0] >= 224 ||
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 &&
            (b[1] == 168 || b[1] == 0 || (b[1] == 88 && b[2] == 99))) ||
        (b[0] == 198 &&
            (b[1] == 18 || b[1] == 19 || (b[1] == 51 && b[2] == 100))) ||
        (b[0] == 203 && b[1] == 0 && b[2] == 113));
  }
  // Global unicast only; exclude transition, documentation and special-use ranges.
  return b.length == 16 &&
      (b[0] & 0xe0) == 0x20 &&
      !(b[0] == 0x20 &&
          (b[1] == 0x02 ||
              (b[1] == 0x01 &&
                  (b[2] <= 1 || (b[2] == 0x0d && b[3] == 0xb8))))) &&
      !(b[0] == 0x3f && b[1] == 0xff);
}

/// A [Socket] facade over an established [RawSecureSocket].
///
/// [SecureSocket.secure] detaches the underlying socket before the handshake
/// completes, so the original [Socket] can no longer close it. Driving
/// [RawSecureSocket] directly keeps the handle usable when a handshake has to
/// be cancelled or times out.
class _PinnedSecureSocket extends Stream<Uint8List> implements Socket {
  _PinnedSecureSocket(this._raw) {
    _raw.listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (!_controller.isClosed) {
          _controller.addError(error, stackTrace);
        }
      },
      onDone: _finish,
    );
  }

  final RawSecureSocket _raw;
  final _controller = StreamController<Uint8List>();
  final _done = Completer<void>();
  final _pending = BytesBuilder();
  Completer<void>? _writable;
  Encoding _encoding = utf8;

  void _onEvent(RawSocketEvent event) {
    if (event == RawSocketEvent.read) {
      while (true) {
        final data = _raw.read();
        if (data == null) break;
        if (!_controller.isClosed) {
          _controller.add(data);
        }
      }
    }
    if (event == RawSocketEvent.readClosed && !_controller.isClosed) {
      _controller.close();
    }
    if (event == RawSocketEvent.write) {
      _flush();
      _notifyWritable();
    }
    if (event == RawSocketEvent.closed) {
      _finish();
    }
  }

  void _notifyWritable() {
    final writable = _writable;
    _writable = null;
    writable?.complete();
  }

  void _finish() {
    if (!_controller.isClosed) {
      _controller.close();
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
    _notifyWritable();
  }

  void _flush() {
    while (_pending.length > 0) {
      final bytes = _pending.takeBytes();
      final written = _raw.write(bytes);
      if (written >= bytes.length) {
        break;
      }
      _pending.add(bytes.sublist(written));
      _raw.writeEventsEnabled = true;
      return;
    }
  }

  Future<void> _drain() async {
    while (_pending.length > 0) {
      if (_done.isCompleted) {
        throw const SocketException(
          'TLS connection closed with pending writes',
        );
      }
      _raw.writeEventsEnabled = true;
      final writable = _writable ??= Completer<void>();
      try {
        await writable.future.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        destroy();
        rethrow;
      }
    }
  }

  void _writeBytes(List<int> data) {
    _pending.add(data);
    _flush();
  }

  @override
  InternetAddress get address => _raw.address;

  @override
  int get port => _raw.port;

  @override
  InternetAddress get remoteAddress => _raw.remoteAddress;

  @override
  int get remotePort => _raw.remotePort;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _controller.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  void add(List<int> data) => _writeBytes(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_controller.isClosed) {
      _controller.addError(error, stackTrace);
    }
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.forEach(_writeBytes);
    await _drain();
  }

  @override
  Future<void> flush() => _drain();

  @override
  Future<void> close() async {
    await _drain();
    await _raw.close();
    if (!_done.isCompleted) {
      await _done.future;
    }
  }

  @override
  Future<void> get done => _done.future;

  @override
  void destroy() {
    unawaited(_raw.close().then((_) {}, onError: (_) {}));
    _finish();
  }

  @override
  void write(Object? object) {
    if (object is String) {
      _writeBytes(_encoding.encode(object));
    } else if (object is List<int>) {
      _writeBytes(object);
    } else if (object != null) {
      _writeBytes(_encoding.encode(object.toString()));
    }
  }

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  Encoding get encoding => _encoding;

  @override
  set encoding(Encoding value) => _encoding = value;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _raw.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) => _raw.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _raw.setRawOption(option);
}

/// Connect to an already validated address, then start TLS with the original
/// DNS [host]. Passing the address itself to [SecureSocket.startConnect] would
/// use the IP literal for SNI and certificate verification, which fails for
/// normal DNS-only certificates.
///
/// The TLS handshake is driven through [RawSecureSocket] so cancelling the
/// returned task, or reaching [timeout], closes the TCP connection instead of
/// leaving a handshake that nothing owns.
ConnectionTask<Socket> startPinnedHttpsConnection(
  InternetAddress address,
  String host, {
  int port = 443,
  void Function()? checkActive,
  Duration timeout = const Duration(seconds: 10),
}) {
  RawSocket? raw;
  _PinnedSecureSocket? pinned;
  var released = false;

  void discard(RawSocket socket) {
    unawaited(socket.close().then((_) {}, onError: (_) {}));
  }

  void release() {
    released = true;
    final established = pinned;
    if (established != null) {
      established.destroy();
    } else {
      final connecting = raw;
      if (connecting != null) {
        discard(connecting);
      }
    }
  }

  final future = () async {
    final connected = await RawSocket.connect(address, port, timeout: timeout);
    raw = connected;
    try {
      checkActive?.call();
      if (released) {
        throw const SocketException('Connection attempt cancelled');
      }
      final handshake = RawSecureSocket.secure(connected, host: host);
      // Dart cannot abort a TLS handshake that is already in flight. Close the
      // socket it eventually produces so a late success cannot leak.
      unawaited(
        handshake.then((secured) {
          if (released) {
            discard(secured);
          }
        }, onError: (Object _) {}),
      );
      final secured = await handshake.timeout(
        timeout,
        onTimeout: () {
          released = true;
          discard(connected);
          throw TimeoutException('TLS handshake timed out', timeout);
        },
      );
      final wrapped = pinned = _PinnedSecureSocket(secured);
      checkActive?.call();
      if (released) {
        throw const SocketException('Connection attempt cancelled');
      }
      return wrapped;
    } catch (_) {
      final socket = pinned;
      if (socket != null) {
        socket.destroy();
      } else {
        discard(connected);
      }
      rethrow;
    }
  }();

  return ConnectionTask.fromSocket<Socket>(future, release);
}

class PluginHttpScope {
  PluginHttpScope(this.pluginId, this.hosts, this.checkActive);
  final String pluginId;
  final List<String> hosts;
  final void Function() checkActive;
  final _clients = <HttpClient>{};
  static int _globalRequests = 0, _globalBuffer = 0;
  static final _requests = <String, int>{}, _buffers = <String, int>{};
  int _calls = 0, _traffic = 0;
  int _held = 0;
  bool _closed = false;
  void _active() {
    requirePlugin(!_closed, '请求已取消', 'PLUGIN_DISABLED');
    checkActive();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final c in _clients) {
      c.close(force: true);
    }
    _clients.clear();
    // Include responses awaiting the JS bridge, not only open socket buffers.
    _globalBuffer -= _held;
    _buffers[pluginId] = (_buffers[pluginId] ?? _held) - _held;
    _held = 0;
  }

  Uri _uri(String url) {
    final uri = Uri.tryParse(url);
    requirePlugin(
      uri != null &&
          uri.scheme == 'https' &&
          uri.port == 443 &&
          uri.userInfo.isEmpty &&
          uri.fragment.isEmpty &&
          hosts.contains(uri.host) &&
          InternetAddress.tryParse(uri.host) == null,
      '网络目标未获授权',
      'PERMISSION_DENIED',
    );
    return uri!;
  }

  Future<Map<String, dynamic>> request(Object? raw) async {
    _active();
    requirePlugin(
      ++_calls <= 4 && _globalRequests < 8 && (_requests[pluginId] ?? 0) < 2,
      '网络请求数量超限',
      'RESOURCE_LIMIT_EXCEEDED',
    );
    final data = pluginObject(raw, 'INVALID_INPUT');
    pluginFields(data, {'url', 'method', 'headers', 'body'}, 'INVALID_INPUT');
    var uri = _uri(pluginText(data['url'], 4096, 'INVALID_INPUT'));
    final method = data['method'];
    requirePlugin(
      method == 'GET' || method == 'POST',
      '只支持 GET / POST',
      'INVALID_INPUT',
    );
    final body = data['body'] ?? '';
    requirePlugin(
      body is String && utf8.encode(body).length <= 256 * 1024,
      '请求内容过长',
      'INVALID_INPUT',
    );
    final headers = data['headers'] == null
        ? <String, dynamic>{}
        : pluginObject(data['headers'], 'INVALID_INPUT');
    requirePlugin(headers.length <= 16, '请求头过多', 'INVALID_INPUT');
    for (final e in headers.entries) {
      requirePlugin(
        {
              'accept',
              'content-type',
              'accept-language',
            }.contains(e.key.toLowerCase()) &&
            e.value is String &&
            (e.value as String).length <= 1024 &&
            !(e.value as String).contains(RegExp(r'[\r\n]')),
        '请求头不受支持',
        'PERMISSION_DENIED',
      );
    }
    _globalRequests++;
    _requests[pluginId] = (_requests[pluginId] ?? 0) + 1;
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 10);
    _clients.add(client);
    var finished = false;
    void checkRequest() {
      _active();
      requirePlugin(!finished, '网络请求已结束', 'NETWORK_ERROR');
    }

    void account(int bytes, {bool buffer = false}) {
      checkRequest();
      _traffic += bytes;
      requirePlugin(
        _traffic <= 2 * 1024 * 1024,
        '单次动作网络流量超限',
        'RESOURCE_LIMIT_EXCEEDED',
      );
      if (buffer) {
        requirePlugin(
          (_buffers[pluginId] ?? 0) + bytes <= 4 * 1024 * 1024 &&
              _globalBuffer + bytes <= 16 * 1024 * 1024,
          '网络缓冲超限',
          'RESOURCE_LIMIT_EXCEEDED',
        );
        _held += bytes;
        _buffers[pluginId] = (_buffers[pluginId] ?? 0) + bytes;
        _globalBuffer += bytes;
      }
    }

    try {
      return await (() async {
        for (var redirects = 0; redirects <= 3; redirects++) {
          checkRequest();
          final addresses = await InternetAddress.lookup(uri.host);
          checkRequest();
          requirePlugin(
            addresses.isNotEmpty && addresses.every(isPublicPluginAddress),
            '禁止访问非公网地址',
            'PERMISSION_DENIED',
          );
          final target = uri;
          client.connectionFactory = (url, proxyHost, proxyPort) async {
            checkRequest();
            requirePlugin(
              url.host == target.host && url.port == 443 && proxyHost == null,
              '连接目标不一致',
              'PERMISSION_DENIED',
            );
            // Pin the validated address while keeping the DNS name for
            // SNI and certificate validation.
            return startPinnedHttpsConnection(
              addresses.first,
              target.host,
              checkActive: checkRequest,
            );
          };
          final request = await client.openUrl(method as String, uri);
          checkRequest();
          request.followRedirects = false;
          request.persistentConnection = false;
          headers.forEach((k, v) => request.headers.set(k, v));
          request.headers.set('accept-encoding', 'identity');
          final bytes = utf8.encode(body as String);
          account(bytes.length);
          if (bytes.isNotEmpty) request.add(bytes);
          final response = await request.close();
          if ({301, 302, 303, 307, 308}.contains(response.statusCode)) {
            requirePlugin(
              redirects < 3 && response.headers.value('location') != null,
              '重定向次数超限',
              'NETWORK_ERROR',
            );
            uri = _uri(
              uri.resolve(response.headers.value('location')!).toString(),
            );
            // Do not drain an unbounded redirect body.
            final subscription = response.listen((_) {});
            await subscription.cancel();
            continue;
          }
          requirePlugin(
            response.contentLength <= 1024 * 1024,
            '响应超过 1 MiB',
            'RESOURCE_LIMIT_EXCEEDED',
          );
          final output = BytesBuilder(copy: false);
          await for (final chunk in response) {
            requirePlugin(
              output.length + chunk.length <= 1024 * 1024,
              '响应超过 1 MiB',
              'RESOURCE_LIMIT_EXCEEDED',
            );
            account(chunk.length, buffer: true);
            output.add(chunk);
          }
          checkRequest();
          return <String, dynamic>{
            'status': response.statusCode,
            'headers': {
              for (final name in [
                'content-type',
                'content-language',
                'etag',
                'last-modified',
              ])
                if (response.headers.value(name) != null)
                  name: response.headers.value(name),
            },
            'body': utf8.decode(output.takeBytes(), allowMalformed: true),
          };
        }
        throw const PluginException('NETWORK_ERROR', '网络重定向失败');
      })().timeout(const Duration(seconds: 10));
    } on PluginException {
      rethrow;
    } catch (_) {
      throw const PluginException('NETWORK_ERROR', '插件网络请求失败或超时');
    } finally {
      finished = true;
      client.close(force: true);
      _clients.remove(client);
      _globalRequests--;
      _requests[pluginId] = (_requests[pluginId] ?? 1) - 1;
    }
  }
}
