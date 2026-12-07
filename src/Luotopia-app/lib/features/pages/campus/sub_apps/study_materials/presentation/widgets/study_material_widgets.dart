import 'package:flutter/material.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

IconData studyMaterialCategoryIcon(String category) {
  return switch (category) {
    '专业课' => Icons.school_outlined,
    '公共必修' => Icons.menu_book_outlined,
    '公共选修' => Icons.auto_stories_outlined,
    _ => Icons.folder_outlined,
  };
}

IconData studyMaterialFileIcon(String ext) {
  return switch (ext) {
    'pdf' => Icons.picture_as_pdf_outlined,
    'doc' || 'docx' => Icons.description_outlined,
    'ppt' || 'pptx' => Icons.slideshow_outlined,
    'xls' || 'xlsx' || 'csv' => Icons.table_chart_outlined,
    'jpg' || 'jpeg' || 'png' || 'gif' || 'bmp' || 'webp' || 'svg' =>
      Icons.image_outlined,
    'zip' || 'rar' || 'gz' || '7z' => Icons.folder_zip_outlined,
    'md' || 'txt' => Icons.article_outlined,
    'c' || 'cpp' || 'h' || 'cs' || 'py' || 'java' || 'ipynb' || 'm' || 'v' ||
    'asm' || 'tex' =>
      Icons.code_outlined,
    'swf' || 'wrl' || 'dwg' => Icons.view_in_ar_outlined,
    'htm' || 'html' => Icons.language_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

Color studyMaterialFileColor(String ext, ColorScheme colors) {
  return switch (ext) {
    'pdf' => const Color(0xFFD64545),
    'doc' || 'docx' => const Color(0xFF3B82F6),
    'ppt' || 'pptx' => const Color(0xFFE08A1E),
    'xls' || 'xlsx' || 'csv' => const Color(0xFF1F9D6B),
    'jpg' || 'jpeg' || 'png' || 'gif' || 'bmp' || 'webp' || 'svg' =>
      const Color(0xFF8B5CF6),
    'zip' || 'rar' || 'gz' || '7z' => const Color(0xFF64748B),
    'c' || 'cpp' || 'h' || 'cs' || 'py' || 'java' || 'ipynb' || 'm' || 'v' ||
    'asm' || 'tex' =>
      const Color(0xFF0EA5E9),
    _ => colors.primary,
  };
}

String studyMaterialDateLabel(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

class StudyMaterialCategoryBadge extends StatelessWidget {
  const StudyMaterialCategoryBadge({required this.category, super.key});

  final String category;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            studyMaterialCategoryIcon(category),
            size: 13,
            color: colors.primary,
          ),
          const SizedBox(width: 4),
          Text(
            category,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class StudyMaterialStateCard extends StatelessWidget {
  const StudyMaterialStateCard({
    required this.icon,
    required this.title,
    this.message,
    this.actionText,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionText;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ui.Card(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(icon, size: 44, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (message != null && message!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          if (onAction != null && actionText != null) ...[
            const SizedBox(height: 16),
            ui.PrimaryButton(onPressed: onAction, child: Text(actionText!)),
          ],
        ],
      ),
    );
  }
}

class StudyMaterialCourseCard extends StatelessWidget {
  const StudyMaterialCourseCard({
    required this.course,
    required this.onTap,
    super.key,
  });

  final StudyMaterialCourse course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = studyMaterialDateLabel(course.updatedAt);
    return ui.CardButton(
      alignment: Alignment.centerLeft,
      onPressed: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              studyMaterialCategoryIcon(course.category),
              size: 22,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (course.readme.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    course.readme,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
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
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(AppIcons.drillIn, size: 18, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }
}

class StudyMaterialCourseRow extends StatelessWidget {
  const StudyMaterialCourseRow({
    required this.course,
    required this.onTap,
    super.key,
  });

  final StudyMaterialCourse course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = studyMaterialDateLabel(course.updatedAt);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.folder_outlined,
                size: 20,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    course.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      '${course.fileCount} 个文件',
                      formatStudyMaterialSize(course.totalBytes),
                      if (updated.isNotEmpty) '更新于 $updated',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              AppIcons.drillIn,
              size: 18,
              color: colors.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

class StudyMaterialEntryRow extends StatelessWidget {
  const StudyMaterialEntryRow({
    required this.entry,
    required this.onTap,
    super.key,
  });

  final StudyMaterialEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = entry.isDir
        ? colors.primary
        : studyMaterialFileColor(entry.ext, colors);
    final icon = entry.isDir
        ? Icons.folder_outlined
        : studyMaterialFileIcon(entry.ext);
    return InkWell(
      onTap: onTap,
      child: Padding(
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
              child: Icon(icon, size: 20, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: entry.isDir ? FontWeight.w600 : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.isDir
                        ? '文件夹'
                        : '${entry.sizeLabel}${entry.ext.isEmpty ? '' : ' · ${entry.ext.toUpperCase()}'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              AppIcons.drillIn,
              size: 18,
              color: colors.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

class StudyMaterialSectionTitle extends StatelessWidget {
  const StudyMaterialSectionTitle({
    required this.title,
    this.trailing,
    super.key,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
