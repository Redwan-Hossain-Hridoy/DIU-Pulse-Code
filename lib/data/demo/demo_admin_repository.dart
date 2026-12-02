import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../models/admin.dart';
import '../models/engagement.dart';
import '../models/reference.dart';
import '../models/event.dart';
import '../models/profile.dart';
import '../repositories/admin_repository.dart';
import 'demo_store.dart';

/// Demo version of the admin-accounts Edge Function rules (spec 4.8).
class DemoAdminRepository implements AdminRepository {
  DemoAdminRepository(this._s);

  final DemoStore _s;

  Profile get _me {
    final p = _s.currentProfile;
    if (p == null) throw const AppException('Please sign in again.');
    return p;
  }

  void _requireSuper() {
    if (!_me.isSuperAdmin) throw const AppException('Only Super Admins can do this.');
  }

  void _requireOriginal() {
    if (!_me.isOriginalSuperAdmin) {
      throw const AppException('Only the Original Super Admin can manage Super Admins.');
    }
  }

  List<ActivityEntry> get _log => (_s.bag['log'] ??= <ActivityEntry>[]) as List<ActivityEntry>;

  void _logAction(String action, String label, [Map<String, dynamic> details = const {}]) =>
      _s.log(action, label, details);

  StaffMember _staff(Profile p) => StaffMember(
        id: p.id,
        role: p.role,
        fullName: p.fullName,
        personType: p.personType ?? PersonType.student,
        email: p.email,
        mobile: p.mobile ?? '',
        idNumber: p.idNumber ?? '',
        departmentId: p.departmentId,
        departmentName: p.departmentName,
        office: p.officeOrDepartment,
        designation: p.designation,
        suspended: p.suspended,
        isOriginal: p.isOriginalSuperAdmin,
        organizerId: p.organizerId,
        organizerName: p.organizerName,
        since: p.createdAt,
      );

  DemoAccount _account(String id) =>
      _s.accounts.values.firstWhere((a) => a.profile.id == id, orElse: () => throw const AppException('Account not found.'));

  @override
  Future<List<CoAdmin>> myOrganizerAdmins() async {
    await _s.latency(200);
    final org = _me.organizerId;
    return [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.admin && a.profile.organizerId == org)
          CoAdmin(
              id: a.profile.id,
              name: a.profile.fullName,
              personType: a.profile.personType ?? PersonType.student,
              isMe: a.profile.id == _me.id),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<List<StaffMember>> organizerAdmins(String organizerId) async {
    await _s.latency();
    _requireSuper();
    return [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.admin && a.profile.organizerId == organizerId) _staff(a.profile),
    ]..sort((a, b) => a.fullName.compareTo(b.fullName));
  }

