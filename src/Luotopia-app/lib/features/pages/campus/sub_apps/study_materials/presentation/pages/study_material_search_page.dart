import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class StudyMaterialSearchPage extends ConsumerStatefulWidget {
  const StudyMaterialSearchPage({super.key});

  @override
  ConsumerState<StudyMaterialSearchPage> createState() =>
      _StudyMaterialSearchPageState();
}

class _StudyMaterialSearchPageState
    extends ConsumerState<StudyMaterialSearchPage> {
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
    _debounce = Timer(const Duration(milliseconds: 350), () {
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

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(studyMaterialsOverviewProvider);
    final categories = overviewAsync.valueOrNull?.categories ?? const [];
    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: '搜索资料')],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: ui.TextField(
              controller: _controller,
              autofocus: true,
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
                    _FilterPill(
                      label: '全部',
                      icon: Icons.apps_outlined,
                      active: _category.isEmpty,
                      onTap: () => setState(() => _category = ''),
                    ),
                    for (final category in categories)
                      _FilterPill(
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
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: StudyMaterialStateCard(
                        icon: Icons.search,
                        title: '搜索学习资料',
                        message: '输入课程名、课件或试卷关键词开始搜索。',
                      ),
                    ),
                  )
                : _SearchResults(query: _query, category: _category),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: active,
        showCheckmark: false,
        avatar: Icon(icon, size: 18),
        label: Text(label),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.query, required this.category});

  final String query;
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      studyMaterialsSearchProvider((query: query, category: category)),
    );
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
            onAction: () => ref.invalidate(
              studyMaterialsSearchProvider((query: query, category: category)),
            ),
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
                message: '换一个课程名或文件名关键词试试。',
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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
