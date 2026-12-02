import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';

/// Greeting header of the Feed and the Overview (guide v2, sections 10 and
/// 12): the logo, "Good afternoon," over the first name, an optional action
/// on the right and optional chips under it.
class GreetingHeader extends StatelessWidget {
  const GreetingHeader({super.key, required this.name, this.trailing, this.chips = const [], this.subtitle});

  final String name;
  final Widget? trailing;
  final List<Widget> chips;

  /// A line under the name (the Feed shows the date).
  final String? subtitle;

  static String greeting([DateTime? now]) {
    final hour = DhakaTime.wall(now ?? DateTime.now()).hour;
    return hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(14), child: const AppLogo(size: 46)),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  label: '${greeting()}, $name',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${greeting()},', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.mutedText)),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.2),
                      ),
                    ],
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.mutedText)),
          ],
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: chips),
          ],
        ],
      ),
    );
  }
}

/// A role chip under the greeting: brand gradient or frosted.
class RoleChip extends StatelessWidget {
  const RoleChip(this.label, {super.key, this.icon, this.primary = false});

  final String label;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = primary ? Colors.white : p.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        gradient: primary ? AppGradients.brand : null,
        color: primary ? null : p.chipBackground,
        borderRadius: BorderRadius.circular(99),
        border: primary ? null : Border.all(color: p.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 6)],
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }
}
