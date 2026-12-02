import 'profile.dart';

/// A co-admin as an Admin sees them (name only, B6).
class CoAdmin {
  const CoAdmin({required this.id, required this.name, required this.personType, this.isMe = false});

  final String id;
  final String name;
  final PersonType personType;
  final bool isMe;

  bool get isStudent => personType == PersonType.student;

  factory CoAdmin.fromJson(Map<String, dynamic> j) => CoAdmin(
        id: j['admin_id'] as String,
        name: (j['full_name'] ?? '') as String,
        personType: PersonType.parse(j['person_type'] as String?),
        isMe: (j['is_me'] ?? false) as bool,
      );
}

/// An Admin or Super Admin with full details (Super Admin screens, B7).
/// CR-21 – a Super Admin as Admins see them.
class SuperAdminContact {
  const SuperAdminContact({
    required this.id,
    required this.name,
    this.personType,
    this.designation,
    this.departmentOrOffice,
    required this.email,
    this.mobile,
    this.isOriginal = false,
  });

  final String id;
  final String name;
  final PersonType? personType;
  final String? designation;
  final String? departmentOrOffice;
  final String email;

  /// Null when the Super Admin hides it from Admins (CR-21.4).
  final String? mobile;
  final bool isOriginal;

  factory SuperAdminContact.fromJson(Map<String, dynamic> j) => SuperAdminContact(
        id: j['id'] as String,
        name: (j['full_name'] ?? '') as String,
        personType: j['person_type'] == null ? null : PersonType.parse(j['person_type'] as String?),
        designation: j['designation'] as String?,
        departmentOrOffice: j['department_or_office'] as String?,
        email: (j['email'] ?? '') as String,
        mobile: (j['mobile'] as String?)?.trim().isEmpty ?? true ? null : j['mobile'] as String,
        isOriginal: (j['is_original'] ?? false) as bool,
      );
}

/// CR-23 – one row of the staff directory PDF.
class DirectoryRow {
  const DirectoryRow({
    required this.kind,
    this.organizerName,
    this.organizerType,
    this.name,
    this.personType,
    this.idNumber,
    this.departmentOrOffice,
    this.designation,
    this.email,
    this.mobile,
    this.isOriginal = false,
    this.adminSince,
  });

  /// 'super_admin', 'admin' or 'no_admin'.
  final String kind;
  final String? organizerName;
  final OrganizerType? organizerType;
  final String? name;
  final PersonType? personType;
  final String? idNumber;
  final String? departmentOrOffice;
  final String? designation;
  final String? email;
  final String? mobile;
  final bool isOriginal;
  final DateTime? adminSince;

  factory DirectoryRow.fromJson(Map<String, dynamic> j) => DirectoryRow(
        kind: j['kind'] as String,
        organizerName: j['organizer_name'] as String?,
        organizerType: j['organizer_type'] == null ? null : OrganizerType.parse(j['organizer_type'] as String?),
        name: j['full_name'] as String?,
        personType: j['person_type'] == null ? null : PersonType.parse(j['person_type'] as String?),
        idNumber: j['id_number'] as String?,
        departmentOrOffice: j['department_or_office'] as String?,
        designation: j['designation'] as String?,
        email: j['email'] as String?,
        mobile: j['mobile'] as String?,
        isOriginal: (j['is_original'] ?? false) as bool,
        adminSince: j['admin_since'] == null ? null : DateTime.parse(j['admin_since'] as String).toUtc(),
      );
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.role,
    required this.fullName,
    required this.personType,
    required this.email,
    required this.mobile,
    required this.idNumber,
    this.departmentId,
    this.departmentName,
    this.office,
    this.designation,
    this.suspended = false,
    this.isOriginal = false,
    this.organizerId,
    this.organizerName,
    this.since,
  });

  final String id;
  final UserRole role;
  final String fullName;
  final PersonType personType;
  final String email;
  final String mobile;
  final String idNumber;
  final String? departmentId;
  final String? departmentName;
  final String? office;
  final String? designation;
  final bool suspended;
  final bool isOriginal;
  final String? organizerId;
  final String? organizerName;
  final DateTime? since;

  String get departmentOrOffice =>
      (personType == PersonType.student ? departmentName : office) ?? departmentName ?? office ?? '—';

  factory StaffMember.fromJson(Map<String, dynamic> j) => StaffMember(
        id: (j['admin_id'] ?? j['id']) as String,
        role: UserRole.parse((j['role'] ?? 'admin') as String?),
        fullName: (j['full_name'] ?? '') as String,
        personType: PersonType.parse(j['person_type'] as String?),
        email: (j['email'] ?? '') as String,
        mobile: (j['mobile'] ?? '') as String,
        idNumber: (j['id_number'] ?? '') as String,
        departmentId: j['department_id'] as String?,
        departmentName: (j['department_name'] ?? (j['departments'] is Map ? (j['departments'] as Map)['name'] : null))
            as String?,
        office: j['office_or_department'] as String?,
        designation: j['designation'] as String?,
        suspended: j['status'] == 'suspended',
        isOriginal: (j['is_original_super_admin'] ?? false) as bool,
        organizerId: j['organizer_id'] as String?,
        organizerName: j['organizer_name'] as String?,
        since: j['assigned_at'] != null
            ? DateTime.parse(j['assigned_at'] as String)
            : (j['created_at'] != null ? DateTime.parse(j['created_at'] as String) : null),
      );
}

