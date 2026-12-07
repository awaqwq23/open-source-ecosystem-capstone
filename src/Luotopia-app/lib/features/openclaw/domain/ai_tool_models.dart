class AiToolDescriptor {
  const AiToolDescriptor({
    required this.name,
    required this.description,
    this.title = '',
    this.module = '',
    this.source = 'native',
    this.pluginId = '',
    this.readOnly = true,
    this.inputSchema = const {
      'type': 'object',
      'properties': <String, dynamic>{},
      'additionalProperties': false,
    },
    this.timeoutMs = 15000,
  });

  final String name, title, description, module, source, pluginId;
  final bool readOnly;
  final Map<String, dynamic> inputSchema;
  final int timeoutMs;

  Map<String, dynamic> toJson() => {
    'name': name,
    if (title.isNotEmpty) 'title': title,
    'description': description,
    if (module.isNotEmpty) 'module': module,
    'source': source,
    if (pluginId.isNotEmpty) 'plugin_id': pluginId,
    'read_only': readOnly,
    'input_schema': inputSchema,
    'timeout_ms': timeoutMs,
  };
}

sealed class OpenClawAppToolEvent {
  const OpenClawAppToolEvent();
}

class OpenClawAppToolCall extends OpenClawAppToolEvent {
  const OpenClawAppToolCall({
    required this.requestId,
    required this.tool,
    required this.arguments,
    this.deadline,
  });

  final String requestId, tool;
  final Map<String, dynamic> arguments;
  final DateTime? deadline;
}

class OpenClawAppToolCancel extends OpenClawAppToolEvent {
  const OpenClawAppToolCancel(this.requestId);

  final String requestId;
}
