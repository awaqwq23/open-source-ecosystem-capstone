import 'package:flutter/material.dart'
    hide AppBar, NavigationBar, NavigationRail, Scaffold;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:luotopia/app/shell/app_shell_destination.dart';
import 'package:luotopia/core/localization/locale_extensions.dart';
import 'package:luotopia/features/pages/ai/domain/repositories/ai_runtime_providers.dart';
import 'package:luotopia/features/pages/settings/domain/providers/settings_state_providers.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class AppShell extends ConsumerWidget {
  static const _compactNavBarHeightWithLabels = 84.0;
  static const _compactNavBarHeightIconsOnly = 72.0;

  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  void _onTap(int visibleIndex, WidgetRef ref) {
    final destination = AppShellDestination.values[visibleIndex];
    if (destination == AppShellDestination.ai &&
        navigationShell.currentIndex != visibleIndex) {
      ref.read(aiPageActivationProvider.notifier).state++;
    }
    navigationShell.goBranch(
      visibleIndex,
      initialLocation: visibleIndex == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navSettings = ref.watch(appNavigationSettingsProvider);
    final isCompact = !ResponsiveBreakpoints.of(context).largerThan(MOBILE);
    final showLabels = navSettings.showLabels;
    final destinations = AppShellDestination.values;
    final current = navigationShell.currentIndex;

    if (isCompact) {
      return ui.Scaffold(
        backgroundColor: ui.Theme.of(context).colorScheme.background,
        footers: [
          _buildNavigationBar(context, destinations, current, showLabels, ref),
        ],
        child: navigationShell,
      );
    }

    return ui.Scaffold(
      backgroundColor: ui.Theme.of(context).colorScheme.background,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: _buildNavigationSidebar(
              context,
              destinations,
              current,
              showLabels,
              ref,
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ui.Card(child: SizedBox.expand(child: navigationShell)),
            ),
          ),
        ],
      ),
    );
  }

  ui.NavigationBar _buildNavigationBar(
    BuildContext context,
    List<AppShellDestination> destinations,
    int current,
    bool showLabels,
    WidgetRef ref,
  ) {
    final compactNavBarHeight = showLabels
        ? _compactNavBarHeightWithLabels
        : _compactNavBarHeightIconsOnly;
    final navIconSize = showLabels ? 24.0 : 28.0;
    final compactNavBarPadding = showLabels
        ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
        : const EdgeInsets.fromLTRB(8, 8, 8, 12);

    return ui.NavigationBar(
      alignment: ui.NavigationBarAlignment.spaceEvenly,
      labelType: showLabels
          ? ui.NavigationLabelType.all
          : ui.NavigationLabelType.none,
      expanded: showLabels,
      expandedSize: compactNavBarHeight,
      padding: compactNavBarPadding,
      spacing: showLabels ? 4 : 0,
      selectedKey: ValueKey(destinations[current].route),
      onSelected: (key) {
        final visibleIndex = destinations.indexWhere(
          (d) => ValueKey(d.route) == key,
        );
        if (visibleIndex >= 0) {
          _onTap(visibleIndex, ref);
        }
      },
      children: [
        for (var index = 0; index < destinations.length; index++)
          ui.NavigationItem(
            key: ValueKey(destinations[index].route),
            label: Text(destinations[index].label(context)),
            child: Icon(
              index == current
                  ? destinations[index].selectedIcon
                  : destinations[index].icon,
              size: navIconSize,
            ),
          ),
      ],
    );
  }

  ui.NavigationSidebar _buildNavigationSidebar(
    BuildContext context,
    List<AppShellDestination> destinations,
    int current,
    bool showLabels,
    WidgetRef ref,
  ) {
    final navIconSize = showLabels ? 24.0 : 28.0;

    return ui.NavigationSidebar(
      selectedKey: ValueKey(destinations[current].route),
      labelType: showLabels
          ? ui.NavigationLabelType.expanded
          : ui.NavigationLabelType.none,
      onSelected: (key) {
        final visibleIndex = destinations.indexWhere(
          (d) => ValueKey(d.route) == key,
        );
        if (visibleIndex >= 0) {
          _onTap(visibleIndex, ref);
        }
      },
      children: [
        for (var index = 0; index < destinations.length; index++)
          ui.NavigationItem(
            key: ValueKey(destinations[index].route),
            label: Text(destinations[index].label(context)),
            child: Icon(
              index == current
                  ? destinations[index].selectedIcon
                  : destinations[index].icon,
              size: navIconSize,
            ),
          ),
      ],
    );
  }
}
