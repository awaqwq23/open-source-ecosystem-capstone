import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/openclaw/application/openclaw_auth_controller.dart';
import 'package:luotopia/features/openclaw/application/openclaw_chat_controller.dart';
import 'package:luotopia/features/openclaw/domain/openclaw_models.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:luotopia/shared/presentation/widgets/app_markdown.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class OpenClawChatPage extends ConsumerStatefulWidget {
  const OpenClawChatPage({this.embedded = false, super.key});

  final bool embedded;

  @override
  ConsumerState<OpenClawChatPage> createState() => _OpenClawChatPageState();
}

typedef _ChatSnapshot = ({
  bool loading,
  List<OpenClawMessage> messages,
  bool sending,
  String? error,
});

class _OpenClawChatPageState extends ConsumerState<OpenClawChatPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  var _scrollScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollToBottom();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollScheduled) {
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!_scroll.hasClients) {
        return;
      }
      final position = _scroll.position;
      // 用户向上翻看时不要强行拉回底部。
      if (position.maxScrollExtent - position.pixels > 160) {
        return;
      }
      _scroll.jumpTo(position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(openClawAuthProvider);
    final luotopia = ref.watch(luotopiaAuthProvider);
    final chat = ref.watch(
      openClawChatProvider.select(
        (state) => (
          loading: state.loading,
          messages: state.messages,
          sending: state.sending,
          error: state.error,
        ),
      ),
    );
    final hasStreaming = ref.watch(
      openClawChatProvider.select(
        (state) => state.streamingText.isNotEmpty,
      ),
    );
    ref.listen<OpenClawChatState>(openClawChatProvider, (previous, next) {
      final changed =
          (previous?.messages.length ?? 0) != next.messages.length ||
          (previous?.streamingText ?? '') != next.streamingText;
      if (changed) {
        _scrollToBottom();
      }
    });

    final trailing = [
      ui.Tooltip(
        tooltip: (context) =>
            Text(_text(context, zh: '会话列表', en: 'Conversations')),
        child: ui.IconButton.ghost(
          icon: const Icon(AppIcons.openTimePicker),
          onPressed: () =>
              context.openSecondary(AppRoutePaths.openclawSessions),
        ),
      ),
      ui.Tooltip(
        tooltip: (context) => Text(_text(context, zh: '新对话', en: 'New chat')),
        child: ui.IconButton.ghost(
          icon: const Icon(AppIcons.add),
          onPressed: () =>
              ref.read(openClawChatProvider.notifier).newConversation(),
        ),
      ),
    ];

    return ui.Scaffold(
      headers: [
        if (widget.embedded)
          buildTabAppBar(title: '小珞.bot', trailing: trailing)
        else
          buildSecondaryAppBar(
            context,
            title: '小珞.bot',
            onBack: () {
              final navigator = Navigator.of(context);
              if (navigator.canPop()) {
                navigator.pop();
              } else {
                context.goPrimary(AppRoutePaths.ai);
              }
            },
            trailing: trailing,
          ),
      ],
      child: SafeArea(
        top: false,
        child: auth.busy
            ? _buildSyncing(context)
            : auth.authorized
            ? _buildChat(context, chat, hasStreaming)
            : _buildAuthorizationGate(context, auth, luotopia.isAuthenticated),
      ),
    );
  }

  Widget _buildSyncing(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            _text(context, zh: '正在同步武大会话…', en: 'Syncing WHU session…'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthorizationGate(
    BuildContext context,
    OpenClawAuthState auth,
    bool luotopiaAuthenticated,
  ) {
    final needsLuotopia =
        !luotopiaAuthenticated ||
        auth.status == OpenClawAuthStatus.needsLuotopiaLogin;
    final needsWhu = auth.status == OpenClawAuthStatus.needsWhuLogin;
    final hasError = auth.status == OpenClawAuthStatus.error;
    final title = needsLuotopia
        ? _text(context, zh: '请先登录 Luotopia 账户', en: 'Sign in to Luotopia first')
        : needsWhu
        ? _text(
            context,
            zh: '请先登录武汉大学统一认证',
            en: 'Sign in to WHU first',
          )
        : _text(context, zh: '小珞.bot 暂不可用', en: '小珞.bot is unavailable');
    final description = hasError
        ? auth.message
        : needsWhu
        ? _text(
            context,
            zh: '小珞.bot 会直接使用 App 的武大会话，无需单独授权。',
            en: '小珞.bot uses the app’s WHU session automatically; no separate authorization is needed.',
          )
        : _text(
            context,
            zh: '登录后小珞.bot 会自动使用 App 的武大会话。',
            en: 'After signing in, 小珞.bot will use the app’s WHU session automatically.',
          );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.aiOutlined, size: 42),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              description ?? '',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              children: [
                if (needsLuotopia)
                  ui.PrimaryButton(
                    onPressed: () =>
                        context.openSecondary(AppRoutePaths.luotopiaLogin),
                    child: Text(_text(context, zh: '登录 Luotopia', en: 'Sign in')),
                  ),
                if (needsWhu)
                  ui.PrimaryButton(
                    onPressed: () => context.openSecondary(
                      AppRoutePaths.whuAccountLogin,
                    ),
                    child: Text(_text(context, zh: '登录武大', en: 'Sign in to WHU')),
                  ),
                if (hasError || (!needsLuotopia && !needsWhu))
                  ui.OutlineButton(
                    onPressed: () =>
                        ref.read(openClawAuthProvider.notifier).sync(),
                    child: Text(_text(context, zh: '重试', en: 'Retry')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChat(
    BuildContext context,
    _ChatSnapshot state,
    bool hasStreaming,
  ) {
    final items = <Widget>[
      for (final message in state.messages) _buildMessage(context, message),
      if (hasStreaming) const _StreamingBubble(),
    ];
    return Column(
      children: [
        if (state.error != null) _ErrorBanner(message: state.error!),
        Expanded(
          child: state.loading && items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? _EmptyHint()
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: items,
                ),
        ),
        _Composer(
          controller: _input,
          sending: state.sending,
          onSend: (text) {
            ref.read(openClawChatProvider.notifier).send(text);
            _input.clear();
          },
        ),
      ],
    );
  }

  Widget _buildMessage(BuildContext context, OpenClawMessage message) {
    switch (message.role) {
      case OpenClawMessageRole.user:
        return _UserBubble(text: message.text);
      case OpenClawMessageRole.assistant:
        if (message.text.trim().isEmpty) {
          return const SizedBox.shrink();
        }
        if (message.kind == 'thinking') {
          return _ThinkingBlock(text: message.text);
        }
        return _AssistantBubble(text: message.text, streaming: false);
      case OpenClawMessageRole.tool:
        return _ToolCard(message: message);
      case OpenClawMessageRole.unknown:
        return const SizedBox.shrink();
    }
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(top: 8, bottom: 4, left: 40),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          text,
          style: theme.textTheme.bodyLarge?.copyWith(
            height: 1.5,
            color: theme.colorScheme.onPrimary,
          ),
        ),
      ),
    );
  }
}

