import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Colour groups of the Alerts tab (CR-18.2.3).
enum AlertTone { update, reminder, registration, cancellation, message, announcement, admin }

/// Kinds of inbox items (spec 9.1, database enum `notif_type`).
enum NotifType {
  newEvent('new_event', LucideIcons.sparkles, AlertTone.update),
  eventUpdated('event_updated', LucideIcons.calendarCog, AlertTone.update),
  eventCancelled('event_cancelled', LucideIcons.calendarX, AlertTone.cancellation),
  eventPostponed('event_postponed', LucideIcons.refreshCcw, AlertTone.update),
  eventReminder('event_reminder', LucideIcons.alarmClock, AlertTone.reminder),
  coadminChange('coadmin_change', LucideIcons.userCog, AlertTone.admin),
  newReport('new_report', LucideIcons.flag, AlertTone.admin),
  accountChange('account_change', LucideIcons.shieldCheck, AlertTone.admin),
  adminChange('admin_change', LucideIcons.shieldCheck, AlertTone.admin),
  // 1.1 (CR-01.2, CR-20, CR-04.4, CR-05.3, CR-03.6).
  registrationOpen('registration_open', LucideIcons.userCheck, AlertTone.update),
  registrationClosing('registration_closing', LucideIcons.hourglass, AlertTone.reminder),
  reportOnEvent('report_on_event', LucideIcons.flag, AlertTone.admin),
  reportOutcome('report_outcome', LucideIcons.listChecks, AlertTone.admin),
  organizerMessage('organizer_message', LucideIcons.messageCircle, AlertTone.message),
  announcement('announcement', LucideIcons.megaphone, AlertTone.announcement),
  feedbackRequest('feedback_request', LucideIcons.messageSquareText, AlertTone.reminder),
  general('general', LucideIcons.bell, AlertTone.admin);

  const NotifType(this.db, this.icon, this.tone);
  final String db;
  final IconData icon;
  final AlertTone tone;

  static NotifType parse(String? v) =>
      NotifType.values.firstWhere((t) => t.db == v, orElse: () => NotifType.general);

  /// Alerts that belong to an event (they lose their link when it is deleted).
  bool get isEventAlert =>
      this == newEvent || this == eventUpdated || this == eventCancelled || this == eventPostponed ||
      this == eventReminder || this == coadminChange || this == newReport || this == registrationOpen ||
      this == registrationClosing || this == reportOnEvent || this == organizerMessage || this == feedbackRequest;
}

/// One row of the Alerts tab (result of `my_inbox()`).
class InboxItem {
  const InboxItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.eventId,
    this.data = const {},
    this.isRead = false,
  });

  final String id;
  final NotifType type;
  final String title;
  final String body;
  final String? eventId;
  final Map<String, dynamic> data;
  final DateTime createdAt;
  final bool isRead;

  InboxItem copyWith({bool? isRead}) => InboxItem(
        id: id,
        type: type,
        title: title,
        body: body,
        eventId: eventId,
        data: data,
        createdAt: createdAt,
        isRead: isRead ?? this.isRead,
      );

  factory InboxItem.fromJson(Map<String, dynamic> j) => InboxItem(
        id: j['id'] as String,
        type: NotifType.parse(j['type'] as String?),
        title: (j['title'] ?? '') as String,
        body: (j['body'] ?? '') as String,
        eventId: j['event_id'] as String?,
        data: j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : const {},
        createdAt: DateTime.parse(j['created_at'] as String).toUtc(),
        isRead: (j['is_read'] ?? false) as bool,
      );
}

/// B3.6 / spec 9.12.
enum NotifFrequency {
  all('all', 'All', 'Every new event, update and reminder'),
  important('important', 'Important only', 'Followed clubs, changes, reminders'),
  minimal('minimal', 'Minimal', 'Only cancellations and the 1-hour reminder');

  const NotifFrequency(this.db, this.label, this.description);
  final String db;
  final String label;
  final String description;

