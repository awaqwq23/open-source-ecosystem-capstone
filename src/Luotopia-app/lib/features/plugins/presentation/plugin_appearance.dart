import 'package:flutter/material.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

/// 插件页可选的受控外观预设。插件只能选择预设，不能注入任意样式。
class PluginAppearance {
  const PluginAppearance({
    required this.id,
    required this.accent,
    this.surfaceTint,
    this.serif = false,
    this.cornerRadius = 12,
  });

  final String id;
  final Color accent;
  final Color? surfaceTint;
  final bool serif;
  final double cornerRadius;

  bool get isPlain => id == 'plain';

  static PluginAppearance resolve(String id, ui.ColorScheme colors) {
    final dark = colors.background.computeLuminance() < 0.4;
    return switch (id) {
      'paper' => PluginAppearance(
        id: 'paper',
        accent: dark ? const Color(0xFFD4756A) : const Color(0xFF9C3D32),
        surfaceTint: dark ? const Color(0xFF1B1916) : const Color(0xFFF7F2E8),
        serif: true,
        cornerRadius: 12,
      ),
      'ember' => PluginAppearance(
        id: 'ember',
        accent: dark ? const Color(0xFFE08A57) : const Color(0xFFC2622E),
        surfaceTint: dark ? const Color(0xFF17130F) : const Color(0xFFFBF7F2),
        cornerRadius: 16,
      ),
      _ => PluginAppearance(id: 'plain', accent: colors.primary),
    };
  }
}
