import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/engagement.dart';
import '../../data/models/event.dart';
import '../../state/engagement_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';

const _star = Color(0xFFF5A623);

/// CR-03.6 on Event details: "How was (event)?" for people who marked it
/// Interested (from the end until it is deleted), and the summary for its
/// Admins and Super Admins.
class EventFeedbackSection extends ConsumerWidget {
  const EventFeedbackSection({super.key, required this.event, required this.canManage});

  final EventItem event;
  final bool canManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!event.hasEnded || event.isCancelled || event.isDraft) return const SizedBox.shrink();
    if (canManage) return _SummaryCard(event: event);
    final state = ref.watch(feedbackStateProvider(event.id)).value;
    if (state != FeedbackState.open) return const SizedBox.shrink();
    return RateEventCard(event: event);
  }
}

class RateEventCard extends ConsumerStatefulWidget {
  const RateEventCard({super.key, required this.event});

  final EventItem event;

  @override
  ConsumerState<RateEventCard> createState() => _RateEventCardState();
}

class _RateEventCardState extends ConsumerState<RateEventCard> {
  final _comment = TextEditingController();
  int? _stars;
  bool _editing = true;
  bool _busy = false;
  bool _loaded = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final stars = _stars;
    if (stars == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(eventRepositoryProvider).rateEvent(widget.event.id, stars, _comment.text);
      Haptics.success();
      ref.read(engagementVersionProvider.notifier).bump();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _editing = false;
      });
      showSnack(context, 'Thanks for your rating.', success: true);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = ref.watch(myFeedbackProvider(widget.event.id));
    if (!_loaded && mine.hasValue) {
      _loaded = true;
      final m = mine.value;
      if (m != null) {
        _stars = m.stars;
        _comment.text = m.comment ?? '';
        _editing = false;
      }
    }
    final p = context.palette;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How was ${widget.event.title}?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Your rating is anonymous: the organizer sees only the average and the comments.',
                style: TextStyle(color: p.mutedText, fontSize: 12.5)),
            const SizedBox(height: 8),
            Wrap(
              children: [
                for (var i = 1; i <= 5; i++)
                  Semantics(
                    button: true,
                    selected: (_stars ?? 0) >= i,
                    label: '$i ${i == 1 ? 'star' : 'stars'}',
                    excludeSemantics: true,
                    child: IconButton(
                      tooltip: '$i ${i == 1 ? 'star' : 'stars'}',
                      iconSize: 32,
                      onPressed: _busy
                          ? null
                          : () {
                              Haptics.tap();
                              setState(() {
                                _stars = i;
                                _editing = true;
                              });
                            },
                      icon: Icon((_stars ?? 0) >= i ? Icons.star_rounded : LucideIcons.star,
                          color: (_stars ?? 0) >= i ? _star : p.mutedText),
                    ),
                  ),
              ],
            ),
            if (_editing) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _comment,
                maxLength: 200,
                maxLines: 3,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Comment (optional)', hintText: 'What went well? What could be better?'),
              ),
              const SizedBox(height: 4),
              BusyButton(
                label: (mine.value == null) ? 'Send rating' : 'Update rating',
                icon: LucideIcons.send,
                busy: _busy,
                onPressed: _stars == null ? null : _send,
              ),
            ] else
              Row(children: [
                Expanded(
                  child: Text('You rated it $_stars ★. You can change it until the event is deleted.',
                      style: TextStyle(color: p.mutedText, fontSize: 12.5)),
                ),
                TextButton(onPressed: () => setState(() => _editing = true), child: const Text('Change')),
              ]),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends ConsumerWidget {
  const _SummaryCard({required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(feedbackSummaryProvider(event.id)).value;
    if (s == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: ListTile(
        leading: const Icon(LucideIcons.star, color: _star),
        title: const Text('Feedback', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(s.isEmpty
            ? 'No ratings yet. People who marked it Interested can rate it until it is deleted.'
            : '${s.label} · ${s.comments.where((c) => !c.hidden).length} comments'),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FeedbackScreen(event: event))),
      ),
    );
  }
}