  static NotifFrequency parse(String? v) =>
      NotifFrequency.values.firstWhere((f) => f.db == v, orElse: () => NotifFrequency.all);
}

/// Notification settings (table `notification_preferences`; defaults = B3).
/// Quiet-hour times are minutes after midnight, Dhaka time.
class NotificationPrefs {
  const NotificationPrefs({
    this.master = true,
    this.newEvents = true,
    this.updates = true,
    this.cancellations = true,
    this.reminder1d = true,
    this.reminder1h = true,
    this.frequency = NotifFrequency.all,
    this.quietEnabled = true,
    this.quietStart = 23 * 60,
    this.quietEnd = 7 * 60,
    this.vibration = true,
    this.touchHaptics = true,
    this.adminCoadminChanges = true,
    this.superNewReports = true,
    this.superAdminChanges = true,
    this.registrationDeadlines = true,
    this.emailMajorChanges = false,
    this.adminReports = true,
  });

  static const defaults = NotificationPrefs();

  final bool master;
  final bool newEvents;
  final bool updates;
  final bool cancellations;
  final bool reminder1d;
  final bool reminder1h;
  final NotifFrequency frequency;
  final bool quietEnabled;
  final int quietStart;
  final int quietEnd;
  final bool vibration;
  final bool touchHaptics;
  final bool adminCoadminChanges;
  final bool superNewReports;
  final bool superAdminChanges;

  /// CR-01.2.10 – "Registration closes tomorrow" alerts.
  final bool registrationDeadlines;

  /// CR-17.2.1 – emails about major changes (off by default).
  final bool emailMajorChanges;

  /// CR-20 – reports about my organizer's events (Admins).
  final bool adminReports;

  /// Is [instantUtc] inside quiet hours (Dhaka wall clock)?
  bool inQuietHours(DateTime instantUtc) {
    if (!quietEnabled) return false;
    final w = instantUtc.toUtc().add(const Duration(hours: 6));
    final m = w.hour * 60 + w.minute;
    return quietStart <= quietEnd ? m >= quietStart && m < quietEnd : m >= quietStart || m < quietEnd;
  }

  /// Should a new-event broadcast be shown on this phone (spec 9.4, 9.12)?
  bool showsNewEvent({required bool followsOrganizer}) {
    if (!master || !newEvents) return false;
    return switch (frequency) {
      NotifFrequency.all => true,
      NotifFrequency.important => followsOrganizer,
      NotifFrequency.minimal => false,
    };
  }

  /// CR-01.2.11 – "Registration open" is shown like a new-event alert: all
  /// with *All*, only from followed organizers with *Important only*, none
  /// with *Minimal*.
  bool showsRegistrationOpen({required bool followsOrganizer}) => showsNewEvent(followsOrganizer: followsOrganizer);

  static int _minutes(Object? v, int fallback) {
    if (v is! String) return fallback;
    final parts = v.split(':');
    if (parts.length < 2) return fallback;
    final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
    if (h == null || m == null) return fallback;
    return (h * 60 + m) % (24 * 60);
  }

  static String _time(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}:00';

  factory NotificationPrefs.fromJson(Map<String, dynamic> j) => NotificationPrefs(
        master: (j['master'] ?? true) as bool,
        newEvents: (j['new_events'] ?? true) as bool,
        updates: (j['updates'] ?? true) as bool,
        cancellations: (j['cancellations'] ?? true) as bool,
        reminder1d: (j['reminder_1d'] ?? true) as bool,
        reminder1h: (j['reminder_1h'] ?? true) as bool,
        frequency: NotifFrequency.parse(j['frequency'] as String?),
        quietEnabled: (j['quiet_enabled'] ?? true) as bool,
        quietStart: _minutes(j['quiet_start'], 23 * 60),
        quietEnd: _minutes(j['quiet_end'], 7 * 60),
        vibration: (j['notif_vibration'] ?? true) as bool,
        touchHaptics: (j['touch_haptics'] ?? true) as bool,
        adminCoadminChanges: (j['admin_coadmin_changes'] ?? true) as bool,
        superNewReports: (j['super_new_reports'] ?? true) as bool,
        superAdminChanges: (j['super_admin_changes'] ?? true) as bool,
        registrationDeadlines: (j['registration_deadlines'] ?? true) as bool,
        emailMajorChanges: (j['email_major_changes'] ?? false) as bool,
        adminReports: (j['admin_reports'] ?? true) as bool,
      );

