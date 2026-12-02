import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/event.dart';
import 'event_details_screen.dart';
import 'widgets/event_widgets.dart';

/// CR-04.3 – "Preview": the Feed card and, on tap, Event details exactly as
/// Users see them, from the form's current values (photos still on the
/// phone included). Nothing is saved; Back returns to the form unchanged.
class EventPreviewScreen extends StatelessWidget {
  const EventPreviewScreen({super.key, required this.event, this.datesMissing = false});

  final EventItem event;

  /// No start date chosen yet: an example date is shown.
  final bool datesMissing;

  void _details(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EventDetailsScreen(eventId: event.id, initial: event, preview: true),
      ));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: 'Preview',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const PreviewBanner(),
          if (datesMissing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('No start date yet: an example date is shown.',
                  style: TextStyle(color: p.mutedText, fontSize: 12.5)),
            ),
          const SizedBox(height: 14),
          const Overline('In the Feed', padding: EdgeInsets.only(left: 4, bottom: 10)),
          EventCard(event: event, preview: true, onTap: () => _details(context)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => _details(context),
            icon: const Icon(LucideIcons.newspaper),
            label: const Text('See Event details'),
          ),
        ],
      ),
    );
  }
}

class PreviewBanner extends StatelessWidget {
  const PreviewBanner({super.key});

  /// Guide v2, section 11 – warning-tint banner.
  @override
  Widget build(BuildContext context) {
    final t = context.palette.warning;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(LucideIcons.eye, color: t.fg, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text('Preview — this is how students see it. Nothing is saved.',
              style: TextStyle(fontWeight: FontWeight.w700, color: t.fg, fontSize: 14)),
        ),
      ]),
    );
  }
}
