import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/notification.dart';
import '../../data/repositories/notification_repository.dart';
import '../../firebase_options.dart';
import '../config/env.dart';

/// A notification the person tapped (spec 9.10).
class PushTap {
  const PushTap({this.eventId, this.notificationId, this.type});

  final String? eventId;
  final String? notificationId;
  final String? type;

  static PushTap fromData(Map<String, dynamic> d) {
    String? s(String k) {
      final v = d[k]?.toString() ?? '';
      return v.isEmpty ? null : v;
    }

    return PushTap(eventId: s('event_id'), notificationId: s('notification_id'), type: s('type'));
  }
}

/// What the phone needs to decide about new-event messages while the app
/// is closed (spec 9.4): the person's settings and followed organizers.
class PushSnapshot {
  const PushSnapshot({required this.userId, required this.prefs, required this.followedOrganizers});

  final String userId;
  final NotificationPrefs prefs;
  final Set<String> followedOrganizers;

  static const _key = 'push.snapshot';

  // SharedPreferencesAsync reads straight from storage, so the background
  // isolate always sees what the app last wrote.
  static final _store = SharedPreferencesAsync();

  Future<void> save() => _store.setString(
        _key,
        jsonEncode({'user': userId, 'prefs': prefs.toJson(), 'orgs': followedOrganizers.toList()}),
      );

  static Future<PushSnapshot?> read() async {
    try {
      final raw = await _store.getString(_key);
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return PushSnapshot(
        userId: j['user'] as String,
        prefs: NotificationPrefs.fromJson(Map<String, dynamic>.from(j['prefs'] as Map)),
        followedOrganizers: {...(j['orgs'] as List).cast<String>()},
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() => _store.remove(_key);
}

/// FCM messages arriving while the app is closed or in the background
/// (spec 9.4). Android shows notification messages itself; data-only
/// new-event messages are checked against the person's settings here.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  if (message.notification != null) return;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
    await PushService.initLocal(background: true);
    await PushService.showDataMessage(message.data);
  } catch (e) {
    debugPrint('Background message failed: $e');
  }
}

/// Push notifications on the phone (spec 9.2–9.10): channels, token
/// registration, topic subscriptions, showing and opening notifications.
class PushService {
  PushService._();

  static final _local = FlutterLocalNotificationsPlugin();
  static bool _localReady = false;
  static bool _started = false;
  static const _system = MethodChannel('diu_pulse/system');

  /// A tapped notification waiting for the signed-in screens to open it.
  static final pendingOpen = ValueNotifier<PushTap?>(null);

  /// Messages received while the app is open (type + data) – the Alerts
  /// badge and inbox refresh on these.
  static final _foreground = StreamController<Map<String, dynamic>>.broadcast();
  static Stream<Map<String, dynamic>> get foregroundMessages => _foreground.stream;

  static NotificationRepository? _repo;
  static String? _userId;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;

  static bool get firebaseReady => Firebase.apps.isNotEmpty;

  // ── Channels (spec 9.5) ──────────────────────────────────────────────
  // Android fixes a channel's vibration when it is created, so every kind
  // exists twice: "_v" vibrates, "_q" is quiet.

  static const _kinds = <(String, String, String, Importance)>[
    ('new_events', 'New events', 'New events from organizers and categories you follow', Importance.defaultImportance),
    ('updates', 'Event updates & cancellations', 'Changes to events you marked Interested', Importance.high),
    ('reminders', 'Reminders', 'Reminders 1 day and 1 hour before events you marked Interested', Importance.high),
    ('admin', 'Organizer & admin alerts', 'Co-admin changes, reports and account changes', Importance.defaultImportance),
    // CR-05.3.2 / CR-17.3 – new channel.
    ('announcements', 'University announcements', 'Announcements from the DIU Pulse Super Admins', Importance.high),
  ];

  static List<AndroidNotificationChannel> get channels => [
        for (final (id, name, description, importance) in _kinds) ...[
          AndroidNotificationChannel('${id}_v', '$name (vibrate)',
              description: description, importance: importance, enableVibration: true),
          AndroidNotificationChannel('${id}_q', '$name (quiet)',
              description: description, importance: importance, enableVibration: false),
        ],
      ];

