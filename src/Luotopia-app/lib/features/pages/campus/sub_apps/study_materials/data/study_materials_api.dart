import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/unified_pull/presentation/providers/pull_providers.dart';
import 'package:luotopia/shared/data/api_client.dart';
import 'package:luotopia/shared/data/ttl_cache.dart';

/// 学习资料 HTTP 层，复用统一 apiClientProvider。
class StudyMaterialsApi {
  StudyMaterialsApi(this._api);

  static const String _base = '/api/v1/study-materials';

  final ApiClient _api;

  final _overviewCache = TtlCache<String, StudyMaterialsOverview>(
    ttl: const Duration(minutes: 10),
  );
  final _coursesCache = TtlCache<String, StudyMaterialCourseResult>(
    ttl: const Duration(minutes: 10),
    maxEntries: 96,
  );
  final _allCoursesCache = TtlCache<String, List<StudyMaterialCourse>>(
    ttl: const Duration(minutes: 10),
    maxEntries: 24,
  );
  final _courseCache = TtlCache<String, StudyMaterialCourse>(
    ttl: const Duration(minutes: 30),
    maxEntries: 64,
  );
  final _entriesCache = TtlCache<String, List<StudyMaterialEntry>>(
    ttl: const Duration(minutes: 10),
    maxEntries: 64,
  );
  final _entryCache = TtlCache<String, StudyMaterialEntry>(
    ttl: const Duration(minutes: 30),
    maxEntries: 64,
  );
  final _searchCache = TtlCache<String, StudyMaterialSearchResult>(
    ttl: const Duration(minutes: 5),
    maxEntries: 32,
  );

  Future<StudyMaterialsOverview> overview({bool refresh = false}) async {
    if (!refresh) {
      final cached = _overviewCache.read('overview');
      if (cached != null) return cached;
    }
    final json = await _api.get('$_base/overview');
    final overview = json['overview'];
    if (overview is Map) {
      final parsed = _parseOverview(Map<String, dynamic>.from(overview));
      _overviewCache.write('overview', parsed);
      return parsed;
    }
    throw const FormatException('学习资料概览数据异常');
  }

  Future<StudyMaterialCourseResult> listCourses({
    String category = '',
    String query = '',
    int offset = 0,
    int limit = 60,
    bool refresh = false,
  }) async {
    final key = '$category|$query|$offset|$limit';
    if (!refresh) {
      final cached = _coursesCache.read(key);
      if (cached != null) return cached;
    }
    final params = <String, String>{
      'offset': '$offset',
      'limit': '$limit',
    };
    if (category.isNotEmpty) params['category'] = category;
    if (query.isNotEmpty) params['q'] = query;
    final path = Uri(path: '$_base/courses', queryParameters: params).toString();
    final json = await _api.get(path);
    final courses = json['courses'] as List? ?? const [];
    final result = StudyMaterialCourseResult(
      courses: courses
          .whereType<Map>()
          .map((item) => StudyMaterialCourse.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false),
      hasMore: json['has_more'] == true,
    );
    _coursesCache.write(key, result);
    return result;
  }

  Future<List<StudyMaterialCourse>> listAllCourses({
    String category = '',
    int pageSize = 100,
    bool refresh = false,
  }) async {
    final key = '$category|$pageSize';
    if (!refresh) {
      final cached = _allCoursesCache.read(key);
      if (cached != null) return cached;
    }
    final courses = <StudyMaterialCourse>[];
    var offset = 0;
    while (true) {
      final page = await listCourses(
        category: category,
        offset: offset,
        limit: pageSize,
        refresh: refresh,
      );
      courses.addAll(page.courses);
      if (!page.hasMore || page.courses.isEmpty) {
        _allCoursesCache.write(key, courses);
        return courses;
      }
      offset += page.courses.length;
    }
  }

  Future<StudyMaterialCourse> getCourse(
    String courseId, {
    bool refresh = false,
  }) async {
    if (!refresh) {
      final cached = _courseCache.read(courseId);
      if (cached != null) return cached;
    }
    final json = await _api.get('$_base/courses/${Uri.encodeComponent(courseId)}');
    final course = json['course'];
    if (course is Map) {
      final parsed = StudyMaterialCourse.fromJson(
        Map<String, dynamic>.from(course),
      );
      _courseCache.write(courseId, parsed);
      return parsed;
    }
    throw const FormatException('课程数据格式异常');
  }

