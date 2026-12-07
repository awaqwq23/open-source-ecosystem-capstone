import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/data/study_materials_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/study_materials/domain/models/study_material_models.dart';

final studyMaterialsOverviewProvider =
    FutureProvider.autoDispose<StudyMaterialsOverview>((ref) {
  return ref.read(studyMaterialsApiProvider).overview();
});

final studyMaterialCoursesProvider = FutureProvider.autoDispose
    .family<List<StudyMaterialCourse>, String>((ref, category) {
  return ref
      .read(studyMaterialsApiProvider)
      .listAllCourses(category: category);
});

final studyMaterialCourseProvider = FutureProvider.autoDispose
    .family<StudyMaterialCourse, String>((ref, courseId) {
  return ref.read(studyMaterialsApiProvider).getCourse(courseId);
});

typedef StudyMaterialEntriesKey = ({String courseId, String parent});
typedef StudyMaterialEntryKey = ({String courseId, String path});
typedef StudyMaterialSearchKey = ({String query, String category});

final studyMaterialEntriesProvider = FutureProvider.autoDispose
    .family<List<StudyMaterialEntry>, StudyMaterialEntriesKey>((ref, key) {
  return ref
      .read(studyMaterialsApiProvider)
      .listEntries(key.courseId, parent: key.parent);
});

final studyMaterialEntryProvider = FutureProvider.autoDispose
    .family<StudyMaterialEntry, StudyMaterialEntryKey>((ref, key) {
  return ref
      .read(studyMaterialsApiProvider)
      .getEntry(key.courseId, key.path);
});

final studyMaterialsSearchProvider = FutureProvider.autoDispose
    .family<StudyMaterialSearchResult, StudyMaterialSearchKey>((ref, key) {
  if (key.query.trim().isEmpty) {
    return Future.value(
      const StudyMaterialSearchResult(courses: [], files: [], hasMore: false),
    );
  }
  return ref
      .read(studyMaterialsApiProvider)
      .search(key.query, category: key.category);
});
