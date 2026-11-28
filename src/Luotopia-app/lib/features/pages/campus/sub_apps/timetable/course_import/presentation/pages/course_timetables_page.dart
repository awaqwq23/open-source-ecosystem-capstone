import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart' as files;
import 'package:share_plus/share_plus.dart';
import 'package:luotopia/features/pages/campus/sub_apps/timetable/course_import/data/whu_course_import_service.dart';
import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/domain/entities/course_timetable.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class CourseTimetablesPage extends ConsumerStatefulWidget {
  const CourseTimetablesPage({super.key});

  @override
  ConsumerState<CourseTimetablesPage> createState() =>
      _CourseTimetablesPageState();
}

class _CourseTimetablesPageState extends ConsumerState<CourseTimetablesPage> {
  bool _fileBusy = false;

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(courseTimetableRepositoryProvider);
    final isZh = _isChinese(context);

    return ui.Scaffold(
      headers: [
        ui.AppBar(
          leading: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.back),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
          title: Text(isZh ? '课程表与导入' : 'Course Tables & Import'),
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.add),
              onPressed: () => _createEmptyTimetable(context, ref),
            ),
          ],
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionTitle(text: isZh ? '导入来源' : 'Import Sources'),
          ListTile(
            leading: const Icon(AppIcons.web),
            title: Text(isZh ? '武汉大学教务系统' : 'WHU Academic System'),
            subtitle: Text(
              isZh ? '通过内嵌网页登录并导入课程' : 'Import courses via embedded web login',
            ),
            trailing: const Icon(AppIcons.drillIn),
            onTap: () =>
                context.openSecondary(AppRoutePaths.campusTimetableImportWhu),
          ),
          ListTile(
            leading: const Icon(AppIcons.import),
            title: Text(isZh ? 'Wakeup 分享口令/链接' : 'Wakeup Share Link/Code'),
            subtitle: Text(
              isZh ? '从分享文本导入课程表' : 'Import timetable from shared text',
            ),
            trailing: const Icon(AppIcons.drillIn),
            onTap: () => context.openSecondary(
              AppRoutePaths.campusTimetableImportWakeup,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.file_open_outlined),
            title: Text(isZh ? '导入教务课表文件' : 'Import WHU timetable file'),
            subtitle: const Text('JSON · kbList'),
            onTap: _fileBusy ? null : () => _withFile(_importFile),
          ),
          const SizedBox(height: 12),
          _SectionTitle(text: isZh ? '课程表列表' : 'Timetables'),
          if (store.timetables.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Text(
                isZh
                    ? '还没有课程表，先从上方导入或手动创建。'
                    : 'No timetable yet. Import or create one first.',
              ),
            )
          else
            for (final timetable in store.timetables)
              ListTile(
                leading: Icon(
                  store.isSelected(timetable.id)
                      ? AppIcons.selected
                      : AppIcons.itemTypeCourse,
                ),
                title: Text(timetable.name),
                subtitle: Text(
                  _sourceLabel(context, timetable.source, timetable.termLabel),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ui.IconButton.ghost(
                      icon: const Icon(AppIcons.selected),
                      onPressed: store.isSelected(timetable.id)
                          ? null
                          : () => ref
                                .read(
                                  courseTimetableRepositoryProvider.notifier,
                                )
                                .setSelectedTimetables({timetable.id}),
                    ),
                    IconButton(
                      tooltip: isZh ? '导出教务 JSON' : 'Export WHU JSON',
                      icon: const Icon(Icons.ios_share),
                      onPressed: _fileBusy
                          ? null
                          : () => _withFile(() => _exportFile(timetable)),
                    ),
                    ui.IconButton.ghost(
                      icon: const Icon(AppIcons.delete),
                      onPressed: () =>
                          _deleteTimetable(context, ref, timetable.id),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _withFile(Future<void> Function() action) async {
    if (_fileBusy) return;
    setState(() => _fileBusy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _fileBusy = false);
    }
  }

  Future<DateTime?> _pickStart(DateTime? date) => showDatePicker(
    context: context,
    helpText: _isChinese(context)
        ? '选择开学日期（所在周为第一周）'
        : 'Select first day of term',
    initialDate: date ?? DateTime.now(),
    firstDate: DateTime(2000),
    lastDate: DateTime(2100, 12, 31),
  );

  Future<void> _importFile() async {
    final file = await files.openFile(
      acceptedTypeGroups: const [
        files.XTypeGroup(
          label: 'JSON',
          extensions: ['json'],
          mimeTypes: ['application/json', 'text/plain'],
          uniformTypeIdentifiers: ['public.json'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    if (await file.length() > 4 * 1024 * 1024) {
      throw const FormatException('课表文件超过 4 MiB');
    }
    final json = jsonDecode(utf8.decode(await file.readAsBytes()));
    if (json is! Map<String, dynamic>) throw const FormatException('缺少教务课表对象');
    final stored = DateTime.tryParse('${json['weekOneMonday'] ?? ''}');
    if (!mounted) return;
    final date = await _pickStart(
      stored != null && stored.year >= 2000 && stored.year <= 2100
          ? stored
          : null,
    );
    if (date == null || !mounted) return;
    final courses = WhuCourseFile.decode(json, weekOneMonday: date);
    final repo = ref.read(courseTimetableRepositoryProvider.notifier);
    final weekOne = ref.read(timetableWeekOneProvider.notifier);
    final timetable = await repo.importCourseTimetable(
      name: json['name'] is String
          ? json['name'] as String
          : file.name.replaceFirst(
              RegExp(r'\.json$', caseSensitive: false),
              '',
            ),
      source: CourseTimetableSource.whuJw,
      termLabel: json['termLabel'] is String ? json['termLabel'] as String : '',
      items: courses.items,
    );
    await weekOne.setMonday(timetable.id, date);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isChinese(context)
                ? '已导入 ${courses.items.length} 次课程'
                : 'Imported ${courses.items.length} classes',
          ),
        ),
      );
    }
  }

  Future<void> _exportFile(CourseTimetable table) async {
    final drafts = ref
        .read(agendaItemRepositoryProvider)
        .where((i) => i.courseDetails.timetableId == table.id)
        .map((i) => i.toDraft())
        .toList();
    final known = ref.read(timetableWeekOneProvider)[table.id];
    final date = known ?? await _pickStart(null);
    if (date == null || !mounted) return;
    final json = WhuCourseFile.encode(
      drafts,
      weekOneMonday: date,
      name: table.name,
      termLabel: table.termLabel,
    );
    final fileName =
        '${table.name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')}.json';
    final data = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(json)),
    );
    if (known == null) {
      await ref
          .read(timetableWeekOneProvider.notifier)
          .setMonday(table.id, date);
    }
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          files.XFile.fromData(
            data,
            mimeType: 'application/json',
            name: fileName,
          ),
        ],
        fileNameOverrides: [fileName],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  String _sourceLabel(
    BuildContext context,
    CourseTimetableSource source,
    String termLabel,
  ) {
    final isZh = _isChinese(context);
    final sourceText = switch (source) {
      CourseTimetableSource.whuJw => isZh ? '来源：武大教务' : 'Source: WHU',
      CourseTimetableSource.wakeup => isZh ? '来源：Wakeup' : 'Source: Wakeup',
      CourseTimetableSource.merged => isZh ? '来源：合并' : 'Source: Merged',
      CourseTimetableSource.manual => isZh ? '来源：手动' : 'Source: Manual',
    };
    if (termLabel.trim().isEmpty) {
      return sourceText;
    }
    return '$sourceText · $termLabel';
  }

  Future<void> _createEmptyTimetable(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final isZh = _isChinese(context);
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(isZh ? '新建课程表' : 'Create timetable'),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: isZh ? '输入课程表名称' : 'Enter timetable name',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(isZh ? '取消' : 'Cancel'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: Text(isZh ? '创建' : 'Create'),
            ),
          ],
        );
      },
    );
    if (result == null) {
      return;
    }
    await ref
        .read(courseTimetableRepositoryProvider.notifier)
        .createTimetable(name: result, source: CourseTimetableSource.manual);
  }

  Future<void> _deleteTimetable(
    BuildContext context,
    WidgetRef ref,
    String timetableId,
  ) async {
    final isZh = _isChinese(context);
    final shouldDelete =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: Text(isZh ? '删除课程表' : 'Delete timetable'),
              content: Text(
                isZh
                    ? '会同时删除该课程表下的所有课程事项。'
                    : 'All course items in this timetable will be deleted.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(isZh ? '取消' : 'Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text(isZh ? '删除' : 'Delete'),
                ),
              ],
            );
          },
        ) ??
        false;
    if (!shouldDelete) {
      return;
    }
    await ref
        .read(courseTimetableRepositoryProvider.notifier)
        .deleteTimetable(timetableId);
  }

  bool _isChinese(BuildContext context) {
    return Localizations.localeOf(
      context,
    ).languageCode.toLowerCase().startsWith('zh');
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}
