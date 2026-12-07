import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/openclaw/ai/ai_tool_schema.dart';
import 'package:luotopia/features/whu_auth/whu_auth.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';

import '../application/plugin_manager.dart';
import '../domain/plugin_error.dart';
import '../domain/plugin_manifest.dart';
import 'plugin_engine.dart';
import 'plugin_http.dart';
import 'plugin_location.dart';
import 'plugin_school_timetable.dart';

final pluginAiRunnerProvider = Provider<PluginAiRunner>((ref) {
  final runner = PluginAiRunner(ref);
  ref.onDispose(runner.dispose);
  return runner;
});

/// 串行执行同一插件的 AI 工具调用，避免共享无头引擎并发。
class PluginAiRunner {
  PluginAiRunner(this._ref);

  final Ref _ref;
  final _runtimes = <String, PluginAiRuntime>{};
  final _queues = <String, Future<void>>{};
  var _disposed = false;

  Future<Object?> invoke(
    String pluginId,
    String toolId,
    Map<String, dynamic> arguments,
  ) {
    if (_disposed) {
      throw const PluginException('PLUGIN_DISABLED', '插件 AI 执行器已关闭');
    }
    final manager = _ref.read(pluginManagerProvider);
    final details = manager.details(pluginId);
    if (!details.enabled) {
      throw const PluginException('PLUGIN_DISABLED', '插件已停用');
    }
    final manifest = details.manifest;
    if (manifest == null) {
      throw const PluginException('PLUGIN_NOT_FOUND', '插件没有可执行的 AI 接口');
    }
    final declaration = manifest.aiTools.where((tool) => tool.id == toolId);
    if (declaration.isEmpty) {
      throw const PluginException('PLUGIN_NOT_FOUND', '插件 AI 工具不存在');
    }
    final tool = declaration.first;
    try {
      validateAiToolArguments(tool.inputSchema, arguments);
    } on AiToolSchemaException catch (error) {
      throw PluginException('INVALID_INPUT', error.message);
    }

    final previous = _queues[pluginId] ?? Future<void>.value();
    final result = previous.then((_) async {
      final runtime = _runtimes.putIfAbsent(
        pluginId,
        () => PluginAiRuntime(_ref, pluginId),
      );
      try {
        return await runtime.invoke(tool, arguments);
      } catch (_) {
        runtime.dispose();
        _runtimes.remove(pluginId);
        rethrow;
      }
    });
    _queues[pluginId] = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  void dispose() {
    _disposed = true;
    for (final runtime in _runtimes.values) {
      runtime.dispose();
    }
    _runtimes.clear();
  }
}

class PluginAiRuntime {
  PluginAiRuntime(Ref ref, this.pluginId)
    : _ref = ref,
      _generation = ref.read(pluginManagerProvider).generation(pluginId) {
    _manager.addListener(_changed);
  }

  final Ref _ref;
  final String pluginId;
  final int _generation;
  PluginEngine? _engine;
  PluginHttpScope? _http;
  bool _active = false;
  bool _disposed = false;
  int _calls = 0;
  int _pending = 0;
  PluginLocation? _location;

  PluginManager get _manager => _ref.read(pluginManagerProvider);

  PluginSummary get _details => _manager.details(pluginId);

  PluginManifest get _manifest {
    final manifest = _details.manifest;
    if (manifest == null) {
      throw const PluginException('PLUGIN_NOT_FOUND', '插件没有可执行的 AI 接口');
    }
    return manifest;
  }

  void _check() {
    requirePlugin(!_disposed, '插件 AI 执行器已关闭', 'PLUGIN_DISABLED');
    final details = _details;
    requirePlugin(details.enabled, '插件已停用', 'PLUGIN_DISABLED');
    requirePlugin(
      _manager.generation(pluginId) == _generation,
      '插件已变更，请重试',
      'PLUGIN_DISABLED',
    );
  }

  void _changed() {
    if (_disposed) {
      return;
    }
    try {
      _check();
    } catch (_) {
      dispose();
    }
  }

  Future<Object?> invoke(
    PluginAiTool tool,
    Map<String, dynamic> arguments,
  ) async {
    _check();
    requirePlugin(!_active, '正在处理上一次操作', 'RESOURCE_LIMIT_EXCEEDED');
    await _ensureStarted();
    return _invoke('aiTool', {
      'name': tool.id,
      'arguments': arguments,
    }, allowWrites: !tool.readOnly && _manager.aiWritesAllowed(pluginId));
  }

  Future<void> _ensureStarted() async {
    final details = _details;
    final manifest = _manifest;
    if (_engine != null) {
      return;
    }
    final engine = PluginEngine();
    try {
      await engine.start(
        pluginId,
        details.script!,
        apiVersion: manifest.apiVersion,
        requiresAiTool: true,
        headless: true,
      );
      _engine = engine;
      await _invoke('activate', {}, allowWrites: false);
    } catch (_) {
      engine.close();
      _engine = null;
      rethrow;
    }
  }

