import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../feedback/feedback_widgets.dart';
import 'event_form_checks.dart';
import 'event_messages.dart';
import 'event_form_screen.dart';
import 'widgets/date_time_field.dart';

/// Manage sheet for an organizer's admins and Super Admins (B6 My Club,
/// B7 Events): Edit, Duplicate (CR-04.2), Publish, Message interested
/// people (CR-04.4), Feedback (CR-03.6), Cancel / Postpone, Delete. The Going
/// list and its PDF were removed in 1.1 (CR-13.7).
Future<void> showEventActions(BuildContext context, WidgetRef ref, EventItem event) async {
  Haptics.tap();
  // CR-24.1: every option is button-style. No Interested number is shown
  // to any role (1.1 decision).
  await showActionSheet<void>(
    context,
    title: event.title,
    options: (sheet) => [
      ActionOption(
        icon: LucideIcons.pencil,
        title: 'Edit',
        enabled: !event.isCancelled,
        onTap: () {
          Navigator.pop(sheet);
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventFormScreen(existing: event)));
        },
      ),
      // CR-04.2.1 – a new draft with the same content and no dates.
      ActionOption(
        icon: LucideIcons.copy,
        title: 'Duplicate',
        subtitle: 'A new draft with the same details; you choose the dates',
        onTap: () {
          Navigator.pop(sheet);
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventFormScreen(duplicateOf: event)));
        },
      ),
      if (event.isDraft)
        ActionOption(
          icon: LucideIcons.send,
          title: 'Publish',
          onTap: () async {
            Navigator.pop(sheet);
            await _run(context, ref, 'Published.', () => ref.read(eventRepositoryProvider).publish(event.id),
                success: true);
          },
        ),
      if ((event.status == EventStatus.published || event.isPostponed) && !event.hasEnded)
        ActionOption(
          icon: LucideIcons.megaphone,
          title: 'Message interested people',
          subtitle: 'Up to 300 characters, e.g. "Room changed to 702"',
          onTap: () {
            Navigator.pop(sheet);
            showMessageInterested(context, ref, event);
          },
        ),
      if (event.hasEnded && !event.isCancelled && !event.isDraft)
        ActionOption(
          icon: LucideIcons.star,
          title: 'Feedback',
          subtitle: 'Average rating and anonymous comments',
          onTap: () {
            Navigator.pop(sheet);
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => FeedbackScreen(event: event)));
          },
        ),
      if (event.status == EventStatus.published || event.isPostponed) ...[
        ActionOption(
          icon: LucideIcons.refreshCcw,
          title: 'Postpone',
          subtitle: 'Choose a new date; interested people are told',
          onTap: () {
            Navigator.pop(sheet);
            _postpone(context, ref, event);
          },
        ),
        ActionOption(
          icon: LucideIcons.circleX,
          title: 'Cancel event',
          subtitle: 'Interested people are told; a banner shows on the card',
          destructive: true,
          onTap: () {
            Navigator.pop(sheet);
            _cancel(context, ref, event);
          },
        ),
      ],
      ActionOption(
        icon: LucideIcons.trash2,
        title: 'Delete',
        destructive: true,
        onTap: () async {
          Navigator.pop(sheet);
          final ok = await confirmDialog(
            context,
            title: 'Delete this event?',
            message: 'The event and its photos are removed for everyone, and interested people are told. '
                'This cannot be undone.',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (!ok || !context.mounted) return;
          await _run(context, ref, 'Event deleted.', () => ref.read(eventRepositoryProvider).deleteEvent(event),
              popDetails: true);
        },
      ),
    ],
  );
}

Future<void> _run(
  BuildContext context,
  WidgetRef ref,
  String done,
  Future<void> Function() action, {
  bool success = false,
  bool popDetails = false,
}) async {
  try {
    await action();
    ref.read(eventsVersionProvider.notifier).bump();
    if (success) Haptics.success();
    if (!context.mounted) return;
    showSnack(context, done, success: true);
    if (popDetails && Navigator.of(context).canPop()) Navigator.of(context).pop();
  } on AppException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  }
}

Future<void> _cancel(BuildContext context, WidgetRef ref, EventItem event) async {
  final note = await _askReason(context,
      title: 'Cancel event', hint: 'e.g. The venue is not available', action: 'Cancel event');
  if (note == null || !context.mounted) return;
  await _run(context, ref, 'Event cancelled. Interested people will be told.',
      () => ref.read(eventRepositoryProvider).cancel(event.id, note));
}

Future<void> _postpone(BuildContext context, WidgetRef ref, EventItem event) async {
  final result = await showDialog<(DateTime, DateTime?, String)>(
    context: context,
    builder: (_) => _PostponeDialog(
      event: event,
      maxLeadDays: ref.read(appLimitsProvider).value?.maxLeadDays ?? AppRules.maxLeadDays,
    ),
  );
  if (result == null || !context.mounted) return;
  await _run(context, ref, 'Event postponed. Interested people will be told.',
      () => ref.read(eventRepositoryProvider).postpone(event.id, result.$1, result.$2, result.$3));
}

