import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/links.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/admin.dart';
import '../../data/models/engagement.dart';
import '../../data/models/event.dart';
import '../../state/admin_state.dart';
import '../../state/engagement_state.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_widgets.dart';
import '../tour/app_tour.dart';
import 'admin_pdfs.dart';
import 'reports_screen.dart';
import 'staff_detail_screen.dart';

/// CR-05.1.3 – "Needs attention": tappable items that open their list;
/// items with 0 are muted. Interested numbers are left out (D-1.1-5).
class NeedsAttentionCard extends ConsumerWidget {
  const NeedsAttentionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(needsAttentionProvider).value ?? const NeedsAttention();
    final storage = ref.watch(photoStorageProvider).value;
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    final items = <Widget>[
      AppTour.target(
        'overview.reports',
        _Item(icon: LucideIcons.flag, label: '${a.reports} ${a.reports == 1 ? 'Report' : 'Reports'}', count: a.reports,
            tone: context.palette.danger, onTap: () => push(const ReportsScreen())),
      ),
      _Item(icon: LucideIcons.penLine, label: '${a.drafts} ${a.drafts == 1 ? 'Draft' : 'Drafts'}', count: a.drafts,
          tone: context.palette.warning, onTap: () => push(const AttentionEventsScreen(drafts: true))),
      _Item(icon: LucideIcons.network, label: 'Organizers without an Admin', count: a.organizersWithoutAdmin,
          tone: context.palette.warning, onTap: () => push(const OrganizersWithoutAdminScreen())),
      _Item(icon: LucideIcons.userX, label: 'Suspended Admins', count: a.suspendedAdmins,
          tone: context.palette.danger, onTap: () => push(const SuspendedAdminsScreen())),
      _Item(icon: LucideIcons.clock, label: 'Starting in 24 h', count: a.starting24h,
          tone: context.palette.success, onTap: () => push(const AttentionEventsScreen(drafts: false))),
      if (storage != null && storage.warning)
        _Item(icon: LucideIcons.images, label: storage.label, count: 1, tone: context.palette.warning, onTap: null),
      if (a.emailLimitReached)
        _Item(icon: LucideIcons.mailWarning, label: 'Email limit reached today', count: 1, tone: context.palette.warning,
            onTap: () => showSnack(context,
                'Today\'s event emails are used up; the rest are skipped. Raise the budget in Settings → App settings.')),
    ];
    return FrostedCard(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Needs attention', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          for (final (i, item) in items.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: context.palette.divider),
            item,
          ],
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.icon, required this.label, required this.count, required this.onTap, required this.tone});

  final IconData icon;
  final String label;
  final int count;
  final VoidCallback? onTap;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final clear = count == 0;
    final showCount = !label.startsWith('$count ') && !label.startsWith('Photo storage') && !label.startsWith('Email');
    // Guide v2, section 12 – rows with a tint tile; 0 shows a success check.
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            IconTile(icon: icon, tone: clear ? p.success : tone, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                    fontSize: 15,
                    color: clear ? p.mutedText : p.text,
                    fontWeight: clear ? FontWeight.w600 : FontWeight.w700,
                  )),
            ),
            if (showCount)
              clear
                  ? Icon(LucideIcons.circleCheck, size: 18, color: p.success.fg)
                  : Text('$count', style: TextStyle(color: tone.fg, fontWeight: FontWeight.w800, fontSize: 16)),
            if (onTap != null) ...[const SizedBox(width: 4), Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText)],
          ]),
        ),
      ),
    );
  }
}