/// CR-03.6.2 / 03.6.6 – average, number of ratings and numbered comments,
/// never who wrote them. Admins of the organizer hide a comment (the rating
/// still counts); Super Admins delete it.
class FeedbackScreen extends ConsumerWidget {
  const FeedbackScreen({super.key, required this.event});

  final EventItem event;

  Future<void> _act(BuildContext context, WidgetRef ref, Future<void> Function() action, String done) async {
    try {
      await action();
      ref.read(engagementVersionProvider.notifier).bump();
      if (context.mounted) showSnack(context, done, success: true);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(feedbackSummaryProvider(event.id));
    final me = ref.watch(currentProfileProvider);
    final isSuper = me?.isSuperAdmin ?? false;
    final isAdmin = (me?.isAdmin ?? false) && me?.organizerId == event.organizerId;
    final p = context.palette;
    final s = async.value;
    Widget comment(FeedbackComment c) => Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(radius: 14, child: Text('${c.number}', style: const TextStyle(fontSize: 12))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // CR-03.6.7 – plain text: links and numbers are not clickable.
                    Text(c.comment, style: TextStyle(color: c.hidden ? p.mutedText : null)),
                    const SizedBox(height: 4),
                    Text('${Fmt.relative(c.createdAt)}${c.hidden ? ' · Hidden' : ''}',
                        style: TextStyle(color: p.mutedText, fontSize: 12)),
                  ]),
                ),
                if (isAdmin)
                  IconButton(
                    tooltip: c.hidden ? 'Show comment' : 'Hide comment',
                    icon: Icon(c.hidden ? LucideIcons.eye : LucideIcons.eyeOff),
                    onPressed: () => _act(context, ref,
                        () => ref.read(eventRepositoryProvider).hideFeedback(c.id, !c.hidden),
                        c.hidden ? 'Comment shown again.' : 'Comment hidden. The rating still counts.'),
                  ),
                if (isSuper)
                  IconButton(
                    tooltip: 'Delete comment',
                    icon: const Icon(LucideIcons.trash2),
                    onPressed: () async {
                      final ok = await confirmDialog(context,
                          title: 'Delete this comment?',
                          message: 'The comment is removed; the rating stays. This is recorded in the Activity Log.',
                          confirmLabel: 'Delete',
                          destructive: true);
                      if (ok && context.mounted) {
                        await _act(context, ref, () => ref.read(eventRepositoryProvider).deleteFeedback(c.id),
                            'Comment deleted.');
                      }
                    },
                  ),
              ],
            ),
          ),
        );
    final visible = s?.comments.where((c) => !c.hidden).toList() ?? const <FeedbackComment>[];
    final hidden = s?.comments.where((c) => c.hidden).toList() ?? const <FeedbackComment>[];
    return GradientScaffold(
      title: 'Feedback',
      body: s == null
          ? (async.hasError
              ? ErrorRetry(message: '${async.error}', onRetry: () => ref.invalidate(feedbackSummaryProvider(event.id)))
              : const Center(child: PulseLoader()))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(event.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.star_rounded, color: _star, size: 30),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 4),
                Text('Ratings are anonymous and are deleted with the event; only monthly totals are kept.',
                    style: TextStyle(color: p.mutedText, fontSize: 12.5)),
                const SizedBox(height: 16),
                Text('Comments · ${visible.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (visible.isEmpty)
                  Padding(padding: const EdgeInsets.all(8), child: Text('No comments.', style: TextStyle(color: p.mutedText))),
                for (final c in visible) comment(c),
                if (hidden.isNotEmpty && (isAdmin || isSuper))
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Hidden comments · ${hidden.length}'),
                    children: [for (final c in hidden) comment(c)],
                  ),
              ],
            ),
    );
  }
}
