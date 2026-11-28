import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:luotopia/core/localization/shadcn_localizations_fallback_delegate.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/build_home_grid.dart';
import 'package:luotopia/features/pages/home/presentation/pages/home_page.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_header_view_model.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';
import 'package:responsive_framework/responsive_framework.dart';

class _Repository extends InMemoryAgendaItemRepository {
  _Repository(this.initial);
  final List<AgendaItem> initial;
  final List<String> deleted = [];
  @override
  List<AgendaItem> build() => initial;
  @override
  Future<void> deleteItem(String id) async {
    deleted.add(id);
    state = state.where((item) => item.id != id).toList();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('zh'));
  testWidgets(
    'long press offers actions, copy enables empty-cell paste, delete targets its ID',
    (tester) async {
      final date = DateTime(2026, 11, 23, 8);
      final item = AgendaItem.fromDraft(
        id: 'instance-1',
        draft: ItemDraft(
          type: ItemType.course,
          title: '数学',
          notes: '',
          location: 'A101',
          color: ItemColorOption.sky,
          reminder: ReminderOption.none,
          repeatRule: RepeatRule.none,
          details: CourseAgendaItemDetails(
            startAt: date,
            endAt: date.add(const Duration(minutes: 45)),
            isAllDay: false,
          ),
        ),
        createdAt: date,
        updatedAt: date,
        sortOrder: 0,
      );
      final other = item.copyWith(id: 'instance-2');
      final repository = _Repository([item, other]);
      final data = const BuildHomeGridUseCase().build(
        localeTag: 'zh',
        anchor: date,
        scope: HomeDisplayScope.week,
        selectedDate: date,
        selectedCell: null,
        settings: const HomeSettings.defaults(),
        items: [
          HomeLaidOutItem(
            item: item,
            columnIndex: 0,
            startMinute: 480,
            endMinute: 525,
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeViewDataProvider.overrideWith((ref, query) => data),
            agendaItemRepositoryProvider.overrideWith(() => repository),
          ],
          child: ui.ShadcnApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              ShadcnFallbackLocalizationsDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: const [Locale('zh')],
            home: ResponsiveBreakpoints.builder(
              breakpoints: const [
                Breakpoint(start: 0, end: 599, name: MOBILE),
                Breakpoint(start: 600, end: 1023, name: TABLET),
                Breakpoint(start: 1024, end: double.infinity, name: DESKTOP),
              ],
              child: const HomePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final coursePoint = tester.getCenter(find.text('数学'));
      final emptyPoint = coursePoint + const Offset(105, 0);
      await tester.tapAt(emptyPoint);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      expect(container.read(homeHeaderViewModelProvider).selectedSlotIndex, 0);
      await tester.longPressAt(emptyPoint);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PopupMenuItem<String>>(
              find.ancestor(
                of: find.text('粘贴'),
                matching: find.byType(PopupMenuItem<String>),
              ),
            )
            .enabled,
        isFalse,
      );
      Navigator.of(tester.element(find.text('粘贴'))).pop();
      await tester.pumpAndSettle();
      await tester.longPressAt(coursePoint);
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(repository.deleted, isEmpty);
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      await tester.longPressAt(emptyPoint);
      await tester.pumpAndSettle();
      expect(find.text('新建'), findsOneWidget);
      expect(
        tester
            .widget<PopupMenuItem<String>>(
              find.ancestor(
                of: find.text('粘贴'),
                matching: find.byType(PopupMenuItem<String>),
              ),
            )
            .enabled,
        isTrue,
      );
      Navigator.of(tester.element(find.text('粘贴'))).pop();
      await tester.pumpAndSettle();
      await tester.longPressAt(coursePoint);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(repository.deleted, ['instance-1']);
      expect(repository.items.map((item) => item.id), ['instance-2']);
    },
  );
}
