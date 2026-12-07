import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/openclaw/ai/agenda_ai_tools.dart';
import 'package:luotopia/features/openclaw/ai/ai_tool_schema.dart';
import 'package:luotopia/features/openclaw/domain/ai_tool_models.dart';
import 'package:luotopia/features/plugins/application/plugin_manager.dart';
import 'package:luotopia/features/plugins/domain/plugin_error.dart';
import 'package:luotopia/features/plugins/runtime/plugin_ai_runtime.dart';

class AiToolException implements Exception {
  const AiToolException(this.code, this.message);

  final String code, message;

  @override
  String toString() => message;
}

typedef AiToolHandler =
    Future<Object?> Function(Ref ref, Map<String, dynamic> arguments);

class AiToolDefinition {
  const AiToolDefinition({required this.descriptor, required this.handler});

  final AiToolDescriptor descriptor;
  final AiToolHandler handler;
}

class AiToolRegistry {
  AiToolRegistry(Map<String, AiToolDefinition> tools)
    : _tools = Map.unmodifiable(tools);

  final Map<String, AiToolDefinition> _tools;

  List<AiToolDescriptor> get descriptors => [
    for (final tool in _tools.values) tool.descriptor,
  ];

  AiToolDescriptor? find(String name) => _tools[name]?.descriptor;

  Future<Object?> invoke(
    Ref ref,
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final tool = _tools[name];
    if (tool == null) {
      throw const AiToolException('tool_not_found', 'App 工具不存在或已停用。');
    }
    try {
      validateAiToolArguments(tool.descriptor.inputSchema, arguments);
    } on AiToolSchemaException catch (error) {
      throw AiToolException('invalid_argument', error.message);
    }
    try {
      return await tool.handler(ref, arguments);
    } on PluginException catch (error) {
      throw AiToolException('plugin_error', error.toString());
    } on AiToolException {
      rethrow;
    } catch (error) {
      throw AiToolException('app_error', '工具执行失败：$error');
    }
  }
}

final aiToolRegistryProvider = Provider<AiToolRegistry>((ref) {
  final manager = ref.watch(pluginManagerProvider);
  final tools = <String, AiToolDefinition>{};

  void add(AiToolDescriptor descriptor, AiToolHandler handler) {
    tools[descriptor.name] = AiToolDefinition(
      descriptor: descriptor,
      handler: handler,
    );
  }

  for (final tool in buildAgendaAiTools()) {
    tools[tool.descriptor.name] = tool;
  }

  add(
    const AiToolDescriptor(
      name: 'app_plugins_list',
      title: '列出 App 插件',
      description: '列出 App 内已安装插件及其启停状态、贡献入口与 AI 工具。只读。',
      module: 'plugins',
      inputSchema: {
        'type': 'object',
        'properties': <String, dynamic>{},
        'additionalProperties': false,
      },
    ),
    (ref, _) async {
      final manager = ref.read(pluginManagerProvider);
      return {
        'items': [
          for (final plugin in manager.list())
            {
              'id': plugin.id,
              'name': plugin.name,
              'enabled': plugin.enabled,
              'source': plugin.source.name,
              'version': plugin.manifest?.version ?? '',
              'contributions': [
                for (final contribution in plugin.contributions)
                  {
                    'id': contribution.id,
                    'title': contribution.title,
                    'route': contribution.route,
                  },
              ],
              'ai_tools': [
                for (final tool in plugin.manifest?.aiTools ?? const [])
                  {
                    'id': tool.id,
                    'title': tool.title,
                    'read_only': tool.readOnly,
                  },
              ],
            },
        ],
      };
    },
  );

  add(
    const AiToolDescriptor(
      name: 'app_plugins_set_enabled',
      title: '启用或停用 App 插件',
      description:
          '启用或停用已安装的 App 插件。写操作：先不带 confirm 调用以取得预览，向用户复述插件与操作并取得明确同意后，再以 confirm=true 调用。',
      module: 'plugins',
      readOnly: false,
      inputSchema: {
        'type': 'object',
        'properties': {
          'plugin_id': {'type': 'string', 'minLength': 1, 'maxLength': 96},
          'enabled': {'type': 'boolean'},
          'confirm': {'type': 'boolean'},
        },
        'required': ['plugin_id', 'enabled'],
        'additionalProperties': false,
      },
    ),
    (ref, arguments) async {
      final pluginId = '${arguments['plugin_id'] ?? ''}'.trim();
      final enabled = arguments['enabled'] == true;
      final manager = ref.read(pluginManagerProvider);
      final plugin = manager.details(pluginId);
      if (arguments['confirm'] != true) {
        return {
          'requires_confirmation': true,
          'plugin_id': plugin.id,
          'name': plugin.name,
          'enabled': enabled,
          'message': '请向用户确认后再以 confirm=true 调用。',
        };
      }
      await manager.setEnabled(plugin.id, enabled);
      return {'ok': true, 'plugin_id': plugin.id, 'enabled': enabled};
    },
  );

  for (final plugin in manager.list()) {
    if (!plugin.enabled) {
      continue;
    }
    final manifest = plugin.manifest;
    if (manifest == null) {
      continue;
    }
    for (final tool in manifest.aiTools) {
      if (!tool.readOnly && !manager.aiWritesAllowed(plugin.id)) {
        continue;
      }
      if (tools.length >= 64) {
        break;
      }
      var name = _pluginToolName(plugin.id, tool.id);
      if (tools.containsKey(name)) {
        name = _pluginToolNameHashed(plugin.id, tool.id);
      }
      add(
        AiToolDescriptor(
          name: name,
          title: tool.title,
          description: tool.description,
          module: 'plugin:${plugin.id}',
          source: 'plugin',
          pluginId: plugin.id,
          readOnly: tool.readOnly,
          inputSchema: tool.inputSchema,
          timeoutMs: tool.timeoutMs,
        ),
        (ref, arguments) => ref
            .read(pluginAiRunnerProvider)
            .invoke(plugin.id, tool.id, arguments),
      );
    }
  }

  return AiToolRegistry(tools);
});

String _pluginToolName(String pluginId, String toolId) {
  final base = 'app_plugin_${pluginId}_$toolId'
      .replaceAll(RegExp('[^a-z0-9_]'), '_')
      .toLowerCase();
  if (base.length <= 64) {
    return base;
  }
  return _pluginToolNameHashed(pluginId, toolId);
}

String _pluginToolNameHashed(String pluginId, String toolId) {
  final base = 'app_plugin_${pluginId}_$toolId'
      .replaceAll(RegExp('[^a-z0-9_]'), '_')
      .toLowerCase();
  final digest = sha256.convert(utf8.encode(base)).toString().substring(0, 8);
  final head = base.length > 55 ? base.substring(0, 55) : base;
  return '${head}_$digest';
}
