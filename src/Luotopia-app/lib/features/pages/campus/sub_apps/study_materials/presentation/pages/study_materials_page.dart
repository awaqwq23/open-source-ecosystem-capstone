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

class StudyMaterialsPage extends ConsumerWidget {
  const StudyMaterialsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(studyMaterialCoursesProvider(''));
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '学习资料共享',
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
              onAction: () => ref.invalidate(studyMaterialCoursesProvider('')),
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
              ref.invalidate(studyMaterialCoursesProvider(''));
              await ref.read(studyMaterialCoursesProvider('').future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Text(
                  '由服务端镜像 openwhu/OpenWHU 公开资料库。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                for (final group in groups.entries) ...[
                  StudyMaterialSectionTitle(
                    title: group.key,
                    trailing: Text(
                      '${group.value.length} 门课程',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  _CourseGroup(courses: group.value),
                  const SizedBox(height: 12),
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

class _CourseGroup extends StatelessWidget {
  const _CourseGroup({required this.courses});

  final List<StudyMaterialCourse> courses;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ui.Card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < courses.length; index++)
            Container(
              decoration: BoxDecoration(
                border: index == courses.length - 1
                    ? null
                    : Border(
                        bottom: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
              ),
              child: StudyMaterialCourseRow(
                course: courses[index],
                onTap: () => context.openSecondary(
                  AppRoutePaths.campusStudyMaterialCourse(courses[index].id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