  Map<String, dynamic> toJson() => {
        'master': master,
        'new_events': newEvents,
        'updates': updates,
        'cancellations': cancellations,
        'reminder_1d': reminder1d,
        'reminder_1h': reminder1h,
        'frequency': frequency.db,
        'quiet_enabled': quietEnabled,
        'quiet_start': _time(quietStart),
        'quiet_end': _time(quietEnd),
        'notif_vibration': vibration,
        'touch_haptics': touchHaptics,
        'admin_coadmin_changes': adminCoadminChanges,
        'super_new_reports': superNewReports,
        'super_admin_changes': superAdminChanges,
        'registration_deadlines': registrationDeadlines,
        'email_major_changes': emailMajorChanges,
        'admin_reports': adminReports,
      };

  NotificationPrefs copyWith({
    bool? master,
    bool? newEvents,
    bool? updates,
    bool? cancellations,
    bool? reminder1d,
    bool? reminder1h,
    NotifFrequency? frequency,
    bool? quietEnabled,
    int? quietStart,
    int? quietEnd,
    bool? vibration,
    bool? touchHaptics,
    bool? adminCoadminChanges,
    bool? superNewReports,
    bool? superAdminChanges,
    bool? registrationDeadlines,
    bool? emailMajorChanges,
    bool? adminReports,
  }) =>
      NotificationPrefs(
        master: master ?? this.master,
        newEvents: newEvents ?? this.newEvents,
        updates: updates ?? this.updates,
        cancellations: cancellations ?? this.cancellations,
        reminder1d: reminder1d ?? this.reminder1d,
        reminder1h: reminder1h ?? this.reminder1h,
        frequency: frequency ?? this.frequency,
        quietEnabled: quietEnabled ?? this.quietEnabled,
        quietStart: quietStart ?? this.quietStart,
        quietEnd: quietEnd ?? this.quietEnd,
        vibration: vibration ?? this.vibration,
        touchHaptics: touchHaptics ?? this.touchHaptics,
        adminCoadminChanges: adminCoadminChanges ?? this.adminCoadminChanges,
        superNewReports: superNewReports ?? this.superNewReports,
        superAdminChanges: superAdminChanges ?? this.superAdminChanges,
        registrationDeadlines: registrationDeadlines ?? this.registrationDeadlines,
        emailMajorChanges: emailMajorChanges ?? this.emailMajorChanges,
        adminReports: adminReports ?? this.adminReports,
      );

  @override
  bool operator ==(Object other) =>
      other is NotificationPrefs && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => toJson().toString().hashCode;
}

/// Followed organizers and categories (D-14). Following nothing means
/// "tell me about every new event" (B3.2).
class Follows {
  const Follows({this.organizers = const {}, this.categories = const {}});

  static const none = Follows();

  final Set<String> organizers;
  final Set<String> categories;

  bool get isEmpty => organizers.isEmpty && categories.isEmpty;

  Follows copyWith({Set<String>? organizers, Set<String>? categories}) => Follows(
        organizers: organizers ?? this.organizers,
        categories: categories ?? this.categories,
      );

  Map<String, dynamic> toJson() => {'organizers': organizers.toList(), 'categories': categories.toList()};

  factory Follows.fromJson(Map<String, dynamic> j) => Follows(
        organizers: {...((j['organizers'] as List?) ?? const []).cast<String>()},
        categories: {...((j['categories'] as List?) ?? const []).cast<String>()},
      );
}
