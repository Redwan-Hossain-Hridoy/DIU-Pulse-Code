import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// One tab of the [GradientTabBar].
class TabBarItem {
  const TabBarItem({required this.icon, required this.label, this.badge = 0, this.iconWrapper});

  final IconData icon;
  final String label;

  /// Unread count (Alerts); 0 hides the badge.
  final int badge;

  /// Wraps the icon (the app tour marks the tabs with it).
  final Widget Function(Widget icon)? iconWrapper;
}

/// The five-tab bottom bar of guide v2, section 7: tab-bar gradient, top
/// corners 26, upward shadow; the open tab is a pill (white, leaf tint in
/// Dark) with the icon in leafDark; the others are white without a pill.
class GradientTabBar extends StatelessWidget {
  const GradientTabBar({super.key, required this.items, required this.currentIndex, required this.onTap});

  final List<TabBarItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        gradient: p.tabBarGradient,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF0A3C5A)).withValues(alpha: p.isDark ? 0.30 : 0.18),
            blurRadius: 26,
            offset: const Offset(0, -10),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(child: _Tab(item: items[i], active: i == currentIndex, onTap: () => onTap(i))),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.active, required this.onTap});

  final TabBarItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final idle = Colors.white.withValues(alpha: 0.86);
    Widget icon = Icon(item.icon, size: 21, color: active ? AppColors.leafDark : idle);
    if (item.badge > 0) {
      icon = Stack(
        clipBehavior: Clip.none,
        children: [
          icon,
          Positioned(
            right: -12,
            top: -8,
            child: Container(
              constraints: const BoxConstraints(minWidth: 19),
              height: 19,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.badge,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text(
                item.badge > 99 ? '99+' : '${item.badge}',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.badgeText, height: 1.1),
              ),
            ),
          ),
        ],
      );
    }
    final semantic = item.badge > 0 ? '${item.label}, ${item.badge} unread' : item.label;
    return Semantics(
      selected: active,
      button: true,
      label: semantic,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          highlightColor: Colors.transparent,
          splashColor: Colors.white.withValues(alpha: 0.18),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  width: 60,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? p.pillBackground : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: active && !p.isDark
                        ? [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 14, offset: const Offset(0, 6))]
                        : null,
                  ),
                  child: item.iconWrapper?.call(icon) ?? icon,
                ),
                const SizedBox(height: 5),
                // Five labels fit at 360 px: a label shrinks instead of wrapping.
                SizedBox(
                  height: 16,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        // White labels (4.5:1 on the bar); idle icons at 86 %.
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
