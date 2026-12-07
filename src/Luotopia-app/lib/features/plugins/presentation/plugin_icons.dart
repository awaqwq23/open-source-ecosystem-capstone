import 'package:flutter/material.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';

IconData pluginIcon(String name) => switch (name) {
  'timer' => Icons.timer_outlined,
  'tune' => Icons.tune,
  'home' => Icons.home_outlined,
  'list' => Icons.list_alt,
  'forum' => Icons.forum_outlined,
  'school' => Icons.school_outlined,
  'settings' => Icons.settings_outlined,
  'book' => Icons.menu_book,
  'calendar' => Icons.calendar_month,
  'star' => Icons.auto_awesome_outlined,
  'code' => Icons.code,
  'cloud' => Icons.cloud_outlined,
  'chart' => Icons.bar_chart,
  _ => Icons.info_outline,
};

Color pluginColor(String name, Brightness brightness) {
  final option = switch (name) {
    'blue' => ItemColorOption.sky,
    'green' => ItemColorOption.jade,
    'amber' => ItemColorOption.amber,
    'purple' => ItemColorOption.violet,
    'pink' => ItemColorOption.rose,
    'slate' => ItemColorOption.slate,
    _ => ItemColorOption.sky,
  };
  return option.resolve(brightness);
}
