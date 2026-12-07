import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/time/now_ticker_provider.dart';
import 'package:luotopia/core/localization/locale_controller.dart';
import 'package:luotopia/features/components/wallpaper/data/bing_wallpaper_repository.dart';
import 'package:luotopia/core/theme/theme_controller.dart';
import 'package:luotopia/features/luotopia_auth/domain/luotopia_auth_state.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/notification/presentation/providers/notification_providers.dart';
import 'package:luotopia/features/openclaw/application/openclaw_app_tool_bridge.dart';
import 'package:luotopia/features/weather/presentation/providers/weather_providers.dart';
import 'package:luotopia/features/pages/settings/domain/providers/settings_state_providers.dart';
import 'package:luotopia/features/components/home_widgets/data/home_widget_sync_service.dart';
import 'package:luotopia/features/unified_pull/pull.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/data/sync/local_sync_store.dart';
import 'package:luotopia/shared/data/sync/sync_service.dart';

class AppRuntimeInitializer extends ConsumerStatefulWidget {
  const AppRuntimeInitializer({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppRuntimeInitializer> createState() =>
      _AppRuntimeInitializerState();
}

class _AppRuntimeInitializerState extends ConsumerState<AppRuntimeInitializer>
    with WidgetsBindingObserver {
  final List<ProviderSubscription<dynamic>> _subs = [];
  HomeWidgetSyncService? _homeWidgetSyncService;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setup();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _handleForegroundResume();
    }
  }

  void _handleForegroundResume() {
    final auth = ref.read(luotopiaAuthProvider);
    if (auth.status != LuotopiaAuthStatus.authenticated) {
      unawaited(_performPublicForegroundPull());
      return;
    }
    unawaited(_performForegroundPull(auth));
  }

  Future<void> _setup() async {
    if (_initialized || !mounted) {
      return;
    }
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);

    ref.read(openClawAppToolBridgeProvider);
    final service = ref.read(homeWidgetSyncServiceProvider);
    _homeWidgetSyncService = service;
    await service.initialize();
    // 预加载今日 Bing 壁纸（provider 惰性加载，首次读取即触发下载）
    ref.read(todayWallpaperProvider);
    _subs.add(
      ref.listenManual(agendaItemRepositoryProvider, (_, _) {
        service.syncDebounced();
        _syncAgendaDebounced();
      }),
    );
    _subs.add(
      ref.listenManual(nowTickerProvider, (_, next) {
        final now = next.value;
        if (now == null) {
          return;
        }
        unawaited(
          ref
              .read(agendaItemRepositoryProvider.notifier)
              .autoCompleteDueSchedules(now),
        );
      }),
    );
    _subs.add(
      ref.listenManual(courseTimetableRepositoryProvider, (_, _) {
        service.syncDebounced();
        _syncAgendaDebounced();
      }),
    );
    _subs.add(
      ref.listenManual(
        appHomeSettingsProvider,
        (_, _) => service.syncDebounced(),
      ),
    );
    _subs.add(
      ref.listenManual(
        appWidgetSettingsProvider,
        (_, _) => service.syncDebounced(),
      ),
    );
    _subs.add(
      ref.listenManual(appLocaleProvider, (_, _) => service.syncDebounced()),
    );
    _subs.add(
      ref.listenManual(appThemeModeProvider, (_, _) => service.syncDebounced()),
    );
    _subs.add(
      ref.listenManual(luotopiaAuthProvider, (_, next) {
        if (next.status == LuotopiaAuthStatus.authenticated &&
            next.accessToken != null &&
            next.accessToken!.isNotEmpty &&
            next.user != null &&
            next.user!.externalId.isNotEmpty) {
          _onAuthenticated(next);
        } else {
          ref.read(agendaSyncServiceProvider).resetCapability();
          unawaited(_performPublicPull());
        }
      }),
    );
    final auth = ref.read(luotopiaAuthProvider);
    if (auth.status == LuotopiaAuthStatus.authenticated &&
        auth.accessToken != null &&
        auth.accessToken!.isNotEmpty &&
        auth.user != null &&
        auth.user!.externalId.isNotEmpty) {
      _onAuthenticated(auth);
    } else {
      unawaited(_performPublicPull());
    }
  }

  void _onAuthenticated(LuotopiaAuthState auth) {
    // 统一拉取：一次请求获取所有信息
    unawaited(_performPull(auth));
  }

  Future<void> _performPull(LuotopiaAuthState auth) async {
    final result = await ref.read(unifiedPullServiceProvider).pullFull();
    await _applyPullResult(auth, result);
  }

  Future<void> _performPublicPull() async {
    final result = await ref
        .read(unifiedPullServiceProvider)
        .pullPublicColdStart();
    if (result.isSuccess) {
      ref.invalidate(weatherProvider);
      ref.invalidate(notificationProvider);
    }
  }

  Future<void> _performPublicForegroundPull() async {
    final result = await ref
        .read(unifiedPullServiceProvider)
        .pullPublicSilent();
    if (result?.isSuccess == true) {
      ref.invalidate(weatherProvider);
      ref.invalidate(notificationProvider);
    }
  }

  Future<void> _performForegroundPull(LuotopiaAuthState auth) async {
    final result = await ref.read(unifiedPullServiceProvider).pullSilent();
    if (result != null) {
      await _applyPullResult(auth, result);
    }
  }

  Future<void> _applyPullResult(
    LuotopiaAuthState auth,
    PullResult result,
  ) async {
    if (result.isSuccess && result.response != null) {
      final data = result.response!;
      ref.invalidate(weatherProvider);
      ref.invalidate(notificationProvider);
      // 同步能力从拉取结果获取
      if (data.sync != null) {
        ref
            .read(agendaSyncServiceProvider)
            .applyCapability(
              userId: auth.user!.externalId,
              enabled: data.sync!.enabled,
            );
        final pending = await ref
            .read(localSyncStoreProvider)
            .pendingChangeCount();
        if (data.sync!.enabled && (data.sync!.hasChanges || pending > 0)) {
          _syncAgendaDebounced();
        }
      }
    }
  }

  void _syncAgendaDebounced() {
    final auth = ref.read(luotopiaAuthProvider);
    final token = auth.accessToken;
    final userId = auth.user?.externalId;
    if (auth.status != LuotopiaAuthStatus.authenticated ||
        token == null ||
        token.isEmpty ||
        userId == null ||
        userId.isEmpty) {
      return;
    }
    ref
        .read(agendaSyncServiceProvider)
        .syncDebounced(accessToken: token, userId: userId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final sub in _subs) {
      sub.close();
    }
    _homeWidgetSyncService?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(openClawAppToolBridgeProvider);
    return widget.child;
  }
}
