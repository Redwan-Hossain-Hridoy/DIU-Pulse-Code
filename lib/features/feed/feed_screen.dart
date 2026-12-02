import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/greeting_header.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/search_picker.dart';
import '../../core/widgets/skeletons.dart';
import '../../data/models/event.dart';
import '../../state/engagement_state.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../common/pickers.dart';
import '../events/event_details_screen.dart';
import '../events/event_form_screen.dart';
import '../events/widgets/event_schedule.dart';
import '../events/widgets/event_widgets.dart';
import '../insights/insights_screen.dart';
import '../tour/app_tour.dart';
import 'feed_extensions.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../core/widgets/pulse_loader.dart';

/// B5 Feed (Users and Admins) and B7 Events tab (Super Admin, [manage]).
class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key, this.manage = false});

  /// Super Admin "Events" tab: drafts included, "Post Event" button.
  final bool manage;

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  String get _key => widget.manage ? 'super' : 'feed';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // CR-26.3.2 – the next page is requested at 70 % of the list.
      final pos = _scroll.position;
      if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent * 0.7) {
        ref.read(feedProvider(_key).notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _setQuery(FeedQuery q) => ref.read(feedProvider(_key).notifier).setQuery(q);

  void _onSearch(String v) {
    _debounce?.cancel();
    // CR-26.3.7 – search waits 300 ms after the last keystroke.
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final q = ref.read(feedProvider(_key)).query;
      _setQuery(q.copyWith(search: v));
    });
  }

  /// CR-02.5.2 / CR-02.5.3 – removes search, organizer and category at once.
  void _clearFilters() {
    Haptics.light();
    _debounce?.cancel();
    _search.clear();
    _setQuery(ref.read(feedProvider(_key)).query.cleared());
    setState(() {});
  }

  Future<void> _refresh() async {
    Haptics.tap();
    ref.invalidate(happeningTodayProvider);
    ref.invalidate(registrationClosingSoonProvider);
    await ref.read(feedProvider(_key).notifier).refresh();
  }

  void _open(EventItem e) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => EventDetailsScreen(eventId: e.id, initial: e),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(feedProvider(_key));
    final profile = ref.watch(currentProfileProvider);
    final refData = ref.watch(referenceDataProvider).value;
    final counts = ref.watch(upcomingCountsProvider).value ?? UpcomingCounts.none;
    final p = context.palette;

    final header = <Widget>[
      if (!widget.manage)
        GreetingHeader(
          name: profile?.firstName ?? '',
          subtitle: Fmt.date(DateTime.now()),
          trailing: AppTour.target(
            'feed.insights',
            RoundIconButton(
              icon: LucideIcons.chartLine,
              tooltip: 'Insights',
              onPressed: () {
                Haptics.tap();
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsightsScreen()));
              },
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: AppTour.target('feed.search', TextField(
          controller: _search,
          onChanged: _onSearch,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search events, venues or organizers',
            prefixIcon: const Icon(LucideIcons.search),
            isDense: true,
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(LucideIcons.x),
                    onPressed: () {
                      _search.clear();
                      _setQuery(state.query.copyWith(search: ''));
                      setState(() {});
                    },
                  ),
          ),
        )),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: AppTour.target('feed.filters', Row(
          children: [
            Expanded(
              child: SearchPickerField<String>(
                label: 'Organizer',
                showLabel: false,
                dense: true,
                hint: 'All organizers',
                noun: 'organizer',
                clearLabel: 'Clear organizer filter',
                options: refData == null ? const [] : organizerOptions(refData, counts: counts),
                value: state.query.organizerId,
                onChanged: (v) => _setQuery(
                  v == null ? state.query.copyWith(clearOrganizer: true) : state.query.copyWith(organizerId: v),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SearchPickerField<String>(
                label: 'Category',
                showLabel: false,
                dense: true,
                hint: 'All categories',
                noun: 'category',
                clearLabel: 'Clear category filter',
                options: refData == null ? const [] : categoryOptions(refData, counts: counts),
                value: state.query.categoryId,
                onChanged: (v) => _setQuery(
                  v == null ? state.query.copyWith(clearCategory: true) : state.query.copyWith(categoryId: v),
                ),
              ),
            ),
          ],
        )),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: [
            // CR-02.5.2: "Clear filters" sits beside the sort control and wraps
            // below it when the text is large.
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PopupMenuButton<FeedSort>(
                  tooltip: 'Sort',
                  initialValue: state.query.sort,
                  onSelected: (s) {
                    Haptics.tap();
                    _setQuery(state.query.copyWith(sort: s));
                  },
                  itemBuilder: (_) => [for (final s in FeedSort.values) PopupMenuItem(value: s, child: Text(s.label))],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.arrowDownAZ, size: 20),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            state.query.sort.label,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const Icon(LucideIcons.chevronDown),
                      ],
                    ),
                  ),
                ),
                // CR-01.2.6 – only events whose registration is open now.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FilterChip(
                    label: const Text('Registration open'),
                    avatar: state.query.registrationOpen ? null : const Icon(LucideIcons.userCheck, size: 18),
                    selected: state.query.registrationOpen,
                    onSelected: (v) {
                      Haptics.tap();
                      _setQuery(state.query.copyWith(registrationOpen: v));
                    },
                  ),
                ),
                if (state.query.isFiltered) TextButton(onPressed: _clearFilters, child: const Text('Clear filters')),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: FeedExtensions.toolbar(context, ref, manage: widget.manage),
            ),
          ],
        ),
      ),
      // Guide v2, section 10 – the strips come after the search and filters.
      if (!widget.manage) const _HappeningToday(),
      if (!widget.manage && !state.query.isFiltered) const _ClosingSoon(),
      if (state.error != null && state.items.isNotEmpty && !state.error!.offline)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            state.error!.message,
            style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12.5),
          ),
        ),
    ];

    Widget body;
    if (state.loading && state.items.isEmpty) {
      body = const Padding(padding: EdgeInsets.all(16), child: CardSkeletonList());
    } else if (state.error != null && state.items.isEmpty) {
      body = ErrorRetry(message: state.error!.message, onRetry: _refresh);
    } else if (state.items.isEmpty && state.query.isFiltered) {
      body = EmptyState(
        icon: LucideIcons.searchX,
        title: 'No events match these filters',
        action: FilledButton.tonal(onPressed: _clearFilters, child: const Text('Clear filters')),
      );
    } else if (state.items.isEmpty) {
      body = const EmptyState(
        icon: LucideIcons.calendarCheck,
        title: 'No upcoming events yet',
        message: 'New events from DIU clubs and institutes will appear here.',
      );
    } else {
      body = const SizedBox.shrink();
    }

    final list = PulseRefresh(
      onRefresh: _refresh,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList(delegate: SliverChildListDelegate(header)),
          if (state.items.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: body)
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              sliver: SliverList.separated(
                itemCount: state.items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 16),
                itemBuilder: (_, i) {
                  final e = state.items[i];
                  return EventCard(
                    event: e,
                    tourStar: i == 0 && !widget.manage,
                    onTap: () => _open(e),
                    trailing: widget.manage && e.isDraft ? StatusTag('Draft', tone: p.warning) : null,
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: state.loadingMore
                      ? const PulseMark(size: 24, semanticLabel: 'Loading more')
                      : Text(
                          state.hasMore ? '' : 'You have seen all ${state.items.length} events',
                          style: TextStyle(color: p.mutedText, fontSize: 12.5),
                        ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 70)),
          ],
        ],
      ),
    );

    // Guide v2, section 10: the Feed opens with the greeting header (no top
    // bar); the Super Admin Events tab has the large title. CR-07.1.2 –
    // Insights is an icon button at the top right.
    return GradientScaffold(
      title: 'Events',
      largeTitle: true,
      showAppBar: widget.manage,
      actions: widget.manage
          ? [
              AppTour.target('feed.insights', RoundIconButton(
                icon: LucideIcons.chartLine,
                tooltip: 'Insights',
                onPressed: () {
                  Haptics.tap();
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsightsScreen()));
                },
              )),
            ]
          : null,
      body: list,
      floatingActionButton: widget.manage
          ? GradientFab(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EventFormScreen())),
              icon: LucideIcons.plus,
              label: 'Post Event',
            )
          : null,
    );
  }
}

