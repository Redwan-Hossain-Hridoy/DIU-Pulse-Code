import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/widgets/common.dart';

/// Date + time picker in Dhaka time (spec 15.2, CR-01.4).
///
/// * The date picker offers only [first] … [last] (CR-01.4.1, CR-01.4.5).
/// * A new date gets [defaultTime] (10:00 AM, CR-01.4.4); an empty field can
///   [propose] a value (End: start + 2 hours).
/// * [showDistance] adds "Sun, 20 Dec 2026 · 3:00 PM · in 56 days" under the
///   field (CR-01.4.3). The +1 week … +8 weeks chips were removed (D-1.1-17).
class DateTimeField extends StatelessWidget {
  const DateTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.first,
    required this.last,
    this.defaultTime = const TimeOfDay(hour: 10, minute: 0),
    this.propose,
    this.optional = false,
    this.info,
    this.errorText,
    this.showDistance = false,
    this.footer,
  });

  final String label;
  final DateTime? value; // UTC instant
  final ValueChanged<DateTime?> onChanged;

  /// Earliest and latest instants offered (their Dhaka dates are used).
  final DateTime first;
  final DateTime last;
  final TimeOfDay defaultTime;

  /// Suggested value when the field is empty.
  final DateTime? propose;
  final bool optional;
  final String? info;
  final String? errorText;
  final bool showDistance;

  /// Shown under the field (e.g. the busy-day hint, CR-01.4.7).
  final Widget? footer;

  static DateTime _day(DateTime instant) {
    final w = DhakaTime.wall(instant);
    return DateTime(w.year, w.month, w.day);
  }

  Future<void> _pick(BuildContext context) async {
    Haptics.tap();
    final firstDay = _day(first);
    var lastDay = _day(last);
    if (lastDay.isBefore(firstDay)) lastDay = firstDay;
    final seed = value ?? propose;
    var initial = seed == null ? firstDay : _day(seed);
    if (initial.isBefore(firstDay)) initial = firstDay;
    if (initial.isAfter(lastDay)) initial = lastDay;

    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDay,
      lastDate: lastDay,
      helpText: label.toUpperCase(),
    );
    if (date == null || !context.mounted) return;
    final seedWall = seed == null ? null : DhakaTime.wall(seed);
    final suggested = seedWall != null && (value != null || _day(seed!) == date)
        ? TimeOfDay(hour: seedWall.hour, minute: seedWall.minute)
        : defaultTime;
    final time = await showTimePicker(context: context, initialTime: suggested, helpText: 'TIME (DHAKA)');
    if (time == null) return;
    onChanged(DhakaTime.fromWall(date.year, date.month, date.day, time.hour, time.minute));
  }

  /// "today", "tomorrow", "in 56 days" (Dhaka calendar days).
  static String distance(DateTime instant, {DateTime? now}) {
    final days = _day(instant).difference(_day(now ?? DateTime.now())).inDays;
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days == -1) return 'yesterday';
    return days > 0 ? 'in $days days' : '${-days} days ago';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final v = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label, info: info, error: errorText != null),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _pick(context),
          child: InputDecorator(
            decoration: InputDecoration(
              errorText: errorText,
              errorMaxLines: 3,
              prefixIcon: const Icon(LucideIcons.calendar, size: 20),
              suffixIcon: optional && v != null
                  ? IconButton(
                      tooltip: 'Remove ${label.toLowerCase()}',
                      icon: const Icon(LucideIcons.x, size: 18),
                      onPressed: () => onChanged(null),
                    )
                  : null,
            ),
            child: Text(
              v == null ? (optional ? 'Not set' : 'Choose date and time') : Fmt.dateTime(v),
              style: TextStyle(color: v == null ? p.mutedText : p.text, fontSize: 14.5),
            ),
          ),
        ),
        if (showDistance && v != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text('${Fmt.dateTime(v)} · ${distance(v)}',
                style: TextStyle(color: p.mutedText, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        ?footer,
      ],
    );
  }
}
