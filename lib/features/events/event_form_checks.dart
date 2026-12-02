import '../../core/config/app_constants.dart';
import '../../core/rich/rich_doc.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/links.dart';
import '../../data/models/event.dart';

/// The fields of the event form, in screen order (CR-09.6, CR-01.4.6).
enum EventField {
  organizer('Organizer'),
  category('Category'),
  title('Title'),
  venue('Venue'),
  start('Start date'),
  end('End date'),
  registration('Registration link'),
  registrationOpens('Registration opens'),
  registrationCloses('Registration closes'),
  cardDate('Date shown on the card'),
  description('Description'),
  photos('Photos'),
  video('Video link');

  const EventField(this.label);
  final String label;
}

/// What the person has entered, for [checkEventForm].
class EventFormValues {
  const EventFormValues({
    required this.organizerId,
    required this.categoryId,
    required this.title,
    required this.venue,
    this.description = '',
    this.descriptionDoc,
    required this.start,
    required this.end,
    required this.video,
    required this.registration,
    this.registrationOpens,
    this.registrationCloses,
    this.cardDateMode = CardDateMode.event,
    this.cardDateText = '',
    this.isLive = false,
    this.datesChanged = true,
    this.maxLeadDays = AppRules.maxLeadDays,
  });

  final String? organizerId;
  final String? categoryId;
  final String title;
  final String venue;

  /// Plain text (old descriptions and tests); [descriptionDoc] wins.
  final String description;
  final List<dynamic>? descriptionDoc;
  final DateTime? start;
  final DateTime? end;
  final String video;
  final String registration;
  final DateTime? registrationOpens;
  final DateTime? registrationCloses;
  final CardDateMode cardDateMode;
  final String cardDateText;

  /// CR-01.1.3 – the setting max_lead_days.
  final int maxLeadDays;

  /// The event is already published or postponed: every save uses the
  /// publishing rules (the database checks them for every non-draft row).
  final bool isLive;

  /// For a live event: the start window is only checked when the dates
  /// changed (the database does the same).
  final bool datesChanged;
}

/// CR-09.6.1 / CR-09.6.2 – one place for the form's rules, the same as the
/// database's (`events_before_write`):
///
/// * **Publish** (and every save of a live event) checks every field.
/// * **Save draft** requires only organizer, category, title and start
///   date; anything else that is filled in must still be valid, because the
///   database refuses an invalid end date or link even for drafts.
///
/// Returns the problems in screen order; empty means "all good". The
/// messages say what to do (CR-09.6.4).
Map<EventField, String> checkEventForm(EventFormValues v, {required bool publish, DateTime? now}) {
  final at = (now ?? DateTime.now()).toUtc();
  final strict = publish || v.isLive;
  final out = <EventField, String>{};

  if (v.organizerId == null) out[EventField.organizer] = 'Choose an organizer';
  if (v.categoryId == null) out[EventField.category] = 'Choose a category';

  final title = v.title.trim();
  if (title.isEmpty) {
    out[EventField.title] = 'Add a title (at least ${AppRules.titleMin} characters)';
  } else {
    final m = _length(title.length, AppRules.titleMin, AppRules.titleMax);
    if (m != null) out[EventField.title] = m;
  }

  final venue = v.venue.trim();
  if (strict && venue.isEmpty) {
    out[EventField.venue] = 'Add the venue (at least ${AppRules.venueMin} characters)';
  } else if (venue.isNotEmpty) {
    final m = _length(venue.length, strict ? AppRules.venueMin : 0, AppRules.venueMax);
    if (m != null) out[EventField.venue] = m;
  }

  final start = v.start;
  if (start == null) {
    out[EventField.start] = 'Choose the start date and time';
  } else if (publish || (v.isLive && v.datesChanged)) {
    final m = startWindowProblem(start, now: at, maxLeadDays: v.maxLeadDays);
    if (m != null) out[EventField.start] = m;
  }

  final end = v.end;
  if (end != null && start != null) {
    if (end.isBefore(start)) {
      out[EventField.end] = 'The end must be after the start';
    } else if (end.difference(start) > AppRules.maxDuration) {
      out[EventField.end] = 'An event can last at most 7 days (end by ${Fmt.shortDate(start.add(AppRules.maxDuration))})';
    }
  }

  // CR-01.5 – date shown on the card.
  if (v.cardDateMode == CardDateMode.registrationDeadline && v.registrationCloses == null) {
    out[EventField.cardDate] = 'Set "Registration closes" first, or choose another option';
  } else if (v.cardDateMode == CardDateMode.custom) {
    final t = v.cardDateText.trim();
    if (t.contains('\n')) {
      out[EventField.cardDate] = 'Write it on one line';
    } else {
      final m = _length(t.runes.length, AppRules.cardDateMin, AppRules.cardDateMax);
      if (m != null) out[EventField.cardDate] = m;
    }
  }

  // CR-01.6 / CR-09.3 – the link is optional; any common form is accepted.
  final reg = LinkRules.check(v.registration, maxChars: 500);
  if (reg.error != null) out[EventField.registration] = reg.error!;

  // CR-01.2.2 – registration period.
  final opens = v.registrationOpens, closes = v.registrationCloses;
  if (opens != null && closes == null) {
    out[EventField.registrationCloses] = 'Choose when registration closes.';
  } else if (opens != null && closes != null && !opens.isBefore(closes)) {
    out[EventField.registrationOpens] = 'Registration must open before it closes.';
  }
  if (closes != null && start != null && closes.isAfter(start)) {
    out[EventField.registrationCloses] = 'Registration must close before the event starts.';
  }

  // CR-09.5.8 – characters students see.
  final docLen = v.descriptionDoc != null ? RichDoc.visibleLength(v.descriptionDoc) : v.description.trim().runes.length;
  if (strict && docLen < AppRules.descriptionMin) {
    out[EventField.description] = docLen == 0
        ? 'Add a description (at least ${AppRules.descriptionMin} characters)'
        : 'Add at least ${AppRules.descriptionMin} characters (now $docLen)';
  } else if (docLen > AppRules.descriptionMax) {
    out[EventField.description] = 'Use at most ${_n(AppRules.descriptionMax)} characters (now ${_n(docLen)})';
  }

  // CR-10.1 – any web link, same rules as above.
  final video = LinkRules.check(v.video);
  if (video.error != null) out[EventField.video] = video.error!;

  return {for (final f in EventField.values) if (out[f] != null) f: out[f]!};
}

