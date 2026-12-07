import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';
import 'package:luotopia/features/luotopia_auth/domain/luotopia_auth_state.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/openclaw/data/openclaw_api.dart';
import 'package:luotopia/features/openclaw/data/whu_session_reporter.dart';
import 'package:luotopia/features/openclaw/domain/openclaw_models.dart';
import 'package:luotopia/features/whu_auth/data/whu_auth_storage.dart';
import 'package:luotopia/features/whu_auth/domain/models/whu_auth_state.dart';
import 'package:luotopia/features/whu_auth/presentation/providers/whu_auth_provider.dart';

final openClawApiProvider = Provider<OpenClawApi>((ref) => OpenClawApi());

final whuSessionReporterProvider = Provider<WhuSessionReporter>(
  (ref) => const WhuSessionReporter(WhuAuthStorage()),
);

final openClawAuthProvider =
    NotifierProvider<OpenClawAuthController, OpenClawAuthState>(
      OpenClawAuthController.new,
    );

enum OpenClawAuthStatus { unknown, unauthenticated, authorized, busy, error }

class OpenClawAuthState {
  const OpenClawAuthState({
    this.status = OpenClawAuthStatus.unknown,
    this.authorization,
    this.message,
  });

  final OpenClawAuthStatus status;
  final OpenClawAuthorization? authorization;
  final String? message;

  bool get authorized =>
      status == OpenClawAuthStatus.authorized &&
      (authorization?.authorized ?? false);

  OpenClawAuthState copyWith({
    OpenClawAuthStatus? status,
    OpenClawAuthorization? authorization,
    String? message,
    bool clearMessage = false,
  }) {
    return OpenClawAuthState(
      status: status ?? this.status,
      authorization: authorization ?? this.authorization,
      message: clearMessage ? null : message ?? this.message,
    );
  }
}

class OpenClawAuthController extends Notifier<OpenClawAuthState> {
  var _disposed = false;

  @override
  OpenClawAuthState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.listen<LuotopiaAuthState>(luotopiaAuthProvider, (previous, next) {
      if (!next.isAuthenticated) {
        state = const OpenClawAuthState(
          status: OpenClawAuthStatus.unauthenticated,
        );
        return;
      }
      if (previous?.accessToken != next.accessToken) {
        unawaited(refresh());
      }
    });
    ref.listen<WhuAuthState>(whuAuthProvider, (previous, next) {
      final wasAuthenticated =
          previous?.status == WhuAuthStatus.authenticated;
      final isAuthenticated = next.status == WhuAuthStatus.authenticated;
      if (isAuthenticated && !wasAuthenticated && state.authorized) {
        unawaited(reReport(silent: true));
      }
    });
    Future.microtask(refresh);
    return const OpenClawAuthState();
  }

  String? get _token => ref.read(luotopiaAuthProvider).accessToken;

  Future<void> refresh() async {
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawAuthState(status: OpenClawAuthStatus.unauthenticated),
      );
      return;
    }
    try {
      final authorization = await ref
          .read(openClawApiProvider)
          .getAuthorization(token);
      _set(
        authorization.authorized
            ? OpenClawAuthState(
                status: OpenClawAuthStatus.authorized,
                authorization: authorization,
              )
            : const OpenClawAuthState(
                status: OpenClawAuthStatus.unauthenticated,
              ),
      );
    } catch (error) {
      _set(
        OpenClawAuthState(
          status: OpenClawAuthStatus.error,
          message: error.toString(),
        ),
      );
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled) {
      await reReport();
    } else {
      await revoke();
    }
  }

  Future<void> reReport({bool silent = false}) async {
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawAuthState(
          status: OpenClawAuthStatus.error,
          message: '请先登录 Luotopia 账户。',
        ),
      );
      return;
    }
    final preferences = ref.read(sharedPreferencesProvider);
    final reporter = ref.read(whuSessionReporterProvider);
    final snapshot = reporter.snapshot(preferences);
    if (snapshot == null || snapshot.casCookieHeader.trim().isEmpty) {
      if (!silent) {
        _set(
          const OpenClawAuthState(
            status: OpenClawAuthStatus.error,
            message: '请先在 App 内登录武汉大学统一认证。',
          ),
        );
      }
      return;
    }
    if (!silent) {
      state = state.copyWith(
        status: OpenClawAuthStatus.busy,
        clearMessage: true,
      );
    }
    try {
      final authorization = await ref
          .read(openClawApiProvider)
          .putWhuSession(
            token,
            deviceId: reporter.ensureDeviceId(preferences),
            casCookie: snapshot.casCookieHeader,
            educationCookie: snapshot.educationCookieHeader,
          );
      _set(
        OpenClawAuthState(
          status: OpenClawAuthStatus.authorized,
          authorization: authorization,
        ),
      );
    } catch (error) {
      if (silent) {
        return;
      }
      _set(
        OpenClawAuthState(
          status: OpenClawAuthStatus.error,
          message: error.toString(),
        ),
      );
    }
  }

  Future<void> revoke() async {
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawAuthState(status: OpenClawAuthStatus.unauthenticated),
      );
      return;
    }
    state = state.copyWith(status: OpenClawAuthStatus.busy, clearMessage: true);
    try {
      await ref.read(openClawApiProvider).deleteWhuSession(token);
      _set(
        const OpenClawAuthState(status: OpenClawAuthStatus.unauthenticated),
      );
    } catch (error) {
      _set(
        OpenClawAuthState(
          status: OpenClawAuthStatus.error,
          message: error.toString(),
        ),
      );
    }
  }

  void _set(OpenClawAuthState next) {
    if (_disposed) {
      return;
    }
    state = next;
  }
}
