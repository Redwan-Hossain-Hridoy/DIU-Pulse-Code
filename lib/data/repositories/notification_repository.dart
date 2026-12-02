import '../models/notification.dart';

/// Alerts inbox, notification settings, follows and this phone's push
/// registration (spec 9.7, 9.9).
abstract class NotificationRepository {
  /// Newest first; [before] loads the next page.
  Future<List<InboxItem>> inbox({int limit = 30, DateTime? before});
  Future<int> unreadCount();
  Future<void> markRead(List<String> ids);
  Future<void> markAllRead();

  /// CR-18.3 – removes alerts from this person's list only (stored on the
  /// server, so they stay deleted on every phone).
  Future<void> deleteAlerts(List<String> ids);

  /// Undo of [deleteAlerts] (5-second snack bar).
  Future<void> restoreAlerts(List<String> ids);

  /// CR-18.3.3 – Clear all.
  Future<void> clearAll();

  Future<NotificationPrefs> loadPrefs();
  Future<void> savePrefs(NotificationPrefs prefs);

  Future<Follows> loadFollows();

  /// Saves the difference between [before] and [after].
  Future<void> saveFollows({required Follows before, required Follows after});

  /// Spec 9.7 – upserts this phone's FCM token for the signed-in person.
  Future<void> registerDevice(String token, String appVersion);
  Future<void> unregisterDevice(String token);
}