/// "Happening today" strip (B5).
class _HappeningToday extends ConsumerWidget {
  const _HappeningToday();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(happeningTodayProvider).value ?? const <EventItem>[];
    return _EventStrip(
      icon: LucideIcons.zap,
      title: 'Happening today · ${items.length}',
      items: items,
      line: (e) => e.isOngoing ? 'Now · ${e.venue}' : '${Fmt.time(e.startsAt)} · ${e.venue}',
    );
  }
}

/// CR-01.7 – "Registration closing soon": registration closes within the
/// next 3 days, soonest deadline first, up to 10; hidden when there are none
/// or a search or filter is active.
class _ClosingSoon extends ConsumerWidget {
  const _ClosingSoon();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(registrationClosingSoonProvider).value ?? const <EventItem>[];
    return _EventStrip(
      icon: LucideIcons.clipboardList,
      tagged: true,
      title: 'Registration closing soon',
      items: items,
      line: (e) => 'Closes ${EventSchedule.moment(e.registrationClosesAt!)}',
    );
  }
}

class _EventStrip extends StatelessWidget {
  const _EventStrip({required this.icon, required this.title, required this.items, required this.line, this.tagged = false});

  final IconData icon;
  final String title;
  final List<EventItem> items;
  final String Function(EventItem) line;

  /// The line shows as a warning tag ("Closes 25 Nov, 11:59 PM").
  final bool tagged;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    // Guide v2, section 10 – horizontal 220 × 150 cards with a dark-to-clear
    // overlay, title and one line; "LIVE NOW" while the event runs.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(title, icon: icon, padding: const EdgeInsets.fromLTRB(20, 16, 20, 10)),
        SizedBox(
          height: 150,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final e = items[i];
              return SizedBox(
                width: 220,
                child: Container(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: p.cardShadow),
                  child: Material(
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          EventImage(path: e.cardImage, categoryName: e.categoryName),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x00061E28), Color(0xE6061E28)],
                              ),
                            ),
                          ),
                          if (e.isOngoing && !e.isCancelled)
                            Positioned(
                              left: 10,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: BorderRadius.circular(99)),
                                child: const Text('LIVE NOW',
                                    style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800)),
                              ),
                            ),
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 12,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, height: 1.25),
                                ),
                                const SizedBox(height: 5),
                                if (tagged)
                                  StatusTag(line(e), tone: p.warning, icon: LucideIcons.clock)
                                else
                                  Text(
                                    line(e),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
