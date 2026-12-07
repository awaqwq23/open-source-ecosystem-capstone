import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/openclaw/application/openclaw_chat_controller.dart';
import 'package:luotopia/features/openclaw/domain/openclaw_models.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class OpenClawSessionsPage extends ConsumerWidget {
  const OpenClawSessionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(openClawChatProvider);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: _text(context, zh: 'OpenClaw 会话', en: 'OpenClaw conversations'),
          trailing: [
            ui.Tooltip(
              tooltip: (context) => Text(_text(context, zh: '新对话', en: 'New chat')),
              child: ui.IconButton.ghost(
                icon: const Icon(AppIcons.add),
                onPressed: () async {
                  await ref
                      .read(openClawChatProvider.notifier)
                      .newConversation();
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
              ),
            ),
          ],
        ),
      ],
      child: SafeArea(
        top: false,
        child: state.conversations.isEmpty
            ? Center(
                child: Text(
                  _text(context, zh: '还没有会话', en: 'No conversations yet'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                itemCount: state.conversations.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final conversation = state.conversations[index];
                  final selected =
                      conversation.id == state.activeConversationId;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    leading: Icon(
                      selected ? AppIcons.selected : AppIcons.aiOutlined,
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    title: Text(
                      _title(context, conversation),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _subtitle(conversation),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: ui.IconButton.ghost(
                      icon: const Icon(AppIcons.delete, size: 18),
                      onPressed: () => ref
                          .read(openClawChatProvider.notifier)
                          .deleteConversation(conversation.id),
                    ),
                    onTap: () async {
                      await ref
                          .read(openClawChatProvider.notifier)
                          .switchConversation(conversation.id);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                  );
                },
              ),
      ),
    );
  }

  String _title(BuildContext context, OpenClawConversation conversation) {
    final title = conversation.title.trim();
    return title.isEmpty ? _text(context, zh: '新对话', en: 'New chat') : title;
  }

  String _subtitle(OpenClawConversation conversation) {
    final updated = conversation.updatedAt;
    if (updated == null) {
      return '';
    }
    return DateFormat('yyyy-MM-dd HH:mm').format(updated.toLocal());
  }

  String _text(BuildContext context, {required String zh, required String en}) {
    return Localizations.localeOf(context).languageCode.startsWith('zh')
        ? zh
        : en;
  }
}
