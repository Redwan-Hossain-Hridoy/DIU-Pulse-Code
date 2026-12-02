import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../data/models/event.dart';
import '../../state/engagement_state.dart';
import '../../state/providers.dart';

/// CR-04.4 – "Message interested people": up to 300 characters, a
/// confirmation (without a number, your decision D-1.1-9), 3 per event per day.
Future<void> showMessageInterested(BuildContext context, WidgetRef ref, EventItem event) async {
  final text = await showDialog<String>(context: context, builder: (_) => _MessageDialog(event: event));
  if (text == null || !context.mounted) return;
  final ok = await confirmDialog(
    context,
    title: 'Send this message?',
    message: 'This will notify everyone who marked this event Interested.',
    confirmLabel: 'Send',
  );
  if (!ok || !context.mounted) return;
  try {
    await ref.read(eventRepositoryProvider).sendEventMessage(event.id, text);
    Haptics.success();
    ref.read(engagementVersionProvider.notifier).bump();
    if (context.mounted) showSnack(context, 'Message sent to interested people.', success: true);
  } on AppException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  }
}

class _MessageDialog extends StatefulWidget {
  const _MessageDialog({required this.event});

  final EventItem event;

  @override
  State<_MessageDialog> createState() => _MessageDialogState();
}

class _MessageDialogState extends State<_MessageDialog> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _text.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Message interested people'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.event.title, style: TextStyle(color: context.palette.mutedText)),
          const SizedBox(height: 10),
          TextField(
            controller: _text,
            autofocus: true,
            maxLength: 300,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Message', hintText: 'e.g. Room changed to 702'),
          ),
          Text('It arrives as "Message from ${widget.event.organizerName}", also during quiet hours. '
              'At most 3 messages per event per day.',
              style: TextStyle(color: context.palette.mutedText, fontSize: 12)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: ready ? () => Navigator.pop(context, _text.text.trim()) : null,
          child: const Text('Next'),
        ),
      ],
    );
  }
}

/// CR-04.4.4 – each message is listed on the event for its admins (text,
/// time, sender).
class EventMessagesSection extends ConsumerWidget {
  const EventMessagesSection({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(eventMessagesProvider(event.id)).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Messages to interested people · ${list.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final m in list) ...[
              const Divider(height: 18),
              Text(m.body),
              const SizedBox(height: 2),
              Text('${Fmt.dateTime(m.createdAt)}${m.senderName == null ? '' : ' · ${m.senderName}'}',
                  style: TextStyle(color: p.mutedText, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}
