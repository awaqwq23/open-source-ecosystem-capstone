import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class StudyMaterialsPage extends ConsumerStatefulWidget {
  const StudyMaterialsPage({super.key});

  @override
  ConsumerState<StudyMaterialsPage> createState() => _StudyMaterialsPageState();
}

class _StudyMaterialsPageState extends ConsumerState<StudyMaterialsPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _category = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(studyMaterialsOverviewProvider);
    ref.invalidate(studyMaterialCoursesProvider(_category));
    if (_query.isNotEmpty) {
      ref.invalidate(
        studyMaterialsSearchProvider((query: _query, category: _category)),
      );
    }
    await ref.read(studyMaterialsOverviewProvider.future);
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final query = value.trim();
      if (query == _query) return;
      setState(() => _query = query);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(studyMaterialsOverviewProvider);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '学习资料共享',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.refresh, size: 20),
              onPressed: _refresh,
            ),
          ],
        ),
      ],
      child: overviewAsync.when(
        loading: () => const Center(child: ui.CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: StudyMaterialStateCard(
              icon: Icons.cloud_off_outlined,
              title: '学习资料加载失败',
              message: error.toString(),
              actionText: '重试',
              onAction: () => ref.invalidate(studyMaterialsOverviewProvider),
            ),
          ),
        ),
        data: (overview) {
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _OverviewCard(overview: overview),
                const SizedBox(height: 12),
                ui.TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearchChanged,
                  hintText: '搜索课程、课件、试卷…',
                  features: [
                    const ui.InputLeadingFeature(Icon(Icons.search, size: 16)),
                    if (_searchController.text.isNotEmpty)
                      ui.InputTrailingFeature(
                        ui.IconButton.ghost(
                          onPressed: _clearSearch,
                          icon: const Icon(Icons.close, size: 16),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_query.isNotEmpty)
                  _SearchResultsBody(query: _query, category: _category)
                else ...[
                  _CategoryFilters(
                    overview: overview,
                    selected: _category,
                    onSelect: (category) =>
                        setState(() => _category = category),
                  ),
                  const SizedBox(height: 8),
                  _CourseListBody(category: _category),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.overview});

  final StudyMaterialsOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = studyMaterialDateLabel(overview.updatedAt);
    return ui.Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_outlined, size: 20, color: colors.primary),
              const SizedBox(width: 8),
              Text('OpenWHU 课程资料', style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '由服务端镜像 openwhu/OpenWHU 公开资料库，按课程浏览或搜索。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _OverviewStat(value: '${overview.courseCount}', label: '门课程'),
              _OverviewStat(value: '${overview.fileCount}', label: '个文件'),
              _OverviewStat(
                value: formatStudyMaterialSize(overview.totalBytes),
                label: '资料总量',
              ),
            ],
          ),
          if (updated.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '最近同步：$updated',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OverviewStat extends StatelessWidget {
  const _OverviewStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryFilters extends StatelessWidget {
  const _CategoryFilters({
    required this.overview,
    required this.selected,
    required this.onSelect,
  });

  final StudyMaterialsOverview overview;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _FilterPill(
            label: '全部',
            count: overview.courseCount,
            icon: Icons.apps_outlined,
            active: selected.isEmpty,
            onTap: () => onSelect(''),
          ),
          for (final category in overview.categories)
            _FilterPill(
              label: category.key,
              count: category.courseCount,
              icon: studyMaterialCategoryIcon(category.key),
              active: selected == category.key,
              onTap: () => onSelect(category.key),
            ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: active,
        showCheckmark: false,
        avatar: Icon(icon, size: 18),
        label: Text('$label $count'),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _CourseListBody extends ConsumerWidget {
  const _CourseListBody({required this.category});

  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(studyMaterialCoursesProvider(category));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: ui.CircularProgressIndicator()),
      ),
      error: (error, _) => StudyMaterialStateCard(
        icon: Icons.cloud_off_outlined,
        title: '课程列表加载失败',
        message: error.toString(),
        actionText: '重试',
        onAction: () => ref.invalidate(studyMaterialCoursesProvider(category)),
      ),
      data: (courses) {
        if (courses.isEmpty) {
          return const StudyMaterialStateCard(
            icon: Icons.folder_open_outlined,
            title: '暂无课程',
            message: '服务端还没有同步任何资料。',
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudyMaterialSectionTitle(
              title: '课程',
              trailing: Text(
                '共 ${courses.length} 门',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final course in courses)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: StudyMaterialCourseCard(
                  course: course,
                  onTap: () => context.openSecondary(
                    AppRoutePaths.campusStudyMaterialCourse(course.id),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SearchResultsBody extends ConsumerWidget {
  const _SearchResultsBody({required this.query, required this.category});

  final String query;
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      studyMaterialsSearchProvider((query: query, category: category)),
    );
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: ui.CircularProgressIndicator()),
      ),
      error: (error, _) => StudyMaterialStateCard(
        icon: Icons.search_off,
        title: '搜索失败',
        message: error.toString(),
        actionText: '重试',
        onAction: () => ref.invalidate(
          studyMaterialsSearchProvider((query: query, category: category)),
        ),
      ),
      data: (result) {
        if (result.courses.isEmpty && result.files.isEmpty) {
          return StudyMaterialStateCard(
            icon: Icons.search_off,
            title: '没有找到相关资料',
            message: '换一个课程名或文件名关键词试试。',
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (result.courses.isNotEmpty) ...[
              const StudyMaterialSectionTitle(title: '相关课程'),
              for (final course in result.courses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: StudyMaterialCourseCard(
                    course: course,
                    onTap: () => context.openSecondary(
                      AppRoutePaths.campusStudyMaterialCourse(course.id),
                    ),
                  ),
                ),
            ],
            if (result.files.isNotEmpty) ...[
              const SizedBox(height: 4),
              StudyMaterialSectionTitle(
                title: '相关文件',
                trailing: Text(
                  '${result.files.length} 个结果',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ui.Card(
                padding: EdgeInsets.zero,
                child: Column(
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
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                  ),
                )
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
