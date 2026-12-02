import 'package:intl/intl.dart';

import '../config/app_constants.dart';

/// All times are stored in UTC and shown in Asia/Dhaka time (UTC+6, no DST),
/// whatever time zone the phone is set to (spec 15.2).
class DhakaTime {
  DhakaTime._();

  /// A DateTime whose *fields* (year, month, day, hour…) are Dhaka wall-clock
  /// values. Use only for display and pickers.
  static DateTime wall(DateTime instant) => instant.toUtc().add(AppRules.dhakaOffset);

  /// Converts Dhaka wall-clock fields back to a real UTC instant.
  static DateTime fromWall(int y, int m, int d, [int h = 0, int min = 0]) =>
      DateTime.utc(y, m, d, h, min).subtract(AppRules.dhakaOffset);

  static DateTime now() => DateTime.now().toUtc();

  /// Start of "today" in Dhaka, as a UTC instant.
  static DateTime startOfToday() {
    final w = wall(now());
    return fromWall(w.year, w.month, w.day);
  }

  static DateTime startOfDay(DateTime wallDay) => fromWall(wallDay.year, wallDay.month, wallDay.day);

  static bool sameDhakaDay(DateTime a, DateTime b) {
    final x = wall(a), y = wall(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }
}

class Fmt {
  Fmt._();

  static final _date = DateFormat('EEE, d MMM yyyy');
  static final _shortDate = DateFormat('d MMM');
  static final _time = DateFormat('h:mm a');
  static final _dateTime = DateFormat('EEE, d MMM yyyy · h:mm a');
  static final _monthYear = DateFormat('MMMM yyyy');
  static final _fileStamp = DateFormat('yyyy-MM-dd HH:mm');

  static String date(DateTime t) => _date.format(DhakaTime.wall(t));
  static String shortDate(DateTime t) => _shortDate.format(DhakaTime.wall(t));
  static String time(DateTime t) => _time.format(DhakaTime.wall(t));
  static String dateTime(DateTime t) => _dateTime.format(DhakaTime.wall(t));
  static String monthYear(DateTime wallMonth) => _monthYear.format(wallMonth);
  static String stamp(DateTime t) => _fileStamp.format(DhakaTime.wall(t));

  /// "Sat, 21 Nov 2026 · 3:00 PM – 5:00 PM" or a two-day range.
  static String range(DateTime start, DateTime? end) {
    if (end == null) return dateTime(start);
    if (DhakaTime.sameDhakaDay(start, end)) return '${dateTime(start)} – ${time(end)}';
    return '${dateTime(start)} → ${dateTime(end)}';
  }

  static String relative(DateTime t) {
    final diff = DateTime.now().toUtc().difference(t.toUtc());
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return '${diff.inDays} d ago';
    return shortDate(t);
  }

  /// Countdown text for event details: "Starts in 2 d 4 h", "Happening now"…
  static String countdown(DateTime start, DateTime? end) {
    final now = DateTime.now().toUtc();
    final effectiveEnd = end ?? start;
    if (now.isAfter(effectiveEnd.toUtc())) return 'Ended';
    if (!now.isBefore(start.toUtc())) return 'Happening now';
    final d = start.toUtc().difference(now);
    if (d.inDays >= 1) return 'Starts in ${d.inDays} d ${d.inHours % 24} h';
    if (d.inHours >= 1) return 'Starts in ${d.inHours} h ${d.inMinutes % 60} min';
    return 'Starts in ${d.inMinutes.clamp(1, 59)} min';
  }

  /// Guide v2, section 15: "Thu, 26 Nov · 10:00 AM"; the year only when it
  /// is not the current one.
  static String friendly(DateTime t) {
    final w = DhakaTime.wall(t);
    final sameYear = w.year == DhakaTime.wall(DateTime.now()).year;
    return '${(sameYear ? _dayMonth : _dayMonthYear).format(w)} · ${_time.format(w)}';
  }

  /// "Thu, 26 Nov" (year only when not the current one).
  static String friendlyDate(DateTime t) {
    final w = DhakaTime.wall(t);
    final sameYear = w.year == DhakaTime.wall(DateTime.now()).year;
    return (sameYear ? _dayMonth : _dayMonthYear).format(w);
  }

  static final _dayMonth = DateFormat('EEE, d MMM');
  static final _dayMonthYear = DateFormat('EEE, d MMM yyyy');

  static String count(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';
}