/// Details typed by a Super Admin when creating or editing staff (B7).
class StaffInput {
  const StaffInput({
    required this.personType,
    required this.fullName,
    required this.email,
    required this.mobile,
    required this.idNumber,
    this.departmentId,
    this.office,
    this.designation,
  });

  final PersonType personType;
  final String fullName;
  final String email;
  final String mobile;
  final String idNumber;
  final String? departmentId;
  final String? office;
  final String? designation;

  Map<String, dynamic> toJson() => {
        'person_type': personType.db,
        'full_name': fullName.trim(),
        'email': email.trim().toLowerCase(),
        'mobile': mobile.trim(),
        'id_number': idNumber.trim(),
        'department_id': personType == PersonType.student ? departmentId : null,
        'office': personType == PersonType.employee ? office?.trim() : null,
        'designation': personType == PersonType.employee ? designation?.trim() : null,
      };
}

/// Result of looking up an existing account before promotion (R2.10).
/// Users have no staff details since v1.1 (CR-12); an Admin who becomes a
/// Super Admin brings theirs, so the promote form can be filled in.
class UserLookup {
  const UserLookup({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    this.personType,
    this.departmentOrOffice = '',
    this.idNumber,
    this.mobile,
    this.departmentId,
    this.office,
    this.designation,
  });

  final String id;
  final String fullName;
  final String email;
  final UserRole role;
  final PersonType? personType;
  final String departmentOrOffice;
  final String? idNumber;
  final String? mobile;
  final String? departmentId;
  final String? office;
  final String? designation;

  factory UserLookup.fromJson(Map<String, dynamic> j) => UserLookup(
        id: j['id'] as String,
        fullName: (j['full_name'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        role: UserRole.parse(j['role'] as String?),
        personType: PersonType.tryParse(j['person_type'] as String?),
        departmentOrOffice: (j['department_or_office'] ?? '') as String,
        idNumber: j['id_number'] as String?,
        mobile: j['mobile'] as String?,
        departmentId: j['department_id'] as String?,
        office: j['office_or_department'] as String?,
        designation: j['designation'] as String?,
      );
}

/// Super Admin Overview cards (B7).
/// CR-08.4.4 – size of all files in photo storage and the quota
/// (setting storage_quota_mb).
class StorageUse {
  const StorageUse({required this.usedBytes, required this.quotaMb});

  final int usedBytes;
  final int quotaMb;

  double get fraction => quotaMb <= 0 ? 0 : usedBytes / (quotaMb * 1024 * 1024);
  bool get warning => fraction > 0.8;

  static String size(num bytes) {
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      final gb = mb / 1024;
      return '${gb == gb.roundToDouble() ? gb.toStringAsFixed(0) : gb.toStringAsFixed(1)} GB';
    }
    return '${mb.round()} MB';
  }

  /// "Photo storage: 640 MB of 1 GB".
  String get label => 'Photo storage: ${size(usedBytes)} of ${size(quotaMb * 1024 * 1024)}';
}

class OverviewStats {
  const OverviewStats({
    this.upcomingEvents = 0,
    this.activeOrganizers = 0,
    this.admins = 0,
    this.superAdmins = 0,
    this.registeredUsers = 0,
    this.openReports = 0,
    this.drafts = 0,
  });

  final int upcomingEvents;
  final int activeOrganizers;
  final int admins;
  final int superAdmins;
  final int registeredUsers;
  final int openReports;
  final int drafts;

  static int _i(Object? v) => (v as num?)?.toInt() ?? 0;

  factory OverviewStats.fromJson(Map<String, dynamic> j) => OverviewStats(
        upcomingEvents: _i(j['upcoming_events']),
        activeOrganizers: _i(j['active_organizers']),
        admins: _i(j['admins']),
        superAdmins: _i(j['super_admins']),
        registeredUsers: _i(j['registered_users']),
        openReports: _i(j['open_reports']),
        drafts: _i(j['drafts']),
      );
}

/// One Activity Log line (B7, kept 180 days).
class ActivityEntry {
  const ActivityEntry({
    required this.id,
    required this.action,
    this.actorName,
    this.targetType,
    this.targetLabel,
    this.details = const {},
    required this.createdAt,
  });

  final int id;
  final String action;
  final String? actorName;
  final String? targetType;
  final String? targetLabel;
  final Map<String, dynamic> details;
  final DateTime createdAt;