/// CR-05.1.4 – events published per week for the last 8 weeks (kept
/// numbers, so weeks whose events are already deleted still count).
class WeeklyChart extends ConsumerWidget {
  const WeeklyChart({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(overviewTrendsProvider);
    final weeks = t.value?.weeks ?? const <WeekCount>[];
    final p = context.palette;
    final max = weeks.fold<int>(0, (m, w) => w.published > m ? w.published : m);
    return FrostedCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Events published per week', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text('Last 8 weeks', style: TextStyle(color: p.mutedText, fontSize: 12.5)),
            const SizedBox(height: 12),
            if (t.isLoading && weeks.isEmpty)
              const SizedBox(height: 120, child: Center(child: PulseMark(size: 28)))
            else
              Semantics(
                label: 'Events published per week: ${[
                  for (final w in weeks) 'week of ${Fmt.shortDate(w.start)}: ${w.published}',
                ].join(', ')}',
                excludeSemantics: true,
                child: SizedBox(
                  height: 140,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final w in weeks)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                FittedBox(child: Text('${w.published}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                                const SizedBox(height: 2),
                                Flexible(
                                  child: FractionallySizedBox(
                                    heightFactor: max == 0 ? 0.02 : (w.published / max).clamp(0.02, 1.0),
                                    child: Opacity(
                                      opacity: w == weeks.last ? 1 : 0.55,
                                      child: Container(
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [AppColors.brandStart, AppColors.ocean],
                                          ),
                                          borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  child: Text(Fmt.shortDate(w.start), style: TextStyle(color: p.mutedText, fontSize: 10)),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
    );
  }
}

/// CR-05.1.5 – top 5 organizers this month by events published.
class TopOrganizersCard extends ConsumerWidget {
  const TopOrganizersCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = ref.watch(overviewTrendsProvider).value?.topOrganizers ?? const <TopOrganizer>[];
    final p = context.palette;
    return FrostedCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Top organizers this month', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (top.isEmpty)
              Text('No events published this month yet.', style: TextStyle(color: p.mutedText))
            else
              for (final (i, o) in top.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    SizedBox(width: 22, child: Text('${i + 1}.', style: TextStyle(color: p.mutedText, fontWeight: FontWeight.w700))),
                    InitialsAvatar(name: o.name, size: 36),
                    const SizedBox(width: 12),
                    Expanded(child: Text(o.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                    Text('${o.published} published', style: TextStyle(color: p.mutedText, fontSize: 13)),
                  ]),
                ),
          ],
        ),
    );
  }
}

// ── Lists behind "Needs attention" ─────────────────────────────────────

final _attentionEventsProvider = FutureProvider.autoDispose.family<List<EventItem>, bool>((ref, drafts) async {
  ref.watch(eventsVersionProvider);
  return ref.watch(eventRepositoryProvider).attentionEvents(drafts: drafts);
});

class AttentionEventsScreen extends ConsumerWidget {
  const AttentionEventsScreen({super.key, required this.drafts});

  final bool drafts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_attentionEventsProvider(drafts));
    return GradientScaffold(
      title: drafts ? 'Drafts' : 'Starting in 24 h',
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(message: '$e', onRetry: () => ref.invalidate(_attentionEventsProvider(drafts))),
        data: (list) => list.isEmpty
            ? EmptyState(
                icon: drafts ? LucideIcons.notebookPen : LucideIcons.clock,
                title: drafts ? 'No drafts' : 'Nothing starts in the next 24 hours',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) => EventTile(
                  event: list[i],
                  subtitle: '${list[i].organizerName} · ${Fmt.dateTime(list[i].startsAt)}',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => EventDetailsScreen(eventId: list[i].id, initial: list[i]),
                  )),
                ),
              ),
      ),
    );
  }
}

final _withoutAdminProvider = FutureProvider.autoDispose<List<SimpleOrganizer>>((ref) async {
  ref.watch(staffVersionProvider);
  return ref.watch(adminRepositoryProvider).organizersWithoutAdmin();
});

