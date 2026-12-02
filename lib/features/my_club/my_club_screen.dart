import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/skeletons.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../events/event_actions.dart';
import '../events/event_details_screen.dart';
import '../events/event_form_screen.dart';
import '../events/widgets/event_widgets.dart';
import '../organizers/organizer_page_screen.dart';
import '../organizers/organizer_profile_screen.dart';
import '../tour/app_tour.dart';
import 'club_reports_screen.dart';
import '../../data/models/admin.dart';
import '../../data/models/engagement.dart';
import '../../state/engagement_state.dart';
import '../super_admin/overview_screen.dart';
import '../../state/admin_state.dart';
import '../../core/widgets/pulse_refresh.dart';

/// B6 My Club: organizer name and its admins, "Create Event", the CR-04.1
/// dashboard — three cards (Upcoming events, Drafts, Reports; your decision
/// D-1.1-8, no Interested number) and the 30-day rating — the drafts notice,
/// then sections Published and Drafts with status, registration state and
/// rating, and the management actions.
enum _ClubFilter { all, upcoming, drafts }

class MyClubScreen extends ConsumerStatefulWidget {
  const MyClubScreen({super.key});

  @override
  ConsumerState<MyClubScreen> createState() => _MyClubScreenState();
}

class _MyClubScreenState extends ConsumerState<MyClubScreen> {
  _ClubFilter _filter = _ClubFilter.all;

  void _openReports() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClubReportsScreen()));

  static Future<void> _editProfile(BuildContext context, WidgetRef ref, String orgId) async {
    try {
      final page = await ref.read(referenceRepositoryProvider).organizerPage(orgId);
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrganizerProfileScreen(page: page)));
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final orgId = profile?.organizerId;
    if (orgId == null) {
      return const GradientScaffold(
        title: 'My Club',
        largeTitle: true,
        body: EmptyState(icon: LucideIcons.usersRound, title: 'No organizer assigned', message: 'Ask a Super Admin.'),
      );
    }
    final events = ref.watch(organizerEventsProvider(orgId));
    final admins = ref.watch(myOrganizerAdminsProvider);
    final dash = ref.watch(clubDashboardProvider(orgId));
    final d = dash.value;
    final p = context.palette;

    final now = DateTime.now().toUtc();
    final all = events.value ?? const <EventItem>[];
    final published = all.where((e) => !e.isDraft && !e.endsEffective.isBefore(now)).toList();
    final ended = all.where((e) => !e.isDraft && e.endsEffective.isBefore(now)).toList();
    final drafts = all.where((e) => e.isDraft).toList();

    Widget section(String title, List<EventItem> list, String empty) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Overline('$title · ${list.length}', padding: const EdgeInsets.fromLTRB(4, 20, 4, 10)),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(empty, style: TextStyle(color: p.mutedText)),
              )
            else
              for (final e in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: EventTile(
                    event: e,
                    subtitle: [
                      if (e.isDraft && e.unpublishReason != null)
                        'Unpublished by a Super Admin: ${e.unpublishReason}'
                      else if (e.isDraft)
                        'Edited ${Fmt.relative(e.updatedAt ?? e.createdAt ?? now)} · starts ${Fmt.shortDate(e.startsAt)}'
                      else
                        '${e.status.label} · ${Fmt.dateTime(e.startsAt)}',
                      // CR-04.1.4 – rating when available (no Interested count).
                      if (d?.eventRatings[e.id] case (final avg, final n)) '${avg.toStringAsFixed(1)} ★ ($n)',
                    ].join(' · '),
                    trailing: IconButton(
                      tooltip: 'Manage',
                      icon: const Icon(LucideIcons.ellipsisVertical),
                      onPressed: () => showEventActions(context, ref, e),
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
                    ),
                  ),
                ),
          ],
        );

    return GradientScaffold(
      title: 'My Club',
      largeTitle: true,
      body: PulseRefresh(
        onRefresh: () async {
          ref.invalidate(organizerEventsProvider(orgId));
          ref.invalidate(myOrganizerAdminsProvider);
          ref.invalidate(clubDashboardProvider(orgId));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
          children: [
            // Guide v2, section 11 – the club card on the deep gradient.
            HeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    InitialsAvatar(name: profile!.organizerName ?? '', size: 56, onDark: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(profile.organizerName ?? '',
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2)),
                        const SizedBox(height: 2),
                        Text('${profile.organizerType?.label ?? 'Club'} · You are an Admin',
                            style: const TextStyle(color: AppColors.leafLight, fontWeight: FontWeight.w600, fontSize: 13)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Text('ADMINS',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8), fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final a in admins.value ?? const <CoAdmin>[])
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(a.isStudent ? LucideIcons.graduationCap : LucideIcons.idCard,
                                size: 14, color: AppColors.leafLight),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(a.isMe ? '${a.name} (you)' : a.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                          ]),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppTour.target('myclub.create', ElevatedButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const EventFormScreen())),
              icon: const Icon(LucideIcons.plus),
              label: const Text('Create Event'),
            )),
            const SizedBox(height: 10),
            // CR-03.5.4.1 – My Club → Edit profile; the page itself.
            Row(children: [
              Expanded(
                child: AppTour.target('myclub.profile', OutlinedButton.icon(
                  onPressed: () => _editProfile(context, ref, orgId),
                  icon: const Icon(LucideIcons.pencil, size: 18),
                  label: const Text('Edit profile'),
                )),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openOrganizerPage(context, orgId),
                  icon: const Icon(LucideIcons.eye, size: 18),
                  label: const Text('View page'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            _Dashboard(
              dashboard: d,
              loading: dash.isLoading && d == null,
              filter: _filter,
              onFilter: (f) => setState(() => _filter = _filter == f ? _ClubFilter.all : f),
              onReports: _openReports,
            ),
            if (events.isLoading && all.isEmpty)
              const Padding(padding: EdgeInsets.only(top: 16), child: CardSkeletonList(compact: true))
            else if (events.hasError && all.isEmpty)
              ErrorRetry(message: '${events.error}', onRetry: () => ref.invalidate(organizerEventsProvider(orgId)))
            else ...[
              if (_filter != _ClubFilter.drafts)
                section('Published', published, 'No published events. Create one or publish a draft.'),
              if (_filter != _ClubFilter.upcoming)
                section('Drafts', drafts,
                    'No drafts. A draft is deleted after 60 days without edits or 24 hours after its planned end.'),
              if (ended.isNotEmpty && _filter == _ClubFilter.all)
                section('Ended (deleted 24 h after the end)', ended, ''),
            ],
          ],
        ),
      ),
    );
  }
}

