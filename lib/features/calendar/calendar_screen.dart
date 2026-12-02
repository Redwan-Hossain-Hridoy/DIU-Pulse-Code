import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_widgets.dart';
import '../events/widgets/interest_button.dart';

/// B5 Calendar tab.
class CalendarScreen extends StatelessWidget {
  const CalendarScreen({super.key});

  @override
  Widget build(BuildContext context) => const GradientScaffold(
        title: 'Calendar',
        largeTitle: true,
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 32),
          child: MonthCalendar(),
        ),
      );
}

/// Month grid (guide v2, section 10): today in the brand gradient, days with
/// events in leaf tint with a count badge, Interested days with a star, a
/// one-line legend; tapping a day lists its events (B5). Also used on the
/// Super Admin Overview (B7).
class MonthCalendar extends ConsumerStatefulWidget {
  const MonthCalendar({super.key});

  @override
  ConsumerState<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends ConsumerState<MonthCalendar> {
  late DateTime _month; // first day, Dhaka wall clock
  late DateTime _selected; // Dhaka wall-clock date

  @override
  void initState() {
    super.initState();
    final w = DhakaTime.wall(DateTime.now());
    _month = DateTime(w.year, w.month);
    _selected = DateTime(w.year, w.month, w.day);
  }

  static DateTime _day(DateTime instant) {
    final w = DhakaTime.wall(instant);
    return DateTime(w.year, w.month, w.day);
  }

  /// Every Dhaka day an event covers (multi-day events count on each day).
  Map<DateTime, List<EventItem>> _byDay(List<EventItem> events) {
    final map = <DateTime, List<EventItem>>{};
    for (final e in events) {
      var d = _day(e.startsAt);
      final last = _day(e.endsEffective);
      var guard = 0;
      while (!d.isAfter(last) && guard++ < 8) {
        (map[d] ??= []).add(e);
        d = d.add(const Duration(days: 1));
      }
    }
    return map;
  }

  void _shift(int months) {
    Haptics.tap();
    setState(() => _month = DateTime(_month.year, _month.month + months));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(calendarMonthProvider(_month));
    final events = async.value ?? const <EventItem>[];
    final byDay = _byDay(events);
    final primary = Theme.of(context).colorScheme.primary;
    final p = context.palette;
    final today = _day(DateTime.now());

    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7; // Sunday = 0
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = <DateTime?>[
      for (var i = 0; i < firstWeekday; i++) null,
      for (var d = 1; d <= daysInMonth; d++) DateTime(_month.year, _month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final dayEvents = byDay[_selected] ?? const <EventItem>[];

    // Guide v2, section 10 – the next event after the selected day, for an
    // empty day.
    EventItem? nextUp;
    for (final e in events.toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt))) {
      if (_day(e.startsAt).isAfter(_selected) && !e.isCancelled) {
        nextUp = e;
        break;
      }
    }
    final selectedInstant = DhakaTime.fromWall(_selected.year, _selected.month, _selected.day, 12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FrostedCard(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          child: Column(
            children: [
              Row(
                children: [
                  _MonthButton(icon: LucideIcons.chevronLeft, tooltip: 'Previous month', onTap: () => _shift(-1)),
                  Expanded(
                    child: Text(Fmt.monthYear(_month),
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  if (async.isLoading)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  _MonthButton(icon: LucideIcons.chevronRight, tooltip: 'Next month', onTap: () => _shift(1)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final d in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
                    Expanded(
                      child: Center(
                        child: Text(d, style: TextStyle(fontSize: 12, color: p.mutedText, fontWeight: FontWeight.w700)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              for (var r = 0; r < cells.length / 7; r++)
                Row(
                  children: [
                    for (var c = 0; c < 7; c++) Expanded(child: _cell(cells[r * 7 + c], byDay, today, primary, p)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const _Legend(),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                '${Fmt.friendlyDate(selectedInstant)}${_selected == today ? ' · Today' : ''}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              '${dayEvents.length} ${dayEvents.length == 1 ? 'event' : 'events'}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.mutedText),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (async.hasError && events.isEmpty)
          ErrorRetry(message: '${async.error}', onRetry: () => ref.invalidate(calendarMonthProvider(_month)))
        else if (dayEvents.isEmpty)
          EmptyStateBox(
            icon: LucideIcons.calendar,
            tone: p.success,
            title: 'Nothing scheduled',
            message: nextUp == null ? null : 'Next up: ${nextUp.title} on ${Fmt.friendlyDate(nextUp.startsAt)}',
          )
        else
          for (final e in dayEvents)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: EventTile(
                event: e,
                subtitle: '${Fmt.time(e.startsAt)} · ${e.organizerName}',
                trailing: InterestStar(event: e),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
                ),
              ),
            ),
      ],
    );
  }

  Widget _cell(DateTime? day, Map<DateTime, List<EventItem>> byDay, DateTime today, Color primary, AppPalette p) {
    if (day == null) return const SizedBox(height: 48);
    final list = byDay[day] ?? const [];
    final count = list.length;
    // CR-13.13: days with an event the person marked Interested get a star.
    final interested = list.any((e) => watchInterested(ref, e));
    final selected = day == _selected;
    final isToday = day == today;
    // Guide v2, section 10: today = brand-gradient square; selected = ocean
    // ring; has events = leaf tint with a count badge; Interested = star.
    return Semantics(
      button: true,
      selected: selected,
      label: '${day.day}${isToday ? ', today' : ''}, $count events${interested ? ', one you are interested in' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          Haptics.tap();
          setState(() => _selected = day);
        },
        child: Container(
          height: 48,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            gradient: isToday ? AppGradients.brand : null,
            color: isToday ? null : (count > 0 ? p.success.bg : null),
            borderRadius: BorderRadius.circular(12),
            border: selected ? Border.all(color: p.link, width: 2) : null,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: isToday || selected || count > 0 ? FontWeight.w800 : FontWeight.w500,
                    color: isToday ? Colors.white : (count > 0 ? p.success.fg : p.text),
                  ),
                ),
              ),
              if (count > 0)
                Positioned(
                  right: 3,
                  top: 2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 15),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: AppColors.ocean, borderRadius: BorderRadius.circular(8)),
                    child: Text('$count',
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              if (interested)
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 2,
                  child: Center(child: Icon(Icons.star_rounded, size: 12, color: interestedStar)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round 40 px month button on an ocean tint.
class _MonthButton extends StatelessWidget {
  const _MonthButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.palette.info;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 20, color: t.fg)),
        ),
      ),
    );
  }
}

/// One-line legend (guide v2): Today · Has events · Interested.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget item(Widget mark, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          mark,
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.mutedText)),
        ]);
    Widget square({Gradient? gradient, Color? color}) => Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(gradient: gradient, color: color, borderRadius: BorderRadius.circular(4)),
        );
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        item(square(gradient: AppGradients.brand), 'Today'),
        item(square(color: p.success.bg), 'Has events'),
        item(const Icon(Icons.star_rounded, size: 16, color: interestedStar), 'Interested'),
      ],
    );
  }
}
