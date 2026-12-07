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

enum OpenClawAuthStatus {
  unknown,
  needsLuotopiaLogin,
  needsWhuLogin,
  reporting,
  authorized,
  error,
}

class OpenClawAuthState {
  const OpenClawAuthState({
    this.status = OpenClawAuthStatus.unknown,
    this.authorization,
    this.message,
  });

  final OpenClawAuthStatus status;
  final OpenClawAuthorization? authorization;
  final String? message;

  bool get authorized => status == OpenClawAuthStatus.authorized;

  bool get busy =>
      status == OpenClawAuthStatus.unknown ||
      status == OpenClawAuthStatus.reporting;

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
  var _epoch = 0;

  @override
  OpenClawAuthState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.listen<LuotopiaAuthState>(luotopiaAuthProvider, (previous, next) {
      if (!next.isAuthenticated) {
        _epoch++;
        final token = previous?.accessToken;
        if (token != null && token.isNotEmpty) {
          unawaited(_deleteWithToken(token));
        }
        _set(
          const OpenClawAuthState(
            status: OpenClawAuthStatus.needsLuotopiaLogin,
          ),
        );
        return;
      }
      if (previous?.accessToken != next.accessToken) {
        unawaited(sync());
      }
    });
    ref.listen<WhuAuthState>(whuAuthProvider, (previous, next) {
      final wasAuthenticated =
          previous?.status == WhuAuthStatus.authenticated;
      final isAuthenticated = next.status == WhuAuthStatus.authenticated;
      if (isAuthenticated && !wasAuthenticated) {
        unawaited(sync());
      } else if (wasAuthenticated &&
          next.status == WhuAuthStatus.unauthenticated) {
        unawaited(_revoke());
      }
    });
    Future.microtask(sync);
    return const OpenClawAuthState();
  }

  String? get _token => ref.read(luotopiaAuthProvider).accessToken;

  /// 小珞与 App 共用 WHU 会话：随登录上报，随登出撤销，不单独过期。
  Future<void> sync() async {
    final epoch = ++_epoch;
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawAuthState(status: OpenClawAuthStatus.needsLuotopiaLogin),
      );
      return;
    }
    if (ref.read(whuAuthProvider).status != WhuAuthStatus.authenticated) {
      _set(const OpenClawAuthState(status: OpenClawAuthStatus.needsWhuLogin));
      return;
    }
    final preferences = ref.read(sharedPreferencesProvider);
    final reporter = ref.read(whuSessionReporterProvider);
    final snapshot = reporter.snapshot(preferences);
    if (snapshot == null || snapshot.casCookieHeader.trim().isEmpty) {
      _set(const OpenClawAuthState(status: OpenClawAuthStatus.needsWhuLogin));
      return;
    }
    _set(
      state.copyWith(
        status: OpenClawAuthStatus.reporting,
        clearMessage: true,
      ),
    );
    try {
      final authorization = await ref
          .read(openClawApiProvider)
          .putWhuSession(
            token,
            deviceId: reporter.ensureDeviceId(preferences),
            casCookie: snapshot.casCookieHeader,
            educationCookie: snapshot.educationCookieHeader,
          );
      if (epoch != _epoch) {
        return;
      }
      _set(
        OpenClawAuthState(
          status: OpenClawAuthStatus.authorized,
          authorization: authorization,
        ),
      );
    } catch (error) {
      if (epoch != _epoch) {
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

  Future<void> _revoke() async {
    _epoch++;
    final token = _token;
    if (token == null || token.isEmpty) {
      _set(
        const OpenClawAuthState(status: OpenClawAuthStatus.needsLuotopiaLogin),
      );
      return;
    }
    await _deleteWithToken(token);
    _set(const OpenClawAuthState(status: OpenClawAuthStatus.needsWhuLogin));
  }

  Future<void> _deleteWithToken(String token) async {
    try {
      await ref.read(openClawApiProvider).deleteWhuSession(token);
    } catch (_) {
      // 登出场景尽力撤销；下次登录会覆盖服务端会话。
    }
  }

  void _set(OpenClawAuthState next) {
    if (_disposed) {
      return;
    }
    state = next;
  }
}