/// CR-04.1.1–04.1.3 – the cards (tapping filters the list; Reports opens
/// the list), the 30-day rating and the drafts notice.
class _Dashboard extends StatelessWidget {
  const _Dashboard({
    required this.dashboard,
    required this.loading,
    required this.filter,
    required this.onFilter,
    required this.onReports,
  });

  final ClubDashboard? dashboard;
  final bool loading;
  final _ClubFilter filter;
  final ValueChanged<_ClubFilter> onFilter;
  final VoidCallback onReports;

  @override
  Widget build(BuildContext context) {
    final d = dashboard ?? const ClubDashboard();
    final p = context.palette;
    Widget card(IconData icon, Tone tone, String label, int value, VoidCallback onTap, {bool selected = false}) =>
        Semantics(
            button: true,
            selected: selected,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: selected ? Border.all(color: p.link, width: 2) : null,
                ),
                child: StatCard(icon: icon, label: label, value: value, loading: loading, tone: tone),
              ),
            ),
        );
    final next = d.nextDraftDeletion;
    // Guide v2, section 11 – three stat tiles (D-1.1-8), the 30-day rating
    // and the draft notice.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: card(LucideIcons.calendarCheck, p.success, 'Upcoming events', d.upcoming,
                  () => onFilter(_ClubFilter.upcoming), selected: filter == _ClubFilter.upcoming),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: card(LucideIcons.penLine, p.warning, 'Drafts', d.drafts, () => onFilter(_ClubFilter.drafts),
                  selected: filter == _ClubFilter.drafts),
            ),
            const SizedBox(width: 10),
            Expanded(child: AppTour.target('myclub.reports', card(LucideIcons.flag, p.danger, 'Reports', d.reports, onReports))),
          ]),
        ),
        if (d.ratingCount > 0) ...[
          const SizedBox(height: 10),
          FrostedCard(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              IconTile(icon: Icons.star_rounded, tone: p.warning, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ratingLabel(d.ratingAverage, d.ratingCount),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Text('Average rating of the last 30 days', style: TextStyle(color: p.mutedText, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
        ],
        if (d.drafts > 0 && next != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: p.warning.bg, borderRadius: BorderRadius.circular(16)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(LucideIcons.penLine, color: p.warning.fg, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(draftNotice(d.drafts, next, d.nextDraftRule),
                    style: TextStyle(color: p.warning.fg, fontWeight: FontWeight.w600, height: 1.35)),
              ),
            ]),
          ),
        ],
      ],
    );
  }
}

/// CR-04.1.3 – "You have 2 drafts — the oldest will be deleted on 5 Jan
/// (60 days without edits)" or "… on 22 Dec (24 hours after its planned end)".
String draftNotice(int drafts, DateTime at, DraftRule rule) {
  final who = drafts == 1 ? 'You have 1 draft — it' : 'You have $drafts drafts — the oldest';
  final why = rule == DraftRule.end ? '24 hours after its planned end' : '60 days without edits';
  return '$who will be deleted on ${Fmt.shortDate(at)} ($why)';
}
