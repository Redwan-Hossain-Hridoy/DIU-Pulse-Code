import '../../core/errors/app_exception.dart';
import '../models/notification.dart';
import '../models/profile.dart';
import '../repositories/notification_repository.dart';
import 'demo_store.dart';

/// Alerts and notification settings on demo data. Push messages are not
/// sent in demo mode; the inbox still fills when demo accounts change events.
class DemoNotificationRepository implements NotificationRepository {
  DemoNotificationRepository(this._s);

  final DemoStore _s;

  Profile get _me {
    final p = _s.currentProfile;
    if (p == null) throw const AppException('Please sign in again.');
    return p;
  }

  @override
  Future<List<InboxItem>> inbox({int limit = 30, DateTime? before}) async {
    await _s.latency(300);
    final me = _me;
    return [
      for (final n in _s.notices.visibleTo(me))
        if (before == null || n.createdAt.isBefore(before))
          InboxItem(
            id: n.id,
            type: n.type,
            title: n.title,
            body: n.body,
            eventId: n.eventId != null && _s.events.containsKey(n.eventId) ? n.eventId : null,
            createdAt: n.createdAt,
            isRead: n.readBy.contains(me.id),
          ),
    ].take(limit).toList();
  }

  @override
  Future<int> unreadCount() async {
    final me = _s.currentProfile;
    if (me == null) return 0;
    return _s.notices.visibleTo(me).where((n) => !n.readBy.contains(me.id)).take(100).length;
  }

  @override
  Future<void> markRead(List<String> ids) async {
    final me = _me;
    for (final n in _s.notices.items) {
      if (ids.contains(n.id)) n.readBy.add(me.id);
    }
  }

  @override
  Future<void> markAllRead() async {
    await _s.latency(200);
    final me = _me;
    for (final n in _s.notices.visibleTo(me)) {
      n.readBy.add(me.id);
    }
  }

  @override
  Future<void> deleteAlerts(List<String> ids) async {
    await _s.latency(150);
    final me = _me;
    for (final n in _s.notices.items) {
      if (ids.contains(n.id)) n.dismissedBy.add(me.id);
    }
  }

  @override
  Future<void> restoreAlerts(List<String> ids) async {
    await _s.latency(100);
    final me = _me;
    for (final n in _s.notices.items) {
      if (ids.contains(n.id)) n.dismissedBy.remove(me.id);
    }
  }

  @override
  Future<void> clearAll() async {
    await _s.latency(200);
    final me = _me;
    for (final n in _s.notices.visibleTo(me)) {
      n.dismissedBy.add(me.id);
    }
  }

  @override
  Future<NotificationPrefs> loadPrefs() async {
    await _s.latency(200);
    return _s.notices.prefs[_me.id] ?? NotificationPrefs.defaults;
  }

  @override
  Future<void> savePrefs(NotificationPrefs prefs) async {
    await _s.latency(150);
    _s.notices.prefs[_me.id] = prefs;
  }

  @override
  Future<Follows> loadFollows() async => _s.notices.follows[_me.id] ?? Follows.none;

  @override
  Future<void> saveFollows({required Follows before, required Follows after}) async {
    await _s.latency(150);
    _s.notices.follows[_me.id] = after;
  }

  @override
  Future<void> registerDevice(String token, String appVersion) async {}

  @override
  Future<void> unregisterDevice(String token) async {}
}
