import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';
import 'package:luotopia/features/unified_pull/presentation/providers/pull_providers.dart';
import 'package:luotopia/shared/data/api_client.dart';

/// 学习资料 HTTP 层，复用统一 apiClientProvider。
class StudyMaterialsApi {
  StudyMaterialsApi(this._api);

  static const String _base = '/api/v1/study-materials';

  final ApiClient _api;

  Future<StudyMaterialsOverview> overview() async {
    final json = await _api.get('$_base/overview');
    final overview = json['overview'];
    if (overview is Map) {
      return _parseOverview(Map<String, dynamic>.from(overview));
    }
    throw const FormatException('学习资料概览数据异常');
  }

  Future<StudyMaterialCourseResult> listCourses({
    String category = '',
    String query = '',
    int offset = 0,
    int limit = 60,
  }) async {
    final params = <String, String>{
      'offset': '$offset',
      'limit': '$limit',
    };
    if (category.isNotEmpty) params['category'] = category;
    if (query.isNotEmpty) params['q'] = query;
    final path = Uri(path: '$_base/courses', queryParameters: params).toString();
    final json = await _api.get(path);
    final courses = json['courses'] as List? ?? const [];
    return StudyMaterialCourseResult(
      courses: courses
          .whereType<Map>()
          .map((item) => StudyMaterialCourse.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList(growable: false),
      hasMore: json['has_more'] == true,
    );
  }

  Future<List<StudyMaterialCourse>> listAllCourses({
    String category = '',
    int pageSize = 100,
  }) async {
    final courses = <StudyMaterialCourse>[];
    var offset = 0;
    while (true) {
      final page = await listCourses(
        category: category,
        offset: offset,
        limit: pageSize,
      );
      courses.addAll(page.courses);
      if (!page.hasMore || page.courses.isEmpty) {
        return courses;
      }
      offset += page.courses.length;
    }
  }

  Future<StudyMaterialCourse> getCourse(String courseId) async {
    final json = await _api.get('$_base/courses/${Uri.encodeComponent(courseId)}');
    final course = json['course'];
    if (course is Map) {
      return StudyMaterialCourse.fromJson(Map<String, dynamic>.from(course));
    }
    throw const FormatException('课程数据格式异常');
  }

  Future<List<StudyMaterialEntry>> listEntries(
    String courseId, {
    String parent = '',
  }) async {
    final params = parent.isEmpty ? null : <String, String>{'parent': parent};
    final path = Uri(
      path: '$_base/courses/${Uri.encodeComponent(courseId)}/entries',
      queryParameters: params,
    ).toString();
    final json = await _api.get(path);
    final entries = json['entries'] as List? ?? const [];
    return entries
        .whereType<Map>()
        .map((item) => StudyMaterialEntry.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList(growable: false);
  }

  Future<StudyMaterialEntry> getEntry(String courseId, String path) async {
    final query = Uri(
      path: '$_base/courses/${Uri.encodeComponent(courseId)}/entry',
      queryParameters: <String, String>{'path': path},
    ).toString();
    final json = await _api.get(query);
    final entry = json['entry'];
    if (entry is Map) {
      return StudyMaterialEntry.fromJson(Map<String, dynamic>.from(entry));
    }
    throw const FormatException('文件数据格式异常');
  }

  Future<StudyMaterialSearchResult> search(
    String query, {
    String category = '',
    int limit = 50,
  }) async {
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
    return StudyMaterialSearchResult(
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