class _StreamingBubble extends ConsumerWidget {
  const _StreamingBubble();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(
      openClawChatProvider.select((state) => state.streamingText),
    );
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    return _AssistantBubble(text: text, streaming: true);
  }
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble({required this.text, required this.streaming});

  final String text;
  final bool streaming;

  void _openInternalLink(BuildContext context, String? href) {
    if (href == null || !href.startsWith('luotopia://')) {
      return;
    }
    final path = '/${href.substring('luotopia://'.length)}';
    context.openSecondary(path);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4, right: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 流式阶段用纯文本，避免每帧重排整段 Markdown。
            if (streaming)
              Text(
                text,
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
              )
            else
              AppMarkdown(
                data: text,
                onTapLink: (linkText, href, title) =>
                    _openInternalLink(context, href),
              ),
            if (streaming)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '▍',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThinkingBlock extends StatelessWidget {
  const _ThinkingBlock({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4, right: 24),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                AppIcons.thinking,
                size: 15,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                '思考',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.55,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.message});

  final OpenClawMessage message;

  static const _labels = {
    'luotopia_timetable_current': '查询我的课表',
    'luotopia_timetable_import_preview': '预览课表导入',
    'luotopia_scores_list': '查询我的成绩',
    'luotopia_scores_summary': '汇总成绩与绩点',
    'luotopia_classroom_search': '查询空闲教室',
    'luotopia_classroom_filters': '获取空闲教室筛选器',
    'luotopia_weather_current': '查询校园天气',
    'luotopia_notifications_list': '查询校园通知',
    'luotopia_school_timetable_terms': '查询全校课表学期',
    'luotopia_school_timetable_search_courses': '检索全校课表',
    'luotopia_school_timetable_class_detail': '查询教学班详情',
    'luotopia_course_review_subject': '查询课程评价概览',
    'luotopia_course_review_list_reviews': '查询课程评价正文',
    'luotopia_sports_projects': '查询运动项目',
    'luotopia_sports_venues': '查询运动场馆',
    'luotopia_sports_availability': '查询场馆可约时段',
    'luotopia_sports_orders': '查询场馆订单',
    'luotopia_sports_rules': '查询场馆预约规则',
    'luotopia_sports_bulletins': '查询场馆公告',
    'luotopia_sports_blacklist': '查询场馆预约限制',
    'luotopia_sports_cancel_order': '取消场馆订单',
    'luotopia_sports_apply_refund': '申请场馆订单退款',
    'luotopia_sports_delete_order': '删除场馆订单记录',
    'luotopia_app_open': '打开应用页面',
    'luotopia_app_tools': '获取 App 工具目录',
    'luotopia_app_call': '调用 App 工具',
    'luotopia_agenda_list_items': '查询我的清单',
    'luotopia_timetable_list': '列出我的课表',
    'luotopia_timetable_courses': '查询课表课程',
    'luotopia_info_list_feeds': '列出信息源',
    'luotopia_info_list_articles': '检索信息文章',
    'luotopia_info_get_article': '读取文章正文',
    'luotopia_study_materials_overview': '学习资料概览',
    'luotopia_study_materials_courses': '检索学习资料课程',
    'luotopia_study_materials_entries': '查看学习资料目录',
    'luotopia_study_materials_entry': '查看学习资料条目',
    'luotopia_study_materials_search': '搜索学习资料',
    'app_agenda_list': '查询我的清单',
    'app_agenda_create': '新建清单事项',
    'app_plugins_list': '列出 App 插件',
    'app_plugins_set_enabled': '启停 App 插件',
    'app_plugin_luotopia_audit_course_search_courses': '蹭课检索',
    'app_plugin_luotopia_grading_stats': '成绩样本统计',
    'app_plugin_luotopia_library_list': '查看借阅台账',
    'app_plugin_org_openwhu_meal_picker_pick': '中午吃什么',
    'memory_search': '检索记忆',
    'memory_recall': '检索记忆',
    'memory_get': '读取记忆',
    'whu_http': '访问武大系统',
  };

  static String? _formatPayload(String raw, {int maxLines = 6, int maxValue = 120}) {
    final text = raw.trim();
    if (text.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        final lines = <String>[];
        for (final entry in decoded.entries) {
          final rawValue = entry.value;
          final value = rawValue is String ? rawValue : jsonEncode(rawValue);
          final clipped = value.length > maxValue
              ? '${value.substring(0, maxValue)}…'
              : value;
          lines.add('${entry.key}：$clipped');
          if (lines.length >= maxLines) {
            break;
          }
        }
        return lines.isEmpty ? null : lines.join('\n');
      }
      if (decoded is List) {
        return decoded.isEmpty ? null : '共 ${decoded.length} 项';
      }
    } catch (_) {
      // 非 JSON 文本直接截断展示。
    }
    return text.length > maxValue * 2
        ? '${text.substring(0, maxValue * 2)}…'
        : text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = message.toolPhase == 'result';
    final title = _labels[message.toolName] ?? message.toolName;
    final statusText = !done
        ? '执行中…'
        : message.toolIsError
        ? '失败'
        : '已完成';
    final statusColor = !done
        ? theme.colorScheme.onSurfaceVariant
        : message.toolIsError
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    final argsText = _formatPayload(message.toolArgs);
    final resultText = done
        ? _formatPayload(message.toolResult, maxLines: 4, maxValue: 90)
        : null;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.toolCall, size: 18, color: statusColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                statusText,
                style: theme.textTheme.bodySmall?.copyWith(color: statusColor),
              ),
            ],
          ),
          if (argsText != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 28),
              child: Text(
                argsText,
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (resultText != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 28),
              child: Text(
                '结果：$resultText',
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ui.TextField(
              controller: controller,
              minLines: 1,
              maxLines: 5,
              hintText: _text(context, zh: '问问小珞.bot…', en: 'Ask 小珞.bot…'),
              textInputAction: TextInputAction.send,
              onSubmitted: (value) {
                if (!sending && value.trim().isNotEmpty) {
                  onSend(value);
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          ui.Tooltip(
            tooltip: (context) => Text(_text(context, zh: '发送', en: 'Send')),
            child: ui.IconButton.primary(
              icon: Icon(sending ? Icons.hourglass_empty : Icons.send_outlined),
              onPressed: sending
                  ? null
                  : () {
                      final text = controller.text;
                      if (text.trim().isNotEmpty) {
                        onSend(text);
                      }
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        _text(
          context,
          zh: '向小珞.bot 询问课表、成绩、空闲教室等校园信息。',
          en: 'Ask 小珞.bot about your timetable, scores, or empty classrooms.',
        ),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.55),
      child: Text(message, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

String _text(BuildContext context, {required String zh, required String en}) {
  return Localizations.localeOf(context).languageCode.startsWith('zh') ? zh : en;
}
