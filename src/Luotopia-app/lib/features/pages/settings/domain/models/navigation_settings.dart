import 'package:flutter/foundation.dart';

@immutable
class NavigationSettings {
  const NavigationSettings({
    required this.showLabels,
    required this.defaultTab,
  });

  const NavigationSettings.defaults() : showLabels = false, defaultTab = '/';

  final bool showLabels;
  final String defaultTab;

  NavigationSettings copyWith({bool? showLabels, String? defaultTab}) {
    return NavigationSettings(
      showLabels: showLabels ?? this.showLabels,
      defaultTab: defaultTab ?? this.defaultTab,
    );
  }
}
