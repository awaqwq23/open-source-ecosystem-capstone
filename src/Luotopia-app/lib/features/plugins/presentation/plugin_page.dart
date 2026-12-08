import 'package:luotopia/features/whu_auth/whu_auth.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import '../runtime/plugin_location.dart';
import '../runtime/plugin_school_timetable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:luotopia/shared/presentation/widgets/app_underline_tab_bar.dart';
import '../application/plugin_manager.dart';
import '../domain/plugin_error.dart';
import '../domain/plugin_view.dart';
import '../runtime/plugin_session.dart';
import 'plugin_appearance.dart';
import 'plugin_view_content.dart';

class PluginPage extends ConsumerStatefulWidget {
  const PluginPage({
    super.key,
    required this.pluginId,
    required this.contributionId,
    required this.viewId,
    this.initialState,
  });
  final String pluginId, contributionId, viewId;
  final Object? initialState;
  @override
  ConsumerState<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends ConsumerState<PluginPage> {
  PluginSession? _session;
  PluginResult? _result;
  String? _error;
  final _tabResults = <String, PluginResult>{};
  String _currentViewId = '';
  String? _pendingViewId;
  bool _tabBusy = false;
  @override
  void initState() {
    super.initState();
    _currentViewId = widget.viewId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void didUpdateWidget(PluginPage old) {
    super.didUpdateWidget(old);
    if (old.pluginId != widget.pluginId ||
        old.contributionId != widget.contributionId ||
        old.viewId != widget.viewId) {
      _open();
    }
  }

  Future<void> _open() async {
    _session?.dispose();
    if (!mounted) return;
    setState(() {
      _error = null;
      _result = null;
      _tabResults.clear();
      _currentViewId = widget.viewId;
      _pendingViewId = null;
      _tabBusy = false;
    });
    try {
      final manager = ref.read(pluginManagerProvider);
      final c = manager.contribution(
        '${widget.pluginId}/${widget.contributionId}',
      );
      manager.checkAccess(c.key, widget.viewId);
      final location = PluginLocation();
      if (manager.details(c.pluginId).manifest!.permissions.contains(
        'location.read',
      )) {
        await location.ensurePermission();
        if (!mounted) return;
      }
      final session = PluginSession(
        manager,
        c,
        widget.viewId,
        schoolTimetable: PluginSchoolTimetable(
          isAuthenticated: () => ref.read(whuAuthProvider).isAuthenticated,
          ownsTimetable: (id) => ref
              .read(schoolTimetableProvenanceProvider)
              .timetableIds
              .contains(id),
          store: () => ref.read(courseTimetableRepositoryProvider),
          items: () => ref.read(agendaItemRepositoryProvider),
        ),
        location: location,
        locale: Localizations.localeOf(context).languageCode == 'zh'
            ? 'zh'
            : 'en',
        theme: ui.Theme.of(context).brightness == Brightness.dark
            ? 'dark'
            : 'light',
      );
      _session = session;
      final result = await session.open(initialState: widget.initialState);
      if (mounted && identical(_session, session)) {
        setState(() {
          _result = result;
          _tabResults[widget.viewId] = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is PluginException ? e.toString() : '插件启动失败，请重试',
        );
      }
    }
  }

  Future<void> _action(
    String id,
    Map<String, dynamic> input,
    String? target,
  ) async {
    if (_tabBusy) return;
    final session = _session!;
    final result = await session.action(id, input, target: target);
    if (!mounted || !identical(session, _session)) return;
    setState(() {
      _result = result;
      _tabResults[_currentViewId] = result;
    });
    if (session.nextView != null) {
      context.push(
        '/plugin-detail/${widget.pluginId}/${widget.contributionId}/${session.nextView}',
        extra: session.nextViewState,
      );
    }
  }

  @override
  void dispose() {
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(schoolTimetableProvenanceProvider, (previous, next) {
      if (previous != null && !identical(previous, next)) {
        _session?.dispose();
        setState(() {
          _result = null;
          _error = '教务账户状态已变化，请重新打开插件并导入课表。';
        });
      }
    });
    ref.watch(pluginManagerProvider);
    final error =
        _error ??
        (_session?.engine.closed == true ? '插件配置或状态已变化，请重新打开。' : null);
    final atRoot = !context.canPop();
    Widget body;
    if (error != null) {
      body = SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(error),
            const SizedBox(height: 16),
            ui.SecondaryButton(onPressed: _open, child: const Text('重试')),
          ],
        ),
      );
    } else if (_result == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final content = PluginViewContent(
        key: ValueKey('${widget.pluginId}/${widget.contributionId}'),
        pluginId: widget.pluginId,
        view: _result!.view,
        busy: _tabBusy,
        onAction: _action,
      );
      body = _result!.view.layout == 'fill'
          ? SizedBox.expand(child: content)
          : SingleChildScrollView(
              key: PageStorageKey('plugin-scroll-$_currentViewId'),
              child: content,
            );
    }
    if (_result != null) {
      final appearance = PluginAppearance.resolve(
        _result!.view.appearance,
        ui.Theme.of(context).colorScheme,
      );
      final tint = appearance.surfaceTint;
      if (tint != null) {
        body = ColoredBox(color: tint, child: body);
      }
    }
    return PopScope(
      canPop: !atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && atRoot) context.go('/');
      },
      child: ui.Scaffold(
        headers: [
          buildSecondaryAppBar(
            context,
            title: _result?.view.title ?? '插件',
            onBack: atRoot ? () => context.go('/') : () => context.pop(),
          ),
        ],
        child: _withTabs(context, body),
      ),
    );
  }

  Widget _withTabs(BuildContext context, Widget body) {
    final view = _result?.view;
    if (view == null || view.tabs.isEmpty) return body;
    final active = _pendingViewId ?? _currentViewId;
    final index = view.tabs.indexWhere((tab) => tab['viewId'] == active);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppUnderlineTabBar(
          labels: [
            for (final tab in view.tabs) tab['label'] as String,
          ],
          index: index < 0 ? 0 : index,
          onChanged: (next) =>
              _switchView(view.tabs[next]['viewId'] as String),
        ),
        if (_tabBusy) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: body),
      ],
    );
  }

  Future<void> _switchView(String viewId) async {
    if (viewId == _currentViewId || _tabBusy) return;
    final session = _session;
    if (session == null) return;
    final cached = _tabResults[viewId];
    if (cached != null) {
      try {
        session.bindView(viewId, cached);
        if (!mounted || !identical(session, _session)) return;
        setState(() {
          _currentViewId = viewId;
          _pendingViewId = null;
          _result = cached;
          _error = null;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = e is PluginException ? e.toString() : '切换标签失败，请重试';
        });
      }
      return;
    }
    final previousView = _currentViewId;
    final previousResult = _result;
    setState(() {
      _pendingViewId = viewId;
      _tabBusy = true;
      _error = null;
    });
    try {
      final result = await session.switchView(viewId);
      if (!mounted || !identical(session, _session)) return;
      _tabResults[viewId] = result;
      setState(() {
        _currentViewId = viewId;
        _pendingViewId = null;
        _result = result;
        _tabBusy = false;
      });
    } catch (e) {
      if (!mounted || !identical(session, _session)) return;
      setState(() {
        _currentViewId = previousView;
        _pendingViewId = null;
        _result = previousResult;
        _tabBusy = false;
        _error = e is PluginException ? e.toString() : '切换标签失败，请重试';
      });
    }
  }
}
