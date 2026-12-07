import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/data/study_materials_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/providers/study_materials_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/presentation/widgets/study_material_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:luotopia/shared/presentation/widgets/app_markdown.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;
import 'package:webview_flutter/webview_flutter.dart';

const _imageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'bmp',
  'webp',
  'svg',
};

const _textExtensions = {'txt', 'csv', 'json', 'xml'};

class StudyMaterialFilePage extends ConsumerStatefulWidget {
  const StudyMaterialFilePage({
    required this.courseId,
    required this.path,
    super.key,
  });

  final String courseId;
  final String path;

  @override
  ConsumerState<StudyMaterialFilePage> createState() =>
      _StudyMaterialFilePageState();
}

class _StudyMaterialFilePageState extends ConsumerState<StudyMaterialFilePage> {
  var _downloading = false;

  Future<void> _download(StudyMaterialEntry entry) async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final api = ref.read(studyMaterialsApiProvider);
      final directory = await getTemporaryDirectory();
      final safeName = entry.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${directory.path}/openwhu_$safeName');
      await api.download(widget.courseId, entry.path, file);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          text: entry.name,
          files: [XFile(file.path, name: entry.name)],
          fileNameOverrides: [entry.name],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('下载失败：$error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entryAsync = ref.watch(
      studyMaterialEntryProvider((courseId: widget.courseId, path: widget.path)),
    );
    final courseAsync = ref.watch(
      studyMaterialCourseProvider(widget.courseId),
    );
    final entry = entryAsync.valueOrNull;
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: entry?.name ?? '资料预览',
          trailing: [
            ui.IconButton.ghost(
              icon: _downloading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined, size: 20),
              onPressed: entry == null || _downloading
                  ? null
                  : () => _download(entry),
            ),
          ],
        ),
      ],
      child: entryAsync.when(
        loading: () => const Center(child: ui.CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: StudyMaterialStateCard(
              icon: Icons.error_outline,
              title: '文件加载失败',
              message: error.toString(),
              actionText: '重试',
              onAction: () => ref.invalidate(
                studyMaterialEntryProvider(
                  (courseId: widget.courseId, path: widget.path),
                ),
              ),
            ),
          ),
        ),
        data: (entry) {
          final course = courseAsync.valueOrNull;
          return _buildBody(course, entry);
        },
      ),
    );
  }

  Widget _buildBody(StudyMaterialCourse? course, StudyMaterialEntry entry) {
    final ext = entry.ext.toLowerCase();
    final api = ref.read(studyMaterialsApiProvider);
    if (ext == 'pdf' && _supportsInlineWebView()) {
      return Column(
        children: [
          _MetadataStrip(course: course, entry: entry),
          Expanded(
            child: _PdfPreview(
              url: api.viewerUrl(widget.courseId, entry.path),
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _PreviewArea(
          child: _buildPreview(api, entry, ext),
        ),
        const SizedBox(height: 16),
        _MetadataCard(course: course, entry: entry),
        const SizedBox(height: 12),
        ui.PrimaryButton(
          onPressed: _downloading ? null : () => _download(entry),
          leading: const Icon(Icons.download_outlined, size: 18),
          child: const Text('下载并分享'),
        ),
      ],
    );
  }

  Widget _buildPreview(
    StudyMaterialsApi api,
    StudyMaterialEntry entry,
    String ext,
  ) {
    if (_imageExtensions.contains(ext)) {
      return InteractiveViewer(
        maxScale: 5,
        child: Image.network(
          api.contentUrl(widget.courseId, entry.path),
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: ui.CircularProgressIndicator()),
            );
          },
          errorBuilder: (context, error, stackTrace) => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: Text('图片加载失败')),
          ),
        ),
      );
    }
    if (ext == 'md') {
      return _TextPreview(
        loader: () => api.fetchText(widget.courseId, entry.path),
        markdown: true,
      );
    }
    if (_textExtensions.contains(ext)) {
      return _TextPreview(
        loader: () => api.fetchText(widget.courseId, entry.path),
        markdown: false,
      );
    }
    return StudyMaterialStateCard(
      icon: Icons.insert_drive_file_outlined,
      title: '该格式暂不支持预览',
      message: '可以下载后使用其他应用打开。',
    );
  }
}

bool _supportsInlineWebView() {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

class _PreviewArea extends StatelessWidget {
  const _PreviewArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ui.Card(
      padding: const EdgeInsets.all(8),
      child: child,
    );
  }
}

class _MetadataStrip extends StatelessWidget {
  const _MetadataStrip({required this.course, required this.entry});

  final StudyMaterialCourse? course;
  final StudyMaterialEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final location = [
      if (course != null) course!.name,
      entry.parent.isEmpty ? entry.name : '${entry.parent}/${entry.name}',
    ].join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            location,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          Text(
            '${entry.sizeLabel} · PDF',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({required this.course, required this.entry});

  final StudyMaterialCourse? course;
  final StudyMaterialEntry entry;

  @override
  Widget build(BuildContext context) {
    return ui.Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('文件信息', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 10),
          _MetadataRow(label: '课程', value: course?.name ?? '—'),
          _MetadataRow(label: '路径', value: entry.path),
          _MetadataRow(label: '大小', value: entry.sizeLabel),
          _MetadataRow(
            label: '类型',
            value: entry.ext.isEmpty ? '未知' : entry.ext.toUpperCase(),
          ),
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _TextPreview extends StatelessWidget {
  const _TextPreview({required this.loader, required this.markdown});

  final Future<String> Function() loader;
  final bool markdown;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: loader(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: ui.CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text('内容加载失败：${snapshot.error}'),
            ),
          );
        }
        final text = snapshot.data ?? '';
        if (markdown) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: AppMarkdown(data: text),
          );
        }
        return Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              height: 1.6,
              fontFamily: 'monospace',
            ),
          ),
        );
      },
    );
  }
}

class _PdfPreview extends StatefulWidget {
  const _PdfPreview({required this.url});

  final String url;

  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<_PdfPreview> {
  late final WebViewController _controller;
  var _progress = 0;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == false) return;
            if (mounted) setState(() => _failed = true);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  void _retry() {
    setState(() {
      _failed = false;
      _progress = 0;
    });
    _controller.loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: WebViewWidget(controller: _controller)),
        if (_progress < 100)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LinearProgressIndicator(value: _progress / 100),
          ),
        if (_failed)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: StudyMaterialStateCard(
                    icon: Icons.picture_as_pdf_outlined,
                    title: 'PDF 加载失败',
                    message: '请检查网络后重试，或下载后使用其他应用打开。',
                    actionText: '重试',
                    onAction: _retry,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
