import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_source_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';

final infoFeedsProvider = FutureProvider.autoDispose<List<InfoFeed>>((ref) {
  return ref.read(infoSourceApiProvider).listFeeds();
});

final infoArticleProvider = FutureProvider.autoDispose.family<InfoArticle, int>(
  (ref, articleId) {
    return ref.read(infoSourceApiProvider).getArticle(articleId);
  },
);
