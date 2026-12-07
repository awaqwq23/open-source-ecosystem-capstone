import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/luotopia_auth/presentation/providers/luotopia_auth_provider.dart';
import 'package:luotopia/features/openclaw/application/openclaw_auth_controller.dart';
import 'package:luotopia/features/pages/settings/presentation/widgets/settings_flat_list.dart';
import 'package:luotopia/features/whu_auth/domain/models/whu_auth_state.dart';
import 'package:luotopia/features/whu_auth/presentation/providers/whu_auth_provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class OpenClawSettingsSection extends ConsumerWidget {
  const OpenClawSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(openClawAuthProvider);
    final luotopia = ref.watch(luotopiaAuthProvider);
    final whu = ref.watch(whuAuthProvider);
    final busy =
        auth.status == OpenClawAuthStatus.busy ||
        auth.status == OpenClawAuthStatus.unknown;
    final enabled = auth.authorized;

    return SettingsFlatSection(
      title: 'OpenClaw',
      children: [
        SettingsFlatTile(
          title: _text(
            context,
            zh: '允许 OpenClaw 使用我的武大会话',
            en: 'Let OpenClaw use my WHU session',
          ),
          subtitle: _statusText(context, auth, luotopia.isAuthenticated, whu.status),
          trailing: Switch(
            value: enabled,
            onChanged: busy
                ? null
                : (value) =>
                      ref.read(openClawAuthProvider.notifier).setEnabled(value),
          ),
        ),
        SettingsFlatTile(
          title: _text(context, zh: '打开 OpenClaw 对话', en: 'Open OpenClaw chat'),
          subtitle: _text(
            context,
            zh: '消息经 Luotopia Server 转发到 OpenClaw Gateway',
            en: 'Messages are relayed through Luotopia Server to the OpenClaw Gateway',
          ),
          leading: const Icon(AppIcons.aiOutlined),
          onTap: () => context.openSecondary(AppRoutePaths.openclaw),
        ),
        if (enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: ui.OutlineButton(
                    onPressed: busy
                        ? null
                        : () => ref
                              .read(openClawAuthProvider.notifier)
                              .reReport(),
                    child: Text(_text(context, zh: '立即重新上报', en: 'Re-report now')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ui.OutlineButton(
                    onPressed: busy
                        ? null
                        : () => ref
                              .read(openClawAuthProvider.notifier)
                              .revoke(),
                    child: Text(_text(context, zh: '撤销授权', en: 'Revoke')),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Text(
            _text(
              context,
              zh: 'OpenClaw 将可以读取你的课表、成绩与空闲教室等数据。'
                  '授权保存的是武大统一认证会话（CASTGC），等同于把该会话的访问能力托管到服务端，'
                  '有效期最长 30 分钟，可随时撤销；关闭授权不影响 App 内的其他功能。',
              en: 'OpenClaw will be able to read your timetable, scores and empty classrooms. '
                  'The authorization uploads your WHU CAS session (CASTGC) to the Luotopia server for at most 30 minutes. '
                  'You can revoke it at any time; the rest of the app keeps working.',
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  String _statusText(
    BuildContext context,
    OpenClawAuthState auth,
    bool luotopiaAuthenticated,
    WhuAuthStatus whuStatus,
  ) {
    if (!luotopiaAuthenticated) {
      return _text(context, zh: '请先登录 Luotopia 账户', en: 'Sign in to Luotopia first');
    }
    switch (auth.status) {
      case OpenClawAuthStatus.unknown:
        return _text(context, zh: '正在读取授权状态…', en: 'Loading authorization…');
      case OpenClawAuthStatus.busy:
        return _text(context, zh: '正在处理…', en: 'Working…');
      case OpenClawAuthStatus.error:
        return auth.message ?? _text(context, zh: '操作失败', en: 'Failed');
      case OpenClawAuthStatus.unauthenticated:
        return whuStatus == WhuAuthStatus.authenticated
            ? _text(context, zh: '未授权', en: 'Not authorized')
            : _text(context, zh: '请先在 App 内登录武汉大学', en: 'Sign in to WHU in the app first');
      case OpenClawAuthStatus.authorized:
        final remaining = auth.authorization?.remaining;
        final minutes = remaining?.inMinutes ?? 0;
        final label = minutes < 1 ? '<1' : '$minutes';
        return _text(context, zh: '已授权 · 剩余约 $label 分钟', en: 'Authorized · ~$label min left');
    }
  }
}

String _text(BuildContext context, {required String zh, required String en}) {
  return Localizations.localeOf(context).languageCode.startsWith('zh') ? zh : en;
}
