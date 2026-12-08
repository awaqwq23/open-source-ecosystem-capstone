import 'package:flutter/material.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';

/// 时间线单条内容，按来源平台切换排版：
/// - 小红书：大图在前，笔记样式；
/// - 公众号：标题摘要在上，16:9 封面；
/// - 新闻网：标题摘要加右侧小图；
/// - 其他：紧凑文字列表。
class InfoTimelinePost extends StatelessWidget {
  const InfoTimelinePost({
    required this.article,
    required this.platform,
    required this.onTap,
    super.key,
  });

  final InfoArticleSummary article;
  final String platform;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PlatformAvatar(sourceId: article.sourceId, platform: platform),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Header(article: article, platform: platform),
                  const SizedBox(height: 6),
                  ..._body(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    return switch (platform) {
      'xiaohongshu' => _imageFirstBody(context),
      'wechat_mp' => _articleBody(context),
      _ => _headlineBody(context),
    };
  }

  List<Widget> _imageFirstBody(BuildContext context) {
    final title = article.title.trim();
    final summary = _summaryText(title);
    final images = article.images.isNotEmpty
        ? article.images
        : (article.coverUrl.isNotEmpty
              ? [article.coverUrl]
              : const <String>[]);
    return [
      if (images.isNotEmpty) ...[
        _ImageGrid(images: images),
        const SizedBox(height: 10),
      ],
      if (title.isNotEmpty) _TitleText(title, maxLines: 3),
      if (summary.isNotEmpty) ...[
        const SizedBox(height: 5),
        _SummaryText(summary, maxLines: 4),
      ],
    ];
  }

  List<Widget> _articleBody(BuildContext context) {
    final title = article.title.trim();
    final summary = _summaryText(title);
    return [
      if (title.isNotEmpty) _TitleText(title, maxLines: 3),
      if (summary.isNotEmpty) ...[
        const SizedBox(height: 5),
        _SummaryText(summary, maxLines: 3),
      ],
      if (article.coverUrl.isNotEmpty) ...[
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: InfoNetworkImage(
              url: article.coverUrl,
              memCacheWidth: 720,
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _headlineBody(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = article.title.trim();
    final summary = _summaryText(title);
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title.isNotEmpty) _TitleText(title, maxLines: 2),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 1.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (article.coverUrl.isNotEmpty) ...[
            const SizedBox(width: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 76,
                height: 76,
                child: InfoNetworkImage(
                  url: article.coverUrl,
                  memCacheWidth: 180,
                ),
              ),
            ),
          ],
        ],
      ),
    ];
  }

  String _summaryText(String title) {
    final summary = article.summary.trim();
    if (summary.isEmpty || summary == title) return '';
    return summary;
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.article, required this.platform});

  final InfoArticleSummary article;
  final String platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = article.sourceName.isNotEmpty
        ? article.sourceName
        : infoPlatformShortLabel(platform);
    final meta = [
      infoPlatformShortLabel(platform),
      if (article.author.isNotEmpty && article.author != name) article.author,
      formatInfoRelativeTime(article.publishedAt),
    ].where((part) => part.isNotEmpty).join(' · ');
    return Row(
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (meta.isNotEmpty)
          Flexible(
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _TitleText extends StatelessWidget {
  const _TitleText(this.text, {required this.maxLines});

  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
    );
  }
}

class _SummaryText extends StatelessWidget {
  const _SummaryText(this.text, {required this.maxLines});

  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: 13.5,
        height: 1.55,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _PlatformAvatar extends StatelessWidget {
  const _PlatformAvatar({required this.sourceId, required this.platform});

  final String sourceId;
  final String platform;

  @override
  Widget build(BuildContext context) {
    return InfoSourceAvatar(
      sourceId: sourceId,
      platform: platform,
      size: 40,
      circle: true,
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({required this.images});

  final List<String> images;

  @override
  Widget build(BuildContext context) {
    if (images.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: InfoNetworkImage(url: images.first, memCacheWidth: 720),
        ),
      );
    }
    final visible = images.take(4).toList(growable: false);
    if (visible.length <= 3) {
      return Row(
        children: [
          for (var index = 0; index < visible.length; index++) ...[
            if (index > 0) const SizedBox(width: 4),
            Expanded(child: _GridTile(url: visible[index])),
          ],
        ],
      );
    }
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _GridTile(url: visible[0])),
            const SizedBox(width: 4),
            Expanded(child: _GridTile(url: visible[1])),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: _GridTile(url: visible[2])),
            const SizedBox(width: 4),
            Expanded(
              child: _GridTile(
                url: visible[3],
                badge: images.length > 4 ? '+${images.length - 4}' : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({required this.url, this.badge});

  final String url;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: 1,
        child: InfoNetworkImage(url: url, memCacheWidth: 420),
      ),
    );
    if (badge == null) return tile;
    return Stack(
      children: [
        tile,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                badge!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
