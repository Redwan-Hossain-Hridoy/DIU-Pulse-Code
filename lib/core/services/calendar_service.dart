import 'package:flutter/services.dart';

import '../../data/models/event.dart';

/// CR-03.1.9 – Add to calendar: opens the phone's calendar app with a new
/// entry already filled in (title, start, end – start + 2 hours when there is
/// no end –, venue and the organizer in the notes). No permission is asked;
/// the person saves the entry in their calendar app.
class CalendarService {
  CalendarService._();

  static const _system = MethodChannel('diu_pulse/system');

  static Map<String, Object?> entryFor(EventItem e) => {
        'title': e.title,
        'begin': e.startsAt.millisecondsSinceEpoch,
        'end': (e.endsAt ?? e.startsAt.add(const Duration(hours: 2))).millisecondsSinceEpoch,
        'location': e.venue,
        'notes': 'Organizer: ${e.organizerName}\nFrom DIU Pulse',
      };

  /// False when no calendar app could be opened.
  static Future<bool> add(EventItem e) async {
    try {
      return await _system.invokeMethod<bool>('addToCalendar', entryFor(e)) ?? false;
    } catch (_) {
      return false;
    }
  }
}