/// CR-09.6.3 / CR-01.1.7 – the start window, worded the same under the date
/// field and when saving.
String? startWindowProblem(DateTime start, {DateTime? now, int maxLeadDays = AppRules.maxLeadDays}) {
  final at = (now ?? DateTime.now()).toUtc();
  if (start.isBefore(at.add(AppRules.minLead))) {
    return 'The event must start at least 1 hour from now';
  }
  final latest = at.add(Duration(days: maxLeadDays));
  if (start.isAfter(latest.add(const Duration(minutes: 5)))) {
    return 'The event can start at most $maxLeadDays days from now (by ${Fmt.shortDate(latest)})';
  }
  return null;
}

/// CR-09.6.9 – which field a server message belongs to (null: no field).
EventField? fieldForServerError(String message) {
  final m = message.toLowerCase();
  if (m.contains('title')) return EventField.title;
  if (m.contains('venue')) return EventField.venue;
  if (m.contains('description')) return EventField.description;
  if (m.contains('registration link')) return EventField.registration;
  if (m.contains('the card') || m.contains('card date')) return EventField.cardDate;
  if (m.contains('registration must open')) return EventField.registrationOpens;
  if (m.contains('registration closes') || m.contains('registration must close') ||
      m.contains('registration deadline first')) {
    return EventField.registrationCloses;
  }
  if (m.contains('video link')) return EventField.video;
  if (m.contains('photo')) return EventField.photos;
  if (m.contains('must start') || m.contains('can start')) return EventField.start;
  if (m.contains('the end must') || m.contains('last at most')) return EventField.end;
  if (m.contains('category')) return EventField.category;
  if (m.contains('organizer')) return EventField.organizer;
  return null;
}

/// CR-09.6.6 – "2 things to fix: Start date · Description".
String problemsSummary(Iterable<EventField> fields) {
  final list = fields.toList();
  final n = list.length;
  return '${n == 1 ? '1 thing' : '$n things'} to fix: ${list.map((f) => f.label).join(' · ')}';
}

String? _length(int len, int min, int max) {
  if (len < min) return 'Add at least $min characters (now $len)';
  if (len > max) return 'Use at most ${_n(max)} characters (now ${_n(len)})';
  return null;
}

String _n(int v) {
  final s = '$v';
  return s.length <= 3 ? s : '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
}
