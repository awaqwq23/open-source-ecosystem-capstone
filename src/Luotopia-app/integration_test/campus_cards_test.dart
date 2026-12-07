import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:luotopia/features/plugins/application/plugin_manager.dart';
import 'package:luotopia/features/plugins/data/bundled_plugins.dart';
import 'package:luotopia/features/plugins/data/plugin_package.dart';
import 'package:luotopia/features/plugins/data/plugin_store.dart';
import 'package:luotopia/features/plugins/domain/plugin_error.dart';
import 'package:luotopia/features/plugins/domain/plugin_view.dart';
import 'package:luotopia/features/plugins/presentation/plugin_view_content.dart';
import 'package:luotopia/features/plugins/runtime/plugin_session.dart';
import 'package:luotopia/features/plugins/runtime/plugin_engine.dart';

import 'campus_card_navigation.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

// Run once with device networking enabled and once disabled, setting this to
// online/offline respectively. auto reports the observed branch for smoke runs.
const _newsNetwork = String.fromEnvironment(
  'CAMPUS_NEWS_NETWORK',
  defaultValue: 'auto',
);

Map<String, dynamic> _input(
  PluginSession session, [
  Map<String, dynamic> changes = const {},
]) => {
  for (final node in session.result!.view.nodes)
    if (const {'input', 'number', 'toggle', 'select'}.contains(node['type']))
      node['id'] as String: node['value'],
  ...changes,
};

Map<String, dynamic> _node(PluginResult result, String id) =>
    result.view.nodes.singleWhere((node) => node['id'] == id);

List<dynamic> _items(PluginResult result, String id) =>
    _node(result, id)['items'] as List;

