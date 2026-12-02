import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../core/utils/formatters.dart';
import '../data/models/event.dart';
import 'live_state.dart';
import 'providers.dart';
import 'session_hooks.dart';

/// Bumped after every change to events (own edits, Going, Realtime), so
/// every list that watches it reloads (spec 8.2).
final eventsVersionProvider = NotifierProvider<EventsVersion, int>(EventsVersion.new);

class EventsVersion extends Notifier<int> {
  Timer? _debounce;

  @override
  int build() {
    final sub = ref.watch(eventRepositoryProvider).changes().listen((_) => bumpSoon());
    ref.onDispose(() {
      sub.cancel();
      _debounce?.cancel();
    });
    return 0;
  }

  void bump() => state++;

  /// Several Realtime messages in a burst cause one reload.
  void bumpSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), bump);
  }
}

// ── Feed with paging (B5: 15 at a time, more on scrolling) ─────────────

class FeedState {
  const FeedState({
    required this.query,
    this.items = const [],
    this.loading = false,
    this.loadingMore = false,
    this.hasMore = true,
    this.error,
  });

  final FeedQuery query;
  final List<EventItem> items;
  final bool loading;
  final bool loadingMore;
  final bool hasMore;
  final AppException? error;

  FeedState copyWith({
    FeedQuery? query,
    List<EventItem>? items,
    bool? loading,
    bool? loadingMore,
    bool? hasMore,
    AppException? error,
    bool clearError = false,
  }) =>
      FeedState(
        query: query ?? this.query,
        items: items ?? this.items,
        loading: loading ?? this.loading,
        loadingMore: loadingMore ?? this.loadingMore,
        hasMore: hasMore ?? this.hasMore,
        error: clearError ? null : (error ?? this.error),
      );
}

/// 'feed' = Users/Admins; 'super' = Super Admin Events tab (with drafts).
final feedProvider = NotifierProvider.family<FeedController, FeedState, String>(FeedController.new);

class FeedController extends Notifier<FeedState> {
  FeedController(this.key);

  final String key;
  static const pageSize = 15;
  int _request = 0;

  @override
  FeedState build() {
    ref.listen(eventsVersionProvider, (_, _) => refresh(silent: true));
    final query = FeedQuery(includeDrafts: key == 'super');
    // Spec 8.4: show the cached first page at once, then replace it.
    final cached = ref.read(feedCacheProvider).read(key, query);
    final initial = FeedState(query: query, items: cached, loading: true);
    Future.microtask(() => _load(query, silent: cached.isNotEmpty));
    return initial;
  }

  Future<void> _load(FeedQuery q, {bool silent = false}) async {
    final req = ++_request;
    if (!silent) state = state.copyWith(query: q, loading: true, clearError: true);
    try {
      final items = await ref.read(eventRepositoryProvider).feedPage(q, offset: 0, limit: pageSize);
      if (req != _request) return;
      state = FeedState(query: q, items: items, hasMore: items.length == pageSize);
      ref.read(feedCacheProvider).save(key, q, items);
    } on AppException catch (e) {
      if (req != _request) return;
      // Spec 8.4: offline → keep showing what we have (or the cached page).
      final cached = state.items.isNotEmpty ? state.items : ref.read(feedCacheProvider).read(key, q);
      state = state.copyWith(query: q, items: cached, loading: false, error: e, hasMore: false);
    }
  }

  Future<void> refresh({bool silent = false}) => _load(state.query, silent: silent);

  void setQuery(FeedQuery q) {
    if (q == state.query) return;
    _load(q);
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore || state.error != null) return;
    state = state.copyWith(loadingMore: true);
    final req = _request;
    try {
      final more = await ref
          .read(eventRepositoryProvider)
          .feedPage(state.query, after: state.items.last, limit: pageSize);
      if (req != _request) return;
      final seen = {for (final e in state.items) e.id};
      state = state.copyWith(
        items: [...state.items, ...more.where((e) => !seen.contains(e.id))],
        loadingMore: false,
        hasMore: more.length == pageSize,
      );
    } on AppException catch (e) {
      state = state.copyWith(loadingMore: false, error: e);
    }
  }

  /// Updates one card after Going/Save without reloading the list.
  void replace(EventItem e) {
    state = state.copyWith(items: [for (final x in state.items) x.id == e.id ? e : x]);
  }
}

