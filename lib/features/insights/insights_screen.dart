import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../data/models/event.dart';
import '../../data/models/notification.dart';
import '../../state/events_state.dart';
import '../../state/live_state.dart';
import '../../state/notifications_state.dart';
import '../../state/providers.dart';
import '../../state/session_hooks.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_widgets.dart';

/// CR-07.4.5 – the last result stays on screen offline.
final insightsProvider = FutureProvider<InsightsSummary>((ref) async {
  ref.watch(eventsVersionProvider);
  final cache = ref.read(localCacheProvider);
  try {
    final s = await ref.watch(eventRepositoryProvider).insights();
    await cache.writeJson('insights', s.toJson());
    return s;
  } on AppException catch (e) {
    final raw = cache.readJson('insights');
    if (e.offline && raw is Map) return InsightsSummary.fromJson(Map<String, dynamic>.from(raw));
    rethrow;
  }
});

/// CR-07 – Insights: every upcoming event (published or postponed, not
/// ended – at most the next 60 days). Each number opens exactly the events
/// it counts. The same for every role; only public information.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(insightsProvider);
    final online = ref.watch(onlineProvider).value ?? true;
    final p = context.palette;
    void open(String title, InsightList list, {String? categoryId}) => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => InsightListScreen(title: title, list: list, categoryId: categoryId),
        ));

    Widget body(InsightsSummary s) {
      final max = s.categories.isEmpty ? 1 : s.categories.map((r) => r.count).reduce((a, b) => a > b ? a : b);
      // Guide v2, section 10 – hero total, the three counts as list rows,
      // then By category with a bar per category.
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          if (!online) const OfflineBanner(),
          HeroCard(
            onTap: () => open('Upcoming events', InsightList.all),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Overline('ALL UPCOMING', color: AppColors.leafLight),
                const SizedBox(height: 6),
                Text(s.total == 1 ? '1 upcoming event' : '${s.total} upcoming events',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                Text('Published by clubs and institutes',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 13.5)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ListGroup(
            margin: EdgeInsets.zero,
            children: [
              _SummaryRow(
                icon: LucideIcons.calendarCheck,
                tone: p.success,
                label: 'Events',
                value: s.total,
                onTap: () => open('Upcoming events', InsightList.all),
              ),
              _SummaryRow(
                icon: LucideIcons.clipboardList,
                tone: p.info,
                label: 'Registration open',
                value: s.registrationOpen,
                onTap: () => open('Registration open', InsightList.registrationOpen),
              ),
              if (s.following != null)
                _SummaryRow(
                  icon: LucideIcons.heart,
                  tone: p.danger,
                  label: 'From what you follow',
                  value: s.following!,
                  onTap: () => open('From what you follow', InsightList.following),
                ),
            ],
          ),
          if (s.categories.isNotEmpty)
            const SectionHeading('By category', icon: LucideIcons.shapes, padding: EdgeInsets.fromLTRB(4, 22, 4, 10)),
          if (s.total == 0) ...[
            const SizedBox(height: 16),
            const EmptyState(
              icon: LucideIcons.chartLine,
              title: 'No upcoming events yet',
              message: 'Check back soon — clubs and institutes post new events often.',
            ),
          ],
          if (s.categories.isNotEmpty)
            ListGroup(
              margin: EdgeInsets.zero,
              children: [
                for (final r in s.categories)
                  InkWell(
                    onTap: () => open(r.categoryName, InsightList.category, categoryId: r.categoryId),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      child: Row(
                        children: [
                          IconTile.of(context, categoryIcon(r.categoryName), AppColors.forKey(r.categoryName)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Expanded(
                                    child: Text(r.categoryName, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  Text('${r.count}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                                ]),
                                const SizedBox(height: 7),
                                _Bar(value: r.count / max, color: AppColors.forKey(r.categoryName)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    return GradientScaffold(
      title: 'Insights',
      body: PulseRefresh(
        onRefresh: () async => ref.invalidate(insightsProvider),
        child: async.when(
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: PulseLoader()),
          error: (e, _) => ErrorRetry(
            message: e is AppException ? e.message : '$e',
            onRetry: () => ref.invalidate(insightsProvider),
          ),
          data: body,
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.tone,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Tone tone;
  final String label;
  final int value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListRowTile(
        leading: IconTile(icon: icon, tone: tone),
        title: label,
        trailing: Text('$value', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        onTap: onTap,
      );
}

/// A rounded 8 px bar in a category's colour on its 15 % tint.
class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        height: 8,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0.0, 1.0),
          child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
        ),
      );
}

/// CR-07.3.2 / CR-07.3.3 – exactly the events counted, from the server,
/// soonest first, 15 at a time.
class InsightListScreen extends ConsumerStatefulWidget {
  const InsightListScreen({super.key, required this.title, required this.list, this.categoryId});

  final String title;
  final InsightList list;
  final String? categoryId;

  @override
  ConsumerState<InsightListScreen> createState() => _InsightListScreenState();
}

class _InsightListScreenState extends ConsumerState<InsightListScreen> {
  final _items = <EventItem>[];
  bool _loading = false;
  bool _more = true;
  AppException? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading || (!_more && !reset)) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _items.clear();
        _more = true;
      }
    });
    try {
      Follows follows = Follows.none;
      if (widget.list == InsightList.following) {
        follows = (await ref.read(notificationSettingsProvider.future)).follows;
      }
      final page = await ref.read(eventRepositoryProvider).insightEvents(
            widget.list,
            categoryId: widget.categoryId,
            followedOrganizers: follows.organizers,
            followedCategories: follows.categories,
            offset: _items.length,
          );
      if (!mounted) return;
      setState(() {
        _items.addAll(page);
        _more = page.length == 15;
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_items.isEmpty && _loading) {
      body = const Center(child: PulseLoader());
    } else if (_items.isEmpty && _error != null) {
      body = ErrorRetry(message: _error!.message, onRetry: () => _load(reset: true));
    } else if (_items.isEmpty) {
      body = const EmptyState(icon: LucideIcons.calendarX, title: 'No upcoming events here');
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _load();
          return false;
        },
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          itemCount: _items.length + (_more ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (i >= _items.length) {
              return const Padding(padding: EdgeInsets.all(12), child: Center(child: PulseMark(size: 24)));
            }
            final e = _items[i];
            return EventTile(
              event: e,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
              ),
            );
          },
        ),
      );
    }
    return GradientScaffold(
      title: widget.title,
      body: RefreshIndicator(onRefresh: () => _load(reset: true), child: body),
    );
  }
}
