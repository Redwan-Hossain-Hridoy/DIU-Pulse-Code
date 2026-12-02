import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/app_theme.dart';

/// Shimmer placeholders shown while lists load (B8).
class CardSkeletonList extends StatelessWidget {
  const CardSkeletonList({super.key, this.count = 3, this.compact = false});

  final int count;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Guide v2, section 8: white 50 % → 70 % (Dark: white 4 % → 8 %).
    final base = p.isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.5);
    final high = p.isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.7);
    Widget box(double h, {double? w, double r = 8}) => Container(
          height: h,
          width: w,
          decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(r)),
        );
    return Semantics(
      label: 'Loading',
      child: Shimmer.fromColors(
        baseColor: base,
        highlightColor: high,
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: compact
                    ? Row(children: [
                        box(58, w: 74, r: 10),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          box(14), const SizedBox(height: 8), box(12, w: 160),
                        ])),
                      ])
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          box(170, r: 16),
                          const SizedBox(height: 10),
                          box(12, w: 140),
                          const SizedBox(height: 8),
                          box(18),
                          const SizedBox(height: 8),
                          box(12, w: 220),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}
