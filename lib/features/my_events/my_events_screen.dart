import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/services/calendar_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pill_tabs.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../core/widgets/search_picker.dart';
import '../../core/widgets/skeletons.dart';
import '../../data/models/event.dart';
import '../../data/models/notification.dart';
import '../../data/models/organizer_page.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/events_state.dart';
import '../../state/notifications_state.dart';
import '../../state/providers.dart';
import '../../state/session_hooks.dart';
import '../common/pickers.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_schedule.dart';
import '../events/widgets/event_widgets.dart';
import '../events/widgets/interest_button.dart';
import '../organizers/organizer_page_screen.dart';

/// CR-26.3.4 – the last loaded list is shown at once from the phone, then
/// refreshed (offline it stays with the offline banner).
final interestedEventsProvider = StreamProvider.autoDispose<List<EventItem>>((ref) async* {
  ref.watch(eventsVersionProvider);
  final cache = ref.read(localCacheProvider);
  final cached = cache.readJson('myEvents.interested');
  if (cached is List) {
    yield [for (final j in cached) EventItem.fromJson(Map<String, dynamic>.from(j as Map))];
  }
  try {
    final fresh = await ref.watch(eventRepositoryProvider).interestedEvents();
    await cache.writeJson('myEvents.interested', [for (final e in fresh) e.toJson()]);
    yield fresh;
  } catch (_) {
    if (cached is! List) rethrow;
  }
});

/// Next upcoming event of an organizer (key "o:" + id) or category ("c:" + id).
final _nextEventProvider = FutureProvider.autoDispose.family<EventItem?, String>((ref, key) async {
  ref.watch(eventsVersionProvider);
  final id = key.substring(2);
  final q = key.startsWith('o:') ? FeedQuery(organizerId: id) : FeedQuery(categoryId: id);
  try {
    final list = await ref.watch(eventRepositoryProvider).feedPage(q, limit: 1);
    return list.isEmpty ? null : list.first;
  } catch (_) {
    return null;
  }
});

/// CR-03.1 – My Events: Interested, Following and Organizers. A tab for
/// Users; Settings → My Events for Admins and Super Admins (CR-03.1.10).
class MyEventsScreen extends ConsumerStatefulWidget {
  const MyEventsScreen({super.key, this.onExplore});

  /// "Explore events" opens the Feed (the User tab bar passes this).
  final VoidCallback? onExplore;

  @override
  ConsumerState<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends ConsumerState<MyEventsScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this, animationDuration: PillTabBar.duration);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GradientScaffold(
        title: 'My Events',
        largeTitle: true,
        body: Column(
          children: [
            PillTabBar(
              controller: _tabs,
              tabs: const [PillTab('Interested'), PillTab('Following'), PillTab('Organizers')],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _InterestedTab(onExplore: widget.onExplore ?? () => Navigator.of(context).maybePop()),
                  const _FollowingTab(),
                  const _OrganizersTab(),
                ],
              ),
            ),
          ],
        ),
      );
}

// ── Interested (CR-03.1.3) ─────────────────────────────────────────────

class _InterestedTab extends ConsumerWidget {
  const _InterestedTab({required this.onExplore});

  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(interestedEventsProvider);
    final overrides = watchInterestOverrides(ref);
    final prefs = ref.watch(notificationSettingsProvider).value?.prefs;
    return PulseRefresh(
      onRefresh: () => ref.refresh(interestedEventsProvider.future),
      child: async.when(
        loading: () => const SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: CardSkeletonList(compact: true, count: 4),
        ),
        error: (e, _) => ErrorRetry(
          message: e is AppException ? e.message : '$e',
          onRetry: () => ref.invalidate(interestedEventsProvider),
        ),
        data: (all) {
          // An event unmarked a moment ago leaves the list at once.
          final list = [for (final e in all) if (overrides[e.id] ?? true) e];
          if (list.isEmpty) {
            return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
              EmptyState(
                icon: LucideIcons.star,
                title: 'Nothing here yet',
                message: 'Tap ☆ Interested on any event to keep it here and get reminders.',
                action: ElevatedButton.icon(
                  onPressed: onExplore,
                  icon: const Icon(LucideIcons.compass, size: 20),
                  label: const Text('Explore events'),
                ),
              ),
            ]);
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            itemCount: list.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) => i == list.length
                ? _FooterHint(icon: LucideIcons.bell, text: _reminderHint(prefs))
                : _InterestedRow(event: list[i], prefs: prefs),
          );
        },
      ),
    );
  }
}

/// Footer of the Interested list: when the reminders come.
String _reminderHint(NotificationPrefs? p) {
  final parts = [
    if (p == null || (p.master && p.reminder1d)) '1 day',
    if (p == null || (p.master && p.reminder1h)) '1 hour',
  ];
  return parts.isEmpty
      ? 'Reminders are off. Turn them on in Settings → Notifications.'
      : "You'll be reminded ${parts.join(' and ')} before each event.";
}

