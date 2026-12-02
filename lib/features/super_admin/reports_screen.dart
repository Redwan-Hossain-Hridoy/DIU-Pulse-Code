import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../events/event_details_screen.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../core/widgets/pulse_loader.dart';

final openReportsProvider = FutureProvider<List<ReportItem>>((ref) async {
  ref.watch(eventsVersionProvider);
  ref.watch(reportsVersionProvider);
  return ref.watch(eventRepositoryProvider).openReports();
});

final reportsVersionProvider = NotifierProvider<ReportsVersion, int>(ReportsVersion.new);

class ReportsVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// R4.8 / B7 – Super Admins review reported events ("Reported" filter).
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  Future<void> _review(BuildContext context, WidgetRef ref, ReportItem r, ReportStatus s) async {
    try {
      await ref.read(eventRepositoryProvider).reviewReport(r.reportId, s);
      Haptics.success();
      ref.read(reportsVersionProvider.notifier).bump();
      if (context.mounted) {
        showSnack(context, s == ReportStatus.dismissed ? 'Report dismissed.' : 'Report closed.', success: true);
      }
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  /// CR-05.2 – back to drafts with a reason (3–300 characters); the
  /// organizer's Admins are told, interested people are not.
  Future<void> _unpublish(BuildContext context, WidgetRef ref, ReportItem r) async {
    final reason = await showTextPrompt(
      context,
      title: 'Unpublish while reviewing?',
      message: 'The event moves back to drafts and disappears from Feeds, Insights, the Calendar and My Events at once. '
          'Its Admins get the reason and can fix it and publish again. Interested marks are kept.',
      label: 'Reason for the Admins',
      hint: 'e.g. The date is wrong — please correct it',
      actionLabel: 'Unpublish',
      cancelLabel: 'Back',
      maxLength: 300,
      maxLines: 3,
      capitalization: TextCapitalization.sentences,
      validator: (v) => (v ?? '').trim().length < 3 ? 'Give a short reason (3–300 characters).' : null,
    );
    if (reason == null || !context.mounted) return;
    try {
      await ref.read(eventRepositoryProvider).unpublish(r.eventId, reason);
      Haptics.success();
      ref.read(reportsVersionProvider.notifier).bump();
      ref.read(eventsVersionProvider.notifier).bump();
      if (context.mounted) showSnack(context, 'Event unpublished. Its Admins were told why.', success: true);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(openReportsProvider);
    final p = context.palette;
    return GradientScaffold(
      title: 'Reports',
      body: PulseRefresh(
        onRefresh: () => ref.refresh(openReportsProvider.future),
        child: async.when(
          loading: () => const Center(child: PulseLoader()),
          error: (e, _) => ErrorRetry(
            message: e is AppException ? e.message : '$e',
            onRetry: () => ref.invalidate(openReportsProvider),
          ),
          data: (list) => list.isEmpty
              ? ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: const [
                  EmptyState(icon: LucideIcons.badgeCheck, title: 'No open reports', message: 'All clear.'),
                ])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final r = list[i];
                    // Guide v2, section 12 – a frosted card with a rose edge.
                    return FrostedCard(
                      border: AppColors.rose.withValues(alpha: 0.45),
                      padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              IconTile(icon: LucideIcons.flag, tone: p.danger, size: 40),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(r.eventTitle,
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 4),
                                  Wrap(spacing: 6, runSpacing: 4, children: [
                                    StatusTag(r.reason.label, tone: p.danger),
                                    if (r.openCount > 1) StatusTag('${r.openCount} reports', tone: p.warning),
                                  ]),
                                ]),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Text(r.organizerName, style: TextStyle(color: p.mutedText, fontSize: 13, fontWeight: FontWeight.w600)),
                            if ((r.details ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text('"${r.details}"', style: const TextStyle(fontStyle: FontStyle.italic)),
                            ],
                            const SizedBox(height: 4),
                            Text('By ${r.reporterName ?? 'a deleted account'} · ${Fmt.relative(r.createdAt)}',
                                style: TextStyle(color: p.mutedText, fontSize: 12)),
                            // CR-20.3 / CR-20.4 – the organizer's answer.
                            if (r.status == ReportStatus.organizerFixed)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(r.status.label,
                                    style: TextStyle(color: p.success.fg, fontWeight: FontWeight.w700)),
                              ),
                            if ((r.adminResponse ?? '').isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('Organizer: "${r.adminResponse}"', style: TextStyle(color: p.text)),
                              ),
                            const SizedBox(height: 6),
                            // CR-24.1.4: actions are outlined buttons; "Open event" is a link.
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                TextButton.icon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: r.eventId)),
                                  ),
                                  icon: const Icon(LucideIcons.externalLink, size: 18),
                                  label: const Text('Open event'),
                                ),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                  onPressed: () => _review(context, ref, r, ReportStatus.closed),
                                  child: const Text('Close (resolved)'),
                                ),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                  onPressed: () => _review(context, ref, r, ReportStatus.dismissed),
                                  child: const Text('Dismiss'),
                                ),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    foregroundColor: p.errorText,
                                    side: BorderSide(color: p.errorText, width: 1.5),
                                  ),
                                  onPressed: () => _unpublish(context, ref, r),
                                  child: const Text('Unpublish'),
                                ),
                              ],
                            ),
                          ],
                        ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
