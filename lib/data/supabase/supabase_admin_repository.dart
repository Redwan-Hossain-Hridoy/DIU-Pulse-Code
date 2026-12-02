import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../models/admin.dart';
import '../models/engagement.dart';
import '../repositories/admin_repository.dart';
import 'guard.dart';

class SupabaseAdminRepository implements AdminRepository {
  SupabaseAdminRepository(this._db);

  final SupabaseClient _db;

  /// Calls the admin-accounts Edge Function. It returns `{ok: true, ...}`
  /// or `{error: "message for the user"}` with a 4xx status.
  Future<Map<String, dynamic>> _call(String action, Map<String, dynamic> body) => guard(() async {
        final res = await _db.functions.invoke('admin-accounts', body: {'action': action, ...body});
        final data = res.data;
        if (data is Map && data['error'] is String) throw AppException(data['error'] as String);
        return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
      }, timeout: const Duration(seconds: 40));

  @override
  Future<List<CoAdmin>> myOrganizerAdmins() => guardRead(() async {
        final rows = await _db.rpc('my_organizer_admins') as List;
        return [for (final r in rows) CoAdmin.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<List<StaffMember>> organizerAdmins(String organizerId) => guardRead(() async {
        final rows = await _db.rpc('organizer_admins_detail', params: {'p_organizer_id': organizerId}) as List;
        return [
          for (final r in rows) StaffMember.fromJson({...Map<String, dynamic>.from(r as Map), 'role': 'admin'}),
        ];
      });

  @override
  Future<List<StaffMember>> superAdmins() => guardRead(() async {
        final rows = await _db
            .from('profiles')
            .select('id, role, full_name, person_type, email, mobile, id_number, department_id, '
                'office_or_department, designation, status, is_original_super_admin, created_at, departments(name)')
            .eq('role', 'super_admin')
            .order('is_original_super_admin', ascending: false)
            .order('full_name');
        return [for (final r in rows) StaffMember.fromJson(r)];
      });

  @override
  Future<OverviewStats> overviewStats() => guardRead(() async {
        final res = await _db.rpc('overview_stats');
        return OverviewStats.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<List<SuperAdminContact>> superAdminContacts() => guardRead(() async {
        final rows = await _db.rpc('super_admin_contacts') as List;
        return [for (final r in rows) SuperAdminContact.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<bool> showMyMobileToAdmins() => guardRead(() async {
        final row = await _db
            .from('profiles')
            .select('show_mobile_to_admins')
            .eq('id', _db.auth.currentUser!.id)
            .single();
        return (row['show_mobile_to_admins'] ?? true) as bool;
      });

  @override
  Future<void> setShowMyMobileToAdmins(bool show) => guard(() async {
        await _db.rpc('set_show_mobile_to_admins', params: {'p_show': show});
      });

  @override
  Future<List<DirectoryRow>> staffDirectory() => guard(() async {
        final rows = await _db.rpc('staff_directory') as List;
        return [for (final r in rows) DirectoryRow.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<StorageUse> photoStorage() => guardRead(() async {
        final rows = await _db.rpc('photo_storage_used') as List;
        final r = rows.isEmpty ? const <String, dynamic>{} : Map<String, dynamic>.from(rows.first as Map);
        return StorageUse(
          usedBytes: ((r['used_bytes'] ?? 0) as num).toInt(),
          quotaMb: ((r['quota_mb'] ?? 1024) as num).toInt(),
        );
      });

  @override
  Future<List<ActivityEntry>> activityLog({int limit = 50, int? beforeId, ActivityFilter filter = const ActivityFilter()}) =>
      guardRead(() async {
        final rows = await _db.rpc('activity_log_search', params: {
          'p_type': filter.type?.db,
          'p_actor': filter.actorId,
          'p_from': filter.from?.toIso8601String().substring(0, 10),
          'p_to': filter.to?.toIso8601String().substring(0, 10),
          'p_query': filter.query.trim().isEmpty ? null : filter.query.trim(),
          'p_before': beforeId,
          'p_limit': limit,
        }) as List;
        return [for (final r in rows) ActivityEntry.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<List<ActivityPerson>> activityPeople() => guardRead(() async {
        final rows = await _db.rpc('activity_log_people') as List;
        final out = [
          for (final r in rows)
            if ((r as Map)['actor_id'] != null) ActivityPerson(r['actor_id'] as String, (r['actor_name'] ?? '') as String),
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return out;
      });

  @override
  Future<void> logActivityExport(int rows, ActivityFilter filter) =>
      guard(() => _db.rpc('log_activity_export', params: {'p_rows': rows, 'p_filters': filter.toJson()}));

  @override
  Future<NeedsAttention> needsAttention() => guardRead(() async =>
      NeedsAttention.fromJson(Map<String, dynamic>.from(await _db.rpc('needs_attention') as Map)));

  @override
  Future<OverviewTrends> overviewTrends() => guardRead(() async =>
      OverviewTrends.fromJson(Map<String, dynamic>.from(await _db.rpc('overview_trends') as Map)));

  @override
  Future<List<SimpleOrganizer>> organizersWithoutAdmin() => guardRead(() async {
        final rows = await _db.rpc('organizers_without_admin') as List;
        return [
          for (final r in rows)
            SimpleOrganizer(id: (r as Map)['id'] as String, name: r['name'] as String, isClub: r['type'] == 'club'),
        ];
      });

  @override
  Future<List<StaffMember>> suspendedAdmins() => guardRead(() async {
        final rows = await _db
            .from('profiles')
            .select('id, role, full_name, person_type, email, mobile, id_number, department_id, '
                'office_or_department, designation, status, is_original_super_admin, created_at, departments(name)')
            .eq('role', 'admin')
            .eq('status', 'suspended')
            .order('full_name');
        return [for (final r in rows) StaffMember.fromJson(r)];
      });

  @override
  Future<MonthlyReport> monthlyReport(DateTime month) => guardRead(() async => MonthlyReport.fromJson(
      Map<String, dynamic>.from(await _db.rpc('monthly_report', params: {'p_month': _day(month)}) as Map)));

  @override
  Future<void> logMonthlyReport(DateTime month) =>
      guard(() => _db.rpc('log_report_export', params: {'p_month': _day(month)}));

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<int> announcementAudience() =>
      guardRead(() async => ((await _db.rpc('announcement_audience')) as num).toInt());

  @override
  Future<void> sendAnnouncement({required String title, required String body, String? link}) => guard(
      () => _db.rpc('send_announcement', params: {'p_title': title.trim(), 'p_body': body.trim(), 'p_link': link}));

  @override
  Future<Map<String, Object?>> appSettings() => guardRead(() async {
        final rows = await _db.from('app_config').select('key, value');
        return {for (final r in rows) r['key'] as String: r['value']};
      });

  @override
  Future<void> updateAppSetting(String key, Object value) =>
      guard(() => _db.rpc('update_app_setting', params: {'p_key': key, 'p_value': value}));

  @override
  Future<UserLookup?> lookupUser(String email) async {
    final res = await _call('lookup_user', {'email': email.trim().toLowerCase()});
    final user = res['user'];
    return user is Map ? UserLookup.fromJson(Map<String, dynamic>.from(user)) : null;
  }

  @override
  Future<void> createAdmin(StaffInput input, {required String organizerId, required String password}) =>
      _call('create_admin', {...input.toJson(), 'organizer_id': organizerId, 'password': password});

  @override
  Future<void> promoteToAdmin(String email, {required String organizerId, required StaffInput details}) =>
      _call('promote_user', {...details.toJson(), 'email': email.trim().toLowerCase(), 'organizer_id': organizerId});

  @override
  Future<void> updateStaff(String profileId, StaffInput input, {String? organizerId}) =>
      _call('update_staff', {...input.toJson(), 'profile_id': profileId, 'organizer_id': organizerId});

  @override
  Future<void> removeAdminRole(String profileId) => _call('remove_admin', {'profile_id': profileId});

  @override
  Future<void> createSuperAdmin(StaffInput input, {required String password}) =>
      _call('create_super_admin', {...input.toJson(), 'password': password});

  @override
  Future<void> promoteToSuperAdmin(String email, {required StaffInput details}) =>
      _call('promote_super_admin', {...details.toJson(), 'email': email.trim().toLowerCase()});

  @override
  Future<void> removeSuperAdmin(String profileId) => _call('remove_super_admin', {'profile_id': profileId});

  @override
  Future<void> transferOriginal(String profileId) => _call('transfer_original', {'profile_id': profileId});

  @override
  Future<void> setSuspended(String profileId, bool suspended) =>
      _call('set_status', {'profile_id': profileId, 'status': suspended ? 'suspended' : 'active'});

  @override
  Future<void> deleteOrganizer(String organizerId, String confirmName) =>
      _call('delete_organizer', {'organizer_id': organizerId, 'confirm_name': confirmName});
}
