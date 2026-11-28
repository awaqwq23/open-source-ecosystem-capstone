import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/shared/data/database/app_database.dart';
import 'package:luotopia/features/pages/item_editor/domain/repositories/item_editor_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/domain/repositories/agenda_item_repository.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';

class SharedItemEditorRepository implements ItemEditorRepository {
  const SharedItemEditorRepository(this._repository, this._db);

  final AgendaItemRepository _repository;
  final AppDatabase _db;

  @override
  Future<List<AgendaItem>> saveCourseSeries({
    required List<String> existingIds,
    required List<ItemDraft> drafts,
  }) => _db.transaction(() async {
    if (drafts.isEmpty) throw ArgumentError('请选择至少一个上课时间');
    final remaining = existingIds.toSet();
    final details = await (_db.select(
      _db.courseItemDetailRows,
    )..where((row) => row.itemId.isIn(remaining))).get();
    final active = await (_db.select(
      _db.agendaItemRows,
    )..where((row) => row.id.isIn(remaining) & row.deletedAt.isNull())).get();
    if (active.length != remaining.length) throw StateError('课程已被删除，请重新打开');
    final result = <AgendaItem>[];
    final usedRanges = <String>{};
    final reserved = {
      for (final detail in details)
        if (drafts.any(
          (draft) =>
              draft.timelineStartAt == detail.startAt &&
              draft.timelineEndAt == detail.endAt,
        ))
          detail.itemId,
    };
    for (final draft in drafts) {
      final key = '${draft.timelineStartAt}/${draft.timelineEndAt}';
      if (!usedRanges.add(key)) continue;
      String? id;
      for (final detail in details) {
        if (remaining.contains(detail.itemId) &&
            detail.startAt == draft.timelineStartAt &&
            detail.endAt == draft.timelineEndAt) {
          id = detail.itemId;
          break;
        }
      }
      final exactOccurrence = id != null;
      id ??= remaining.where((id) => !reserved.contains(id)).firstOrNull;
      final next =
          !exactOccurrence &&
              (draft.courseDetails.sourceKind != CourseItemSourceKind.manual ||
                  draft.sourceKind != AgendaItemSourceKind.manual)
          ? draft.copyWith(
              sourceKind: AgendaItemSourceKind.manual,
              sourceRef: '',
              courseDetails: ItemCourseDetails(
                timetableId: draft.courseDetails.timetableId,
                courseNature: draft.courseDetails.courseNature,
                instructor: draft.courseDetails.instructor,
              ),
            )
          : draft;
      if (id != null) {
        remaining.remove(id);
        result.add((await _repository.updateItem(id, next))!);
      } else {
        result.add(await _repository.createItem(next));
      }
    }
    for (final id in remaining) {
      await _repository.deleteItem(id);
    }
    return result;
  });

  @override
  Future<AgendaItem> createItem(ItemDraft draft) {
    return _repository.createItem(draft);
  }

  @override
  Future<AgendaItem?> updateItem(String id, ItemDraft draft) {
    return _repository.updateItem(id, draft);
  }

  @override
  Future<int> updateCourseColorByTitle({
    required String title,
    required ItemColorOption color,
  }) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      return 0;
    }

    var updatedCount = 0;
    final targets = [
      for (final item in _repository.items)
        if (item.type == ItemType.course &&
            item.title.trim() == normalizedTitle)
          item,
    ];
    for (final item in targets) {
      await _repository.updateItem(
        item.id,
        item.toDraft().copyWith(color: color),
      );
      updatedCount++;
    }
    return updatedCount;
  }
}

final itemEditorRepositoryProvider = Provider<ItemEditorRepository>((ref) {
  final repository = ref.read(agendaItemRepositoryProvider.notifier);
  return SharedItemEditorRepository(repository, ref.read(appDatabaseProvider));
});
