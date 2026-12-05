import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/presentation/plugin_view_content.dart';
import 'package:luotopia/main.dart' as app;

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}

void registerCampusCardNavigationTest() {
  testWidgets('open five campus cards from the app and return to campus', (
    tester,
  ) async {
    await app.main();
    final campus = find.byKey(const ValueKey('luotopia.campus/tab'));
    await _waitFor(tester, campus);
    await tester.tap(campus);
    for (final (id, action) in const [
      ('audit-course', '查询课程'),
      ('library', '登记借阅'),
      ('grading', '保存成绩'),
      ('study-materials', '检索资料'),
      ('campus-news', '获取近期新闻'),
    ]) {
      final tile = find.byKey(ValueKey('luotopia.$id/card'));
      await _waitFor(tester, tile);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      final button = find.descendant(
        of: find.byType(PluginViewContent),
        matching: find.text(action),
      );
      await _waitFor(tester, button);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tile, findsOneWidget);
      expect(find.byType(PluginViewContent), findsNothing);
    }
  });
}
