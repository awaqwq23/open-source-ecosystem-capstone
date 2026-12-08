import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/luotopia_auth/domain/luotopia_auth_state.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/openclaw/application/openclaw_auth_controller.dart';
import 'package:luotopia/features/openclaw/demo/demo_day_plan.dart';
import 'package:luotopia/features/openclaw/domain/openclaw_models.dart';

final openClawChatProvider =
    NotifierProvider<OpenClawChatController, OpenClawChatState>(
      OpenClawChatController.new,
    );

class OpenClawChatState {
  const OpenClawChatState({
    this.loading = true,
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.streamingText = '',
    this.sending = false,
    this.error,
  });

  final bool loading;
  final List<OpenClawConversation> conversations;
  final String? activeConversationId;
  final List<OpenClawMessage> messages;
  final String streamingText;
  final bool sending;
  final String? error;

  OpenClawConversation? get activeConversation {
    final id = activeConversationId;
    if (id == null) {
      return null;
    }
    for (final conversation in conversations) {
      if (conversation.id == id) {
        return conversation;
      }
    }
    return null;
  }

  OpenClawChatState copyWith({
    bool? loading,
    List<OpenClawConversation>? conversations,
    String? activeConversationId,
    List<OpenClawMessage>? messages,
    String? streamingText,
    bool? sending,
    String? error,
    bool clearError = false,
    bool clearActive = false,
  }) {
    return OpenClawChatState(
      loading: loading ?? this.loading,
      conversations: conversations ?? this.conversations,
      activeConversationId: clearActive
          ? null
          : activeConversationId ?? this.activeConversationId,
      messages: messages ?? this.messages,
      streamingText: streamingText ?? this.streamingText,
      sending: sending ?? this.sending,
      error: clearError ? null : error ?? this.error,
    );
  }
}

class OpenClawChatController extends Notifier<OpenClawChatState> {
  static const _sendTimeout = Duration(minutes: 3);
  static const _demoDayPlanEnabled = true;
  static const _streamThrottleInterval = Duration(milliseconds: 60);

  StreamSubscription<OpenClawStreamEvent>? _subscription;
  Timer? _retryTimer;
  Timer? _sendWatchdog;
  Timer? _streamThrottle;
  String _pendingStreamText = '';
  var _epoch = 0;
  var _demoRun = 0;
  var _disposed = false;

