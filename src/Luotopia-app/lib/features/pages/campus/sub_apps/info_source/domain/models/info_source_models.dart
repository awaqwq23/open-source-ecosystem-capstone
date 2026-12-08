class InfoFeed {
  const InfoFeed({
    required this.id,
    required this.name,
    required this.description,
    required this.platform,
    required this.icon,
    required this.tags,
    required this.itemCount,
    required this.lastUpdatedAt,
    required this.websiteUrl,
  });

  final String id;
  final String name;
  final String description;
  final String platform;
  final String icon;
  final List<String> tags;
  final int itemCount;
  final DateTime? lastUpdatedAt;
  final String websiteUrl;

  factory InfoFeed.fromJson(Map<String, dynamic> json) {
    return InfoFeed(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '未命名信息源',
      description: (json['description'] as String?) ?? '',
      platform: (json['platform'] as String?) ?? '',
      icon: (json['icon'] as String?) ?? '',
      tags: (json['tags'] as List? ?? const []).whereType<String>().toList(
        growable: false,
      ),
      itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
      lastUpdatedAt: parseInfoDate(json['last_updated_at']),
      websiteUrl: (json['website_url'] as String?) ?? '',
    );
  }

  String get platformLabel => switch (platform) {
    'wechat_mp' => '微信公众号',
    'rss' => 'RSS',
    'weibo' => '微博',
    'xiaohongshu' => '小红书',
    'whu_news' => '武汉大学新闻网',
    _ => platform,
  };
}

class InfoArticleSummary {
  const InfoArticleSummary({
    required this.id,
    required this.sourceId,
    required this.sourceName,
    required this.title,
    required this.link,
    required this.author,
    required this.summary,
    required this.coverUrl,
    required this.images,
    required this.publishedAt,
  });

  final int id;
  final String sourceId;
  final String sourceName;
  final String title;
  final String link;
  final String author;
  final String summary;
  final String coverUrl;
  final List<String> images;
  final DateTime? publishedAt;

  factory InfoArticleSummary.fromJson(Map<String, dynamic> json) {
    return InfoArticleSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      sourceId: (json['source_id'] as String?) ?? '',
      sourceName: (json['source_name'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      link: (json['link'] as String?) ?? '',
      author: (json['author'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      coverUrl: (json['cover_url'] as String?) ?? '',
      images: (json['images'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false),
      publishedAt: parseInfoDate(json['published_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source_id': sourceId,
      'source_name': sourceName,
      'title': title,
      'link': link,
      'author': author,
      'summary': summary,
      'cover_url': coverUrl,
      'images': images,
      'published_at': publishedAt?.toUtc().toIso8601String(),
    };
  }
}

class InfoArticle {
  const InfoArticle({
    required this.id,
    required this.sourceId,
    required this.sourceName,
    required this.guid,
    required this.title,
    required this.link,
    required this.author,
    required this.summary,
    required this.coverUrl,
    required this.publishedAt,
    required this.contentHtml,
    required this.contentText,
    required this.images,
    required this.categories,
  });

  final int id;
  final String sourceId;
  final String sourceName;
  final String guid;
  final String title;
  final String link;
  final String author;
  final String summary;
  final String coverUrl;
  final DateTime? publishedAt;
  final String contentHtml;
  final String contentText;
  final List<String> images;
  final List<String> categories;

  factory InfoArticle.fromJson(Map<String, dynamic> json) {
    return InfoArticle(
      id: (json['id'] as num?)?.toInt() ?? 0,
      sourceId: (json['source_id'] as String?) ?? '',
      sourceName: (json['source_name'] as String?) ?? '',
      guid: (json['guid'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      link: (json['link'] as String?) ?? '',
      author: (json['author'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      coverUrl: (json['cover_url'] as String?) ?? '',
      publishedAt: parseInfoDate(json['published_at']),
      contentHtml: (json['content_html'] as String?) ?? '',
      contentText: (json['content_text'] as String?) ?? '',
      images: (json['images'] as List? ?? const []).whereType<String>().toList(
        growable: false,
      ),
      categories: (json['categories'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false),
    );
  }

  List<String> get paragraphs {
    final source = contentHtml.trim().isNotEmpty
        ? _htmlToText(contentHtml)
        : contentText.replaceAll('\r\n', '\n');
    return source
        .split(RegExp(r'\n+'))
        .map((paragraph) => paragraph.trim())
        .where((paragraph) => paragraph.isNotEmpty)
        .toList(growable: false);
  }
}

/// 归档正文的纯文本字段常被压平，改从 HTML 的块级标签还原段落。
String _htmlToText(String html) {
  var text = html
      .replaceAll(
        RegExp(
          r'<(script|style)[^>]*>.*?</\1>',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(p|div|section|article|li|h[1-6]|blockquote|tr)>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]*>'), '');
  text = text.replaceAllMapped(
    RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
    (match) => _decodeHtmlEntity(match.group(1)!),
  );
  final lines = text.split('\n').map(
    (line) => line.replaceAll(RegExp('[ \t\u00A0\u3000]+'), ' ').trim(),
  );
  return lines.join('\n');
}

String _decodeHtmlEntity(String entity) {
  switch (entity) {
    case 'nbsp':
      return ' ';
    case 'amp':
      return '&';
    case 'lt':
      return '<';
    case 'gt':
      return '>';
    case 'quot':
      return '"';
    case 'apos':
      return "'";
    case 'mdash':
      return '—';
    case 'ndash':
      return '–';
    case 'hellip':
      return '…';
    case 'ldquo':
      return '“';
    case 'rdquo':
      return '”';
    case 'lsquo':
      return '‘';
    case 'rsquo':
      return '’';
  }
  if (entity.startsWith('#x') || entity.startsWith('#X')) {
    final code = int.tryParse(entity.substring(2), radix: 16);
    return code == null ? '&$entity;' : String.fromCharCode(code);
  }
  if (entity.startsWith('#')) {
    final code = int.tryParse(entity.substring(1));
    return code == null ? '&$entity;' : String.fromCharCode(code);
  }
  return '&$entity;';
}

class InfoArticlePageResult {
  const InfoArticlePageResult({required this.items, required this.nextCursor});

  final List<InfoArticleSummary> items;
  final String nextCursor;

  Map<String, dynamic> toJson() {
    return {
      'items': items.map((item) => item.toJson()).toList(growable: false),
      'next_cursor': nextCursor,
    };
  }

  factory InfoArticlePageResult.fromJson(Map<String, dynamic> json) {
    return InfoArticlePageResult(
      items: (json['items'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                InfoArticleSummary.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      nextCursor: (json['next_cursor'] as String?) ?? '',
    );
  }
}

DateTime? parseInfoDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}