Future<void> _show(WidgetTester tester, PluginSession session) async {
  await tester.pumpWidget(
    ui.ShadcnApp(
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: SingleChildScrollView(
        child: PluginViewContent(
          view: session.result!.view,
          onAction: (id, input, _) async {
            await session.action(id, input);
          },
        ),
      ),
    ),
  );
  await tester.pump();
  expect(find.text(session.result!.view.title), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerCampusCardNavigationTest();
  late List<PluginPackage> bundles;
  late Directory directory;
  late PluginStore store;
  late PluginManager manager;
  final managers = <PluginManager>[];
  final sessions = <PluginSession>[];

  Future<PluginManager> newManager() async {
    final result = PluginManager(store: store, bundledPackages: bundles);
    managers.add(result);
    await result.load();
    expect(result.loadError, isNull);
    return result;
  }

  Future<PluginSession> open(String id) async {
    final entry = manager.contribution('luotopia.$id/card');
    final session = PluginSession(manager, entry, entry.viewId);
    sessions.add(session);
    await session.open();
    return session;
  }

  setUpAll(() async {
    bundles = await loadBundledPlugins();
    expect(
      bundles.map((p) => p.manifest.id),
      containsAll([
        'luotopia.campus-news',
        'luotopia.audit-course',
        'luotopia.library',
        'luotopia.grading',
        'luotopia.study-materials',
      ]),
    );
    expect(['auto', 'online', 'offline'], contains(_newsNetwork));
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('campus-cards-device-');
    store = PluginStore(directory);
    manager = await newManager();
  });

  tearDown(() async {
    for (final session in sessions) {
      session.dispose();
      expect(await session.engine.terminated, isTrue);
    }
    sessions.clear();
    for (final instance in managers) {
      instance.dispose();
    }
    managers.clear();
    await directory.delete(recursive: true);
  });

  testWidgets('bundled news opens and refreshes with visible network status', (
    tester,
  ) async {
    final session = await open('campus-news');
    await _show(tester, session);
    expect(find.text('获取近期新闻'), findsOneWidget);
    expect(find.text('来源：武汉大学新闻网 · 综合新闻'), findsOneWidget);
    final refreshed = await session.action('refresh', _input(session));
    final articles = (refreshed.state as Map)['articles'] as List;
    final source = _node(refreshed, 'source')['text'] as String;
    if (_newsNetwork == 'online') expect(articles, isNotEmpty);
    if (_newsNetwork == 'offline') {
      expect(articles, isEmpty);
      expect(source, '暂时无法获取新闻，请稍后重试。');
    }
    await _show(tester, session);
    expect(find.text(source), findsOneWidget);
    if (articles.isNotEmpty) {
      expect(source, '武汉大学新闻网 · 综合新闻');
      final index = articles.length - 1;
      final selected = await session.action('news$index', _input(session));
      expect((selected.state as Map)['selected'], index);
      expect(_node(selected, 'articleUrl')['value'], articles[index]['url']);
      await _show(tester, session);
      expect(
        find.byKey(const ValueKey('plugin-field-articleUrl')),
        findsOneWidget,
      );
      expect(
        find.text(_node(selected, 'news$index')['label'] as String),
        findsOneWidget,
      );
    } else {
      expect(source, '暂时无法获取新闻，请稍后重试。');
      expect(
        find.byKey(const ValueKey('plugin-field-articleUrl')),
        findsNothing,
      );
    }
    // Only branch status is logged; fetched headlines and URLs stay off logs.
    debugPrint(
      'campus-news live: ${articles.isEmpty ? 'retry branch' : 'HTTP 200, ${articles.length} articles'}',
    );
  });

  testWidgets(
    'news bundled script renders success, second article and offline retry',
    (tester) async {
      final package = bundles.singleWhere(
        (p) => p.manifest.id == 'luotopia.campus-news',
      );
      final engine = PluginEngine();
      addTearDown(() async {
        engine.close();
        expect(await engine.terminated, isTrue);
      });
      await engine.start(package.manifest.id, package.script);
      const context = {
        'pluginId': 'luotopia.campus-news',
        'contributionId': 'card',
        'viewId': 'main',
        'locale': 'zh',
        'theme': 'light',
        'config': <String, dynamic>{},
      };
      // Public site's list format; transport alone is replaced, bundle/QuickJS and
      // view validation stay real. The live HTTP test above remains independent.
      const html =
          '<ul><li><a href="../info/1002/100001.htm"><h4>Fixture first</h4></a>'
          '<time><span>05</span>2026.12</time><p>First summary</p></li>'
          '<li><a href="../info/1002/100002.htm"><h4>Fixture second</h4></a>'
          '<time><span>04</span>2026.12</time><p>Second summary</p></li></ul>';
      var offline = false;
      var requests = 0;
      Future<Object?> host(String name, List<dynamic> args) async {
        expect(name, 'http.request');
        expect(args.single['url'], 'https://news.whu.edu.cn/wdzx/zhxw.htm');
        requests++;
        if (offline) throw const SocketException('fixture offline');
        return {'status': 200, 'headers': <String, dynamic>{}, 'body': html};
      }

      var result = PluginResult.fromJson(
        await engine.invoke('render', {'state': null}, context, host),
      );
      Future<void> action(String id) async {
        final input = <String, dynamic>{
          for (final node in result.view.nodes)
            if (const {
              'input',
              'number',
              'toggle',
              'select',
            }.contains(node['type']))
              node['id'] as String: node['value'],
        };
        result = PluginResult.fromJson(
          await engine.invoke(
            'onAction',
            {
              'actionId': id,
              'state': result.state,
              'input': result.view.validateAction(id, input),
            },
            context,
            host,
          ),
        );
      }

      Future<void> show() async {
        await tester.pumpWidget(
          ui.ShadcnApp(
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            home: SingleChildScrollView(
              child: PluginViewContent(
                view: result.view,
                onAction: (id, input, _) async => action(id),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      await action('refresh');
      expect((result.state as Map)['articles'], hasLength(2));
      await show();
      expect(find.text('2026-12-04  Fixture second'), findsOneWidget);
      await action('news1');
      expect(
        _node(result, 'articleUrl')['value'],
        'https://news.whu.edu.cn/info/1002/100002.htm',
      );
      await show();
      expect(find.text('Second summary'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plugin-field-articleUrl')),
        findsOneWidget,
      );
      offline = true;
      await action('refresh');
      expect(_node(result, 'source')['text'], '暂时无法获取新闻，请稍后重试。');
      expect((result.state as Map)['articles'], hasLength(2));
      expect((result.state as Map)['selected'], 1);
      await show();
      expect(find.text('暂时无法获取新闻，请稍后重试。'), findsOneWidget);
      expect(find.text('Second summary'), findsOneWidget);
      expect(requests, 2);
      debugPrint(
        'campus-news fixture: HTTP 200, 2 articles; offline retained list',
      );
    },
  );

  testWidgets('audit course filters weekday and period and pages results', (
    tester,
  ) async {
    final session = await open('audit-course');
    await expectLater(
      session.action('search', {'query': ''}),
      throwsA(
        isA<PluginException>().having((e) => e.code, 'code', 'INVALID_INPUT'),
      ),
    );
    final filtered = await session.action(
      'search',
      _input(session, {'day': '1', 'period': '1'}),
    );
    expect((filtered.state as Map)['day'], '1');
    expect((filtered.state as Map)['period'], '1');
    expect(_items(filtered, 'results'), isNotEmpty);
    for (final item in _items(filtered, 'results')) {
      expect(item['subtitle'], contains('周一'));
      expect(item['subtitle'], matches(RegExp(r'周一 · 第[^·]+周 · 第1(?:–\d+)?节')));
    }
    await _show(tester, session);
    expect(
      find.text(_node(filtered, 'count')['text'] as String),
      findsOneWidget,
    );
    final first = await session.action(
      'search',
      _input(session, {'day': 'all', 'period': 'all'}),
    );
    final firstIds = _items(first, 'results').map((item) => item['id']).toSet();
    expect(firstIds, isNotEmpty);
    final second = await session.action('next', _input(session));
    expect((second.state as Map)['offset'], greaterThan(0));
    expect(
      _items(
        second,
        'results',
      ).map((item) => item['id']).toSet().intersection(firstIds),
      isEmpty,
    );
    await _show(tester, session);
    expect(find.text('上一页'), findsOneWidget);
    final back = await session.action('prev', _input(session));
    expect(_items(back, 'results').map((item) => item['id']).toSet(), firstIds);
  });

  testWidgets(
    'library registration and return survive manager and session reopen',
    (tester) async {
      var session = await open('library');
      final saved = await session.action(
        'save',
        _input(session, {'name': '设备回归借阅', 'value': '2027-01-31'}),
      );
      expect(_items(saved, 'records').single['title'], '设备回归借阅');
      await _show(tester, session);
      expect(find.text('设备回归借阅'), findsWidgets);
      session.dispose();
      expect(await session.engine.terminated, isTrue);
      manager = await newManager();
      session = await open('library');
      expect(_items(session.result!, 'records').single['title'], '设备回归借阅');
      final returned = await session.action('remove', _input(session));
      expect(
        returned.view.nodes.any((node) => node['id'] == 'records'),
        isFalse,
      );
      expect(_items(returned, 'history').single['subtitle'], contains('归还'));
      session.dispose();
      expect(await session.engine.terminated, isTrue);
      manager = await newManager();
      session = await open('library');
      expect(_items(session.result!, 'history').single['title'], '设备回归借阅');
      await _show(tester, session);
      expect(find.text('归还历史 · 1 本'), findsOneWidget);
      expect(find.text('登记借阅'), findsOneWidget);
    },
  );

  testWidgets(
    'grading adds personal samples and calculates course statistics',
    (tester) async {
      final session = await open('grading');
      for (final score in ['80', '100']) {
        await session.action(
          'save',
          _input(session, {'name': '设备回归课程', 'value': score}),
        );
      }
      final result = session.result!;
      expect(_items(result, 'records'), hasLength(2));
      final summary = _items(result, 'averages').single;
      expect(summary['title'], '设备回归课程');
      expect(summary['subtitle'], contains('个人样本 2 条 · 均值 90.00 分'));
      expect(summary['subtitle'], contains('80～<90：1'));
      expect(summary['subtitle'], contains('90～100：1'));
      await _show(tester, session);
      expect(find.text(summary['subtitle'] as String), findsOneWidget);
      expect(find.text('保存成绩'), findsOneWidget);
    },
  );

  testWidgets(
    'study materials filters by course and generates selected share text',
    (tester) async {
      final session = await open('study-materials');
      for (final course in ['数据库', '操作系统']) {
        await session.action(
          'save',
          _input(session, {
            'course': course,
            'name': '$course复习',
            'value': 'https://example.com/${course == '数据库' ? 'db' : 'os'}',
          }),
        );
      }
      final filtered = await session.action(
        'search',
        _input(session, {'courseFilter': '数据库', 'query': '复习'}),
      );
      expect(_items(filtered, 'records'), hasLength(1));
      expect(_items(filtered, 'records').single['title'], '数据库复习');
      await _show(tester, session);
      expect(find.text('数据库复习'), findsWidgets);
      expect(find.text('操作系统复习'), findsNothing);
      final shared = await session.action('share', _input(session));
      expect(
        _node(shared, 'shareText')['value'],
        '数据库 · 数据库复习\nhttps://example.com/db',
      );
      await _show(tester, session);
      expect(
        find.byKey(const ValueKey('plugin-field-shareText')),
        findsOneWidget,
      );
      expect(find.text('长按全选并复制'), findsOneWidget);
    },
  );
}
