import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/ds.dart';

/// CR-06.3 – "What's new in 1.x": once per version after an update, up to
/// 4 points and Got it. Never in the same session as the tour (CR-19.4).
class WhatsNew {
  WhatsNew._();

  static const _key = 'whatsNew.seen';

  /// The points of this version (included in the app).
  static const points = <(IconData, String)>[
    (Icons.star_rounded, 'Interested replaces Going and Saved: tap ☆ for reminders and change alerts.'),
    (LucideIcons.bookmarkCheck, 'My Events: your Interested events, your follows and every club\'s page.'),
    (LucideIcons.calendarCheck, 'Events up to 60 days ahead, with registration dates and a "Registration open" filter.'),
    (LucideIcons.chartLine, 'Insights is now the chart button at the top of the Feed.'),
  ];

  static String titleFor(String version) {
    final parts = version.split('.');
    return "What's new in ${parts.length >= 2 ? '${parts[0]}.${parts[1]}' : version}";
  }

  /// Marks [version] as seen without showing (a first sign-in gets the tour).
  static Future<void> markSeen(SharedPreferences prefs, String version) => prefs.setString(_key, version);

  static bool due(SharedPreferences prefs, String version) => prefs.getString(_key) != version;

  static Future<void> show(BuildContext context, SharedPreferences prefs, String version) async {
    await markSeen(prefs, version);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(s).height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Guide v2, section 13 – gradient tile, title, one tinted
                // tile per point.
                Row(children: [
                  const GradientIconTile(icon: LucideIcons.sparkles, size: 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(titleFor(version), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  ),
                ]),
                const SizedBox(height: 18),
                for (final (i, (icon, text)) in points.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(children: [
                      IconTile(
                        icon: icon,
                        tone: [s.palette.success, s.palette.info, s.palette.warning, s.palette.extra][i % 4],
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.35))),
                    ]),
                  ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: () => Navigator.pop(s), child: const Text('Got it')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