class OrganizersWithoutAdminScreen extends ConsumerWidget {
  const OrganizersWithoutAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_withoutAdminProvider);
    final p = context.palette;
    return GradientScaffold(
      title: 'Organizers without an Admin',
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(message: '$e', onRetry: () => ref.invalidate(_withoutAdminProvider)),
        data: (list) => list.isEmpty
            ? const EmptyState(icon: LucideIcons.shieldCheck, title: 'Every organizer has an Admin')
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text('Add Admins in the Organizers tab.', style: TextStyle(color: p.mutedText)),
                  const SizedBox(height: 8),
                  for (final o in list)
                    Card(
                      child: ListTile(
                        leading: Icon(o.isClub ? LucideIcons.usersRound : LucideIcons.landmark),
                        title: Text(o.name),
                        subtitle: Text(o.isClub ? 'Club' : 'Institute'),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

final _suspendedProvider = FutureProvider.autoDispose<List<StaffMember>>((ref) async {
  ref.watch(staffVersionProvider);
  return ref.watch(adminRepositoryProvider).suspendedAdmins();
});

class SuspendedAdminsScreen extends ConsumerWidget {
  const SuspendedAdminsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_suspendedProvider);
    return GradientScaffold(
      title: 'Suspended Admins',
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(message: '$e', onRetry: () => ref.invalidate(_suspendedProvider)),
        data: (list) => list.isEmpty
            ? const EmptyState(icon: LucideIcons.circleCheck, title: 'No suspended Admins')
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  for (final m in list)
                    Card(
                      child: ListTile(
                        leading: const Icon(LucideIcons.ban),
                        title: Text(m.fullName),
                        subtitle: Text(m.email),
                        trailing: const Icon(LucideIcons.chevronRight),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => StaffDetailScreen(member: m))),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

// ── Announcement (CR-05.3) ─────────────────────────────────────────────

class AnnouncementScreen extends ConsumerStatefulWidget {
  const AnnouncementScreen({super.key});

  @override
  ConsumerState<AnnouncementScreen> createState() => _AnnouncementScreenState();
}

class _AnnouncementScreenState extends ConsumerState<AnnouncementScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _link = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _body, _link]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _body, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _linkProblem {
    if (_link.text.trim().isEmpty) return null;
    final c = LinkRules.check(_link.text);
    return c.ok ? null : c.error;
  }

  bool get _ready =>
      _title.text.trim().length >= 3 && _body.text.trim().length >= 3 && _linkProblem == null && !_busy;

  Future<void> _send() async {
    final repo = ref.read(adminRepositoryProvider);
    setState(() => _busy = true);
    try {
      final n = await repo.announcementAudience();
      if (!mounted) return;
      // CR-05.3.3 – "This will notify all N people".
      final ok = await confirmDialog(
        context,
        title: 'Send this announcement?',
        message: 'This will notify all $n people. Only one announcement can be sent per day.',
        confirmLabel: 'Send',
      );
      if (!ok || !mounted) {
        setState(() => _busy = false);
        return;
      }
      await repo.sendAnnouncement(
        title: _title.text,
        body: _body.text,
        link: _link.text.trim().isEmpty ? null : LinkRules.clean(_link.text),
      );
      Haptics.success();
      ref.read(engagementVersionProvider.notifier).bump();
      if (!mounted) return;
      showSnack(context, 'Announcement sent.', success: true);
      Navigator.pop(context);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: 'Announcement',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('Goes to every User, Admin and Super Admin as an alert and on the Announcements channel. '
              'It is delivered silently during quiet hours and stays in Alerts for 15 days.',
              style: TextStyle(color: p.mutedText)),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Campus closed tomorrow'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            maxLength: 300,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Text'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: 'Link (optional)', hintText: 'diu.edu.bd/notice', errorText: _linkProblem),
          ),
          const SizedBox(height: 16),
          BusyButton(label: 'Send announcement', icon: LucideIcons.megaphone, busy: _busy, onPressed: _ready ? _send : null),
        ],
      ),
    );
  }
}

// ── Monthly report (CR-05.4) ───────────────────────────────────────────

/// Month picker for the last 24 months (the kept numbers' retention).
Future<void> showMonthlyReport(BuildContext context, WidgetRef ref) async {
  final now = DhakaTime.wall(DateTime.now().toUtc());
  final months = [for (var i = 0; i < 24; i++) DateTime(now.year, now.month - i)];
  final month = await showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (s) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(s).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Download report — choose a month', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            for (final m in months)
              ListTile(
                leading: const Icon(LucideIcons.calendar),
                title: Text(Fmt.monthYear(m)),
                onTap: () => Navigator.pop(s, m),
              ),
          ],
        ),
      ),
    ),
  );
  if (month == null || !context.mounted) return;
  final repo = ref.read(adminRepositoryProvider);
  final me = ref.read(currentProfileProvider)?.fullName ?? 'Super Admin';
  try {
    showSnack(context, 'Creating the report for ${Fmt.monthYear(month)}…');
    final report = await repo.monthlyReport(month);
    await MonthlyReportPdf.share(report, createdBy: me);
    await repo.logMonthlyReport(month);
  } on AppException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  }
}