Future<String?> _askReason(BuildContext context,
        {required String title, required String hint, required String action}) =>
    showTextPrompt(
      context,
      title: title,
      label: 'Reason (shown on the event)',
      hint: hint,
      actionLabel: action,
      cancelLabel: 'Back',
      maxLength: AppRules.statusNoteMax,
      maxLines: 3,
      validator: (v) => (v ?? '').trim().length < 3 ? 'Give a short reason' : null,
    );

class _PostponeDialog extends StatefulWidget {
  const _PostponeDialog({required this.event, required this.maxLeadDays});

  final EventItem event;
  final int maxLeadDays;

  @override
  State<_PostponeDialog> createState() => _PostponeDialogState();
}

class _PostponeDialogState extends State<_PostponeDialog> {
  final _note = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final now = DateTime.now().toUtc();
    String? err;
    if (_start == null) {
      err = 'Choose the new start date and time.';
    } else if (_start!.isBefore(now.add(AppRules.minLead))) {
      err = 'The new start must be at least 1 hour from now.';
    } else if (startWindowProblem(_start!, now: now, maxLeadDays: widget.maxLeadDays) case final m?) {
      err = '$m.';
    } else if (widget.event.registrationClosesAt != null && _start!.isBefore(widget.event.registrationClosesAt!)) {
      // CR-01.2.9.
      err = 'Move the registration deadline first.';
    } else if (_end != null && _end!.isBefore(_start!)) {
      err = 'The end must be after the start.';
    } else if (_end != null && _end!.difference(_start!) > AppRules.maxDuration) {
      err = 'An event can last at most 7 days.';
    } else if (_note.text.trim().length < 3) {
      err = 'Give a short reason.';
    }
    if (err != null) {
      Haptics.error();
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, (_start!, _end, _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Postpone event'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DateTimeField(
                label: 'New start',
                value: _start,
                onChanged: (v) => setState(() => _start = v),
                first: DateTime.now(),
                last: DateTime.now().add(Duration(days: widget.maxLeadDays)),
                showDistance: true,
              ),
              const SizedBox(height: 10),
              DateTimeField(
                label: 'New end (optional)',
                value: _end,
                onChanged: (v) => setState(() => _end = v),
                first: _start ?? DateTime.now(),
                last: (_start ?? DateTime.now()).add(AppRules.maxDuration),
                propose: _start?.add(const Duration(hours: 2)),
                optional: true,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                maxLength: AppRules.statusNoteMax,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Reason', hintText: 'e.g. Clash with mid-term exams'),
              ),
              if (_error != null)
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
          FilledButton(onPressed: _submit, child: const Text('Postpone')),
        ],
      );
}

/// R4.8 – report an event with a reason.
Future<void> showReportDialog(BuildContext context, WidgetRef ref, EventItem event) async {
  final picked = await showDialog<(ReportReason, String)>(context: context, builder: (_) => const _ReportDialog());
  if (picked == null || !context.mounted) return;
  try {
    await ref.read(eventRepositoryProvider).report(event.id, picked.$1, picked.$2);
    if (context.mounted) showSnack(context, 'Thank you. A Super Admin will review it.', success: true);
  } on AppException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  }
}

/// Owns its controller (CR-22.5.2).
class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _details = TextEditingController();
  var _reason = ReportReason.falseInformation;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Guide v2, section 11 – reasons as selectable rows, the chosen one in
    // the danger tint; Send report in rose.
    return AlertDialog(
      title: Row(children: [
        IconTile(icon: LucideIcons.flag, tone: p.danger, size: 40),
        const SizedBox(width: 12),
        const Expanded(child: Text('Report this event')),
      ]),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RadioGroup<ReportReason>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v ?? _reason),
            child: Column(
              children: [
                for (final r in ReportReason.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: _reason == r ? p.danger.bg : p.fieldFill,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: _reason == r ? p.errorText : p.fieldBorder, width: _reason == r ? 1.5 : 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: RadioListTile<ReportReason>(
                        value: r,
                        dense: true,
                        activeColor: p.errorText,
                        contentPadding: const EdgeInsets.only(left: 4, right: 10),
                        title: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _details,
            maxLength: AppRules.reportDetailsMax,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Details (optional)'),
          ),
          Text('A Super Admin will review your report. The organizer does not see who reported.',
              style: TextStyle(fontSize: 12, color: p.mutedText)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: solidButton(AppColors.rose),
          onPressed: () => Navigator.pop(context, (_reason, _details.text.trim())),
          child: const Text('Send report'),
        ),
      ],
    );
  }
}
