import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/common.dart';
import '../data/models/event.dart';
import '../data/repositories/event_repository.dart';
import 'app_state.dart';
import 'events_state.dart';
import 'providers.dart';
import 'session_hooks.dart';

/// True while the phone has a network connection (R1.6). Demo mode is
/// always "online" because it needs no network.
final onlineProvider = StreamProvider<bool>((ref) async* {
  if (ref.watch(dataModeProvider) == DataMode.demo) {
    yield true;
    return;
  }
  final c = Connectivity();
  bool isOnline(List<ConnectivityResult> r) => r.any((x) => x != ConnectivityResult.none);
  try {
    yield isOnline(await c.checkConnectivity());
  } catch (_) {
    yield true;
  }
  yield* c.onConnectivityChanged.map(isOnline).distinct();
});

/// CR-26.3.10 – true while the tab on screen shows events (Feed, Events,
/// Calendar, My Club, My Events, Overview); Realtime runs only then.
final liveTabProvider = NotifierProvider<LiveTab, bool>(LiveTab.new);

class LiveTab extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool on) {
    if (state != on) state = on;
  }
}

/// Wraps the signed-in shells: Realtime while in the foreground on a tab
/// that shows events (CR-26.3.10), a refresh on resume only after more
/// than 2 minutes away (CR-26.3.3) or when the connection returns (spec
/// 8.1–8.2), and the "You are offline" banner (R1.6).
class LiveUpdates extends ConsumerStatefulWidget {
  const LiveUpdates({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LiveUpdates> createState() => _LiveUpdatesState();
}

class _LiveUpdatesState extends ConsumerState<LiveUpdates> {
  late final AppLifecycleListener _lifecycle;
  // Kept in a field: Riverpod does not allow `ref` inside dispose().
  late final EventRepository _repo;
  DateTime? _hiddenAt;

  static const staleAfter = Duration(minutes: 2);

  @override
  void initState() {
    super.initState();
    _repo = ref.read(eventRepositoryProvider);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final away = _hiddenAt == null ? Duration.zero : DateTime.now().difference(_hiddenAt!);
        _hiddenAt = null;
        if (away > staleAfter) ref.read(eventsVersionProvider.notifier).bump();
        _start();
      },
      onHide: () {
        _hiddenAt = DateTime.now();
        _stop();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _start() {
    if (!ref.read(liveTabProvider)) return;
    _repo.startLive().catchError((_) {});
  }
  void _stop() => _repo.stopLive().catchError((_) {});

  @override
  void dispose() {
    _lifecycle.dispose();
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveTabProvider, (_, on) => on ? _start() : _stop());
    ref.listen(onlineProvider, (prev, next) {
      final was = prev?.value ?? true;
      final now = next.value ?? true;
      if (!was && now) {
        // Back online: reload and reconnect.
        ref.read(eventsVersionProvider.notifier).bump();
        _stop();
        _start();
      }
    });
    final online = ref.watch(onlineProvider).value ?? true;
    return Column(
      children: [
        if (!online) const SafeArea(bottom: false, child: OfflineBanner()),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: !online, child: widget.child),
        ),
      ],
    );
  }
}

/// Spec 8.4 – the first page of the default feed, kept on the phone.
class LocalFeedCache extends FeedCache {
  const LocalFeedCache(this.ref);

  final Ref ref;

  bool _default(FeedQuery q) =>
      q.search.trim().isEmpty && q.organizerId == null && q.categoryId == null && q.sort == FeedSort.soonest;

  @override
  void save(String key, FeedQuery q, List<EventItem> items) {
    if (!_default(q)) return;
    ref.read(localCacheProvider).writeJson('feed.$key', [for (final e in items) e.toJson()]);
  }

  @override
  List<EventItem> read(String key, FeedQuery q) {
    if (!_default(q)) return const [];
    final raw = ref.read(localCacheProvider).readJson('feed.$key');
    if (raw is! List) return const [];
    try {
      return [for (final e in raw) EventItem.fromJson(Map<String, dynamic>.from(e as Map))];
    } catch (_) {
      return const [];
    }
  }
}

/// Shows a snack when an action is tried offline (spec 8.3).
void showOfflineSnack(BuildContext context) =>
    showSnack(context, 'You are offline — try again when connected.', error: true);
