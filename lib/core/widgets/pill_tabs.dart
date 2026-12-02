import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptics.dart';

/// One tab of a [PillTabBar]: a name and, where useful, a count shown on a
/// second line (CR-24.2.1, CR-22.1.2).
class PillTab {
  const PillTab(this.label, {this.count});

  final String label;
  final int? count;
}

/// CR-24.2 – the tab style used inside screens: tabs share the width
/// equally and always fit; the selected tab is a filled rounded pill
/// (primary colour, white text), the others are plain with muted text; no
/// underline. The pill slides with the [TabController] (create it with
/// `animationDuration: PillTabBar.duration`), and swiping the TabBarView
/// changes the tab.
class PillTabBar extends StatelessWidget {
  const PillTabBar({super.key, required this.controller, required this.tabs});

  final TabController controller;
  final List<PillTab> tabs;

  /// CR-24.2.1: the pill slides to the new tab in 200 ms.
  static const duration = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scaler = MediaQuery.textScalerOf(context);
    final hasCounts = tabs.any((t) => t.count != null);
    // Guide v2, section 8 – segmented control. Grows with the phone's font
    // size instead of cutting the text off (40–42 px at normal size).
    final height = scaler.scale(13.5) * 1.35 * (hasCounts ? 2 : 1) + 20;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.cardBorder),
      ),
      child: TabBar(
        controller: controller,
        isScrollable: false,
        onTap: (_) => Haptics.tap(),
        dividerColor: Colors.transparent,
        dividerHeight: 0,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          gradient: AppGradients.brand,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: AppColors.ocean.withValues(alpha: 0.22 * p.shadowStrength),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        labelColor: Colors.white,
        unselectedLabelColor: p.mutedText,
        labelStyle: const TextStyle(fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        splashBorderRadius: BorderRadius.circular(12),
        overlayColor: WidgetStateProperty.all(p.accent.withValues(alpha: 0.08)),
        tabs: [
          for (final t in tabs)
            Tab(
              height: height,
              child: Semantics(
                label: t.count == null ? t.label : '${t.label}, ${t.count}',
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(t.label, style: const TextStyle(fontSize: 13.5)),
                      if (t.count != null) Text('${t.count}', style: const TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