/// Offline cache of the first feed page (implemented by [LocalFeedCache]).
class FeedCache {
  const FeedCache();
  void save(String key, FeedQuery q, List<EventItem> items) {}
  List<EventItem> read(String key, FeedQuery q) => const [];
}

final feedCacheProvider = Provider<FeedCache>((ref) => LocalFeedCache(ref));

// ── Other event lists ───────────────────────────────────────────────────

final happeningTodayProvider = FutureProvider<List<EventItem>>((ref) async {
  ref.watch(eventsVersionProvider);
  return ref.watch(eventRepositoryProvider).happeningToday();
});

/// Guide v2, section 12 – the next event for the Overview hero card: the
/// first published or postponed event that has not ended, within 60 days.
final nextEventProvider = FutureProvider<EventItem?>((ref) async {
  ref.watch(eventsVersionProvider);
  final now = DateTime.now();
  try {
    final list = await ref.watch(eventRepositoryProvider).calendarRange(now, now.add(const Duration(days: 60)));
    final open = [
      for (final e in list)
        if ((e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.hasEnded) e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return open.isEmpty ? null : open.first;
  } catch (_) {
    return null;
  }
});

/// CR-02.6.4 – upcoming events per organizer and category for the pulse
/// counts in pickers. A failure only hides the counts.
final upcomingCountsProvider = FutureProvider<UpcomingCounts>((ref) async {
  ref.watch(eventsVersionProvider);
  try {
    return await ref.watch(eventRepositoryProvider).upcomingCounts();
  } catch (_) {
    return UpcomingCounts.none;
  }
});

/// CR-07.5 / CR-01.4.7 – events counted by Insights (published or
/// postponed, not ended) on one Dhaka day ([wallDay] at midnight). A failure
/// only hides the hint.
final busyDayProvider = FutureProvider.family<List<EventItem>, DateTime>((ref, wallDay) async {
  ref.watch(eventsVersionProvider);
  final start = DhakaTime.fromWall(wallDay.year, wallDay.month, wallDay.day);
  final end = start.add(const Duration(days: 1));
  try {
    final list = await ref.watch(eventRepositoryProvider).calendarRange(start, end);
    return [
      for (final e in list)
        if ((e.status == EventStatus.published || e.status == EventStatus.postponed) &&
            !e.hasEnded &&
            e.startsAt.isBefore(end))
          e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  } catch (_) {
    return const [];
  }
});

final eventDetailsProvider = FutureProvider.family<EventItem?, String>((ref, id) async {
  ref.watch(eventsVersionProvider);
  return ref.watch(eventRepositoryProvider).getEvent(id);
});

final organizerEventsProvider = FutureProvider.family<List<EventItem>, String>((ref, organizerId) async {
  ref.watch(eventsVersionProvider);
  return ref.watch(eventRepositoryProvider).organizerEvents(organizerId);
});

/// Calendar month (Dhaka wall-clock month), loaded with ± 1 week (spec 8.2).
final calendarMonthProvider = FutureProvider.family<List<EventItem>, DateTime>((ref, month) async {
  ref.watch(eventsVersionProvider);
  final from = DhakaTime.fromWall(month.year, month.month, 1).subtract(const Duration(days: 7));
  final to = DhakaTime.fromWall(month.year, month.month + 1, 1).add(const Duration(days: 7));
  final cache = ref.read(localCacheProvider);
  final key = 'cal.${month.year}-${month.month}';
  try {
    final list = await ref.watch(eventRepositoryProvider).calendarRange(from, to);
    await cache.writeJson(key, [for (final e in list) e.toJson()]);
    return list;
  } on AppException catch (e) {
    final raw = cache.readJson(key);
    if (e.offline && raw is List) {
      return [for (final x in raw) EventItem.fromJson(Map<String, dynamic>.from(x as Map))];
    }
    rethrow;
  }
});
