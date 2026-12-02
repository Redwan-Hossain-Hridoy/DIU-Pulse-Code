import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/notification.dart';

/// CR-24.3 – the three frequency options as cards, each with its own
/// colour, icon, name and explanation line. The selected card has a stronger
/// tint, a 2 dp border and a check mark, so the difference never relies on
/// colour alone.
class FrequencyCards extends StatelessWidget {
  const FrequencyCards({super.key, required this.value, required this.onChanged, this.enabled = true});

  final NotifFrequency value;
  final ValueChanged<NotifFrequency> onChanged;
  final bool enabled;

  /// Light and dark variants of each card colour (CR-24.3.3).
  static Color colorOf(NotifFrequency f, {required bool dark}) => switch (f) {
        // Guide v2, section 8: All = leaf, Important only = amber, Minimal = ocean.
        NotifFrequency.all => dark ? const Color(0xFF8FDCA5) : AppColors.leafDark,
        NotifFrequency.important => dark ? const Color(0xFFF2C77A) : AppColors.amber,
        NotifFrequency.minimal => dark ? const Color(0xFF8CC4F0) : AppColors.ocean,
      };

  static IconData iconOf(NotifFrequency f, {bool selected = false}) => switch (f) {
        NotifFrequency.all => selected ? LucideIcons.bellRing : LucideIcons.bellRing,
        NotifFrequency.important => selected ? Icons.star_rounded : LucideIcons.star,
        NotifFrequency.minimal => selected ? LucideIcons.bellMinus : LucideIcons.bellMinus,
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final f in NotifFrequency.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _FrequencyCard(
              option: f,
              selected: f == value,
              enabled: enabled,
              onTap: () => onChanged(f),
            ),
          ),
      ],
    );
  }
}

class _FrequencyCard extends StatelessWidget {
  const _FrequencyCard({required this.option, required this.selected, required this.enabled, required this.onTap});

  final NotifFrequency option;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = FrequencyCards.colorOf(option, dark: p.isDark);
    final radius = BorderRadius.circular(16);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      button: true,
      enabled: enabled,
      label: '${option.label}. ${option.description}',
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: c.withValues(alpha: selected ? (p.isDark ? 0.24 : 0.16) : (p.isDark ? 0.10 : 0.06)),
            borderRadius: radius,
            border: Border.all(color: selected ? c : c.withValues(alpha: 0.35), width: selected ? 2 : 1),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: enabled && !selected ? onTap : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(selected ? 11 : 12, 10, selected ? 11 : 12, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: c.withValues(alpha: 0.18), shape: BoxShape.circle),
                        child: Icon(FrequencyCards.iconOf(option, selected: selected), color: c, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(option.label,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.text)),
                            const SizedBox(height: 2),
                            Text(option.description, style: TextStyle(fontSize: 12.5, color: p.mutedText)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (selected)
                        Icon(LucideIcons.circleCheck, color: c, size: 24)
                      else
                        Icon(LucideIcons.circle, color: p.mutedText.withValues(alpha: 0.6), size: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