  factory ActivityEntry.fromJson(Map<String, dynamic> j) => ActivityEntry(
        id: (j['id'] as num).toInt(),
        action: (j['action'] ?? '') as String,
        actorName: j['actor_name'] as String?,
        targetType: j['target_type'] as String?,
        targetLabel: j['target_label'] as String?,
        details: Map<String, dynamic>.from((j['details'] ?? const {}) as Map),
        createdAt: DateTime.parse(j['created_at'] as String).toUtc(),
      );

  /// Readable sentence for the log list.
  String get sentence {
    final who = actorName ?? 'System';
    final what = targetLabel ?? '';
    return switch (action) {
      'event.created' => '$who created the draft "$what"',
      'event.published' => '$who published "$what"',
      'event.edited' => '$who edited "$what"',
      'event.cancelled' => '$who cancelled "$what"',
      'event.postponed' => '$who postponed "$what"',
      'event.deleted' => '$who deleted "$what"',
      'event.status_changed' => '$who changed the status of "$what"',
      'events.expired_deleted' => 'Automatic clean-up removed ${details['count'] ?? ''} ended events',
      'organizer.created' => '$who added the organizer $what',
      'organizer.deleted' => '$who deleted the organizer $what',
      'organizer.renamed' => '$who renamed ${details['old_name'] ?? 'an organizer'} to $what',
      'category.created' => '$who added the category $what',
      'category.deleted' => '$who deleted the category $what',
      'category.events_moved' => '${details['events'] ?? ''} events moved from ${details['from'] ?? ''} to Others',
      'admin.created' => '$who created the admin account of $what',
      'admin.promoted' => '$who promoted $what to Admin',
      'admin.updated' => '$who edited the details of $what',
      'admin.role_removed' => '$who removed the Admin role of $what',
      'super_admin.created' => '$who added $what as Super Admin',
      'super_admin.promoted' => '$who made $what a Super Admin',
      'super_admin.removed' => '$who removed the Super Admin role of $what',
      'original.transferred' => '$who transferred Original Super Admin status to $what',
      'original.seeded' => 'Original Super Admin $what was set up',
      'account.suspended' => '$who suspended $what',
      'account.reactivated' => '$who reactivated $what',
      'account.deleted' => '$what deleted their account',
      'report.dismissed' => '$who dismissed a report on "$what"',
      'report.actioned' => '$who acted on a report on "$what"',
      'report.closed' => '$who closed a report on "$what"',
      'report.responded' => '$who responded to a report on "$what"',
      'report.organizer_fixed' => '$who marked a report on "$what" as fixed',
      'event.message' => '$who messaged the interested people of "$what"',
      'event.unpublished' => '$who unpublished "$what": ${details['reason'] ?? ''}',
      'feedback.hidden' => '$who hid a comment on "$what"',
      'feedback.shown' => '$who showed a hidden comment on "$what" again',
      'feedback.deleted' => '$who deleted a comment on "$what"',
      'announcement.sent' => '$who sent the announcement "$what"',
      'settings.changed' => '$who changed $what from ${_v(details['old'])} to ${_v(details['new'])}',
      'organizer.profile_updated' => '$who edited the page of $what',
      'staff_directory.exported' => '$who exported the staff directory',
      'activity_log.exported' => '$who exported the Activity Log (${details['rows'] ?? ''} entries)',
      'monthly_report.created' => '$who created the monthly report for $what',
      'cleanup.nightly' => _cleanupSentence(),
      _ => '$who · $action · $what',
    };
  }

  static String _v(Object? v) => v == null || '$v'.isEmpty ? '(empty)' : '$v';

  /// "Nightly clean-up removed 3 ended events, 1 idle draft, 120 old alerts".
  String _cleanupSentence() {
    int n(Object? v) => v is num ? v.toInt() : (v is Map && v['events'] is num ? (v['events'] as num).toInt() : 0);
    String part(int count, String one, String many) => '$count ${count == 1 ? one : many}';
    final parts = [
      if (n(details['expired_events']) > 0) part(n(details['expired_events']), 'ended event', 'ended events'),
      if (n(details['idle_drafts']) > 0) part(n(details['idle_drafts']), 'idle draft', 'idle drafts'),
      if (n(details['inbox_items']) > 0) part(n(details['inbox_items']), 'old alert', 'old alerts'),
      if (n(details['activity_log']) > 0) part(n(details['activity_log']), 'old log line', 'old log lines'),
      if (n(details['reports']) > 0) part(n(details['reports']), 'old report', 'old reports'),
      if (n(details['device_tokens']) > 0) part(n(details['device_tokens']), 'unused phone', 'unused phones'),
      if (n(details['unfinished_signups']) > 0)
        part(n(details['unfinished_signups']), 'unfinished sign-up', 'unfinished sign-ups'),
      if (n(details['stray_files']) > 0) part(n(details['stray_files']), 'stray photo file', 'stray photo files'),
    ];
    final errors = details['errors'] is List ? ' (some steps failed — see details)' : '';
    return parts.isEmpty
        ? 'Nightly clean-up: nothing to remove$errors'
        : 'Nightly clean-up removed ${parts.join(', ')}$errors';
  }
}