  Future<List<StudyMaterialEntry>> listEntries(
    String courseId, {
    String parent = '',
    bool refresh = false,
  }) async {
    final key = '$courseId|$parent';
    if (!refresh) {
      final cached = _entriesCache.read(key);
      if (cached != null) return cached;
    }
    final params = parent.isEmpty ? null : <String, String>{'parent': parent};
    final path = Uri(
      path: '$_base/courses/${Uri.encodeComponent(courseId)}/entries',
      queryParameters: params,
    ).toString();
    final json = await _api.get(path);
    final entries = (json['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StudyMaterialEntry.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList(growable: false);
    _entriesCache.write(key, entries);
    return entries;
  }

  Future<StudyMaterialEntry> getEntry(
    String courseId,
    String path, {
    bool refresh = false,
  }) async {
    final key = '$courseId|$path';
    if (!refresh) {
      final cached = _entryCache.read(key);
      if (cached != null) return cached;
    }
    final query = Uri(
      path: '$_base/courses/${Uri.encodeComponent(courseId)}/entry',
      queryParameters: <String, String>{'path': path},
    ).toString();
    final json = await _api.get(query);
    final entry = json['entry'];
    if (entry is Map) {
      final parsed = StudyMaterialEntry.fromJson(
        Map<String, dynamic>.from(entry),
      );
      _entryCache.write(key, parsed);
      return parsed;
    }
    throw const FormatException('文件数据格式异常');
  }

  Future<StudyMaterialSearchResult> search(
    String query, {
    String category = '',
    int limit = 50,
    bool refresh = false,
  }) async {
    final key = '$query|$category|$limit';
    if (!refresh) {
      final cached = _searchCache.read(key);
      if (cached != null) return cached;
    }
    final params = <String, String>{'q': query, 'limit': '$limit'};
    if (category.isNotEmpty) params['category'] = category;
    final path = Uri(path: '$_base/search', queryParameters: params).toString();
    final json = await _api.get(path);
    final result = json['results'];
    if (result is! Map) {
      return const StudyMaterialSearchResult(
        courses: [],
        files: [],
        hasMore: false,
      );
    }
    final data = Map<String, dynamic>.from(result);
    final courses = data['courses'] as List? ?? const [];
    final files = data['files'] as List? ?? const [];
    final parsed = StudyMaterialSearchResult(
      courses: courses
          .whereType<Map>()
          .map((item) => StudyMaterialCourse.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false),
      files: files
          .whereType<Map>()
          .map((item) => StudyMaterialSearchFile.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false),
      hasMore: data['has_more'] == true,
    );
    _searchCache.write(key, parsed);
    return parsed;
  }

  void clearCache() {
    _overviewCache.clear();
    _coursesCache.clear();
    _allCoursesCache.clear();
    _courseCache.clear();
    _entriesCache.clear();
    _entryCache.clear();
    _searchCache.clear();
  }

  String _contentPath(String courseId, String path) {
    return Uri(
      path: '$_base/courses/${Uri.encodeComponent(courseId)}/content',
      queryParameters: <String, String>{'path': path},
    ).toString();
  }

  String contentUrl(String courseId, String path) {
    return '${_api.baseUrl}${_contentPath(courseId, path)}';
  }

  String viewerUrl(String courseId, String path) {
    final params = <String, String>{'course': courseId, 'path': path};
    final query = Uri(queryParameters: params).query;
    return '${_api.baseUrl}$_base/assets/pdfjs/viewer.html?$query';
  }

  Future<String> fetchText(String courseId, String path) {
    return _api.getText(_contentPath(courseId, path));
  }

  Future<void> download(String courseId, String path, File destination) {
    return _api.downloadToFile(contentUrl(courseId, path), destination);
  }

  StudyMaterialsOverview _parseOverview(Map<String, dynamic> json) {
    final categories = json['categories'] as List? ?? const [];
    return StudyMaterialsOverview(
      categories: categories
          .whereType<Map>()
          .map((item) => StudyMaterialCategory.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false),
      courseCount: (json['course_count'] as num?)?.toInt() ?? 0,
      fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      updatedAt: parseStudyMaterialDate(json['updated_at']),
    );
  }
}

final studyMaterialsApiProvider = Provider<StudyMaterialsApi>((ref) {
  return StudyMaterialsApi(ref.read(apiClientProvider));
});
