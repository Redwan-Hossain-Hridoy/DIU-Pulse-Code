import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/widgets/common.dart';
import '../../../data/models/event.dart';
import '../../../state/events_state.dart';
import '../../../state/providers.dart';
import '../../../state/session.dart';

/// Star colour of a marked event (CR-13.1).
/// Guide v2, section 3: filled stars are amber #FFB020.
const Color interestedStar = Color(0xFFFFB020);

/// Interested marks changed on this phone, shown at once on every card and
/// screen while the lists reload (CR-13.1). Keys are "user id:event id",
/// so a mark never carries over to another account on the same phone.
final interestOverridesProvider = NotifierProvider<InterestOverrides, Map<String, bool>>(InterestOverrides.new);

class InterestOverrides extends Notifier<Map<String, bool>> {
  @override
  Map<String, bool> build() => const {};

  static String key(String? userId, String eventId) => '$userId:$eventId';

  void set(String eventId, bool on) => state = {...state, key(ref.read(currentProfileProvider)?.id, eventId): on};
}

/// The current person's marks changed on this phone, by event id.
Map<String, bool> watchInterestOverrides(WidgetRef ref) {
  final me = ref.watch(currentProfileProvider.select((p) => p?.id));
  final prefix = '$me:';
  return {
    for (final e in ref.watch(interestOverridesProvider).entries)
      if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
  };
}

/// The person's own mark for [e], including a change made a moment ago.
bool watchInterested(WidgetRef ref, EventItem e) => watchInterestOverrides(ref)[e.id] ?? e.isInterested;

/// CR-13.1 / CR-13.12 – marks or unmarks [e]. Returns the new state, or
/// null when it failed (the reason is shown in a snack bar).
Future<bool?> toggleInterest(BuildContext context, WidgetRef ref, EventItem e, {bool offerUndo = false}) async {
  // The container outlives the row: Undo works after the row has left the
  // list (CR-03.1.3).
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final on = await _toggle(container, e);
    if (context.mounted) {
      showSnack(
        context,
        on ? "Marked Interested. We'll remind you before it starts." : 'Removed from Interested.',
        success: on,
        // CR-03.1.3 – My Events → Interested: Undo for 5 seconds.
        actionLabel: !on && offerUndo ? 'Undo' : null,
        onAction: !on && offerUndo ? () => _toggle(container, e).catchError((Object _) => false) : null,
      );
    }
    return on;
  } on AppException catch (err) {
    if (context.mounted) showSnack(context, err.message, error: true);
    return null;
  }
}

Future<bool> _toggle(ProviderContainer c, EventItem e) async {
  final overrides = c.read(interestOverridesProvider.notifier);
  final mine = InterestOverrides.key(c.read(currentProfileProvider)?.id, e.id);
  final before = c.read(interestOverridesProvider)[mine] ?? e.isInterested;
  Haptics.light();
  overrides.set(e.id, !before); // optimistic
  try {
    final on = await c.read(eventRepositoryProvider).toggleInterest(e.id);
    overrides.set(e.id, on);
    c.read(eventsVersionProvider.notifier).bumpSoon();
    return on;
  } catch (_) {
    overrides.set(e.id, before);
    rethrow;
  }
}

/// Star button on event cards and rows. Hidden where Interested is not
/// available (drafts, cancelled and ended events, CR-13.12).
class InterestStar extends ConsumerStatefulWidget {
  const InterestStar({super.key, required this.event, this.onDark = false, this.offerUndo = false});

  final EventItem event;
  final bool onDark;

  /// Removing shows Undo (My Events → Interested, CR-03.1.3).
  final bool offerUndo;

  @override
  ConsumerState<InterestStar> createState() => _InterestStarState();
}

class _InterestStarState extends ConsumerState<InterestStar> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    if (!e.canChangeInterest) return const SizedBox.shrink();
    final on = watchInterested(ref, e);
    final idle = widget.onDark ? Colors.white : Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      toggled: on,
      label: on ? 'Interested, tap to remove' : 'Mark Interested',
      excludeSemantics: true,
      child: IconButton(
        tooltip: on ? 'Interested' : 'Mark Interested',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: _busy
            ? null
            : () async {
                setState(() => _busy = true);
                await toggleInterest(context, ref, e, offerUndo: widget.offerUndo);
                if (mounted) setState(() => _busy = false);
              },
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: Icon(
            on ? Icons.star_rounded : LucideIcons.star,
            key: ValueKey(on),
            size: 28,
            color: on ? interestedStar : idle,
            shadows: widget.onDark ? const [Shadow(blurRadius: 6)] : null,
          ),
        ),
      ),
    );
  }
}