  Future<Object?> _invoke(
    String method,
    Map<String, dynamic> payload, {
    required bool allowWrites,
  }) async {
    _check();
    final engine = _engine;
    if (engine == null) {
      throw const PluginException('PLUGIN_DISABLED', '插件执行器已关闭');
    }
    final manifest = _manifest;
    _active = true;
    _calls = 0;
    _pending = 0;
    _http = PluginHttpScope(pluginId, manifest.networkHosts, () {
      _check();
      requirePlugin(_active, '动作已结束', 'PLUGIN_DISABLED');
    });
    try {
      return await engine.invoke(method, payload, _context(manifest), (
        name,
        args,
      ) async {
        _check();
        requirePlugin(_active, '动作已结束', 'PLUGIN_DISABLED');
        requirePlugin(
          ++_calls <= 32 && _pending < 16,
          '宿主调用过多',
          'RESOURCE_LIMIT_EXCEEDED',
        );
        requirePlugin(
          utf8.encode(jsonEncode(args)).length <= 256 * 1024,
          '调用参数过大',
          'INVALID_INPUT',
        );
        _pending++;
        try {
          return await _capability(method, manifest, allowWrites, name, args);
        } finally {
          _pending--;
        }
      });
    } on PluginException {
      _resetEngine();
      rethrow;
    } catch (_) {
      _resetEngine();
      rethrow;
    } finally {
      _active = false;
      _http?.close();
      _http = null;
    }
  }

  Map<String, dynamic> _context(PluginManifest manifest) => {
    'pluginId': pluginId,
    'contributionId': '',
    'viewId': 'ai',
    'locale': 'zh',
    'theme': 'light',
    'config': _manager.configuration(pluginId),
  };

  Future<Object?> _capability(
    String activeMethod,
    PluginManifest manifest,
    bool allowWrites,
    String name,
    List<dynamic> args,
  ) async {
    if (name.startsWith('storage.')) {
      requirePlugin(
        manifest.permissions.contains('storage.self'),
        '未授权插件存储',
        'PERMISSION_DENIED',
      );
      requirePlugin(
        args.length == (name == 'storage.set' ? 2 : 1) && args.first is String,
        '存储参数不正确',
        'INVALID_INPUT',
      );
      if (name == 'storage.get') {
        return _manager.storageGet(pluginId, args.first as String);
      }
      requirePlugin(allowWrites, '该 AI 工具为只读，不能修改插件数据', 'PERMISSION_DENIED');
      requirePlugin(
        activeMethod == 'aiTool',
        '只能在 AI 工具调用时修改数据',
        'PERMISSION_DENIED',
      );
      requirePlugin(
        name == 'storage.set' || name == 'storage.remove',
        '未知存储方法',
        'PERMISSION_DENIED',
      );
      await _manager.storageWrite(
        pluginId,
        args.first as String,
        args.length == 2 ? args[1] : null,
        expectedGeneration: _generation,
        remove: name == 'storage.remove',
      );
      return null;
    }
    if (name == 'location.get') {
      requirePlugin(
        manifest.permissions.contains('location.read'),
        '未授权读取位置',
        'PERMISSION_DENIED',
      );
      requirePlugin(
        activeMethod == 'aiTool' || activeMethod == 'activate',
        '当前阶段不能读取位置',
        'PERMISSION_DENIED',
      );
      requirePlugin(args.isEmpty, '定位参数不正确', 'INVALID_INPUT');
      _location ??= PluginLocation();
      return _location!.get();
    }
    if (name.startsWith('schoolTimetable.')) {
      requirePlugin(
        activeMethod == 'aiTool',
        '只能在 AI 工具调用时读取教务课表',
        'PERMISSION_DENIED',
      );
      requirePlugin(
        manifest.permissions.contains('schoolTimetable.read'),
        '未授权读取教务课表',
        'PERMISSION_DENIED',
      );
      final capability = PluginSchoolTimetable(
        isAuthenticated: () => _ref.read(whuAuthProvider).isAuthenticated,
        ownsTimetable: (id) => _ref
            .read(schoolTimetableProvenanceProvider)
            .timetableIds
            .contains(id),
        store: () => _ref.read(courseTimetableRepositoryProvider),
        items: () => _ref.read(agendaItemRepositoryProvider),
      );
      return capability.read(
        name,
        args,
        authorized: manifest.permissions.contains('schoolTimetable.read'),
      );
    }
    if (name == 'http.request') {
      requirePlugin(
        manifest.permissions.contains('network.https'),
        '未授权网络访问',
        'PERMISSION_DENIED',
      );
      requirePlugin(
        activeMethod == 'aiTool',
        '只能在 AI 工具调用时访问网络',
        'PERMISSION_DENIED',
      );
      requirePlugin(args.length == 1, '网络参数不正确', 'INVALID_INPUT');
      final request = args.first;
      final requestMethod = request is Map ? '${request['method']}' : '';
      requirePlugin(
        allowWrites || requestMethod == 'GET',
        '只读 AI 工具只能发起 GET 请求',
        'PERMISSION_DENIED',
      );
      return _http!.request(request);
    }
    requirePlugin(false, '不支持此宿主能力', 'PERMISSION_DENIED');
    return null;
  }

  void _resetEngine() {
    _engine?.close();
    _engine = null;
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _manager.removeListener(_changed);
    _resetEngine();
    _http?.close();
    _http = null;
  }
}
