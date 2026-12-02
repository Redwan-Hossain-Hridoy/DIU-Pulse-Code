import '../tour/app_tour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../events/event_details_screen.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/greeting_header.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/admin.dart';
import '../../state/admin_state.dart';
import '../../state/engagement_state.dart';
import '../../state/events_state.dart';
import '../../state/session.dart';
import '../calendar/calendar_screen.dart';
import 'overview_parts.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../core/widgets/pulse_refresh.dart';

/// B7 / CR-05.1 Overview in the dashboard template of guide v2, section 12:
/// greeting and role chips, the next-event hero card, At a glance, Needs
/// attention, the two actions, photo storage, the 8-week chart, the top 5
/// organizers of the month and the calendar.
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(overviewStatsProvider);
    final s = stats.value ?? const OverviewStats();
    final profile = ref.watch(currentProfileProvider);
    final p = context.palette;
    Widget tile(IconData icon, Tone tone, String label, int value) =>
        StatCard(icon: icon, label: label, value: value, loading: stats.isLoading && !stats.hasValue, tone: tone);
    return GradientScaffold(
      showAppBar: false,
      body: PulseRefresh(
        onRefresh: () async {
          ref.invalidate(overviewStatsProvider);
          ref.invalidate(needsAttentionProvider);
          ref.invalidate(overviewTrendsProvider);
          ref.invalidate(photoStorageProvider);
          ref.read(eventsVersionProvider.notifier).bump();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            GreetingHeader(
              name: profile?.firstName ?? '',
              chips: [
                const RoleChip('Super Admin', icon: LucideIcons.shieldCheck, primary: true),
                if (profile?.isOriginalSuperAdmin == true) const RoleChip('Original'),
              ],
            ),
            const Padding(padding: EdgeInsets.fromLTRB(20, 14, 20, 0), child: NextEventHero()),
            const SectionHeading('At a glance'),
            if (stats.hasError && !stats.hasValue)
              ErrorRetry(message: '${stats.error}', onRetry: () => ref.invalidate(overviewStatsProvider))
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: AppTour.target(
                  'overview.stats',
                  Column(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: tile(LucideIcons.calendarCheck, p.success, 'Upcoming events', s.upcomingEvents),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: tile(LucideIcons.network, p.info, 'Active organizers', s.activeOrganizers)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: tile(LucideIcons.shieldCheck, p.warning, 'Admins', s.admins)),
                            const SizedBox(width: 12),
                            Expanded(child: tile(LucideIcons.users, p.extra, 'Registered users', s.registeredUsers)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            // CR-05.1.2 / 05.1.3 – no Super Admins chip; "Needs attention".
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: NeedsAttentionCard()),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      icon: LucideIcons.megaphone,
                      label: 'Announcement',
                      onPressed: () =>
                          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AnnouncementScreen())),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionButton(
                      icon: LucideIcons.fileText,
                      label: 'Download report',
                      onPressed: () => showMonthlyReport(context, ref),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: _StorageLine()),
            const SizedBox(height: 12),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: WeeklyChart()),
            const SizedBox(height: 12),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: TopOrganizersCard()),
            const SizedBox(height: 12),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: MonthCalendar()),
          ],
        ),
      ),
    );
  }
}

/// A secondary button with a label that always fits on one line.
class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: context.palette.link),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    ),
  );
}

/// Guide v2, section 12 – the next event on the deep gradient: overline,
/// title, organizer · category, date and venue pills, countdown, "Open ›".
class NextEventHero extends ConsumerWidget {
  const NextEventHero({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(nextEventProvider);
    final e = next.value;
    void open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e!.id)));
    return HeroCard(
      onTap: e == null ? null : open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e != null && e.isOngoing ? 'HAPPENING NOW' : 'NEXT EVENT',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: AppColors.leafLight,
                  ),
                ),
              ),
              if (e != null)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Open',
                      style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                    Icon(LucideIcons.chevronRight, size: 18, color: Colors.white),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (e == null)
            Text(
              next.isLoading ? 'Loading…' : 'No upcoming events',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
            )
          else ...[
            Text(
              e.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2),
            ),
            const SizedBox(height: 4),
            Text(
              '${e.organizerName} · ${e.categoryName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                HeroPill(icon: LucideIcons.calendar, label: Fmt.friendly(e.startsAt)),
                HeroPill(icon: LucideIcons.mapPin, label: e.venue),
              ],
            ),
            if (!e.isOngoing) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Starts in',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: CountdownBoxes(until: e.startsAt),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// CR-24.6 / guide v2 – stat tile: an icon tile in its own tint, the number
/// (28 / 800) and the label. Long names wrap; at large text sizes the tile
/// grows.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.loading = false,
    this.tone,
  });

  final IconData icon;
  final String label;
  final int value;
  final bool loading;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: loading ? '$label: loading' : '$label: $value',
      excludeSemantics: true,
      child: FrostedCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: icon, tone: tone ?? p.success, size: 40),
            const SizedBox(height: 10),
            if (loading)
              const PulseMark(size: 28)
            else
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('$value', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.1)),
              ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.mutedText),
            ),
          ],
        ),
      ),
    );
  }
}

/// CR-08.4.4 – "Photo storage: 640 MB of 1 GB"; a warning above 80 %.
class _StorageLine extends ConsumerWidget {
  const _StorageLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final use = ref.watch(photoStorageProvider).value;
    if (use == null) return const SizedBox.shrink();
    final p = context.palette;
    final warn = use.warning;
    return FrostedCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: warn ? LucideIcons.triangleAlert : LucideIcons.images,
                tone: warn ? p.warning : p.info,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(use.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: use.label,
            excludeSemantics: true,
            child: Container(
              height: 8,
              decoration: BoxDecoration(color: p.divider, borderRadius: BorderRadius.circular(6)),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: use.fraction.clamp(0.02, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: warn ? null : AppGradients.brand,
                    color: warn ? p.warning.fg : null,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ),
          if (warn)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Lower max photos or upgrade storage', style: TextStyle(color: p.text, fontSize: 13)),
            ),
        ],
      ),
    );
  }
}
