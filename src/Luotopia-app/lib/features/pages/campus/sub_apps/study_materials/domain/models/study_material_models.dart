DateTime? parseStudyMaterialDate(Object? value) {
  if (value is! String || value.isEmpty) {
    return null;
  }
  return DateTime.tryParse(value);
}

String formatStudyMaterialSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 ? 0 : (value >= 100 ? 0 : 1);
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

class StudyMaterialCategory {
  const StudyMaterialCategory({
    required this.key,
    required this.courseCount,
    required this.fileCount,
  });

  final String key;
  final int courseCount;
  final int fileCount;

  factory StudyMaterialCategory.fromJson(Map<String, dynamic> json) {
    return StudyMaterialCategory(
      key: (json['key'] as String?) ?? '',
      courseCount: (json['course_count'] as num?)?.toInt() ?? 0,
      fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class StudyMaterialsOverview {
  const StudyMaterialsOverview({
    required this.categories,
    required this.courseCount,
    required this.fileCount,
    required this.totalBytes,
    required this.updatedAt,
  });

  final List<StudyMaterialCategory> categories;
  final int courseCount;
  final int fileCount;
  final int totalBytes;
  final DateTime? updatedAt;
}

class StudyMaterialCourse {
  const StudyMaterialCourse({
    required this.id,
    required this.category,
    required this.name,
    required this.path,
    required this.fileCount,
    required this.totalBytes,
    required this.readme,
    required this.updatedAt,
  });

  final String id;
  final String category;
  final String name;
  final String path;
  final int fileCount;
  final int totalBytes;
  final String readme;
  final DateTime? updatedAt;

  factory StudyMaterialCourse.fromJson(Map<String, dynamic> json) {
    return StudyMaterialCourse(
      id: (json['id'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      name: (json['name'] as String?) ?? '未命名课程',
      path: (json['path'] as String?) ?? '',
      fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      readme: (json['readme'] as String?) ?? '',
      updatedAt: parseStudyMaterialDate(json['updated_at']),
    );
  }
}

class StudyMaterialCourseResult {
  const StudyMaterialCourseResult({
    required this.courses,
    required this.hasMore,
  });

  final List<StudyMaterialCourse> courses;
  final bool hasMore;
}

class StudyMaterialEntry {
  const StudyMaterialEntry({
    required this.path,
    required this.parent,
    required this.name,
    required this.isDir,
    required this.size,
    required this.ext,
  });

  final String path;
  final String parent;
  final String name;
  final bool isDir;
  final int size;
  final String ext;

  factory StudyMaterialEntry.fromJson(Map<String, dynamic> json) {
    return StudyMaterialEntry(
      path: (json['path'] as String?) ?? '',
      parent: (json['parent'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      isDir: json['is_dir'] == true,
      size: (json['size'] as num?)?.toInt() ?? 0,
      ext: (json['ext'] as String?) ?? '',
    );
  }

  String get sizeLabel => formatStudyMaterialSize(size);
}

class StudyMaterialSearchFile {
  const StudyMaterialSearchFile({
    required this.courseId,
    required this.courseName,
    required this.category,
    required this.path,
    required this.name,
    required this.size,
    required this.ext,
  });

  final String courseId;
  final String courseName;
  final String category;
  final String path;
  final String name;
  final int size;
  final String ext;

  factory StudyMaterialSearchFile.fromJson(Map<String, dynamic> json) {
    return StudyMaterialSearchFile(
      courseId: (json['course_id'] as String?) ?? '',
      courseName: (json['course_name'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      path: (json['path'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      ext: (json['ext'] as String?) ?? '',
    );
  }

  String get sizeLabel => formatStudyMaterialSize(size);
}

class StudyMaterialSearchResult {
  const StudyMaterialSearchResult({
    required this.courses,
    required this.files,
    required this.hasMore,
  });

  final List<StudyMaterialCourse> courses;
  final List<StudyMaterialSearchFile> files;
  final bool hasMore;
}
