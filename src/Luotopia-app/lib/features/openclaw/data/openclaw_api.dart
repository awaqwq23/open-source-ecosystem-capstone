import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:luotopia/features/luotopia_auth/data/luotopia_auth_repository.dart';
import 'package:luotopia/features/openclaw/domain/ai_tool_models.dart';
import 'package:luotopia/features/openclaw/domain/openclaw_models.dart';

class OpenClawApi {
  OpenClawApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  static String get baseUrl => LuotopiaAuthRepository.baseUrl;

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('$baseUrl/api/v1/openclaw$path').replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  Future<Map<String, dynamic>> _decodeResponse(http.Response response) async {
    final body = utf8.decode(response.bodyBytes);
    Map<String, dynamic>? decoded;
    if (body.isNotEmpty) {
      try {
        final parsed = jsonDecode(body);
        if (parsed is Map<String, dynamic>) {
          decoded = parsed;
        }
      } on FormatException {
        decoded = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded?['error'];
      final message = error is Map<String, dynamic>
          ? error['message'] as String? ?? '小珞.bot 请求失败'
          : '小珞.bot 请求失败（HTTP ${response.statusCode}）';
      throw OpenClawApiException(
        message,
        code: error is Map<String, dynamic> ? error['code'] as String? : null,
      );
    }
    return decoded ?? const {};
  }

  Future<OpenClawAuthorization> getAuthorization(String token) async {
    final response = await _client
        .get(_uri('/authorization'), headers: _headers(token))
        .timeout(_timeout);
    return OpenClawAuthorization.fromJson(await _decodeResponse(response));
  }

  Future<OpenClawAuthorization> putWhuSession(
    String token, {
    required String deviceId,
    required String casCookie,
    required String educationCookie,
  }) async {
    final response = await _client
        .post(
          _uri('/whu-session'),
          headers: _headers(token),
          body: jsonEncode({
            'device_id': deviceId,
            'cas_cookie': casCookie,
            'education_cookie': educationCookie,
          }),
        )
        .timeout(_timeout);
    return OpenClawAuthorization.fromJson(await _decodeResponse(response));
  }

  Future<void> deleteWhuSession(String token) async {
    final response = await _client
        .delete(_uri('/whu-session'), headers: _headers(token))
        .timeout(_timeout);
    await _decodeResponse(response);
  }

  Future<List<OpenClawConversation>> listConversations(String token) async {
    final response = await _client
        .get(_uri('/conversations'), headers: _headers(token))
        .timeout(_timeout);
    final decoded = await _decodeResponse(response);
    final items = decoded['items'];
    return items is List
        ? items
              .whereType<Map<String, dynamic>>()
              .map(OpenClawConversation.fromJson)
              .toList()
        : const [];
  }

  Future<OpenClawConversation> createConversation(
    String token, {
    String title = '',
  }) async {
    final response = await _client
        .post(
          _uri('/conversations'),
          headers: _headers(token),
          body: jsonEncode({'title': title}),
        )
        .timeout(_timeout);
    final decoded = await _decodeResponse(response);
    final conversation = decoded['conversation'];
    return OpenClawConversation.fromJson(
      conversation is Map<String, dynamic> ? conversation : const {},
    );
  }

  Future<void> deleteConversation(String token, String id) async {
    final response = await _client
        .delete(_uri('/conversations/$id'), headers: _headers(token))
        .timeout(_timeout);
    await _decodeResponse(response);
  }

  Future<List<OpenClawMessage>> listMessages(
    String token,
    String conversationId, {
    int afterSeq = 0,
    int limit = 200,
  }) async {
    final response = await _client
        .get(
          _uri('/conversations/$conversationId/messages', {
            'after_seq': '$afterSeq',
            'limit': '$limit',
          }),
          headers: _headers(token),
        )
        .timeout(_timeout);
    final decoded = await _decodeResponse(response);
    final items = decoded['items'];
    return items is List
        ? items
              .whereType<Map<String, dynamic>>()
              .map(OpenClawMessage.fromJson)
              .toList()
        : const [];
  }

  Future<void> postMessage(String token, String conversationId, String text) async {
    final response = await _client
        .post(
          _uri('/conversations/$conversationId/messages'),
          headers: _headers(token),
          body: jsonEncode({'text': text}),
        )
        .timeout(_timeout);
    await _decodeResponse(response);
  }

  Future<void> putAppToolCatalog(
    String token,
    List<AiToolDescriptor> tools,
  ) async {
    final response = await _client
        .put(
          _uri('/app-tools/catalog'),
          headers: _headers(token),
          body: jsonEncode({
            'tools': [for (final tool in tools) tool.toJson()],
          }),
        )
        .timeout(_timeout);
    await _decodeResponse(response);
  }

  Future<void> postAppToolResult(
    String token, {
    required String requestId,
    required bool isError,
    Object? content,
    String message = '',
  }) async {
    final response = await _client
        .post(
          _uri('/app-tools/results'),
          headers: _headers(token),
          body: jsonEncode({
            'request_id': requestId,
            'is_error': isError,
            'content': content,
            'message': message,
          }),
        )
        .timeout(_timeout);
    await _decodeResponse(response);
  }

  Stream<OpenClawAppToolEvent> streamAppToolCalls(String token) async* {
    final request = http.Request('GET', _uri('/app-tools/stream'));
    request.headers['Authorization'] = 'Bearer $token';
    request.headers['Accept'] = 'text/event-stream';
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 403) {
        throw const OpenClawApiException('尚未授权小珞.bot 使用武大会话');
      }
      throw const OpenClawApiException('小珞.bot 工具通道连接失败');
    }
    var buffer = '';
    await for (final chunk in response.stream.transform(utf8.decoder)) {
      buffer += chunk;
      var boundary = buffer.indexOf('\n\n');
      while (boundary >= 0) {
        final block = buffer.substring(0, boundary);
        buffer = buffer.substring(boundary + 2);
        final event = _parseAppToolSseBlock(block);
        if (event != null) {
          yield event;
        }
        boundary = buffer.indexOf('\n\n');
      }
    }
  }

  OpenClawAppToolEvent? _parseAppToolSseBlock(String block) {
    var event = 'message';
    final dataLines = <String>[];
    for (final line in block.split('\n')) {
      if (line.startsWith('event:')) {
        event = line.substring('event:'.length).trim();
      } else if (line.startsWith('data:')) {
        dataLines.add(line.substring('data:'.length).trim());
      }
    }
    if (dataLines.isEmpty) {
      return null;
    }
    Map<String, dynamic>? decoded;
    try {
      final parsed = jsonDecode(dataLines.join('\n'));
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } on FormatException {
      return null;
    }
    if (decoded == null) {
      return null;
    }
    switch (event) {
      case 'tool_call':
        final requestId = decoded['request_id'] as String? ?? '';
        final tool = decoded['tool'] as String? ?? '';
        if (requestId.isEmpty || tool.isEmpty) {
          return null;
        }
        final rawArguments = decoded['arguments'];
        return OpenClawAppToolCall(
          requestId: requestId,
          tool: tool,
          arguments: rawArguments is Map<String, dynamic>
              ? rawArguments
              : const {},
          deadline: DateTime.tryParse(decoded['deadline'] as String? ?? ''),
        );
      case 'tool_cancel':
        final requestId = decoded['request_id'] as String? ?? '';
        return requestId.isEmpty ? null : OpenClawAppToolCancel(requestId);
      default:
        return null;
    }
  }

  Stream<OpenClawStreamEvent> streamConversation(
    String token,
    String conversationId, {
    int afterSeq = 0,
  }) async* {
    final request = http.Request(
      'GET',
      _uri('/conversations/$conversationId/stream', {'after_seq': '$afterSeq'}),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.headers['Accept'] = 'text/event-stream';
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const OpenClawApiException('小珞.bot 消息流连接失败');
    }
    var buffer = '';
    await for (final chunk in response.stream.transform(utf8.decoder)) {
      buffer += chunk;
      var boundary = buffer.indexOf('\n\n');
      while (boundary >= 0) {
        final block = buffer.substring(0, boundary);
        buffer = buffer.substring(boundary + 2);
        final event = _parseSseBlock(block);
        if (event != null) {
          yield event;
        }
        boundary = buffer.indexOf('\n\n');
      }
    }
  }

  OpenClawStreamEvent? _parseSseBlock(String block) {
    var event = 'message';
    final dataLines = <String>[];
    for (final line in block.split('\n')) {
      if (line.startsWith('event:')) {
        event = line.substring('event:'.length).trim();
      } else if (line.startsWith('data:')) {
        dataLines.add(line.substring('data:'.length).trim());
      }
    }
    if (dataLines.isEmpty) {
      return null;
    }
    Map<String, dynamic>? decoded;
    try {
      final parsed = jsonDecode(dataLines.join('\n'));
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } on FormatException {
      return null;
    }
    if (decoded == null) {
      return null;
    }
    switch (event) {
      case 'message':
        return OpenClawMessageEvent(OpenClawMessage.fromJson(decoded));
      case 'delta':
        return OpenClawDeltaEvent(decoded['text'] as String? ?? '');
      default:
        return null;
    }
  }
}
