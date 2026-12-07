import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/luotopia_auth/domain/luotopia_auth_state.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/openclaw/ai/ai_tool_registry.dart';
import 'package:luotopia/features/openclaw/application/openclaw_auth_controller.dart';
import 'package:luotopia/features/openclaw/domain/ai_tool_models.dart';

final openClawAppToolBridgeProvider = Provider<OpenClawAppToolBridge>((ref) {
  final bridge = OpenClawAppToolBridge(ref);
  ref.onDispose(bridge.dispose);
  bridge.start();
  return bridge;
});

/// 保持 App 与小珞服务端的工具调用通道，并执行 App 内模块/插件注册的 AI 工具。
class OpenClawAppToolBridge {
  OpenClawAppToolBridge(this._ref);

  final Ref _ref;
  StreamSubscription<OpenClawAppToolEvent>? _subscription;
  Timer? _retryTimer;
  String? _token;
  int _epoch = 0;
  int _retryAttempt = 0;
  bool _disposed = false;
  final _cancelled = <String>{};

  static const _retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];

  void start() {
    _ref.listen<LuotopiaAuthState>(luotopiaAuthProvider, (previous, next) {
      _syncConnection();
    });
    _ref.listen<OpenClawAuthState>(openClawAuthProvider, (previous, next) {
      _syncConnection();
    });
    _ref.listen<AiToolRegistry>(aiToolRegistryProvider, (previous, next) {
      unawaited(_syncCatalog());
    });
    _syncConnection();
  }

  bool get _enabled {
    final auth = _ref.read(luotopiaAuthProvider);
    final openClaw = _ref.read(openClawAuthProvider);
    return auth.isAuthenticated && openClaw.authorized;
  }

  void _syncConnection() {
    if (_disposed) {
      return;
    }
    if (!_enabled) {
      _disconnect();
      return;
    }
    final token = _ref.read(luotopiaAuthProvider).accessToken;
    if (token == null || token.isEmpty) {
      _disconnect();
      return;
    }
    if (_subscription != null && _token == token) {
      return;
    }
    _connect(token);
  }

  void _connect(String token) {
    _disconnect(keepRetry: false);
    _token = token;
    final epoch = ++_epoch;
    _subscription = _ref
        .read(openClawApiProvider)
        .streamAppToolCalls(token)
        .listen(
          (event) {
            if (_disposed || epoch != _epoch) {
              return;
            }
            _retryAttempt = 0;
            _handleEvent(event);
          },
          onError: (Object error) {
            if (_disposed || epoch != _epoch) {
              return;
            }
            _scheduleRetry(epoch);
          },
          onDone: () {
            if (_disposed || epoch != _epoch) {
              return;
            }
            _scheduleRetry(epoch);
          },
          cancelOnError: true,
        );
    unawaited(_syncCatalog());
  }

  void _disconnect({bool keepRetry = false}) {
    _epoch++;
    _subscription?.cancel();
    _subscription = null;
    if (!keepRetry) {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
  }

  void _scheduleRetry(int epoch) {
    _subscription = null;
    if (_disposed || _retryTimer != null || !_enabled) {
      return;
    }
    final delay =
        _retryDelays[_retryAttempt.clamp(0, _retryDelays.length - 1).toInt()];
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_disposed || epoch != _epoch) {
        return;
      }
      final token = _ref.read(luotopiaAuthProvider).accessToken;
      if (token != null && token.isNotEmpty) {
        _connect(token);
      }
    });
  }

  Future<void> _syncCatalog() async {
    final token = _ref.read(luotopiaAuthProvider).accessToken;
    if (token == null || token.isEmpty || !_enabled) {
      return;
    }
    try {
      await _ref
          .read(openClawApiProvider)
          .putAppToolCatalog(
            token,
            _ref.read(aiToolRegistryProvider).descriptors,
          );
    } catch (error) {
      debugPrint('[OpenClaw] 同步 App 工具目录失败：$error');
    }
  }

  void _handleEvent(OpenClawAppToolEvent event) {
    switch (event) {
      case OpenClawAppToolCall():
        unawaited(_execute(event));
      case OpenClawAppToolCancel(:final requestId):
        _cancelled.add(requestId);
        if (_cancelled.length > 512) {
          _cancelled.clear();
        }
    }
  }

  Future<void> _execute(OpenClawAppToolCall call) async {
    final registry = _ref.read(aiToolRegistryProvider);
    final descriptor = registry.find(call.tool);
    if (descriptor == null) {
      await _postError(call.requestId, 'tool_not_found', 'App 工具不存在或已停用。');
      return;
    }
    final deadline = call.deadline;
    if (deadline != null && deadline.isBefore(DateTime.now().toUtc())) {
      await _postError(call.requestId, 'deadline_exceeded', '工具调用已超时。');
      return;
    }
    final timeout = Duration(
      milliseconds: descriptor.timeoutMs.clamp(1000, 60000),
    );
    try {
      final result = await registry
          .invoke(_ref, call.tool, call.arguments)
          .timeout(
            timeout,
            onTimeout: () {
              throw const AiToolException('timeout', 'App 工具执行超时。');
            },
          );
      if (_cancelled.remove(call.requestId)) {
        return;
      }
      final encoded = jsonEncode(result);
      if (encoded.length > 256 * 1024) {
        await _postError(call.requestId, 'result_too_large', '工具结果过大。');
        return;
      }
      await _post(call.requestId, isError: false, content: result);
    } on AiToolException catch (error) {
      await _postError(call.requestId, error.code, error.message);
    } catch (error) {
      await _postError(call.requestId, 'app_error', '工具执行失败：$error');
    }
  }

  Future<void> _postError(String requestId, String code, String message) {
    if (_cancelled.remove(requestId)) {
      return Future.value();
    }
    return _post(
      requestId,
      isError: true,
      content: null,
      message: '工具错误（$code）：$message',
    );
  }

  Future<void> _post(
    String requestId, {
    required bool isError,
    required Object? content,
    String message = '',
  }) async {
    final token = _ref.read(luotopiaAuthProvider).accessToken;
    if (token == null || token.isEmpty) {
      return;
    }
    try {
      await _ref
          .read(openClawApiProvider)
          .postAppToolResult(
            token,
            requestId: requestId,
            isError: isError,
            content: content,
            message: message,
          );
    } catch (error) {
      debugPrint('[OpenClaw] 回传 App 工具结果失败：$error');
    }
  }

  void dispose() {
    _disposed = true;
    _disconnect();
  }
}
