import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/application/plugin_manager.dart';
import 'package:luotopia/features/plugins/data/plugin_package.dart';
import 'package:luotopia/features/plugins/presentation/plugin_labels.dart';
import 'package:luotopia/features/plugins/presentation/plugin_market_page.dart';

void main() {
  test('personal timetable permission is clearly disclosed', () {
    expect(pluginPermissionLabel('schoolTimetable.read'), contains('个人课表'));
    expect(
      pluginPermissionLabel('schoolTimetable.read'),
      isNot(contains('HTTPS')),
    );
  });
  testWidgets(
    'offline catalogue returns the real bundled package for approval',
    (tester) async {
      PluginPackage? selected;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pluginManagerProvider.overrideWith((_) => PluginManager()),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    selected = await Navigator.of(context).push<PluginPackage>(
                      MaterialPageRoute(
                        builder: (_) => const PluginMarketPage(),
                      ),
                    );
                  },
                  child: const Text('打开市场'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开市场'));
      await tester.pumpAndSettle();
      expect(find.text('番茄钟'), findsOneWidget);
      expect(find.text('预览并授权安装'), findsNWidgets(6));
      expect(find.text('今天吃什么'), findsOneWidget);
      expect(find.text('课表空档'), findsOneWidget);
      expect(find.text('我的教务课表'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.ensureVisible(find.text('番茄钟'));
      await tester.tap(find.text('番茄钟'));
      await tester.pumpAndSettle();
      expect(selected?.manifest.id, 'org.example.study-time');
      expect(selected?.manifest.version, '2.0.0');
      expect(selected?.digest, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(find.text('打开市场'), findsOneWidget);
    },
  );
  testWidgets('matching installed package offers no failing update', (
    tester,
  ) async {
    final bytes = await rootBundle.load(
      'assets/market/pomodoro-2.0.0.luoplugin',
    );
    final package = PluginPackage.decode(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    final manager = PluginManager();
    await manager.install(
      package,
      approvedPermissions: {'storage.self'},
      validate: (_) async {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [pluginManagerProvider.overrideWith((_) => manager)],
        child: MaterialApp(home: PluginMarketPage(onInstall: (_) async {})),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已安装'), findsOneWidget);
    expect(find.text('番茄钟'), findsNothing);
    expect(find.text('预览并授权安装'), findsNWidgets(5));
    await tester.tap(find.text('已安装'));
    await tester.pumpAndSettle();
    expect(find.text('番茄钟'), findsOneWidget);
    await manager.setEnabled(package.manifest.id, false);
    await tester.pumpAndSettle();
    expect(find.text('已停用'), findsOneWidget);
    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(find.text('番茄钟'), findsNothing);
    await manager.uninstall(package.manifest.id);
    await tester.pumpAndSettle();
    expect(find.text('番茄钟'), findsOneWidget);
  });
}
