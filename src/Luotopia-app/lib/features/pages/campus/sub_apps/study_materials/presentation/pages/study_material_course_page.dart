import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class StudyMaterialCoursePage extends ConsumerStatefulWidget {
  const StudyMaterialCoursePage({required this.courseId, super.key});

  final String courseId;

  @override
  ConsumerState<StudyMaterialCoursePage> createState() =>
      _StudyMaterialCoursePageState();
}

class _StudyMaterialCoursePageState
    extends ConsumerState<StudyMaterialCoursePage> {
  String _parent = '';
  var _readmeExpanded = false;

  String _parentOf(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index);
  }

  void _goUp() {
    if (_parent.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _parent = _parentOf(_parent));
  }

  Future<void> _refresh() async {
    ref.invalidate(studyMaterialCourseProvider(widget.courseId));
    ref.invalidate(
      studyMaterialEntriesProvider(
        (courseId: widget.courseId, parent: _parent),
      ),
    );
    await ref.read(studyMaterialCourseProvider(widget.courseId).future);
  }

  @override
  Widget build(BuildContext context) {
    final courseAsync = ref.watch(
      studyMaterialCourseProvider(widget.courseId),
    );
    final course = courseAsync.valueOrNull;
    return PopScope(
      canPop: _parent.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() => _parent = _parentOf(_parent));
      },
      child: ui.Scaffold(
        headers: [
          buildSecondaryAppBar(
            context,
            title: course?.name ?? '课程资料',
            onBack: _goUp,
          ),
        ],
        child: courseAsync.when(
          loading: () => const Center(child: ui.CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: StudyMaterialStateCard(
                icon: Icons.cloud_off_outlined,
                title: '课程加载失败',
                message: error.toString(),
                actionText: '重试',
                onAction: () => ref.invalidate(
                  studyMaterialCourseProvider(widget.courseId),
                ),
              ),
            ),
          ),
          data: (course) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  _CourseHeader(
                    course: course,
                    readmeExpanded: _readmeExpanded,
                    onToggleReadme: () =>
                        setState(() => _readmeExpanded = !_readmeExpanded),
                  ),
                  const SizedBox(height: 12),
                  _Breadcrumbs(
                    parent: _parent,
                    onSelect: (value) => setState(() => _parent = value),
                  ),
                  const SizedBox(height: 8),
                  _EntriesBody(
                    courseId: widget.courseId,
                    parent: _parent,
                    onOpenFolder: (entry) =>
                        setState(() => _parent = entry.path),
                    onOpenFile: (entry) => context.openSecondary(
                      AppRoutePaths.campusStudyMaterialFile(
                        widget.courseId,
                        entry.path,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CourseHeader extends StatelessWidget {
  const _CourseHeader({
    required this.course,
    required this.readmeExpanded,
    required this.onToggleReadme,
  });

  final StudyMaterialCourse course;
  final bool readmeExpanded;
  final VoidCallback onToggleReadme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = studyMaterialDateLabel(course.updatedAt);
    final readme = course.readme.trim();
    final canExpand = readme.length > 140 || readme.contains('\n');
    return ui.Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StudyMaterialCategoryBadge(category: course.category),
              Text(
                '${course.fileCount} 个文件 · '
                '${formatStudyMaterialSize(course.totalBytes)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (updated.isNotEmpty)
                Text(
                  '更新于 $updated',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (readme.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              readme,
              maxLines: readmeExpanded ? null : 4,
              overflow: readmeExpanded ? null : TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
            ),
            if (canExpand)
              Align(
                alignment: Alignment.centerLeft,
                child: ui.SecondaryButton(
                  density: ui.ButtonDensity.compact,
                  onPressed: onToggleReadme,
                  child: Text(readmeExpanded ? '收起简介' : '展开简介'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.parent, required this.onSelect});

  final String parent;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final segments = parent.isEmpty ? const <String>[] : parent.split('/');
    final crumbs = <Widget>[
      _Crumb(
        label: '全部资料',
        active: segments.isEmpty,
        onTap: segments.isEmpty ? null : () => onSelect(''),
      ),
    ];
    var path = '';
    for (var index = 0; index < segments.length; index++) {
      path = path.isEmpty ? segments[index] : '$path/${segments[index]}';
      final value = path;
      crumbs.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Icon(
            Icons.chevron_right,
            size: 15,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
      crumbs.add(
        _Crumb(
          label: segments[index],
          active: index == segments.length - 1,
          onTap: index == segments.length - 1 ? null : () => onSelect(value),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: crumbs),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({required this.label, required this.active, this.onTap});

  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: active ? colors.onSurface : colors.primary,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _EntriesBody extends ConsumerWidget {
  const _EntriesBody({
    required this.courseId,
    required this.parent,
    required this.onOpenFolder,
    required this.onOpenFile,
  });

  final String courseId;
  final String parent;
  final ValueChanged<StudyMaterialEntry> onOpenFolder;
  final ValueChanged<StudyMaterialEntry> onOpenFile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      studyMaterialEntriesProvider((courseId: courseId, parent: parent)),
    );
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: ui.CircularProgressIndicator()),
      ),
      error: (error, _) => StudyMaterialStateCard(
        icon: Icons.cloud_off_outlined,
        title: '目录加载失败',
        message: error.toString(),
        actionText: '重试',
        onAction: () => ref.invalidate(
          studyMaterialEntriesProvider((courseId: courseId, parent: parent)),
        ),
      ),
      data: (entries) {
        if (entries.isEmpty) {
          return const StudyMaterialStateCard(
            icon: Icons.folder_open_outlined,
            title: '这个文件夹是空的',
          );
        }
        final colors = Theme.of(context).colorScheme;
        return ui.Card(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < entries.length; index++)
                Container(
                  decoration: BoxDecoration(
                    border: index == entries.length - 1
                        ? null
                        : Border(
                            bottom: BorderSide(
                              color: colors.outlineVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                  ),
                  child: StudyMaterialEntryRow(
                    entry: entries[index],
                    onTap: () => entries[index].isDir
                        ? onOpenFolder(entries[index])
                        : onOpenFile(entries[index]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
