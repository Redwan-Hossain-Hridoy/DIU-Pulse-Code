import '../models/admin.dart';
import '../models/engagement.dart';

/// Admin and Super Admin management (spec 4.8). Changes go through the
/// `admin-accounts` Edge Function, which checks the caller's role and
/// writes the Activity Log.
abstract class AdminRepository {
  /// Admin: names of the admins of their own organizer.
  Future<List<CoAdmin>> myOrganizerAdmins();

  /// Super Admin: full details of one organizer's admins.
  Future<List<StaffMember>> organizerAdmins(String organizerId);

  /// Super Admin: every Super Admin.
  Future<List<StaffMember>> superAdmins();

  Future<OverviewStats> overviewStats();

  /// CR-21 – Super Admins for Admins (Original first, then A–Z).
  Future<List<SuperAdminContact>> superAdminContacts();

  /// CR-21.4 – the signed-in Super Admin's own switch.
  Future<bool> showMyMobileToAdmins();
  Future<void> setShowMyMobileToAdmins(bool show);

  /// CR-23 – data of the staff directory PDF (Super Admins; logged).
  Future<List<DirectoryRow>> staffDirectory();

  /// CR-08.4.4 – photo storage use (Super Admins).
  Future<StorageUse> photoStorage();

  /// CR-05.6 – newest first, filtered by type, person, dates and text.
  Future<List<ActivityEntry>> activityLog({int limit = 50, int? beforeId, ActivityFilter filter = const ActivityFilter()});

  /// People who appear in the log (for the person filter).
  Future<List<ActivityPerson>> activityPeople();

  /// CR-05.6.2 – the export is recorded in the log.
  Future<void> logActivityExport(int rows, ActivityFilter filter);

  // ── Phase 3 Overview, announcements, report, settings (CR-05) ───────
  Future<NeedsAttention> needsAttention();
  Future<OverviewTrends> overviewTrends();
  Future<List<SimpleOrganizer>> organizersWithoutAdmin();

  /// CR-05.1.3 "Suspended Admins".
  Future<List<StaffMember>> suspendedAdmins();

  /// CR-05.4 – numbers of one month (any day of it).
  Future<MonthlyReport> monthlyReport(DateTime month);
  Future<void> logMonthlyReport(DateTime month);

  /// CR-05.3 – "This will notify all N people"; one per day.
  Future<int> announcementAudience();
  Future<void> sendAnnouncement({required String title, required String body, String? link});

  /// CR-05.5 – every app_config value, and a change with its checks.
  Future<Map<String, Object?>> appSettings();
  Future<void> updateAppSetting(String key, Object value);

  /// Finds an existing account by email (for "promote existing User").
  Future<UserLookup?> lookupUser(String email);

  Future<void> createAdmin(StaffInput input, {required String organizerId, required String password});
  /// CR-12.3.1 – a User becomes an Admin only with complete staff details.
  Future<void> promoteToAdmin(String email, {required String organizerId, required StaffInput details});
  Future<void> updateStaff(String profileId, StaffInput input, {String? organizerId});
  Future<void> removeAdminRole(String profileId);

  /// Original Super Admin only (R2.9).
  Future<void> createSuperAdmin(StaffInput input, {required String password});
  Future<void> promoteToSuperAdmin(String email, {required StaffInput details});
  Future<void> removeSuperAdmin(String profileId);
  Future<void> transferOriginal(String profileId);

  Future<void> setSuspended(String profileId, bool suspended);

  /// R3.3 – typed name confirmation; blocked while active events exist.
  Future<void> deleteOrganizer(String organizerId, String confirmName);
}