  @override
  Future<List<StaffMember>> superAdmins() async {
    await _s.latency();
    _requireSuper();
    return [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.superAdmin) _staff(a.profile),
    ]..sort((a, b) => a.isOriginal ? -1 : (b.isOriginal ? 1 : a.fullName.compareTo(b.fullName)));
  }

  Set<String> get _hiddenMobiles => (_s.bag['hiddenMobiles'] ??= <String>{}) as Set<String>;

  @override
  Future<List<SuperAdminContact>> superAdminContacts() async {
    await _s.latency();
    if (_me.role == UserRole.user) throw const AppException('Only Admins and Super Admins can see this list.');
    final list = [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.superAdmin && !a.profile.suspended)
          SuperAdminContact(
            id: a.profile.id,
            name: a.profile.fullName,
            personType: a.profile.personType,
            designation: a.profile.designation,
            departmentOrOffice: a.profile.departmentName ?? a.profile.officeOrDepartment,
            email: a.profile.email,
            mobile: _me.isSuperAdmin || !_hiddenMobiles.contains(a.profile.id) ? a.profile.mobile : null,
            isOriginal: a.profile.isOriginalSuperAdmin,
          ),
    ]..sort((a, b) => a.isOriginal != b.isOriginal ? (a.isOriginal ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<bool> showMyMobileToAdmins() async => !_hiddenMobiles.contains(_me.id);

  @override
  Future<void> setShowMyMobileToAdmins(bool show) async {
    await _s.latency(150);
    _requireSuper();
    show ? _hiddenMobiles.remove(_me.id) : _hiddenMobiles.add(_me.id);
  }

  @override
  Future<List<DirectoryRow>> staffDirectory() async {
    await _s.latency();
    _requireSuper();
    _logAction('staff_directory.exported', 'Staff directory (PDF)');
    final supers = [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.superAdmin)
          DirectoryRow(
            kind: 'super_admin',
            name: a.profile.fullName,
            personType: a.profile.personType,
            idNumber: a.profile.idNumber,
            departmentOrOffice: a.profile.departmentName ?? a.profile.officeOrDepartment,
            designation: a.profile.designation,
            email: a.profile.email,
            mobile: a.profile.mobile,
            isOriginal: a.profile.isOriginalSuperAdmin,
          ),
    ]..sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
    final orgs = [..._s.organizers]
      ..sort((a, b) => a.type != b.type ? a.type.index.compareTo(b.type.index) : a.name.compareTo(b.name));
    final admins = <DirectoryRow>[];
    final none = <DirectoryRow>[];
    for (final o in orgs) {
      final mine = [
        for (final a in _s.accounts.values)
          if (a.profile.role == UserRole.admin && a.profile.organizerId == o.id) a.profile,
      ];
      if (mine.isEmpty) {
        if (o.isActive) none.add(DirectoryRow(kind: 'no_admin', organizerName: o.name, organizerType: o.type));
        continue;
      }
      for (final p in mine) {
        admins.add(DirectoryRow(
          kind: 'admin',
          organizerName: o.name,
          organizerType: o.type,
          name: p.fullName,
          personType: p.personType,
          idNumber: p.idNumber,
          departmentOrOffice: p.departmentName ?? p.officeOrDepartment,
          designation: p.designation,
          email: p.email,
          mobile: p.mobile,
          adminSince: p.createdAt,
        ));
      }
    }
    return [...supers, ...admins, ...none];
  }

  @override
  Future<StorageUse> photoStorage() async {
    await _s.latency(150);
    _requireSuper();
    // About 0.6 MB per photo (full image + thumbnail, CR-08.4.6).
    final photos = _s.events.values.fold<int>(0, (n, e) => n + e.photos.length);
    return StorageUse(usedBytes: photos * 600 * 1024 + (_s.bag['demo.extraStorage'] as int? ?? 0), quotaMb: 1024);
  }

  @override
  Future<OverviewStats> overviewStats() async {
    await _s.latency();
    _requireSuper();
    final now = DateTime.now().toUtc();
    final profiles = _s.accounts.values.map((a) => a.profile);
    return OverviewStats(
      upcomingEvents: _s.events.values
          .where((e) =>
              (e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.endsEffective.isBefore(now))
          .length,
      activeOrganizers: _s.organizers.where((o) => o.isActive).length,
      admins: profiles.where((p) => p.role == UserRole.admin).length,
      superAdmins: profiles.where((p) => p.role == UserRole.superAdmin).length,
      registeredUsers: profiles.where((p) => p.role == UserRole.user).length,
      openReports: _s.reports.where((r) => r.status.isPending).length,
      drafts: _s.events.values.where((e) => e.status == EventStatus.draft).length,
    );
  }

  @override
  Future<List<ActivityEntry>> activityLog({int limit = 50, int? beforeId, ActivityFilter filter = const ActivityFilter()}) async {
    await _s.latency();
    _requireSuper();
    final q = filter.query.trim().toLowerCase();
    bool matches(ActivityEntry e) {
      if (filter.type != null && ActivityType.of(e.action) != filter.type) return false;
      if (filter.actorName != null && e.actorName != filter.actorName) return false;
      final day = DhakaTime.wall(e.createdAt);
      final d = DateTime(day.year, day.month, day.day);
      if (filter.from != null && d.isBefore(DateTime(filter.from!.year, filter.from!.month, filter.from!.day))) return false;
      if (filter.to != null && d.isAfter(DateTime(filter.to!.year, filter.to!.month, filter.to!.day))) return false;
      if (q.isNotEmpty &&
          !'${e.actorName} ${e.targetLabel} ${e.action} ${e.details}'.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }

    return _log.where((e) => (beforeId == null || e.id < beforeId) && matches(e)).take(limit).toList();
  }

  @override
  Future<List<ActivityPerson>> activityPeople() async {
    _requireSuper();
    final names = {for (final e in _log) if (e.actorName != null) e.actorName!};
    return [for (final n in names.toList()..sort()) ActivityPerson(n, n)];
  }

  @override
  Future<void> logActivityExport(int rows, ActivityFilter filter) async {
    _requireSuper();
    _logAction('activity_log.exported', 'Activity Log', {'rows': rows, 'filters': filter.toJson()});
  }

  // ── Phase 3 Overview, announcements, report, settings ────────────────

  int _stat(String column, {DateTime? from, DateTime? to, String? organizer}) {
    var n = 0;
    for (final MapEntry(:key, :value) in _s.stats.entries) {
      final parts = key.split('|');
      if (parts[2] != column) continue;
      if (organizer != null && parts[1] != organizer) continue;
      final day = DateTime.parse(parts[0]);
      if (from != null && day.isBefore(from)) continue;
      if (to != null && day.isAfter(to)) continue;
      n += value;
    }
    return n;
  }

  DateTime get _today {
    final w = DhakaTime.wall(DateTime.now().toUtc());
    return DateTime(w.year, w.month, w.day);
  }

  @override
  Future<NeedsAttention> needsAttention() async {
    await _s.latency();
    _requireSuper();
    final now = DateTime.now().toUtc();
    final profiles = _s.accounts.values.map((a) => a.profile);
    return NeedsAttention(
      reports: _s.reports.where((r) => r.status.isPending).length,
      drafts: _s.events.values.where((e) => e.status == EventStatus.draft).length,
      organizersWithoutAdmin: (await organizersWithoutAdmin()).length,
      suspendedAdmins: profiles.where((p) => p.role == UserRole.admin && p.suspended).length,
      starting24h: _s.events.values
          .where((e) =>
              (e.status == EventStatus.published || e.status == EventStatus.postponed) &&
              e.startsAt.isAfter(now) &&
              !e.startsAt.isAfter(now.add(const Duration(hours: 24))))
          .length,
      emailLimitReached: _s.bag['demo.emailLimit'] == true,
    );
  }

  @override
  Future<OverviewTrends> overviewTrends() async {
    await _s.latency();
    _requireSuper();
    final today = _today;
    final weeks = [
      for (var g = 7; g >= 0; g--)
        () {
          final start = today.subtract(Duration(days: 6 + 7 * g));
          return WeekCount(start, _stat('published', from: start, to: start.add(const Duration(days: 6))));
        }(),
    ];
    final monthStart = DateTime(today.year, today.month);
    final top = <TopOrganizer>[
      for (final o in _s.organizers)
        if (_stat('published', from: monthStart, organizer: o.id) > 0)
          TopOrganizer(id: o.id, name: o.name, published: _stat('published', from: monthStart, organizer: o.id)),
    ]..sort((a, b) => b.published != a.published ? b.published.compareTo(a.published) : a.name.compareTo(b.name));
    return OverviewTrends(weeks: weeks, topOrganizers: top.take(5).toList());
  }

  @override
  Future<List<SimpleOrganizer>> organizersWithoutAdmin() async {
    _requireSuper();
    final withAdmin = {
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.admin && a.profile.organizerId != null) a.profile.organizerId!,
    };
    return [
      for (final o in _s.organizers)
        if (o.isActive && !withAdmin.contains(o.id)) SimpleOrganizer(id: o.id, name: o.name, isClub: o.type == OrganizerType.club),
    ]..sort((a, b) => a.isClub != b.isClub ? (a.isClub ? -1 : 1) : a.name.compareTo(b.name));
  }

  @override
  Future<List<StaffMember>> suspendedAdmins() async {
    _requireSuper();
    return [
      for (final a in _s.accounts.values)
        if (a.profile.role == UserRole.admin && a.profile.suspended) _staff(a.profile),
    ]..sort((a, b) => a.fullName.compareTo(b.fullName));
  }

  @override
  Future<MonthlyReport> monthlyReport(DateTime month) async {
    await _s.latency();
    _requireSuper();
    final from = DateTime(month.year, month.month);
    final to = DateTime(month.year, month.month + 1).subtract(const Duration(days: 1));
    int t(String c, [String? org]) => _stat(c, from: from, to: to, organizer: org);
    final key = '${from.year}-${from.month.toString().padLeft(2, '0')}';
    var rs = 0, rc = 0;
    for (final MapEntry(key: k, :value) in _s.keptRatings.entries) {
      if (k.startsWith('$key|')) {
        rs += value.$1;
        rc += value.$2;
      }
    }
    final orgs = [
      for (final o in _s.organizers)
        if (t('published', o.id) + t('cancelled', o.id) + t('postponed', o.id) > 0)
          ReportRow(
            name: o.name,
            published: t('published', o.id),
            cancelled: t('cancelled', o.id),
            postponed: t('postponed', o.id),
            ratingSum: _s.keptRatings['$key|${o.id}']?.$1 ?? 0,
            ratingCount: _s.keptRatings['$key|${o.id}']?.$2 ?? 0,
          ),
    ]..sort((a, b) => b.published.compareTo(a.published));
    final byCat = <String, int>{};
    for (final e in _s.events.values) {
      if (e.publishedAt == null) continue;
      final d = DhakaTime.wall(e.publishedAt!);
      if (d.year == from.year && d.month == from.month) byCat[e.categoryName] = (byCat[e.categoryName] ?? 0) + 1;
    }
    return MonthlyReport(
      month: from,
      published: t('published'),
      cancelled: t('cancelled'),
      postponed: t('postponed'),
      messages: t('messages'),
      announcements: t('announcements'),
      reports: t('reports'),
      reportsClosed: t('reports_closed'),
      reportsDismissed: t('reports_dismissed'),
      reportsUnpublished: t('reports_unpublished'),
      ratingSum: rs,
      ratingCount: rc,
      byCategory: [
        for (final MapEntry(:key, :value) in (byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
          ReportRow(name: key, published: value),
      ],
      byOrganizer: orgs,
    );
  }

  @override
  Future<void> logMonthlyReport(DateTime month) async =>
      _logAction('monthly_report.created', Fmt.monthYear(month));

  @override
  Future<int> announcementAudience() async {
    _requireSuper();
    return _s.accounts.values.where((a) => !a.profile.suspended).length;
  }

  @override
  Future<void> sendAnnouncement({required String title, required String body, String? link}) async {
    await _s.latency();
    _requireSuper();
    final t = title.trim(), b = body.trim();
    if (t.length < 3 || t.length > 80) throw const AppException('Give a title of 3–80 characters.');
    if (b.length < 3 || b.length > 300) throw const AppException('Write a text of 3–300 characters.');
    final start = DhakaTime.startOfToday();
    if (_s.announcements.any((a) => !a.at.isBefore(start))) {
      throw const AppException('Only one announcement can be sent per day. Try again tomorrow.');
    }
    _s.announcements.add((title: t, body: b, link: link, at: DateTime.now().toUtc()));
    _s.count('announcements');
    _logAction('announcement.sent', t, {'body': b});
    _s.notices.announcement(t, b);
    _s.notify('notifications');
  }

  @override
  Future<Map<String, Object?>> appSettings() async {
    await _s.latency(150);
    return {..._s.config};
  }

  @override
  Future<void> updateAppSetting(String key, Object value) async {
    await _s.latency();
    _requireSuper();
    final spec = AppSettingsSpec.all.where((x) => x.key == key).firstOrNull;
    if (spec == null) throw const AppException("This setting can't be changed in the app.");
    if (spec.originalOnly && !_me.isOriginalSuperAdmin) {
      throw const AppException('Only the Original Super Admin can change the minimum app version.');
    }
    final problem = spec.problem('$value');
    if (problem != null) throw AppException(problem);
    final v = spec.kind == SettingKind.number ? int.parse('$value'.trim()) : '$value'.trim();
    final old = _s.config[key];
    if (old == v) return;
    _s.config[key] = v;
    _s.limits = AppLimits.fromConfig(_s.config);
    _logAction('settings.changed', key, {'key': key, 'old': old, 'new': v});
    _s.notify('config');
  }

  @override
  Future<UserLookup?> lookupUser(String email) async {
    await _s.latency();
    _requireSuper();
    final a = _s.accounts[Validators.normalizeEmail(email)];
    if (a == null) return null;
    final p = a.profile;
    return UserLookup(
      id: p.id,
      fullName: p.fullName,
      email: p.email,
      role: p.role,
      personType: p.personType,
      departmentOrOffice: p.isStaff ? p.departmentOrOffice : '',
      idNumber: p.idNumber,
      mobile: p.mobile,
      departmentId: p.departmentId,
      office: p.officeOrDepartment,
      designation: p.designation,
    );
  }

  Profile _newProfile(StaffInput i, UserRole role, {String? organizerId}) {
    final dep = _s.departments.where((d) => d.id == i.departmentId).firstOrNull;
    final org = _s.organizers.where((o) => o.id == organizerId).firstOrNull;
    return Profile(
      id: _s.newId('u'),
      role: role,
      personType: i.personType,
      fullName: i.fullName.trim(),
      email: Validators.normalizeEmail(i.email),
      mobile: i.mobile.trim(),
      idNumber: i.idNumber.trim(),
      departmentId: i.personType == PersonType.student ? dep?.id : null,
      departmentName: i.personType == PersonType.student ? dep?.name : null,
      officeOrDepartment: i.personType == PersonType.employee ? i.office?.trim() : null,
      designation: i.personType == PersonType.employee ? i.designation?.trim() : null,
      createdAt: DateTime.now().toUtc(),
      organizerId: org?.id,
      organizerName: org?.name,
      organizerType: org?.type,
    );
  }

  void _checkNew(StaffInput i) {
    final email = Validators.normalizeEmail(i.email);
    if (!Validators.isDiuEmail(email)) throw const AppException('Please use an official DIU email address.');
    if (_s.accounts.containsKey(email)) {
      throw const AppException('This email already has an account. Use "Promote existing account" instead.');
    }
    _checkId(i.idNumber);
  }

  /// CR-12.6.2 – IDs are unique among staff accounts (Users have none).
  void _checkId(String id, {String? exceptId}) {
    final v = id.trim().toLowerCase();
    final taken = _s.accounts.values.any((a) =>
        a.profile.id != exceptId &&
        a.profile.isStaff &&
        !a.profile.isOriginalSuperAdmin &&
        (a.profile.idNumber ?? '').toLowerCase() == v);
    if (taken) throw const AppException('This ID already belongs to another staff account.');
  }

  /// The staff details of [i] as profile columns (other type's fields empty).
  Map<String, dynamic> _staffColumns(StaffInput i) {
    final dep = _s.departments.where((d) => d.id == i.departmentId).firstOrNull;
    final student = i.personType == PersonType.student;
    return {
      'person_type': i.personType.db,
      'mobile': i.mobile.trim(),
      'id_number': i.idNumber.trim(),
      'department_id': student ? dep?.id : null,
      'department_name': student ? dep?.name : null,
      'office_or_department': student ? null : i.office?.trim(),
      'designation': student ? null : i.designation?.trim(),
    };
  }

  /// CR-12.3.2 – a role change back to User keeps only name and email.
  static const Map<String, dynamic> _noStaffDetails = {
    'person_type': null,
    'mobile': null,
    'id_number': null,
    'department_id': null,
    'department_name': null,
    'office_or_department': null,
    'designation': null,
  };

  @override
  Future<void> createAdmin(StaffInput input, {required String organizerId, required String password}) async {
    await _s.latency(600);
    _requireSuper();
    _checkNew(input);
    final p = _newProfile(input, UserRole.admin, organizerId: organizerId);
    _s.accounts[p.email] = DemoAccount(p, password);
    _logAction('admin.created', p.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> promoteToAdmin(String email, {required String organizerId, required StaffInput details}) async {
    await _s.latency();
    _requireSuper();
    final a = _s.accounts[Validators.normalizeEmail(email)];
    if (a == null) throw const AppException('No account exists for this email.');
    if (a.profile.role != UserRole.user) throw const AppException('This account is already an Admin or Super Admin.');
    if (a.profile.suspended) throw const AppException('This account is suspended. Reactivate it first.');
    _checkId(details.idNumber, exceptId: a.profile.id);
    final org = _s.organizers.firstWhere((o) => o.id == organizerId);
    a.profile = Profile.fromJson({
      ...a.profile.toJson(),
      ..._staffColumns(details),
      'role': 'admin',
      'organizer_id': org.id,
      'organizer_name': org.name,
      'organizer_type': org.type.db,
    });
    _logAction('admin.promoted', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> updateStaff(String profileId, StaffInput input, {String? organizerId}) async {
    await _s.latency();
    _requireSuper();
    final a = _account(profileId);
    if (a.profile.role == UserRole.superAdmin && !_me.isOriginalSuperAdmin && a.profile.id != _me.id) {
      throw const AppException('Only the Original Super Admin can edit other Super Admins.');
    }
    _checkId(input.idNumber, exceptId: a.profile.id);
    final org = organizerId == null ? null : _s.organizers.firstWhere((o) => o.id == organizerId);
    a.profile = Profile.fromJson({
      ...a.profile.toJson(),
      ..._staffColumns(input),
      'full_name': input.fullName.trim(),
      if (org != null) 'organizer_id': org.id,
      if (org != null) 'organizer_name': org.name,
      if (org != null) 'organizer_type': org.type.db,
    });
    _logAction('admin.updated', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> removeAdminRole(String profileId) async {
    await _s.latency();
    _requireSuper();
    final a = _account(profileId);
    a.profile = Profile.fromJson({
      ...a.profile.toJson(),
      ..._noStaffDetails,
      'role': 'user',
      'organizer_id': null,
      'organizer_name': null,
      'organizer_type': null,
    });
    _logAction('admin.role_removed', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> createSuperAdmin(StaffInput input, {required String password}) async {
    await _s.latency(600);
    _requireOriginal();
    _checkNew(input);
    final p = _newProfile(input, UserRole.superAdmin);
    _s.accounts[p.email] = DemoAccount(p, password);
    _logAction('super_admin.created', p.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> promoteToSuperAdmin(String email, {required StaffInput details}) async {
    await _s.latency();
    _requireOriginal();
    final a = _s.accounts[Validators.normalizeEmail(email)];
    if (a == null) throw const AppException('No account exists for this email.');
    if (a.profile.role == UserRole.superAdmin) throw const AppException('This account is already a Super Admin.');
    if (a.profile.suspended) throw const AppException('This account is suspended. Reactivate it first.');
    _checkId(details.idNumber, exceptId: a.profile.id);
    a.profile = Profile.fromJson({
      ...a.profile.toJson(),
      ..._staffColumns(details),
      'role': 'super_admin',
      'organizer_id': null,
      'organizer_name': null,
      'organizer_type': null,
    });
    _logAction('super_admin.promoted', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> removeSuperAdmin(String profileId) async {
    await _s.latency();
    _requireOriginal();
    final a = _account(profileId);
    if (a.profile.isOriginalSuperAdmin) throw const AppException('The Original Super Admin cannot be removed.');
    a.profile = Profile.fromJson({...a.profile.toJson(), ..._noStaffDetails, 'role': 'user'});
    _logAction('super_admin.removed', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> transferOriginal(String profileId) async {
    await _s.latency();
    _requireOriginal();
    final target = _account(profileId);
    if (target.profile.role != UserRole.superAdmin) throw const AppException('Choose another Super Admin.');
    final me = _s.accounts[_s.currentEmail]!;
    me.profile = me.profile.copyWith(isOriginalSuperAdmin: false);
    target.profile = target.profile.copyWith(isOriginalSuperAdmin: true);
    _logAction('original.transferred', target.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> setSuspended(String profileId, bool suspended) async {
    await _s.latency();
    _requireSuper();
    final a = _account(profileId);
    if (a.profile.isOriginalSuperAdmin) throw const AppException('The Original Super Admin cannot be suspended.');
    if (a.profile.role == UserRole.superAdmin && !_me.isOriginalSuperAdmin) {
      throw const AppException('Only the Original Super Admin can suspend Super Admins.');
    }
    a.profile = Profile.fromJson({...a.profile.toJson(), 'status': suspended ? 'suspended' : 'active'});
    _logAction(suspended ? 'account.suspended' : 'account.reactivated', a.profile.fullName);
    _s.notify('admins');
  }

  @override
  Future<void> deleteOrganizer(String organizerId, String confirmName) async {
    await _s.latency(600);
    _requireSuper();
    final o = _s.organizers.firstWhere((x) => x.id == organizerId);
    if (confirmName.trim() != o.name) throw const AppException('Type the organizer name exactly to confirm.');
    if (_s.activeEventCount(organizerId) > 0) {
      throw const AppException('This organizer still has active events. Cancel or delete them first.');
    }
    _s.events.removeWhere((_, e) => e.organizerId == organizerId);
    for (final a in _s.accounts.values) {
      if (a.profile.role == UserRole.admin && a.profile.organizerId == organizerId) {
        a.profile = Profile.fromJson({
          ...a.profile.toJson(),
          ..._noStaffDetails,
          'role': 'user',
          'organizer_id': null,
          'organizer_name': null,
          'organizer_type': null,
        });
      }
    }
    _s.organizers.removeWhere((x) => x.id == organizerId);
    _logAction('organizer.deleted', o.name);
    _s.notify('organizers');
  }
}
