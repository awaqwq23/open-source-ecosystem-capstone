import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/data/study_materials_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class StudyMaterialsPage extends ConsumerStatefulWidget {
  const StudyMaterialsPage({super.key});

  @override
  ConsumerState<StudyMaterialsPage> createState() =>
      _StudyMaterialsPageState();
}

class _StudyMaterialsPageState extends ConsumerState<StudyMaterialsPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _category = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final query = value.trim();
      if (query == _query) return;
      setState(() => _query = query);
    });
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() => _query = '');
  }

  Future<void> _refresh() async {
    ref.read(studyMaterialsApiProvider).clearCache();
    ref.invalidate(studyMaterialsOverviewProvider);
    ref.invalidate(studyMaterialCoursesProvider(''));
    if (_query.isNotEmpty) {
      ref.invalidate(
        studyMaterialsSearchProvider((query: _query, category: _category)),
      );
    }
    await ref.read(studyMaterialCoursesProvider('').future);
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(studyMaterialsOverviewProvider);
    final categories =
        overview.valueOrNull?.categories ?? const <StudyMaterialCategory>[];
    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: '学习资料')],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: ui.TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              hintText: '搜索课程、课件、试卷…',
              features: [
                const ui.InputLeadingFeature(Icon(Icons.search, size: 16)),
                if (_controller.text.isNotEmpty)
                  ui.InputTrailingFeature(
                    ui.IconButton.ghost(
                      onPressed: _clear,
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ),
              ],
            ),
          ),
          if (categories.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _CategoryPill(
                      label: '全部',
                      icon: Icons.apps_outlined,
                      active: _category.isEmpty,
                      onTap: () => setState(() => _category = ''),
                    ),
                    for (final category in categories)
                      _CategoryPill(
                        label: category.key,
                        icon: studyMaterialCategoryIcon(category.key),
                        active: _category == category.key,
                        onTap: () =>
                            setState(() => _category = category.key),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _query.isEmpty
                ? _CourseList(category: _category, onRefresh: _refresh)
                : _SearchResults(query: _query, category: _category),
          ),
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ui.Chip(
        onPressed: onTap,
        style: active
            ? ui.ButtonVariance.primary
            : ui.ButtonVariance.secondary,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 12.5, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseList extends ConsumerWidget {
  const _CourseList({required this.category, required this.onRefresh});

  final String category;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(studyMaterialCoursesProvider(''));
    return async.when(
      loading: () => const Center(child: ui.CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StudyMaterialStateCard(
            icon: Icons.cloud_off_outlined,
            title: '学习资料加载失败',
            message: error.toString(),
            actionText: '重试',
            onAction: () {
              ref.read(studyMaterialsApiProvider).clearCache();
              ref.invalidate(studyMaterialCoursesProvider(''));
            },
          ),
        ),
      ),
      data: (allCourses) {
        final courses = category.isEmpty
            ? allCourses
            : allCourses
                  .where((course) => course.category == category)
                  .toList(growable: false);
        if (courses.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: StudyMaterialStateCard(
                icon: Icons.folder_open_outlined,
                title: '暂无课程',
                message: '服务端还没有同步任何资料。',
              ),
            ),
          );
        }
        final groups = category.isEmpty
            ? _groupByCategory(courses)
            : {category: courses};
        return RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              for (final group in groups.entries) ...[
                if (category.isEmpty)
                  StudyMaterialSectionTitle(
                    title: group.key,
                    trailing: Text(
                      '${group.value.length} 门课程',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                _CourseGroup(courses: group.value),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.query, required this.category});

  final String query;
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (query: query, category: category);
    final async = ref.watch(studyMaterialsSearchProvider(key));
    return async.when(
      loading: () => const Center(child: ui.CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StudyMaterialStateCard(
            icon: Icons.search_off,
            title: '搜索失败',
            message: error.toString(),
            actionText: '重试',
            onAction: () => ref.invalidate(studyMaterialsSearchProvider(key)),
          ),
        ),
      ),
      data: (result) {
        if (result.courses.isEmpty && result.files.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: StudyMaterialStateCard(
                icon: Icons.search_off,
                title: '没有找到相关资料',
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (result.courses.isNotEmpty) ...[
              const StudyMaterialSectionTitle(title: '相关课程'),
              _CourseGroup(courses: result.courses),
            ],
            if (result.files.isNotEmpty) ...[
              const StudyMaterialSectionTitle(title: '相关文件'),
              Column(
                children: [
                  for (var index = 0; index < result.files.length; index++)
                    _SearchFileRow(
                      file: result.files[index],
                      showDivider: index != result.files.length - 1,
                      onTap: () => context.openSecondary(
                        AppRoutePaths.campusStudyMaterialFile(
                          result.files[index].courseId,
                          result.files[index].path,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (result.hasMore)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  '仅显示前 ${result.files.length} 条结果，请输入更精确的关键词。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

Map<String, List<StudyMaterialCourse>> _groupByCategory(
  List<StudyMaterialCourse> courses,
) {
  final groups = <String, List<StudyMaterialCourse>>{};
  for (final course in courses) {
    groups.putIfAbsent(course.category, () => []).add(course);
  }
  return groups;
}

class _CourseGroup extends StatelessWidget {
  const _CourseGroup({required this.courses});

  final List<StudyMaterialCourse> courses;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: colors.outlineVariant.withValues(alpha: 0.45),
    );
    return Column(
      children: [
        for (var index = 0; index < courses.length; index++) ...[
          StudyMaterialCourseRow(
            course: courses[index],
            onTap: () => context.openSecondary(
              AppRoutePaths.campusStudyMaterialCourse(courses[index].id),
            ),
          ),
          if (index != courses.length - 1) divider,
        ],
      ],
    );
  }
}

class _SearchFileRow extends StatelessWidget {
  const _SearchFileRow({
    required this.file,
    required this.showDivider,
    required this.onTap,
  });

  final StudyMaterialSearchFile file;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = studyMaterialFileColor(file.ext, colors);
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          border: showDivider
              ? Border(
                  bottom: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: 0.45),
                  ),
                )
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                studyMaterialFileIcon(file.ext),
                size: 20,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${file.courseName} · ${file.path}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              file.sizeLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
