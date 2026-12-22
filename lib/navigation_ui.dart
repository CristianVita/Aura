import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'navigation_preferences.dart';

String appTabLabel(BuildContext context, AppTab tab) => switch (tab) {
  AppTab.home => context.appStrings.navigationHome,
  AppTab.library => context.appStrings.navigationLibrary,
  AppTab.search => context.appStrings.navigationSearch,
  AppTab.settings => context.appStrings.navigationSettings,
};

IconData appTabIcon(AppTab tab, {bool selected = false}) => switch (tab) {
  AppTab.home => selected ? Icons.home_rounded : Icons.home_outlined,
  AppTab.library =>
    selected ? Icons.library_music_rounded : Icons.library_music_outlined,
  AppTab.search => Icons.search_rounded,
  AppTab.settings => Icons.tune_rounded,
};

extension BottomBarLabel on BottomBarStyle {
  String label(BuildContext context) => switch (this) {
    BottomBarStyle.accentLine => context.appStrings.navAccentLine,
    BottomBarStyle.floatingPill => context.appStrings.navFloatingPill,
    BottomBarStyle.integrated => context.appStrings.navIntegrated,
  };
}

class AuraNavigation extends StatelessWidget {
  const AuraNavigation({
    super.key,
    required this.preferences,
    required this.selected,
    required this.onSelected,
    this.rail = false,
    this.leading,
    this.miniPlayer,
  });
  final NavigationPreferences preferences;
  final AppTab selected;
  final ValueChanged<AppTab> onSelected;
  final bool rail;
  final Widget? leading;
  final Widget? miniPlayer;
  @override
  Widget build(BuildContext context) {
    final tabs = preferences.visible;
    final index = tabs.indexOf(preferences.resolve(selected));
    final extended =
        preferences.labels == NavigationLabels.adaptive ||
        preferences.labels == NavigationLabels.always;
    if (rail) {
      return NavigationRail(
        extended: extended,
        labelType: !extended && preferences.labels == NavigationLabels.selected
            ? NavigationRailLabelType.selected
            : NavigationRailLabelType.none,
        backgroundColor: context.auraSurface,
        leading: leading,
        selectedIndex: index,
        onDestinationSelected: (index) => onSelected(tabs[index]),
        destinations: [
          for (final tab in tabs)
            NavigationRailDestination(
              icon: Icon(appTabIcon(tab)),
              selectedIcon: Icon(appTabIcon(tab, selected: true)),
              label: Text(appTabLabel(context, tab)),
            ),
        ],
      );
    }
    final integrated = preferences.style == BottomBarStyle.integrated;
    final bottom = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?miniPlayer,
        _BottomBar(
          preferences: preferences,
          tabs: tabs,
          index: index,
          onSelected: onSelected,
        ),
      ],
    );
    if (!integrated) return bottom;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 5),
      child: ClipRRect(borderRadius: BorderRadius.circular(22), child: bottom),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.preferences,
    required this.tabs,
    required this.index,
    required this.onSelected,
  });
  final NavigationPreferences preferences;
  final List<AppTab> tabs;
  final int index;
  final ValueChanged<AppTab> onSelected;

  bool get pill => preferences.style == BottomBarStyle.floatingPill;
  bool get line => preferences.style == BottomBarStyle.accentLine;
  bool get expanded =>
      pill && preferences.bottomLabels == NavigationLabels.selected;
  bool get stacked =>
      preferences.bottomLabels == NavigationLabels.always ||
      (!pill && preferences.bottomLabels == NavigationLabels.selected);

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 210);
    final background = Color.alphaBlend(
      context.auraOnSurface.withValues(alpha: line ? .035 : .065),
      context.auraSurface,
    );
    final extra = stacked
        ? (MediaQuery.textScalerOf(context).scale(12) - 12).clamp(0.0, 12.0)
        : 0.0;
    return Padding(
      padding: pill ? const EdgeInsets.fromLTRB(10, 0, 10, 5) : EdgeInsets.zero,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(pill ? 36 : 0),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.all(pill ? 6 : 0),
          child: SizedBox(
            height:
                (stacked
                    ? 68.0
                    : pill
                    ? 50.0
                    : 62.0) +
                extra,
            child: LayoutBuilder(
              builder: (context, bounds) {
                final width = bounds.maxWidth;
                final equal = width / tabs.length;
                // Reserve a full touch target for every inactive destination.
                final available = width - 48 * (tabs.length - 1);
                final wide = expanded && available > equal
                    ? (width * .4).clamp(128.0, 220.0).clamp(equal, available)
                    : equal;
                final small = (width - wide) / (tabs.length - 1);
                return Stack(
                  children: [
                    if (pill)
                      AnimatedPositionedDirectional(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        start: small * index,
                        top: 0,
                        bottom: 0,
                        width: wide,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              stacked ? 26 : 32,
                            ),
                            color: context.auraAccent,
                          ),
                        ),
                      ),
                    for (int i = 0; i < tabs.length; i++)
                      AnimatedPositionedDirectional(
                        key: ValueKey(tabs[i]),
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        start: small * i + (i > index ? wide - small : 0),
                        width: i == index ? wide : small,
                        top: 0,
                        bottom: 0,
                        child: _destination(context, i, duration),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _destination(BuildContext context, int i, Duration duration) {
    final tab = tabs[i];
    final active = i == index;
    final name = appTabLabel(context, tab);
    final show =
        preferences.bottomLabels == NavigationLabels.always ||
        (active && preferences.bottomLabels == NavigationLabels.selected);
    final color = active
        ? (pill ? context.auraOnAccent : context.auraAccent)
        : context.auraMuted;
    final icon = Icon(
      appTabIcon(tab, selected: active),
      size: 24,
      color: color,
    );
    final label = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        name,
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontSize: expanded ? 13 : 12,
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
    );
    final content = expanded
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              if (show) ...[const SizedBox(width: 5), Flexible(child: label)],
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!line && !pill)
                AnimatedContainer(
                  duration: duration,
                  width: stacked ? 36 : 46,
                  height: stacked ? 36 : 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? context.auraAccent.withValues(alpha: .18)
                        : Colors.transparent,
                  ),
                  child: icon,
                )
              else
                icon,
              if (show) ...[const SizedBox(height: 3), label],
            ],
          );
    return Semantics(
      selected: active,
      button: true,
      label: name,
      inMutuallyExclusiveGroup: true,
      child: Tooltip(
        message: name,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('bottom-${tab.name}'),
            borderRadius: BorderRadius.circular(pill ? 28 : 12),
            onTap: () => onSelected(tab),
            child: ExcludeSemantics(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (line)
                    Positioned(
                      top: 0,
                      child: AnimatedContainer(
                        duration: duration,
                        width: active ? 38 : 0,
                        height: 3,
                        decoration: BoxDecoration(
                          color: context.auraAccent,
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: content,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
