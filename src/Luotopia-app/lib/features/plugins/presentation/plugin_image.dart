import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Persistent disk + memory cache for plugin-supplied venue images.
///
/// The cache key is the validated HTTPS URL; Baidu thumbnails carry content
/// hashes in the URL, so a changed photo naturally becomes a new entry.
final CacheManager pluginImageCacheManager = CacheManager(
  Config(
    'luotopia-plugin-images',
    stalePeriod: const Duration(days: 30),
    maxNrOfCacheObjects: 2000,
  ),
);

class PluginImage extends StatelessWidget {
  const PluginImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    required this.fallback,
    this.borderRadius,
    this.memCacheWidth = 120,
  });

  final String url;
  final double? width, height;
  final Widget fallback;
  final BorderRadius? borderRadius;
  final int memCacheWidth;

  @override
  Widget build(BuildContext context) {
    final image = CachedNetworkImage(
      imageUrl: url,
      cacheKey: url,
      cacheManager: pluginImageCacheManager,
      width: width,
      height: height,
      fit: BoxFit.cover,
      memCacheWidth: memCacheWidth,
      memCacheHeight: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 150),
      httpHeaders: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
      },
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
    final radius = borderRadius;
    return radius == null
        ? image
        : ClipRRect(borderRadius: radius, child: image);
  }
}
