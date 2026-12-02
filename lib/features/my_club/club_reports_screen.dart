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
import '../../core/widgets/pulse_refresh.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../events/event_details_screen.dart';
import '../events/event_form_screen.dart';
import '../super_admin/reports_screen.dart' show reportsVersionProvider;

final clubReportsProvider = FutureProvider.autoDispose<List<ReportItem>>((ref) async {
  ref.watch(eventsVersionProvider);
  ref.watch(reportsVersionProvider);
  return ref.watch(eventRepositoryProvider).myOrganizerReports();
});

/// CR-20 – My Club → Reports: reports about this organizer's events. The
/// reporter's name and email are never shown to Admins (CR-20.2).
class ClubReportsScreen extends ConsumerWidget {
  const ClubReportsScreen({super.key});

  Future<void> _respond(BuildContext context, WidgetRef ref, ReportItem r, {bool fixOnly = false}) async {
    final result = fixOnly ? ('', true) : await showDialog<(String, bool)>(
      context: context,
      builder: (_) => _RespondDialog(initial: r.adminResponse ?? ''),
    );
    if (result == null || !context.mounted) return;
    try {
      await ref.read(eventRepositoryProvider).respondToReport(r.reportId, result.$1, markFixed: result.$2);
      Haptics.success();
      ref.read(reportsVersionProvider.notifier).bump();
      if (context.mounted) {
        showSnack(context, result.$2 ? 'Marked as fixed. A Super Admin will review it.' : 'Your note was sent.',
            success: true);
      }
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(clubReportsProvider);
    final p = context.palette;
    return GradientScaffold(
      title: 'Reports',
      body: PulseRefresh(
        onRefresh: () => ref.refresh(clubReportsProvider.future),
        child: async.when(
          loading: () => const Center(child: PulseLoader()),
          error: (e, _) => ErrorRetry(
            message: e is AppException ? e.message : '$e',
            onRetry: () => ref.invalidate(clubReportsProvider),
          ),
          data: (list) => list.isEmpty
              ? ListView(children: const [
                  SizedBox(height: 60),
                  EmptyState(
                    icon: LucideIcons.badgeCheck,
                    title: 'No reports',
                    message: 'When someone reports one of your events, it appears here.',
                  ),
                ])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final r = list[i];
                    final color = switch (r.status) {
                      ReportStatus.open => AppColors.error,
                      ReportStatus.organizerFixed => AppColors.warning,
                      _ => AppColors.success,
                    };
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(LucideIcons.flag, color: color, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(r.eventTitle,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                              ),
                            ]),
                            const SizedBox(height: 4),
                            Text('${r.reason.label} · ${Fmt.relative(r.createdAt)}',
                                style: TextStyle(color: p.mutedText, fontSize: 13)),
                            if ((r.details ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text('"${r.details}"', style: const TextStyle(fontStyle: FontStyle.italic)),
                            ],
                            const SizedBox(height: 6),
                            Text(r.status.label, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                            if ((r.adminResponse ?? '').isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('Your note: "${r.adminResponse}"'),
                              ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                TextButton.icon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: r.eventId)),
                                  ),
                                  icon: const Icon(LucideIcons.externalLink, size: 18),
                                  label: const Text('Open event'),
                                ),
                                if (r.status.isPending) ...[
                                  TextButton.icon(
                                    onPressed: () async {
                                      final e = await ref.read(eventRepositoryProvider).getEvent(r.eventId);
                                      if (e != null && context.mounted) {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute(builder: (_) => EventFormScreen(existing: e)),
                                        );
                                      }
                                    },
                                    icon: const Icon(LucideIcons.pencil, size: 18),
                                    label: const Text('Edit event'),
                                  ),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                    onPressed: () => _respond(context, ref, r),
                                    child: const Text('Respond'),
                                  ),
                                  if (r.status == ReportStatus.open)
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                      onPressed: () => _respond(context, ref, r, fixOnly: true),
                                      child: const Text('Mark as fixed'),
                                    ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// CR-20.3 – a note of up to 300 characters for the Super Admins.
class _RespondDialog extends StatefulWidget {
  const _RespondDialog({required this.initial});

  final String initial;

  @override
  State<_RespondDialog> createState() => _RespondDialogState();
}

class _RespondDialogState extends State<_RespondDialog> {
  late final _text = TextEditingController(text: widget.initial);
  bool _fixed = true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Respond to the report'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _text,
            maxLength: 300,
            maxLines: 4,
            minLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note for the Super Admins',
              hintText: 'e.g. Venue corrected',
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _fixed,
            onChanged: (v) => setState(() => _fixed = v ?? false),
            title: const Text('Mark as fixed'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, (_text.text.trim(), _fixed)),
            child: const Text('Send'),
          ),
        ],
      );
}
