import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/data/study_materials_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class StudyMaterialsPage extends ConsumerWidget {
  const StudyMaterialsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(studyMaterialCoursesProvider(''));
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '学习资料',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.search, size: 20),
              onPressed: () => context.openSecondary(
                AppRoutePaths.campusStudyMaterialSearch,
              ),
            ),
          ],
        ),
      ],
      child: async.when(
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
        data: (courses) {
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
          final groups = _groupByCategory(courses);
          return RefreshIndicator(
            onRefresh: () async {
              ref.read(studyMaterialsApiProvider).clearCache();
              ref.invalidate(studyMaterialCoursesProvider(''));
              await ref.read(studyMaterialCoursesProvider('').future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _SearchEntry(
                  onTap: () => context.openSecondary(
                    AppRoutePaths.campusStudyMaterialSearch,
                  ),
                ),
                for (final group in groups.entries) ...[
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
      ),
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

class _SearchEntry extends StatelessWidget {
  const _SearchEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                '搜索课程、课件、试卷',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
