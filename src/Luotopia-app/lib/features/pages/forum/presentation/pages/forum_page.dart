import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/localization/locale_extensions.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

const _topics = [
  (
    id: 'study-spots',
    category: '自习情报',
    title: '下一节课前，去哪儿坐一会？',
    body: '只有一小时空档时，你会留在教学楼，还是去图书馆？推荐一个你常去的角落，也说说它适合安静阅读还是小组讨论。',
    icon: Icons.chair_outlined,
  ),
  (
    id: 'campus-walks',
    category: '珞珈漫步',
    title: '把你最喜欢的一段校园路留下来',
    body: '从哪儿出发，走到哪里，最适合什么时间？用三句话写一条下课后就能出发的散步路线。',
    icon: Icons.directions_walk_outlined,
  ),
  (
    id: 'course-tips',
    category: '课程交流',
    title: '送给第一次上这门课的同学一句话',
    body: '哪次实验、哪本参考书，或者哪种复习方法真的帮到了你？写下课程名和一条具体建议。',
    icon: Icons.menu_book_outlined,
  ),
];

class ForumPage extends StatelessWidget {
  const ForumPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ui.Scaffold(
      headers: [buildTabAppBar(title: context.l10n.forumTitle)],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          Text('校园话题', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          const Text('留言仅保存在此设备。'),
          const SizedBox(height: 16),
          for (final topic in _topics)
            _TopicCard(key: ValueKey(topic.id), topic: topic),
        ],
      ),
    );
  }
}

typedef _Topic = ({
  String id,
  String category,
  String title,
  String body,
  IconData icon,
});

class _TopicCard extends ConsumerStatefulWidget {
  const _TopicCard({super.key, required this.topic});
  final _Topic topic;

  @override
  ConsumerState<_TopicCard> createState() => _TopicCardState();
}

class _TopicCardState extends ConsumerState<_TopicCard> {
  final _draft = TextEditingController();
  bool _saving = false;
  String? _error;
  String get _key => 'forum.localReplies.${widget.topic.id}';

  Future<void> _save() async {
    if (_saving) return;
    final message = _draft.text.trim();
    if (message.isEmpty) {
      setState(() => _error = '请先写下你的留言');
      return;
    }
    final prefs = ref.read(sharedPreferencesProvider);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (prefs == null ||
          !await prefs.setStringList(_key, [
            ...?prefs.getStringList(_key),
            message,
          ])) {
        throw StateError('storage unavailable');
      }
      if (mounted) _draft.clear();
    } catch (_) {
      if (mounted) _error = '保存失败，请重试';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.topic;
    final theme = Theme.of(context);
    final replies =
        ref.watch(sharedPreferencesProvider)?.getStringList(_key) ?? const [];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(topic.icon, color: theme.colorScheme.primary),
        title: Text(topic.title),
        subtitle: Text(
          replies.isEmpty
              ? topic.category
              : '${topic.category} · ${replies.length} 条本机留言',
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          Text(topic.body),
          for (final reply in replies.reversed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('我 · $reply'),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _draft,
            enabled: !_saving,
            maxLines: 3,
            minLines: 1,
            maxLength: 300,
            decoration: InputDecoration(labelText: '写条留言', errorText: _error),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('保存留言'),
            ),
          ),
        ],
      ),
    );
  }
}
