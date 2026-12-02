import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/engagement.dart';
import '../data/models/event.dart';
import 'admin_state.dart';
import 'events_state.dart';
import 'providers.dart';

/// Phase 3 data: feedback, messages, the My Club dashboard and the Super
/// Admin Overview. Everything reloads when events change
/// ([eventsVersionProvider]) or after a Phase 3 action
/// ([engagementVersionProvider]).
final engagementVersionProvider = NotifierProvider<EngagementVersion, int>(EngagementVersion.new);

class EngagementVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

// ── Feedback (CR-03.6) ─────────────────────────────────────────────────

final feedbackStateProvider = FutureProvider.autoDispose.family<FeedbackState, String>((ref, eventId) async {
  ref.watch(eventsVersionProvider);
  ref.watch(engagementVersionProvider);
  return ref.watch(eventRepositoryProvider).feedbackState(eventId);
});

final myFeedbackProvider = FutureProvider.autoDispose.family<MyFeedback?, String>((ref, eventId) async {
  ref.watch(engagementVersionProvider);
  return ref.watch(eventRepositoryProvider).myFeedback(eventId);
});

final feedbackSummaryProvider = FutureProvider.autoDispose.family<FeedbackSummary, String>((ref, eventId) async {
  ref.watch(engagementVersionProvider);
  return ref.watch(eventRepositoryProvider).feedbackSummary(eventId);
});

// ── Messages (CR-04.4) ─────────────────────────────────────────────────

final eventMessagesProvider = FutureProvider.autoDispose.family<List<EventMessage>, String>((ref, eventId) async {
  ref.watch(engagementVersionProvider);
  return ref.watch(eventRepositoryProvider).eventMessages(eventId);
});

// ── My Club (CR-04.1) ──────────────────────────────────────────────────

final clubDashboardProvider = FutureProvider.autoDispose.family<ClubDashboard, String>((ref, organizerId) async {
  ref.watch(eventsVersionProvider);
  ref.watch(engagementVersionProvider);
  return ref.watch(eventRepositoryProvider).clubDashboard(organizerId);
});

// ── Feed strip (CR-01.7) ───────────────────────────────────────────────

final registrationClosingSoonProvider = FutureProvider<List<EventItem>>((ref) async {
  ref.watch(eventsVersionProvider);
  try {
    return await ref.watch(eventRepositoryProvider).registrationClosingSoon();
  } catch (_) {
    return const []; // The strip is optional: hidden when it cannot load.
  }
});

// ── Super Admin (CR-05) ────────────────────────────────────────────────

final needsAttentionProvider = FutureProvider<NeedsAttention>((ref) async {
  ref.watch(staffVersionProvider);
  ref.watch(eventsVersionProvider);
  ref.watch(engagementVersionProvider);
  return ref.watch(adminRepositoryProvider).needsAttention();
});

final overviewTrendsProvider = FutureProvider<OverviewTrends>((ref) async {
  ref.watch(eventsVersionProvider);
  ref.watch(engagementVersionProvider);
  return ref.watch(adminRepositoryProvider).overviewTrends();
});

final appSettingsProvider = FutureProvider.autoDispose<Map<String, Object?>>((ref) async {
  ref.watch(engagementVersionProvider);
  return ref.watch(adminRepositoryProvider).appSettings();
});
