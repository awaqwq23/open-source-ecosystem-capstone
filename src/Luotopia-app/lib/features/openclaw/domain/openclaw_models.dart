class OpenClawAuthorization {
  const OpenClawAuthorization({
    required this.authorized,
    this.deviceId = '',
    this.scopes = const [],
    this.expiresAt,
    this.updatedAt,
  });

  final bool authorized;
  final String deviceId;
  final List<String> scopes;
  final DateTime? expiresAt;
  final DateTime? updatedAt;

  factory OpenClawAuthorization.fromJson(Map<String, dynamic> json) {
    return OpenClawAuthorization(
      authorized: json['authorized'] == true,
      deviceId: json['device_id'] as String? ?? '',
      scopes: (json['scopes'] as List?)?.whereType<String>().toList() ?? const [],
      expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
    );
  }

}

class OpenClawConversation {
  const OpenClawConversation({
    required this.id,
    required this.title,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory OpenClawConversation.fromJson(Map<String, dynamic> json) {
    return OpenClawConversation(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
    );
  }
}

enum OpenClawMessageRole { user, assistant, tool, unknown }

class OpenClawMessage {
  const OpenClawMessage({
    required this.id,
    required this.seq,
    required this.role,
    this.text = '',
    this.kind = '',
    this.toolName = '',
    this.toolPhase = '',
    this.toolArgs = '',
    this.toolResult = '',
    this.toolIsError = false,
    this.runId = '',
    this.createdAt,
  });

  final String id;
  final int seq;
  final OpenClawMessageRole role;
  final String text;
  final String kind;
  final String toolName;
  final String toolPhase;
  final String toolArgs;
  final String toolResult;
  final bool toolIsError;
  final String runId;
  final DateTime? createdAt;

  factory OpenClawMessage.fromJson(Map<String, dynamic> json) {
    final content = json['content'];
    final contentMap = content is Map<String, dynamic> ? content : const <String, dynamic>{};
    final roleText = json['role'] as String? ?? '';
    return OpenClawMessage(
      id: json['id'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      role: switch (roleText) {
        'user' => OpenClawMessageRole.user,
        'assistant' => OpenClawMessageRole.assistant,
        'tool' => OpenClawMessageRole.tool,
        _ => OpenClawMessageRole.unknown,
      },
      text: contentMap['text'] as String? ?? '',
      kind: contentMap['kind'] as String? ?? '',
      toolName: contentMap['name'] as String? ?? '',
      toolPhase: contentMap['phase'] as String? ?? '',
      toolArgs: contentMap['args'] as String? ?? '',
      toolResult: contentMap['result'] as String? ?? '',
      toolIsError: contentMap['is_error'] == true,
      runId: json['run_id'] as String? ?? '',
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
    );
  }
}

sealed class OpenClawStreamEvent {
  const OpenClawStreamEvent();
}

class OpenClawMessageEvent extends OpenClawStreamEvent {
  const OpenClawMessageEvent(this.message);

  final OpenClawMessage message;
}

class OpenClawDeltaEvent extends OpenClawStreamEvent {
  const OpenClawDeltaEvent(this.text);

  final String text;
}

class OpenClawApiException implements Exception {
  const OpenClawApiException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}
