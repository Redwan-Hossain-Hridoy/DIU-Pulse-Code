import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../models/notification.dart';
import '../repositories/notification_repository.dart';
import 'guard.dart';

class SupabaseNotificationRepository implements NotificationRepository {
  SupabaseNotificationRepository(this._db);

  final SupabaseClient _db;

  String get _uid {
    final id = _db.auth.currentUser?.id;
    if (id == null) throw const AppException('Please sign in again.');
    return id;
  }

  @override
  Future<List<InboxItem>> inbox({int limit = 30, DateTime? before}) => guardRead(() async {
        final rows = await _db.rpc('my_inbox', params: {
          'p_limit': limit,
          'p_before': before?.toUtc().toIso8601String(),
        }) as List<dynamic>;
        return [for (final r in rows) InboxItem.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<int> unreadCount() => guardRead(() async {
        final n = await _db.rpc('unread_count');
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<void> markRead(List<String> ids) => guard(() async {
        if (ids.isEmpty) return;
        await _db.rpc('mark_read', params: {'p_ids': ids});
      });

  @override
  Future<void> markAllRead() => guard(() => _db.rpc('mark_all_read'));

  @override
  Future<void> deleteAlerts(List<String> ids) => guard(() async {
        if (ids.isEmpty) return;
        await _db.rpc('delete_notifications', params: {'p_ids': ids});
      });

  @override
  Future<void> restoreAlerts(List<String> ids) => guard(() async {
        if (ids.isEmpty) return;
        await _db.rpc('restore_notifications', params: {'p_ids': ids});
      });

  @override
  Future<void> clearAll() => guard(() => _db.rpc('clear_all_notifications'));

  @override
  Future<NotificationPrefs> loadPrefs() => guardRead(() async {
        final row = await _db.from('notification_preferences').select().eq('user_id', _uid).maybeSingle();
        return row == null ? NotificationPrefs.defaults : NotificationPrefs.fromJson(row);
      });

  @override
  Future<void> savePrefs(NotificationPrefs prefs) => guard(() async {
        await _db.from('notification_preferences').upsert({...prefs.toJson(), 'user_id': _uid});
      });

  @override
  Future<Follows> loadFollows() => guardRead(() async {
        final uid = _uid;
        final results = await Future.wait([
          _db.from('followed_organizers').select('organizer_id').eq('user_id', uid),
          _db.from('followed_categories').select('category_id').eq('user_id', uid),
        ]);
        return Follows(
          organizers: {for (final r in results[0]) r['organizer_id'] as String},
          categories: {for (final r in results[1]) r['category_id'] as String},
        );
      });

  @override
  Future<void> saveFollows({required Follows before, required Follows after}) => guard(() async {
        final uid = _uid;
        final addOrg = after.organizers.difference(before.organizers);
        final dropOrg = before.organizers.difference(after.organizers);
        final addCat = after.categories.difference(before.categories);
        final dropCat = before.categories.difference(after.categories);
        if (dropOrg.isNotEmpty) {
          await _db.from('followed_organizers').delete().eq('user_id', uid).inFilter('organizer_id', dropOrg.toList());
        }
        if (dropCat.isNotEmpty) {
          await _db.from('followed_categories').delete().eq('user_id', uid).inFilter('category_id', dropCat.toList());
        }
        if (addOrg.isNotEmpty) {
          await _db.from('followed_organizers').upsert(
            [for (final o in addOrg) {'user_id': uid, 'organizer_id': o}],
            ignoreDuplicates: true,
          );
        }
        if (addCat.isNotEmpty) {
          await _db.from('followed_categories').upsert(
            [for (final c in addCat) {'user_id': uid, 'category_id': c}],
            ignoreDuplicates: true,
          );
        }
      });

  @override
  Future<void> registerDevice(String token, String appVersion) => guard(() => _db.rpc(
        'register_device_token',
        params: {'p_token': token, 'p_app_version': appVersion},
      ));

  @override
  Future<void> unregisterDevice(String token) =>
      guard(() => _db.rpc('unregister_device_token', params: {'p_token': token}), timeout: const Duration(seconds: 6));
}