  @override
  OpenClawChatState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _epoch++;
      _demoRun++;
      _subscription?.cancel();
      _retryTimer?.cancel();
      _sendWatchdog?.cancel();
      _resetStreamText();
    });
    ref.listen<LuotopiaAuthState>(luotopiaAuthProvider, (previous, next) {
      if (!next.isAuthenticated) {
        _teardown();
        _set(
          const OpenClawChatState(
            loading: false,
            error: '请先登录 Luotopia 账户。',
          ),
        );
        return;
      }
      if (previous?.accessToken != next.accessToken) {
        unawaited(load());
      }
    });
    Future.microtask(load);
    return const OpenClawChatState();
  }

  String? get _token => ref.read(luotopiaAuthProvider).accessToken;

  Future<void> load() async {
    _teardown();
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawChatState(
          loading: false,
          error: '请先登录 Luotopia 账户。',
        ),
      );
      return;
    }
    _set(state.copyWith(loading: true, clearError: true));
    try {
      var conversations = await ref
          .read(openClawApiProvider)
          .listConversations(token);
      if (conversations.isEmpty) {
        final created = await ref
            .read(openClawApiProvider)
            .createConversation(token);
        conversations = [created];
      }
      final activeId = state.activeConversationId;
      final stillExists = conversations.any((it) => it.id == activeId);
      final selectedId = stillExists ? activeId : conversations.first.id;
      _set(
        state.copyWith(
          loading: false,
          conversations: conversations,
          activeConversationId: selectedId,
          messages: const [],
          streamingText: '',
          sending: false,
          clearError: true,
        ),
      );
      await _loadHistoryAndStream();
    } catch (error) {
      _set(
        state.copyWith(
          loading: false,
          error: error.toString(),
        ),
      );
    }
  }

  Future<void> _loadHistoryAndStream() async {
    final token = _token;
    final conversationId = state.activeConversationId;
    if (token == null || conversationId == null) {
      return;
    }
    try {
      final history = await ref
          .read(openClawApiProvider)
          .listMessages(token, conversationId);
      if (_disposed || state.activeConversationId != conversationId) {
        return;
      }
      _set(state.copyWith(messages: history, streamingText: ''));
    } catch (error) {
      _set(state.copyWith(error: error.toString()));
    }
    _openStream();
  }

  void _openStream() {
    final token = _token;
    final conversationId = state.activeConversationId;
    if (token == null || conversationId == null) {
      return;
    }
    final epoch = ++_epoch;
    _subscription?.cancel();
    final afterSeq = state.messages.isEmpty ? 0 : state.messages.last.seq;
    _subscription = ref
        .read(openClawApiProvider)
        .streamConversation(token, conversationId, afterSeq: afterSeq)
        .listen(
          (event) {
            if (_disposed || epoch != _epoch) {
              return;
            }
            switch (event) {
              case OpenClawMessageEvent(:final message):
                _appendMessage(message);
              case OpenClawDeltaEvent(:final text):
                _queueStreamText(text);
            }
          },
          onError: (Object error) {
            if (_disposed || epoch != _epoch) {
              return;
            }
            _set(state.copyWith(error: '消息流连接中断，正在重连…'));
            _scheduleRetry(epoch);
          },
          onDone: () {
            if (_disposed || epoch != _epoch) {
              return;
            }
            _scheduleRetry(epoch);
          },
        );
  }

  void _scheduleRetry(int epoch) {
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 2), () {
      if (_disposed || epoch != _epoch) {
        return;
      }
      _openStream();
    });
  }

  void _appendMessage(OpenClawMessage message) {
    final messages = [...state.messages];
    final index = messages.indexWhere((it) => it.id == message.id);
    if (index >= 0) {
      messages[index] = message;
    } else {
      messages.add(message);
      messages.sort((a, b) => a.seq.compareTo(b.seq));
    }
    final isThinking =
        message.role == OpenClawMessageRole.assistant &&
        message.kind == 'thinking';
    final completed =
        message.role == OpenClawMessageRole.assistant && !isThinking;
    if (completed || isThinking) {
      _resetStreamText();
    }
    if (completed) {
      _clearSendWatchdog();
    }
    final streaming = completed || isThinking ? '' : state.streamingText;
    _set(
      state.copyWith(
        messages: messages,
        streamingText: streaming,
        sending: completed ? false : state.sending,
        clearError: true,
      ),
    );
  }

  void _queueStreamText(String text) {
    _pendingStreamText = text;
    if (_streamThrottle != null) {
      return;
    }
    _streamThrottle = Timer(_streamThrottleInterval, _flushStreamText);
  }

  void _flushStreamText() {
    _streamThrottle = null;
    if (_disposed) {
      return;
    }
    final text = _pendingStreamText;
    if (state.streamingText == text) {
      return;
    }
    _set(state.copyWith(streamingText: text, clearError: true));
  }

  void _resetStreamText() {
    _streamThrottle?.cancel();
    _streamThrottle = null;
    _pendingStreamText = '';
  }

  void _startSendWatchdog() {
    _sendWatchdog?.cancel();
    _sendWatchdog = Timer(_sendTimeout, () {
      if (_disposed || !state.sending) {
        return;
      }
      _set(state.copyWith(sending: false, error: '小珞.bot 响应超时，请稍后重试。'));
    });
  }

  void _clearSendWatchdog() {
    _sendWatchdog?.cancel();
    _sendWatchdog = null;
  }

  Future<void> send(String text) async {
    final token = _token;
    final conversationId = state.activeConversationId;
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.sending) {
      return;
    }
    if (_demoDayPlanEnabled && matchesDayPlanDemo(trimmed)) {
      await _playDemoDayPlan();
      return;
    }
    if (token == null || conversationId == null) {
      return;
    }
    _set(state.copyWith(sending: true, clearError: true));
    _startSendWatchdog();
    try {
      await ref
          .read(openClawApiProvider)
          .postMessage(token, conversationId, trimmed);
    } catch (error) {
      _clearSendWatchdog();
      _set(state.copyWith(sending: false, error: error.toString()));
    }
  }

  Future<void> switchConversation(String conversationId) async {
    if (conversationId == state.activeConversationId) {
      return;
    }
    _teardown();
    _set(
      state.copyWith(
        activeConversationId: conversationId,
        messages: const [],
        streamingText: '',
        sending: false,
        clearError: true,
      ),
    );
    await _loadHistoryAndStream();
  }

  Future<void> newConversation() async {
    final token = _token;
    if (token == null) {
      return;
    }
    try {
      final created = await ref
          .read(openClawApiProvider)
          .createConversation(token);
      final conversations = [created, ...state.conversations];
      _set(
        state.copyWith(
          conversations: conversations,
          activeConversationId: created.id,
          messages: const [],
          streamingText: '',
          sending: false,
          clearError: true,
        ),
      );
      await _loadHistoryAndStream();
    } catch (error) {
      _set(state.copyWith(error: error.toString()));
    }
  }

  Future<void> deleteConversation(String conversationId) async {
    final token = _token;
    if (token == null) {
      return;
    }
    try {
      await ref
          .read(openClawApiProvider)
          .deleteConversation(token, conversationId);
      final conversations = state.conversations
          .where((it) => it.id != conversationId)
          .toList();
      final wasActive = state.activeConversationId == conversationId;
      _set(
        state.copyWith(
          conversations: conversations,
          clearActive: wasActive,
          messages: wasActive ? const [] : null,
          streamingText: wasActive ? '' : null,
          sending: wasActive ? false : null,
        ),
      );
      if (wasActive) {
        if (conversations.isEmpty) {
          await newConversation();
        } else {
          await switchConversation(conversations.first.id);
        }
      }
    } catch (error) {
      _set(state.copyWith(error: error.toString()));
    }
  }

  Future<void> _playDemoDayPlan() async {
    final run = ++_demoRun;
    final random = math.Random();
    _clearSendWatchdog();
    _set(state.copyWith(sending: true, clearError: true));
    var seq = state.messages.isEmpty ? 1 : state.messages.last.seq + 1;
    var counter = 0;
    String nextId() => 'demo_${DateTime.now().microsecondsSinceEpoch}_${counter++}';

    _upsertDemoMessage(
      OpenClawMessage(
        id: nextId(),
        seq: seq++,
        role: OpenClawMessageRole.user,
        text: '帮我规划今日日程',
        createdAt: DateTime.now(),
      ),
    );
    if (!await _demoWait(random, 400, 800, run)) {
      return;
    }

    for (final step in demoDayPlanSteps) {
      if (_disposed || run != _demoRun) {
        return;
      }
      switch (step) {
        case DemoThinkingStep(:final text):
          final id = nextId();
          final messageSeq = seq++;
          final at = DateTime.now();
          _upsertDemoMessage(
            OpenClawMessage(
              id: id,
              seq: messageSeq,
              role: OpenClawMessageRole.assistant,
              kind: 'thinking',
              createdAt: at,
            ),
          );
          if (!await _demoTypeThinking(random, run, id, messageSeq, text, at)) {
            return;
          }
          if (!await _demoWait(random, 150, 350, run)) {
            return;
          }
        case DemoToolStep(:final name, :final args, :final result):
          final id = nextId();
          final messageSeq = seq++;
          final at = DateTime.now();
          _upsertDemoMessage(
            OpenClawMessage(
              id: id,
              seq: messageSeq,
              role: OpenClawMessageRole.tool,
              toolName: name,
              toolPhase: 'start',
              toolArgs: args,
              createdAt: at,
            ),
          );
          if (!await _demoWait(random, 400, 1000, run)) {
            return;
          }
          _upsertDemoMessage(
            OpenClawMessage(
              id: id,
              seq: messageSeq,
              role: OpenClawMessageRole.tool,
              toolName: name,
              toolPhase: 'result',
              toolArgs: args,
              toolResult: result,
              createdAt: at,
            ),
          );
          if (!await _demoWait(random, 150, 350, run)) {
            return;
          }
        case DemoAssistantStep(:final text):
          if (!await _demoWait(random, 500, 900, run)) {
            return;
          }
          if (!await _demoTypeStreaming(random, run, text)) {
            return;
          }
          _upsertDemoMessage(
            OpenClawMessage(
              id: nextId(),
              seq: seq++,
              role: OpenClawMessageRole.assistant,
              text: text,
              createdAt: DateTime.now(),
            ),
          );
          _set(state.copyWith(streamingText: ''));
          if (!await _demoWait(random, 250, 450, run)) {
            return;
          }
      }
    }
    if (_disposed || run != _demoRun) {
      return;
    }
    _set(state.copyWith(sending: false, streamingText: '', clearError: true));
  }

  Future<bool> _demoWait(
    math.Random random,
    int minMs,
    int maxMs,
    int run,
  ) async {
    final ms = minMs + random.nextInt(maxMs - minMs + 1);
    await Future<void>.delayed(Duration(milliseconds: ms));
    return !_disposed && run == _demoRun;
  }

  Duration _demoCharDelay(math.Random random, String char) {
    var ms = 8 + random.nextInt(18);
    if ('，。！？；：、\n'.contains(char)) {
      ms += 80 + random.nextInt(120);
    } else if (char == ' ') {
      ms += 10;
    }
    return Duration(milliseconds: ms);
  }

  Future<bool> _demoTypeThinking(
    math.Random random,
    int run,
    String id,
    int messageSeq,
    String text,
    DateTime at,
  ) async {
    var i = 0;
    while (i < text.length) {
      if (_disposed || run != _demoRun) {
        return false;
      }
      i = math.min(i + 1 + random.nextInt(2), text.length);
      _upsertDemoMessage(
        OpenClawMessage(
          id: id,
          seq: messageSeq,
          role: OpenClawMessageRole.assistant,
          kind: 'thinking',
          text: text.substring(0, i),
          createdAt: at,
        ),
      );
      await Future<void>.delayed(_demoCharDelay(random, text[i - 1]));
    }
    return true;
  }

  Future<bool> _demoTypeStreaming(
    math.Random random,
    int run,
    String text,
  ) async {
    var i = 0;
    while (i < text.length) {
      if (_disposed || run != _demoRun) {
        return false;
      }
      i = math.min(i + 1 + random.nextInt(3), text.length);
      _set(
        state.copyWith(
          streamingText: text.substring(0, i),
          clearError: true,
        ),
      );
      await Future<void>.delayed(_demoCharDelay(random, text[i - 1]));
    }
    return true;
  }

  void _upsertDemoMessage(OpenClawMessage message) {
    final messages = [...state.messages];
    final index = messages.indexWhere((it) => it.id == message.id);
    if (index >= 0) {
      messages[index] = message;
    } else {
      messages.add(message);
      messages.sort((a, b) => a.seq.compareTo(b.seq));
    }
    _set(state.copyWith(messages: messages, clearError: true));
  }

  void _teardown() {
    _epoch++;
    _demoRun++;
    _subscription?.cancel();
    _subscription = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _clearSendWatchdog();
    _resetStreamText();
  }

  void _set(OpenClawChatState next) {
    if (_disposed) {
      return;
    }
    state = next;
  }
}
