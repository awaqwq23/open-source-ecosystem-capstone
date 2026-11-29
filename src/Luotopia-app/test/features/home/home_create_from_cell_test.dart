import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/localization/shadcn_localizations_fallback_delegate.dart';
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/build_home_grid.dart';
import 'package:luotopia/features/pages/home/presentation/pages/home_page.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_header_view_model.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_defaults.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

void main() {
  setUpAll(() => initializeDateFormatting('zh'));
  testWidgets(
    'empty lunch Create routes a course with exact times; time grid still creates schedules',
    (tester) async {
      final date = DateTime(2026, 11, 23);
      for (final mode in [HomeGridMode.courseGrid, HomeGridMode.timeGrid]) {
        final data = const BuildHomeGridUseCase().build(
          localeTag: 'zh',
          anchor: date,
          scope: HomeDisplayScope.week,
          selectedDate: date,
          selectedCell: null,
          settings: const HomeSettings.defaults().copyWith(gridMode: mode),
          items: [],
        );
        final slot = mode == HomeGridMode.courseGrid
            ? data.timeSlots.singleWhere((slot) => slot.shortLabel == '午休')
            : data.timeSlots.first;
        ItemEditorPrefill? captured;
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (context, state) => const HomePage()),
            GoRoute(
              path: AppRoutePaths.itemEditorFlow,
              builder: (context, state) {
                captured = state.extra! as ItemEditorPrefill;
                return const Material(child: Text('Editor destination'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(mode),
            overrides: [
              homeViewDataProvider.overrideWith((ref, query) => data),
            ],
            child: ui.ShadcnApp.router(
              routerConfig: router,
              locale: const Locale('zh'),
              supportedLocales: const [Locale('zh')],
              localizationsDelegates: const [
                ShadcnFallbackLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
              builder: (context, child) => ResponsiveBreakpoints.builder(
                breakpoints: const [
                  Breakpoint(start: 0, end: 599, name: MOBILE),
                  Breakpoint(start: 600, end: 1023, name: TABLET),
                  Breakpoint(start: 1024, end: double.infinity, name: DESKTOP),
                ],
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final row = tester.getRect(
          find.ancestor(
            of: find.text(slot.shortLabel),
            matching: find.byWidgetPredicate(
              (widget) => widget.runtimeType.toString() == '_TimelineLabel',
            ),
          ),
        );
        await tester.longPressAt(Offset(row.right + 8, row.center.dy));
        await tester.pumpAndSettle();
        expect(captured, isNull);
        await tester.tap(find.text('新建'));
        await tester.pumpAndSettle();
        expect(find.text('Editor destination'), findsOneWidget);
        expect(
          captured?.type,
          mode == HomeGridMode.courseGrid ? ItemType.course : ItemType.schedule,
        );
        final start = date.add(Duration(minutes: slot.startMinute));
        final end = date.add(Duration(minutes: slot.endMinute));
        expect(captured?.startAt, start);
        expect(captured?.endAt, end);
        final draft = ItemEditorDefaults.createDraft(captured);
        expect(draft.type, captured?.type);
        expect(draft.timelineStartAt, start);
        expect(draft.timelineEndAt, end);
        if (mode == HomeGridMode.courseGrid) {
          expect(start, DateTime(2026, 11, 23, 12, 15));
          expect(end, DateTime(2026, 11, 23, 14, 5));
          expect(draft.courseAgendaDetails, isNotNull);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );
}
