import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:luotopia/core/localization/shadcn_localizations_fallback_delegate.dart';
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/build_home_grid.dart';
import 'package:luotopia/features/pages/home/presentation/pages/home_page.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_header_view_model.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

void main() {
  setUpAll(() => initializeDateFormatting('zh'));
  for (final size in [const Size(320, 568), const Size(412, 915)]) {
    testWidgets('phone $size at 150% text shows full times and last period', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final date = DateTime(2026, 11, 23);
      final data = const BuildHomeGridUseCase().build(
        localeTag: 'zh',
        anchor: date,
        scope: HomeDisplayScope.week,
        selectedDate: date,
        selectedCell: null,
        settings: const HomeSettings.defaults().copyWith(
          timelineRows: {
            'courseGrid:530': const HomeTimelineRow(
              label: '辅导',
              alternateLabel: '自定义辅导时间',
            ),
          },
        ),
        items: [],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [homeViewDataProvider.overrideWith((ref, query) => data)],
          child: ui.ShadcnApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh')],
            localizationsDelegates: const [
              ShadcnFallbackLocalizationsDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.5)),
              child: child!,
            ),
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
      expect(tester.takeException(), isNull);
      expect(data.timeSlots, hasLength(14));
      expect(find.text('第6节'), findsOneWidget);
      expect(find.text('第13节'), findsOneWidget);
      expect(find.text('午休'), findsOneWidget);
      await tester.longPress(find.text('午休'));
      await tester.pumpAndSettle();
      expect(find.text('自定义左侧行'), findsOneWidget);
      expect(find.text('移除此行'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byType(SingleChildScrollView));
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.pixels, 0);
      expect(scrollable.position.maxScrollExtent, closeTo(0, 0.01));
      final lastPeriod = find.text(data.timeSlots.last.shortLabel);
      final lastRect = tester.getRect(lastPeriod);
      expect(viewport.contains(lastRect.topLeft), isTrue);
      expect(viewport.contains(lastRect.bottomRight), isTrue);

      await tester.tap(find.text(data.timeSlots.first.shortLabel));
      await tester.pumpAndSettle();
      final time = find.text('08:00\n08:45');
      expect(time, findsOneWidget);
      expect(find.text('12:15\n14:05'), findsOneWidget);
      final widget = tester.widget<Text>(time);
      expect(widget.maxLines, 2);
      expect(widget.softWrap, isFalse);
      final customText = find.text('自定义辅导时间');
      expect(customText, findsOneWidget);
      expect(tester.widget<Text>(customText).softWrap, isFalse);
      expect(tester.widget<Text>(customText).maxLines, 1);
      final customBounds = tester.getRect(
        find.ancestor(
          of: customText,
          matching: find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == '_TimelineLabel',
          ),
        ),
      );
      final customTextBounds = tester.getRect(customText);
      expect(
        customBounds.inflate(0.01).contains(customTextBounds.topLeft),
        isTrue,
      );
      expect(
        customBounds.inflate(0.01).contains(customTextBounds.bottomRight),
        isTrue,
      );
      final paragraph = tester.renderObject<RenderParagraph>(time);
      final startBoxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );
      final endBoxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 6, extentOffset: 11),
      );
      expect(startBoxes, hasLength(1));
      expect(endBoxes, hasLength(1));
      expect(startBoxes.single.bottom, lessThanOrEqualTo(endBoxes.single.top));
      final label = find.ancestor(
        of: time,
        matching: find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_TimelineLabel',
        ),
      );
      final labelBounds = tester.getRect(label);
      for (final box in [...startBoxes, ...endBoxes]) {
        final start = paragraph.localToGlobal(Offset(box.left, box.top));
        final end = paragraph.localToGlobal(Offset(box.right, box.bottom));
        expect(labelBounds.inflate(0.01).contains(start), isTrue);
        expect(labelBounds.inflate(0.01).contains(end), isTrue);
      }
      final lastTime = find.text(
        data.timeSlots.last.label.replaceFirst('~', '\n'),
      );
      final lastTimeRect = tester.getRect(lastTime);
      expect(viewport.contains(lastTimeRect.topLeft), isTrue);
      expect(viewport.contains(lastTimeRect.bottomRight), isTrue);
      final rowBounds = tester.getRect(
        find.ancestor(
          of: lastTime,
          matching: find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == '_TimelineLabel',
          ),
        ),
      );
      final cellPoint = Offset(rowBounds.right + 8, rowBounds.center.dy);
      await tester.tapAt(cellPoint);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      expect(
        container.read(homeHeaderViewModelProvider).selectedSlotIndex,
        data.timeSlots.last.index,
      );
      await tester.longPressAt(cellPoint);
      await tester.pumpAndSettle();
      expect(find.text('新建'), findsOneWidget);
      expect(find.text('粘贴'), findsOneWidget);
      expect(scrollable.position.pixels, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
