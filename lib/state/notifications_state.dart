import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors/app_exception.dart';
import '../core/services/push_service.dart';
import '../core/utils/haptics.dart';
import '../data/demo/demo_notification_repository.dart';
import '../data/models/notification.dart';
import '../data/models/profile.dart';
import '../data/repositories/notification_repository.dart';
import '../data/supabase/supabase_notification_repository.dart';
import 'app_state.dart';
import 'events_state.dart';
import 'providers.dart';
import 'session.dart';
import 'session_hooks.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) =>
    ref.watch(dataModeProvider) == DataMode.live
        ? SupabaseNotificationRepository(ref.watch(supabaseProvider))
        : DemoNotificationRepository(ref.watch(demoStoreProvider)));

// ── Touch haptics switch (spec 10) ──────────────────────────────────────

class HapticsSetting {
  HapticsSetting._();

  static const _key = 'haptics.enabled';

  /// Called once at start-up so the switch works before the network answers.
  static void load(SharedPreferences prefs) => Haptics.enabled = prefs.getBool(_key) ?? true;

  static Future<void> save(SharedPreferences prefs, bool on) async {
    Haptics.enabled = on;
    await prefs.setBool(_key, on);
  }
}

// ── Sign-in / sign-out hooks (spec 9.7) ─────────────────────────────────

bool _hooksRegistered = false;

/// Registers push registration with the session hooks (called from main).
void registerNotificationHooks() {
  if (_hooksRegistered) return;
  _hooksRegistered = true;
  SessionHooks.profileLoaded.add((ref, profile) async {
    // Never delay sign-in for this: it runs in the background.
    unawaited(_afterProfileLoaded(ref, profile));
  });
  SessionHooks.signingOut.add((ref) async {
    if (ref.read(dataModeProvider) != DataMode.live) return;
    await PushService.signingOut().timeout(const Duration(seconds: 12), onTimeout: () {});
  });
}

Future<void> _afterProfileLoaded(Ref ref, Profile profile) async {
  try {
    final repo = ref.read(notificationRepositoryProvider);
    final results = await Future.wait([repo.loadPrefs(), repo.loadFollows()]);
    final prefs = results[0] as NotificationPrefs;
    final follows = results[1] as Follows;
    await HapticsSetting.save(ref.read(sharedPrefsProvider), prefs.touchHaptics);
    if (ref.read(dataModeProvider) == DataMode.live) {
      await PushService.signedIn(repo, userId: profile.id, prefs: prefs, follows: follows);
    }
  } catch (_) {
    // Offline or not configured yet: tried again on the next start.
  }
}

// ── Inbox (Alerts tab) ──────────────────────────────────────────────────

/// Bumped when something new may be in the inbox: a push arrived, the app
/// came back to the foreground, or events changed.
final inboxVersionProvider = NotifierProvider<InboxVersion, int>(InboxVersion.new);

class InboxVersion extends Notifier<int> {
  @override
  int build() {
    ref.listen(eventsVersionProvider, (_, _) => bump());
    return 0;
  }

  void bump() => state++;
}

/// Unread counter for the Alerts tab badge.
/// Lives while the signed-in shell shows it, so a new session starts fresh.
final unreadCountProvider = NotifierProvider.autoDispose<UnreadCount, int>(UnreadCount.new);

class UnreadCount extends Notifier<int> {
  @override
  int build() {
    final me = ref.watch(currentProfileProvider)?.id;
    if (me == null) return 0;
    ref.listen(inboxVersionProvider, (_, _) => refresh());
    Future.microtask(refresh);
    return 0;
  }

  Future<void> refresh() async {
    try {
      final n = await ref.read(notificationRepositoryProvider).unreadCount();
      if (ref.mounted) state = n;
    } on AppException {
      // keep the last number when offline
    }
  }

  void set(int n) => state = n < 0 ? 0 : n;
}

class InboxState {
  const InboxState({this.items = const [], this.hasMore = true, this.loadingMore = false, this.offline = false});

  final List<InboxItem> items;
  final bool hasMore;
  final bool loadingMore;

  /// Showing the copy kept on the phone (spec 8.4).
  final bool offline;

  int get unread => items.where((i) => !i.isRead).length;

  InboxState copyWith({List<InboxItem>? items, bool? hasMore, bool? loadingMore, bool? offline}) => InboxState(
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        loadingMore: loadingMore ?? this.loadingMore,
        offline: offline ?? this.offline,
      );
}

final inboxProvider = AsyncNotifierProvider.autoDispose<InboxController, InboxState>(InboxController.new);

class InboxController extends AsyncNotifier<InboxState> {
  static const pageSize = 30;