class _InterestedRow extends StatelessWidget {
  const _InterestedRow({required this.event, required this.prefs});

  final EventItem event;
  final NotificationPrefs? prefs;

  /// "Reminders: 1 day, 1 hour" or "Reminders off".
  String get _reminders {
    final p = prefs;
    if (p == null) return '';
    final parts = [if (p.master && p.reminder1d) '1 day', if (p.master && p.reminder1h) '1 hour'];
    return parts.isEmpty ? 'Reminders off' : 'Reminders: ${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final e = event;
    final (_, date) = EventSchedule.cardDate(e);
    final reg = EventSchedule.cardRegistration(e);
    final muted = TextStyle(fontSize: 13, color: p.mutedText, fontWeight: FontWeight.w500);
    final when = e.isCancelled ? 'Cancelled' : (e.isOngoing ? 'Happening now' : Fmt.countdown(e.startsAt, e.endsAt));
    final whenTone = e.isCancelled ? p.danger : (e.isOngoing ? p.success : p.info);
    // Guide v2, section 10 – compact Interested card (a themed Card: frosted).
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
          child: Column(
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(width: 64, height: 64, child: FramedImage(path: e.cardImage, categoryName: e.categoryName)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                          decoration: e.isCancelled ? TextDecoration.lineThrough : null,
                        )),
                    const SizedBox(height: 3),
                    Text('$date · ${e.venue}', maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
                    const SizedBox(height: 5),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      StatusTag(when, tone: whenTone, icon: e.isOngoing ? null : LucideIcons.hourglass, dot: e.isOngoing),
                    ]),
                    if (reg != null) ...[
                      const SizedBox(height: 4),
                      Text(reg, style: muted),
                    ],
                    if (_reminders.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(_reminders, style: muted.copyWith(fontSize: 12.5)),
                    ],
                  ]),
                ),
                InterestStar(event: e, offerUndo: true),
              ]),
              Divider(height: 14, color: p.divider),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    Haptics.tap();
                    final ok = await CalendarService.add(e);
                    if (!ok && context.mounted) {
                      showSnack(context, 'No calendar app on this phone could open the entry.', error: true);
                    }
                  },
                  icon: const Icon(LucideIcons.calendarPlus, size: 18),
                  label: const Text('Add to calendar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A muted footer line with an icon (guide v2: "Footer hint").
class _FooterHint extends StatelessWidget {
  const _FooterHint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: p.mutedText),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: p.mutedText, height: 1.4))),
        ],
      ),
    );
  }
}

// ── Following (CR-03.1.5) ──────────────────────────────────────────────

class _FollowingTab extends ConsumerWidget {
  const _FollowingTab();

  Future<void> _save(BuildContext context, WidgetRef ref, Follows next) async {
    try {
      await ref.read(notificationSettingsProvider.notifier).updateFollows(next);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notificationSettingsProvider);
    final refData = ref.watch(referenceDataProvider).value ?? ReferenceData.empty;
    final counts = ref.watch(upcomingCountsProvider).value ?? UpcomingCounts.none;
    final f = settings.value?.follows;
    if (f == null) {
      return settings.hasError
          ? ErrorRetry(message: '${settings.error}', onRetry: () => ref.invalidate(notificationSettingsProvider))
          : const Center(child: CircularProgressIndicator());
    }
    Future<void> followMore() async {
      final which = await showActionSheet<String>(
        context,
        title: 'Follow more',
        options: (sheet) => [
          ActionOption(
            icon: LucideIcons.network,
            title: 'Clubs and institutes',
            subtitle: 'Get alerts when they post or change events',
            onTap: () => Navigator.pop(sheet, 'o'),
          ),
          ActionOption(
            icon: LucideIcons.shapes,
            title: 'Categories',
            subtitle: 'Get alerts for kinds of events, like Workshop or Seminar',
            onTap: () => Navigator.pop(sheet, 'c'),
          ),
        ],
      );
      if (which == null || !context.mounted) return;
      if (which == 'o') {
        final picked = await showMultiPicker<String>(context,
            title: 'Follow organizers', options: organizerOptions(refData, counts: counts), selected: f.organizers,
            noun: 'organizer');
        if (picked != null && context.mounted) await _save(context, ref, f.copyWith(organizers: picked));
      } else {
        final picked = await showMultiPicker<String>(context,
            title: 'Follow categories', options: categoryOptions(refData, counts: counts), selected: f.categories,
            noun: 'category');
        if (picked != null && context.mounted) await _save(context, ref, f.copyWith(categories: picked));
      }
    }

    if (f.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
        EmptyState(
          icon: LucideIcons.heart,
          title: 'Not following anything',
          message: 'Follow clubs and categories to get alerts only for them.',
          action: ElevatedButton.icon(
            onPressed: followMore,
            icon: const Icon(LucideIcons.plus, size: 20),
            label: const Text('Follow more'),
          ),
        ),
      ]);
    }
    final orgs = [for (final id in f.organizers) ?refData.organizer(id)]
      ..sort((a, b) => ReferenceData.byName(a.name, b.name));
    final cats = [for (final id in f.categories) ?refData.category(id)]
      ..sort((a, b) => ReferenceData.byName(a.name, b.name));
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        if (orgs.isNotEmpty)
          ListGroup(
            title: 'Clubs and institutes · ${orgs.length}',
            margin: EdgeInsets.zero,
            children: [
              for (final o in orgs)
                _FollowRow(
                  leading: OrganizerLogo(
                    page: OrganizerPage(id: o.id, name: o.name, type: o.type, logoPath: o.logoPath),
                    size: 42,
                  ),
                  name: o.name,
                  kind: o.type == OrganizerType.club ? 'Club' : 'Institute',
                  nextKey: 'o:${o.id}',
                  onOpen: () => openOrganizerPage(context, o.id),
                  onUnfollow: () => _save(context, ref, f.copyWith(organizers: {...f.organizers}..remove(o.id))),
                ),
            ],
          ),
        if (cats.isNotEmpty) ...[
          Overline('Categories · ${cats.length}', padding: const EdgeInsets.fromLTRB(4, 18, 4, 10)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in cats)
                InputChip(
                  avatar: Icon(categoryIcon(c.name), size: 18, color: AppColors.forKey(c.name)),
                  label: Text(c.name),
                  deleteIcon: const Icon(LucideIcons.x, size: 16),
                  deleteButtonTooltipMessage: 'Unfollow ${c.name}',
                  onDeleted: () => _save(context, ref, f.copyWith(categories: {...f.categories}..remove(c.id))),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(onPressed: followMore, icon: const Icon(LucideIcons.plus, size: 20), label: const Text('Follow more')),
      ],
    );
  }
}