  static Future<void> initLocal({bool background = false}) async {
    if (_localReady) return;
    await _local.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_pulse')),
      onDidReceiveNotificationResponse: background ? null : _onLocalTap,
    );
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final c in channels) {
      await android?.createNotificationChannel(c);
    }
    _localReady = true;
  }

  /// Start-up step (spec 15.1, live mode): channels, message listeners and
  /// the notification that opened the app, if any.
  static Future<void> start() async {
    if (_started) return;
    _started = true;
    await initLocal();
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) _openPayload(launch!.notificationResponse?.payload);
    if (!firebaseReady) return;
    FirebaseMessaging.onMessage.listen(_onForeground);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => pendingOpen.value = PushTap.fromData(m.data));
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) pendingOpen.value = PushTap.fromData(initial.data);
  }

  static void _onLocalTap(NotificationResponse r) => _openPayload(r.payload);

  static void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      pendingOpen.value = PushTap.fromData(Map<String, dynamic>.from(jsonDecode(payload) as Map));
    } catch (_) {}
  }

  static Future<void> _onForeground(RemoteMessage m) async {
    _foreground.add(m.data);
    final n = m.notification;
    if (n != null) {
      // Android does not show notification messages while the app is open.
      await _show(
        channel: m.data['channel']?.toString() ?? 'updates_v',
        title: n.title ?? m.data['title']?.toString() ?? 'DIU Pulse',
        body: n.body ?? m.data['body']?.toString() ?? '',
        data: m.data,
      );
    } else {
      await showDataMessage(m.data);
    }
  }

  /// Data-only messages (new events and "Registration open", CR-01.2):
  /// quiet hours, frequency, follows and the vibration switch are applied on
  /// the phone (spec 9.4).
  static Future<void> showDataMessage(Map<String, dynamic> data) async {
    final type = data['type']?.toString();
    if (type == 'announcement') return _showAnnouncement(data);
    if (type != 'new_event' && type != 'registration_open') return;
    final snap = await PushSnapshot.read();
    if (snap == null) return; // signed out on this phone
    if (data['actor_id']?.toString() == snap.userId) return; // own event
    final follows = snap.followedOrganizers.contains(data['organizer_id']?.toString());
    final shows = type == 'registration_open'
        ? snap.prefs.showsRegistrationOpen(followsOrganizer: follows)
        : snap.prefs.showsNewEvent(followsOrganizer: follows);
    if (!shows) return;
    if (snap.prefs.inQuietHours(DateTime.now().toUtc())) return;
    await _show(
      channel: snap.prefs.vibration ? 'new_events_v' : 'new_events_q',
      title: data['title']?.toString() ?? 'New event',
      body: data['body']?.toString() ?? '',
      data: data,
    );
  }

  /// CR-05.3.2 – announcements ignore the frequency level and are shown
  /// silently during quiet hours.
  static Future<void> _showAnnouncement(Map<String, dynamic> data) async {
    final snap = await PushSnapshot.read();
    if (snap == null || !snap.prefs.master) return;
    if (data['actor_id']?.toString() == snap.userId) return; // the sender
    final quiet = snap.prefs.inQuietHours(DateTime.now().toUtc());
    await _show(
      channel: snap.prefs.vibration && !quiet ? 'announcements_v' : 'announcements_q',
      title: data['title']?.toString() ?? 'Announcement',
      body: data['body']?.toString() ?? '',
      data: data,
      silent: quiet,
    );
  }

  static Future<void> _show({
    required String channel,
    required String title,
    required String body,
    required Map<String, dynamic> data,
    bool silent = false,
  }) async {
    await initLocal();
    final kind = _kinds.firstWhere((k) => channel.startsWith(k.$1), orElse: () => _kinds[1]);
    final key = data['notification_id']?.toString() ?? data['event_id']?.toString() ?? '$title$body';
    await _local.show(
      id: key.hashCode & 0x7fffffff,
      title: title,
      body: body,
      payload: jsonEncode({
        'event_id': data['event_id'] ?? '',
        'notification_id': data['notification_id'] ?? '',
        'type': data['type'] ?? '',
      }),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          kind.$2,
          channelDescription: kind.$3,
          importance: kind.$4,
          priority: kind.$4 == Importance.high ? Priority.high : Priority.defaultPriority,
          icon: 'ic_stat_pulse',
          color: const Color(0xFF14967F),
          enableVibration: channel.endsWith('_v'),
          silent: silent,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
    );
  }

  // ── Permission (spec 9.6) ────────────────────────────────────────────

  static Future<bool> permissionGranted() async {
    if (!firebaseReady) return false;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  /// Shows Android's permission dialog (Android 13+). Returns true if allowed.
  static Future<bool> requestPermission() async {
    if (!firebaseReady) return false;
    try {
      final s = await FirebaseMessaging.instance.requestPermission();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  /// Opens the phone's notification settings for DIU Pulse.
  static Future<void> openSystemSettings() async {
    try {
      await _system.invokeMethod<void>('openNotificationSettings');
    } catch (e) {
      debugPrint('Could not open notification settings: $e');
    }
  }

  // ── Token and topics (spec 9.2, 9.7) ─────────────────────────────────

  static final _store = SharedPreferencesAsync();
  static const _regKey = 'push.registered';
  static const _topicsKey = 'push.topics';

  /// After sign-in and on every start: register this phone (at most once a
  /// day unless the token or account changed), then align topics.
  static Future<void> signedIn(
    NotificationRepository repo, {
    required String userId,
    required NotificationPrefs prefs,
    required Follows follows,
  }) async {
    _repo = repo;
    _userId = userId;
    await PushSnapshot(userId: userId, prefs: prefs, followedOrganizers: follows.organizers).save();
    if (!firebaseReady) return;
    final fm = FirebaseMessaging.instance;
    // D6: registration tokens are still the documented FCM HTTP v1 target.
    // ignore: deprecated_member_use
    final token = await fm.getToken();
    if (token == null) return;
    _token = token;
    try {
      await _register(token);
    } catch (e) {
      debugPrint('Device registration failed (will retry next start): $e');
    }
    // ignore: deprecated_member_use
    _refreshSub ??= fm.onTokenRefresh.listen((t) {
      _token = t;
      _register(t, force: true).catchError((Object e) => debugPrint('Token refresh failed: $e'));
    });
    await syncTopics(prefs, follows);
  }

  static Future<void> _register(String token, {bool force = false}) async {
    final repo = _repo, user = _userId;
    if (repo == null || user == null) return;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final stamp = '${token.hashCode}|$user|$today';
    if (!force && await _store.getString(_regKey) == stamp) return;
    final version = (await PackageInfo.fromPlatform()).version;
    await repo.registerDevice(token, version);
    await _store.setString(_regKey, stamp);
  }

  /// Topics this phone should be subscribed to (spec 9.2).
  static Set<String> desiredTopics(NotificationPrefs p, Follows f) {
    if (!p.master) return {};
    // CR-05.3.2 – every phone with notifications on hears announcements.
    const always = {'announcements'};
    if (!p.newEvents || p.frequency == NotifFrequency.minimal) return always;
    if (p.frequency == NotifFrequency.important) return {...always, for (final o in f.organizers) 'org_$o'};
    if (f.isEmpty) return {...always, 'all_new_events'};
    return {...always, for (final o in f.organizers) 'org_$o', for (final c in f.categories) 'cat_$c'};
  }

  static Future<void> syncTopics(NotificationPrefs prefs, Follows follows) async {
    await PushSnapshot(userId: _userId ?? '', prefs: prefs, followedOrganizers: follows.organizers).save();
    if (!firebaseReady || _userId == null) return;
    final prefix = Env.fcmTopicPrefix;
    final want = {for (final t in desiredTopics(prefs, follows)) '$prefix$t'};
    final have = {...(await _store.getStringList(_topicsKey)) ?? const <String>[]};
    final fm = FirebaseMessaging.instance;
    final now = {...have};
    for (final t in have.difference(want)) {
      try {
        await fm.unsubscribeFromTopic(t);
        now.remove(t);
      } catch (e) {
        debugPrint('unsubscribe $t failed: $e');
      }
    }
    for (final t in want.difference(have)) {
      try {
        await fm.subscribeToTopic(t);
        now.add(t);
      } catch (e) {
        debugPrint('subscribe $t failed: $e');
      }
    }
    await _store.setStringList(_topicsKey, now.toList());
  }

  /// Sign-out and account deletion (spec 9.7): remove the token row, leave
  /// all topics and forget the token, so this phone gets nothing more.
  static Future<void> signingOut() async {
    final repo = _repo, token = _token;
    _userId = null;
    await PushSnapshot.clear();
    try {
      await _local.cancelAll();
    } catch (_) {}
    if (!firebaseReady) return;
    if (repo != null && token != null) {
      try {
        await repo.unregisterDevice(token);
      } catch (_) {}
    }
    final topics = (await _store.getStringList(_topicsKey)) ?? const <String>[];
    for (final t in topics) {
      try {
        await FirebaseMessaging.instance.unsubscribeFromTopic(t).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken().timeout(const Duration(seconds: 6));
    } catch (_) {}
    await _store.remove(_topicsKey);
    await _store.remove(_regKey);
    _token = null;
    _repo = null;
  }
}
