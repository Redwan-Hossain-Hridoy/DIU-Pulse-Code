import '../../core/services/app_update.dart';
import '../models/organizer_page.dart';
import '../models/profile.dart';
import '../models/reference.dart';

/// Departments, organizers and categories (B3, B10).
abstract class ReferenceRepository {
  Future<ReferenceData> load();

  /// CR-01.1.3 / CR-08.1 – limits from App settings (defaults when offline).
  Future<AppLimits> limits();

  /// CR-25 – the update settings (null when they cannot be read).
  Future<UpdateConfig?> updateConfig();

  /// Organizers with admin and active-event counts (Super Admin Organizers tab).
  Future<List<Organizer>> organizerSummaries();

  Future<void> addOrganizer(String name, OrganizerType type);
  Future<void> addCategory(String name);

  /// CR-22.4.2 – drafts and upcoming events that would move to "Others".
  Future<int> categoryActiveEvents(String categoryId);

  /// R3.2 – events of a deleted category move to "Others".
  Future<void> deleteCategory(String categoryId);

  /// CR-03.5 – an organizer page (visible to everyone signed in).
  Future<OrganizerPage> organizerPage(String organizerId);

  /// CR-03.5.4 – admins of the organizer and Super Admins. A new logo is
  /// stored as a 512 × 512 WebP (at most 200 KB); the old file is deleted.
  Future<void> saveOrganizerProfile(String organizerId, OrganizerProfileInput input);

  /// CR-03.5.4.5 – name and type, Super Admins only.
  Future<void> renameOrganizer(String organizerId, String name, OrganizerType type);

  /// Public address of a stored logo.
  String logoUrl(String path);
}
