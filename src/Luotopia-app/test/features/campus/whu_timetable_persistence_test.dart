import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/timetable/course_import/data/whu_course_import_service.dart';
import 'package:luotopia/shared/data/database/app_database.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/course_timetable.dart';

Future<List<AgendaItem>> persistedItems(
  ProviderContainer container,
  String tableId,
) async {
  final done = Completer<List<AgendaItem>>();
  final subscription = container.listen(agendaItemRepositoryProvider, (
    _,
    items,
  ) {
    final matching = items
        .where((item) => item.courseDetails.timetableId == tableId)
        .toList();
    if (matching.length == 2 && !done.isCompleted) done.complete(matching);
  }, fireImmediately: true);
  try {
    return await done.future.timeout(const Duration(seconds: 5));
  } finally {
    subscription.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'local JSON persists course details and independent timetable identities through DB export and import',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final monday = DateTime(2026, 9, 7);
      final parsed = WhuCourseFile.decode(
        jsonDecode(
          jsonEncode({
            'kbList': [
              {
                'kcmc': 'Database',
                'xm': 'Teacher',
                'cdmc': 'A301',
                'bz': 'Bring laptop',
                'xqj': 3,
                'zcd': '2,4',
                'jcs': '2-3',
                'jxb_id': 'external-course-id',
              },
            ],
          }),
        ),
        weekOneMonday: monday,
      );
      final repository = container.read(
        courseTimetableRepositoryProvider.notifier,
      );
      final first = await repository.importCourseTimetable(
        name: 'Original',
        source: CourseTimetableSource.whuJw,
        termLabel: 'Autumn',
        items: parsed.items,
      );
      final firstItems = await persistedItems(container, first.id);
      final file = WhuCourseFile.encode(
        firstItems.map((item) => item.toDraft()),
        weekOneMonday: monday,
        name: first.name,
        termLabel: first.termLabel,
      );
      final reread = WhuCourseFile.decode(
        jsonDecode(jsonEncode(file)),
        weekOneMonday: monday,
      );
      final second = await repository.importCourseTimetable(
        name: file['name'] as String,
        source: CourseTimetableSource.whuJw,
        termLabel: file['termLabel'] as String,
        items: reread.items,
      );
      final secondItems = await persistedItems(container, second.id);
      expect(second.id, isNot(first.id));
      expect(second.name, 'Original');
      expect(second.termLabel, 'Autumn');
      expect(
        secondItems
            .map((item) => item.id)
            .toSet()
            .intersection(firstItems.map((item) => item.id).toSet()),
        isEmpty,
      );
      for (final items in [firstItems, secondItems]) {
        for (final item in items) {
          expect(item.notes, 'Bring laptop');
          expect(item.courseDetails.instructor, 'Teacher');
          expect(item.location, 'A301');
          expect(item.courseDetails.sourceCourseId, 'external-course-id');
          expect(item.sourceRef, 'external-course-id');
        }
      }
      expect(
        secondItems.map((item) => item.courseDetails.timetableId).toSet(),
        {second.id},
      );
      expect(
        secondItems.map((item) => item.timelineStartAt).toSet(),
        firstItems.map((item) => item.timelineStartAt).toSet(),
      );
      expect(
        secondItems.map((item) => item.timelineEndAt).toSet(),
        firstItems.map((item) => item.timelineEndAt).toSet(),
      );

      await container
          .read(timetableWeekOneProvider.notifier)
          .setMonday(second.id, DateTime(2026, 9, 9));
      container.invalidate(timetableWeekOneProvider);
      expect(container.read(timetableWeekOneProvider)[second.id], monday);
      final restarted = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(restarted.dispose);
      expect(restarted.read(timetableWeekOneProvider)[second.id], monday);
    },
  );
}
