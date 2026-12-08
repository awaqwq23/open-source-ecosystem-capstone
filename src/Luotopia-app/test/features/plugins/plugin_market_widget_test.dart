import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/application/plugin_manager.dart';
import 'package:luotopia/features/plugins/application/plugin_market_providers.dart';
import 'package:luotopia/features/plugins/data/plugin_market_service.dart';
import 'package:luotopia/features/plugins/data/plugin_package.dart';
import 'package:luotopia/features/plugins/domain/plugin_manifest.dart';
import 'package:luotopia/features/plugins/presentation/plugin_market_page.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

import 'plugin_manifest_test.dart' show exampleManifest;

class _FakeService extends PluginMarketService {
  _FakeService(this.plugins);
  final List<MarketPlugin> plugins;

  @override
  Future<List<MarketPlugin>> listFunctionPlugins({
    String? repo,
    String? ref,
    bool refresh = false,
  }) async {
    final targetRepo = repo ?? PluginMarketService.defaultRepository;
    final targetRef = ref ?? PluginMarketService.defaultRef;
    return plugins
        .where((plugin) => plugin.repo == targetRepo && plugin.ref == targetRef)
        .toList();
  }

  @override
  Future<PluginPackage> fetchPackage(MarketPlugin plugin) async {
    return PluginPackage.fromSource(
      manifestText: plugin.manifestText,
      script: 'globalThis.luotopiaPlugin = {};',
      license: 'MIT',
      repo: plugin.repo,
      path: plugin.path,
      ref: plugin.ref,
    );
  }
}

MarketPlugin _plugin(String version) {
  final raw = exampleManifest()..['version'] = version;
  final manifest = PluginManifest.fromJson(raw);
  return MarketPlugin(
    repo: PluginMarketService.defaultRepository,
    ref: PluginMarketService.defaultRef,
    id: manifest.id,
    path: 'function-plugins/${manifest.id}',
    files: {
      'manifest.json': MarketFile('a' * 64, 10),
      'main.js': MarketFile('b' * 64, 20),
      'LICENSE.txt': MarketFile('c' * 64, 3),
    },
    manifest: manifest,
    manifestText: jsonEncode(raw),
  );
}

void main() {
  setUpAll(() {
    dotenv.loadFromString(
      envString: 'LUOTOPIA_PLUGIN_REPOSITORY=Enchograph/luotopia-plugins',
    );
  });

  testWidgets('loads plugins directly from the repository tree', (
    tester,
  ) async {
    final service = _FakeService([_plugin('1.0.0')]);
    PluginPackage? selected;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pluginMarketServiceProvider.overrideWithValue(service),
          pluginManagerProvider.overrideWith((_) => PluginManager()),
        ],
        child: ui.ShadcnApp(
          home: PluginMarketPage(
            onInstall: (package) async {
              selected = package;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('学习统计'), findsOneWidget);
    expect(find.textContaining('v1.0.0'), findsWidgets);
    await tester.tap(find.text('学习统计'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('function-plugins/org.example.study-time'),
      findsOneWidget,
    );
    expect(find.text('安装'), findsOneWidget);
    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
    expect(selected!.source!.repo, PluginMarketService.defaultRepository);
    expect(selected!.manifest.version, '1.0.0');
  });

  testWidgets('official tab lists built-in plugins', (tester) async {
    final service = _FakeService(const []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pluginMarketServiceProvider.overrideWithValue(service),
          pluginManagerProvider.overrideWith((_) => PluginManager()),
        ],
        child: ui.ShadcnApp(
          home: PluginMarketPage(onInstall: (_) async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('官方'));
    await tester.pumpAndSettle();
    expect(find.text('校园天气与通知'), findsOneWidget);
    expect(find.text('课程表'), findsOneWidget);
    expect(find.text('已启用'), findsWidgets);
    expect(find.text('内置'), findsNothing);
    await tester.tap(find.text('课程表'));
    await tester.pumpAndSettle();
    expect(find.text('应用自带'), findsWidgets);
    expect(find.text('周课表、午休行、批量排课与教务导入导出'), findsOneWidget);
  });

  testWidgets('offers an update for an installed plugin with a source', (
    tester,
  ) async {
    final manager = PluginManager();
    final installed = PluginPackage.fromSource(
      manifestText: jsonEncode(exampleManifest()..['version'] = '1.0.0'),
      script: 'globalThis.luotopiaPlugin = {};',
      license: 'MIT',
      repo: PluginMarketService.defaultRepository,
      path: 'function-plugins/org.example.study-time',
      ref: PluginMarketService.defaultRef,
    );
    await manager.install(
      installed,
      approvedPermissions: {'storage.self'},
      validate: (_) async {},
    );
    final service = _FakeService([_plugin('2.0.0')]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pluginMarketServiceProvider.overrideWithValue(service),
          pluginManagerProvider.overrideWith((_) => manager),
        ],
        child: ui.ShadcnApp(home: PluginMarketPage(onInstall: (_) async {})),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('已安装'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学习统计'));
    await tester.pumpAndSettle();
    expect(find.text('更新到 2.0.0'), findsOneWidget);
    expect(
      find.text(
        'Enchograph/luotopia-plugins/function-plugins/org.example.study-time',
      ),
      findsOneWidget,
    );
  });
}