class _FollowRow extends ConsumerWidget {
  const _FollowRow({
    required this.leading,
    required this.name,
    required this.kind,
    required this.nextKey,
    required this.onUnfollow,
    this.onOpen,
  });

  final Widget leading;
  final String name;
  final String kind;
  final String nextKey;
  final VoidCallback onUnfollow;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final next = ref.watch(_nextEventProvider(nextKey)).value;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  next == null ? '$kind · No upcoming events' : '$kind · Next: ${next.title} · ${Fmt.shortDate(next.startsAt)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: p.mutedText),
                ),
              ]),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: onUnfollow,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFamily: kAppFont),
              ),
              child: const Text('Unfollow'),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Organizers (CR-03.1.6) ─────────────────────────────────────────────

class _OrganizersTab extends ConsumerStatefulWidget {
  const _OrganizersTab();

  @override
  ConsumerState<_OrganizersTab> createState() => _OrganizersTabState();
}

class _OrganizersTabState extends ConsumerState<_OrganizersTab> with SingleTickerProviderStateMixin {
  late final TabController _seg = TabController(length: 2, vsync: this, animationDuration: PillTabBar.duration)
    ..addListener(() {
      final t = _seg.index == 0 ? OrganizerType.club : OrganizerType.institute;
      if (t != _type) setState(() => _type = t);
    });
  OrganizerType _type = OrganizerType.club;
  String _q = '';

  @override
  void dispose() {
    _seg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final refData = ref.watch(referenceDataProvider).value ?? ReferenceData.empty;
    final counts = ref.watch(upcomingCountsProvider).value ?? UpcomingCounts.none;
    final all = _type == OrganizerType.club ? refData.clubs : refData.institutes;
    final q = _q.trim().toLowerCase();
    final list = q.isEmpty ? all : all.where((o) => o.name.toLowerCase().contains(q)).toList();
    return Column(
      children: [
        PillTabBar(
          controller: _seg,
          tabs: [
            PillTab('Clubs', count: refData.clubs.length),
            PillTab('Institutes', count: refData.institutes.length),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(
              hintText: _type == OrganizerType.club ? 'Search clubs' : 'Search institutes',
              prefixIcon: const Icon(LucideIcons.search, size: 20),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: const [
                  EmptyState(icon: LucideIcons.searchX, title: 'No matches', message: 'Try another name.'),
                ])
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final o = list[i];
                    final n = counts.organizers[o.id] ?? 0;
                    return GroupedRow(
                      first: i == 0,
                      last: i == list.length - 1,
                      child: InkWell(
                        onTap: () => openOrganizerPage(context, o.id),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                          child: Row(
                            children: [
                              OrganizerLogo(
                                page: OrganizerPage(id: o.id, name: o.name, type: o.type, logoPath: o.logoPath),
                                size: 42,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(o.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  // Count and Follow wrap under each other with large text.
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      Text.rich(TextSpan(children: [
                                        WidgetSpan(alignment: PlaceholderAlignment.middle, child: PulseCount(count: n)),
                                        TextSpan(
                                          text: n == 1 ? '  upcoming event' : '  upcoming events',
                                          style: TextStyle(fontSize: 12.5, color: p.mutedText),
                                        ),
                                      ])),
                                      FollowButton(organizerId: o.id, compact: true),
                                    ],
                                  ),
                                ]),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
