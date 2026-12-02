import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../data/models/event.dart';
import 'date_time_field.dart';

/// Texts for the event's dates and registration period (CR-01.2.4, CR-01.5).
/// Sorting, the Calendar, reminders and deletion always use the real dates;
/// these are only labels (CR-01.5.4).
class EventSchedule {
  EventSchedule._();

  /// "30 Nov, 11:59 PM".
  static String moment(DateTime t) => '${Fmt.shortDate(t)}, ${Fmt.time(t)}';

  /// CR-01.5.1 / CR-01.5.2 – what the card shows as its date.
  static (IconData, String) cardDate(EventItem e, {DateTime? now}) {
    final at = (now ?? DateTime.now()).toUtc();
    switch (e.cardDateMode) {
      case CardDateMode.registrationDeadline:
        final closes = e.registrationClosesAt;
        if (closes != null && at.isBefore(closes) && !e.isCancelled) {
          return (LucideIcons.userCheck, 'Registration deadline: ${moment(closes)}');
        }
      case CardDateMode.custom:
        final text = (e.cardDateText ?? '').trim();
        if (text.isNotEmpty) return (LucideIcons.calendar, text);
      case CardDateMode.event:
        break;
    }
    return (LucideIcons.clock, Fmt.range(e.startsAt, e.endsAt));
  }

  /// CR-01.2.4 – the registration line on cards and in My Club (null: no
  /// registration period, or cancelled).
  static String? cardRegistration(EventItem e, {DateTime? now}) {
    final closes = e.registrationClosesAt;
    return switch (e.registrationState(now)) {
      RegistrationState.none => null,
      RegistrationState.opensSoon => 'Registration opens ${Fmt.shortDate(e.registrationOpensAt!)}',
      RegistrationState.open =>
        closes == null ? 'Registration open' : 'Registration open · closes ${Fmt.shortDate(closes)}',
      RegistrationState.closed => 'Registration closed',
    };
  }

  /// CR-01.2.4 – the line under the Register button in Event details.
  static String? registerNote(EventItem e, {DateTime? now}) {
    final closes = e.registrationClosesAt;
    return switch (e.registrationState(now)) {
      RegistrationState.opensSoon => 'Opens ${moment(e.registrationOpensAt!)}',
      RegistrationState.open when closes != null => 'closes ${DateTimeField.distance(closes, now: now)}',
      _ => null,
    };
  }
}