  NotificationRepository get _repo => ref.read(notificationRepositoryProvider);

  @override
  Future<InboxState> build() async {
    ref.watch(currentProfileProvider.select((p) => p?.id));
    ref.listen(inboxVersionProvider, (_, _) => refresh());
    return _firstPage();
  }

  Future<InboxState> _firstPage() async {
    final cache = ref.read(localCacheProvider);
    try {
      final items = await _repo.inbox(limit: pageSize);
      unawaited(cache.writeJson('inbox', [for (final i in items) _toJson(i)]));
      return InboxState(items: items, hasMore: items.length == pageSize);
    } on AppException catch (e) {
      final raw = cache.readJson('inbox');
      if (e.offline && raw is List) {
        final items = [for (final r in raw) InboxItem.fromJson(Map<String, dynamic>.from(r as Map))];
        return InboxState(items: items, hasMore: false, offline: true);
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _toJson(InboxItem i) => {
        'id': i.id,
        'type': i.type.db,
        'title': i.title,
        'body': i.body,
        'event_id': i.eventId,
        'data': i.data,
        'created_at': i.createdAt.toIso8601String(),
        'is_read': i.isRead,
      };

  /// Pull-to-refresh and background refreshes keep the list on screen.
  Future<void> refresh() async {
    try {
      final next = await _firstPage();
      if (ref.mounted) state = AsyncData(next);
    } catch (e, st) {
      if (ref.mounted && state.value == null) state = AsyncError(e, st);
    }
  }

  Future<void> loadMore() async {
    final s = state.value;
    if (s == null || s.loadingMore || !s.hasMore || s.items.isEmpty) return;
    state = AsyncData(s.copyWith(loadingMore: true));
    try {
      final more = await _repo.inbox(limit: pageSize, before: s.items.last.createdAt);
      final seen = {for (final i in s.items) i.id};
      state = AsyncData(s.copyWith(
        items: [...s.items, ...more.where((i) => !seen.contains(i.id))],
        hasMore: more.length == pageSize,
        loadingMore: false,
      ));
    } on AppException {
      state = AsyncData(s.copyWith(loadingMore: false, hasMore: false));
    }
  }

  void _setRead(bool Function(InboxItem i) which) {
    final s = state.value;
    if (s == null) return;
    state = AsyncData(s.copyWith(items: [for (final i in s.items) which(i) ? i.copyWith(isRead: true) : i]));
  }

  /// Marks one item read (optimistic; the badge follows at once).
  Future<void> markRead(String id) async {
    final s = state.value;
    final wasUnread = s?.items.any((i) => i.id == id && !i.isRead) ?? true;
    _setRead((i) => i.id == id);
    if (wasUnread) {
      final badge = ref.read(unreadCountProvider.notifier);
      badge.set(ref.read(unreadCountProvider) - 1);
    }
    try {
      await _repo.markRead([id]);
    } on AppException {
      // The next refresh shows the true state.
    }
    unawaited(ref.read(unreadCountProvider.notifier).refresh());
  }

  Future<void> markAllRead() async {
    final before = state.value;
    _setRead((_) => true);
    ref.read(unreadCountProvider.notifier).set(0);
    try {
      await _repo.markAllRead();
    } on AppException {
      if (before != null) state = AsyncData(before);
      unawaited(ref.read(unreadCountProvider.notifier).refresh());
      rethrow;
    }
  }

  /// CR-18.3.2 – marks the selected alerts read.
  Future<void> markSelectedRead(Set<String> ids) async {
    if (ids.isEmpty) return;
    final unread = state.value?.items.where((i) => ids.contains(i.id) && !i.isRead).length ?? 0;
    _setRead((i) => ids.contains(i.id));
    final badge = ref.read(unreadCountProvider.notifier);
    badge.set(ref.read(unreadCountProvider) - unread);
    try {
      await _repo.markRead(ids.toList());
    } on AppException {
      // The next refresh shows the true state.
    }
    unawaited(badge.refresh());
  }

  /// CR-18.3.1 / 18.3.2 – removes alerts at once (the badge follows at once,
  /// CR-18.3.6); returns the removed items so they can be put back by Undo.
  Future<List<InboxItem>> delete(Set<String> ids) async {
    final s = state.value;
    if (s == null || ids.isEmpty) return const [];
    final removed = [for (final i in s.items) if (ids.contains(i.id)) i];
    state = AsyncData(s.copyWith(items: [for (final i in s.items) if (!ids.contains(i.id)) i]));
    final badge = ref.read(unreadCountProvider.notifier);
    badge.set(ref.read(unreadCountProvider) - removed.where((i) => !i.isRead).length);
    try {
      await _repo.deleteAlerts(ids.toList());
    } on AppException {
      if (ref.mounted) state = AsyncData(s);
      unawaited(badge.refresh());
      rethrow;
    }
    unawaited(_saveCopy());
    return removed;
  }

  /// Undo of [delete] (5-second snack bar).
  Future<void> undoDelete(List<InboxItem> removed) async {
    if (removed.isEmpty) return;
    final s = state.value ?? const InboxState();
    final seen = {for (final i in s.items) i.id};
    final merged = [...s.items, ...removed.where((i) => !seen.contains(i.id))]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = AsyncData(s.copyWith(items: merged));
    final badge = ref.read(unreadCountProvider.notifier);
    badge.set(ref.read(unreadCountProvider) + removed.where((i) => !i.isRead).length);
    try {
      await _repo.restoreAlerts([for (final i in removed) i.id]);
    } on AppException {
      // The next refresh shows the true state.
    }
    unawaited(badge.refresh());
    unawaited(_saveCopy());
  }

  /// CR-18.3.3 – Clear all (on every phone of this person).
  Future<void> clearAll() async {
    final before = state.value;
    state = AsyncData((before ?? const InboxState()).copyWith(items: const [], hasMore: false));
    ref.read(unreadCountProvider.notifier).set(0);
    try {
      await _repo.clearAll();
    } on AppException {
      if (before != null && ref.mounted) state = AsyncData(before);
      unawaited(ref.read(unreadCountProvider.notifier).refresh());
      rethrow;
    }
    unawaited(_saveCopy());
  }

  /// Keeps the offline copy in step with deletions.
  Future<void> _saveCopy() async {
    final items = state.value?.items ?? const <InboxItem>[];
    await ref.read(localCacheProvider).writeJson('inbox', [for (final i in items.take(pageSize)) _toJson(i)]);
  }
}

/// Marks an item read when it was opened from a push (no list needed).
Future<void> markNotificationRead(WidgetRef ref, String id) async {
  if (ref.exists(inboxProvider) && ref.read(inboxProvider).hasValue) {
    await ref.read(inboxProvider.notifier).markRead(id);
    return;
  }
  try {
    await ref.read(notificationRepositoryProvider).markRead([id]);
  } on AppException {
    return;
  }
  await ref.read(unreadCountProvider.notifier).refresh();
}

// ── Notification settings ───────────────────────────────────────────────

class NotificationSettings {
  const NotificationSettings({required this.prefs, required this.follows});

  final NotificationPrefs prefs;
  final Follows follows;

  NotificationSettings copyWith({NotificationPrefs? prefs, Follows? follows}) =>
      NotificationSettings(prefs: prefs ?? this.prefs, follows: follows ?? this.follows);
}

final notificationSettingsProvider = AsyncNotifierProvider.autoDispose<NotificationSettingsController,
    NotificationSettings>(NotificationSettingsController.new);

class NotificationSettingsController extends AsyncNotifier<NotificationSettings> {
  NotificationRepository get _repo => ref.read(notificationRepositoryProvider);

  @override
  Future<NotificationSettings> build() async {
    ref.watch(currentProfileProvider.select((p) => p?.id));
    final results = await Future.wait([_repo.loadPrefs(), _repo.loadFollows()]);
    return NotificationSettings(prefs: results[0] as NotificationPrefs, follows: results[1] as Follows);
  }

  /// Saves at once (optimistic); on failure the old value comes back.
  Future<void> updatePrefs(NotificationPrefs next) async {
    final before = state.value;
    if (before == null || before.prefs == next) return;
    final updated = before.copyWith(prefs: next);
    state = AsyncData(updated);
    try {
      await _repo.savePrefs(next);
      await _applied(updated);
    } on AppException {
      state = AsyncData(before);
      rethrow;
    }
  }

  Future<void> updateFollows(Follows next) async {
    final before = state.value;
    if (before == null) return;
    final updated = before.copyWith(follows: next);
    state = AsyncData(updated);
    try {
      await _repo.saveFollows(before: before.follows, after: next);
      await _applied(updated);
    } on AppException {
      state = AsyncData(before);
      rethrow;
    }
  }

  /// Side effects of a saved change: haptics switch, push topics, and the
  /// Alerts list (which depends on follows and the new-events switch).
  Future<void> _applied(NotificationSettings s) async {
    await HapticsSetting.save(ref.read(sharedPrefsProvider), s.prefs.touchHaptics);
    if (ref.read(dataModeProvider) == DataMode.live) {
      unawaited(PushService.syncTopics(s.prefs, s.follows).catchError((_) {}));
    }
    ref.read(inboxVersionProvider.notifier).bump();
  }
}
