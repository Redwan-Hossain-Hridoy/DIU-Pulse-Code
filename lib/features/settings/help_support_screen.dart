import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/env.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/providers.dart';
import '../../state/session.dart';

/// CR-06.2 – Help & Support: FAQ (16 questions), Report a problem,
/// Request to correct my details and the reply time from App settings.
class HelpSupportScreen extends ConsumerWidget {
  const HelpSupportScreen({super.key});

  static const _system = MethodChannel('diu_pulse/system');

  /// CR-06.2.1 – the questions and short, friendly answers.
  static const faq = <(String, String)>[
    ('How do I register for an event?',
        'Use the Register button on the event, or follow the organizer\'s instructions in the description. '
            'Interested doesn\'t register you.'),
    ('What does Interested do?',
        'Tap ☆ on an event to keep it in My Events → Interested, get reminders 1 day and 1 hour before it starts, '
            'and alerts when it changes, is postponed or cancelled.'),
    ('Can organizers see that I\'m interested?',
        'No. Nobody sees who is interested or how many people are – not even the organizer.'),
    ('Why did an event disappear?',
        'Events are deleted automatically 24 hours after they end. A cancelled event is deleted the same way, and '
            'an event can also be taken down for review.'),
    ('How do I follow a club or a category?',
        'Open My Events → Organizers and tap Follow, or use Settings → Notification settings → Follow.'),
    ('How do I get notifications only for some clubs?',
        'Follow those clubs or categories. When you follow something, new-event alerts come only from what you '
            'follow; following nothing means all new events.'),
    ('Why am I not getting notifications?',
        'Check that notifications are allowed for DIU Pulse in the phone\'s settings, that battery saver doesn\'t '
            'stop the app, and your quiet hours and frequency in Notification settings.'),
    ('How do I turn on email for important changes?',
        'Settings → Notification settings → Email: "Email me about major changes". Emails come only for events '
            'you marked Interested that are cancelled, postponed, or change their date, time or venue.'),
    ('How do I change my name?', 'Settings → your profile → Edit name.'),
    ('How do I change or reset my password?',
        'Signed in: Settings → Change password. Signed out: Forgot password? on the sign-in page.'),
    ('How do I save sign-in details on my phone?',
        'After you sign in, your phone\'s password manager (for example Google Password Manager) may offer to save '
            'them. DIU Pulse never stores your password.'),
    ('How do I report a wrong or harmful event?',
        'Open the event and tap Report. Choose a reason and add details if you like.'),
    ('How do I save an event photo?',
        'Open the photo full screen and tap Download, or long-press a photo in the event. It is saved to '
            'Pictures/DIU Pulse.'),
    ('How do I delete my account, and what is deleted?',
        'Settings → Delete account. Your profile, Interested marks, ratings and comments, follows, alerts and '
            'settings are deleted.'),
    ('How can my club or institute use DIU Pulse?',
        'Write to us through Help & Support. A Super Admin can add your organizer and its Admins.'),
    ('How do I update the app?',
        'When a new version is out, the app shows "Update available" — tap Update now. The Google Play version '
            'updates through Google Play; the version from GitHub downloads the update, checks it and opens Android\'s '
            'installer (Android asks once to allow this).'),
  ];

  Future<String> _device() async {
    try {
      final m = await _system.invokeMapMethod<String, Object?>('deviceInfo');
      return 'Phone: ${m?['model'] ?? 'unknown'}\nAndroid: ${m?['android'] ?? '?'} (SDK ${m?['sdk'] ?? '?'})';
    } catch (_) {
      return 'Phone: unknown';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final reply = (ref.watch(appLimitsProvider).value ?? AppLimits.defaults).supportReplyText;
    final p = context.palette;

    Future<void> mail(String subject, String intro, {bool details = false, bool device = false}) async {
      final info = await PackageInfo.fromPlatform();
      final phone = device ? '\n${await _device()}' : '';
      final who = profile == null || !details ? '' : _details(profile);
      if (!context.mounted) return;
      await LinkOpener.email(
        context,
        subject: 'DIU Pulse – $subject',
        body: '$intro$who\n\nApp version: ${info.version} (${info.buildNumber})$phone\n',
      );
    }

    Future<void> correct() async {
      if (profile == null) return;
      if (profile.role == UserRole.user) {
        // CR-06.2.3 – Users change their name themselves.
        final go = await confirmDialog(
          context,
          title: 'Request to correct my details',
          message: 'You can change your name yourself in Settings → Edit name. For anything else, for example a '
              'wrong email, write to us.',
          confirmLabel: 'Write an email',
          cancelLabel: 'Close',
        );
        if (!go) return;
        await mail('Correction request', 'Please correct the following:\n\n', details: true);
      } else {
        await mail('Correction request', 'Please correct these details (current values below):\n\n', details: true);
      }
    }

    return GradientScaffold(
      title: 'Help & Support',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SectionCard(
            title: 'QUESTIONS',
            children: [for (final (q, a) in faq) _Faq(q, a)],
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'WRITE TO US',
            children: [
              ListTile(
                leading: IconTile(icon: LucideIcons.bug, tone: p.danger, size: 40),
                trailing: Icon(LucideIcons.externalLink, size: 16, color: p.mutedText),
                title: const Text('Report a problem', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Something does not work as expected'),
                onTap: () => mail(
                  'Problem report',
                  'Screen / step:\nWhat I did:\nWhat I expected:\nWhat happened:\n',
                  device: true,
                ),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.notebookPen, tone: p.info, size: 40),
                trailing: Icon(LucideIcons.externalLink, size: 16, color: p.mutedText),
                title: const Text('Request to correct my details'),
                subtitle: const Text('For example a wrong email'),
                onTap: correct,
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.lightbulb, tone: p.warning, size: 40),
                trailing: Icon(LucideIcons.externalLink, size: 16, color: p.mutedText),
                title: const Text('Suggest an idea'),
                onTap: () => mail('Suggestion', 'My idea:\n'),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.userMinus, tone: p.danger, size: 40),
                trailing: Icon(LucideIcons.externalLink, size: 16, color: p.mutedText),
                title: const Text('Delete my account by email'),
                subtitle: const Text('If you cannot use Settings → Delete account'),
                onTap: () => mail('Account deletion request', 'Please delete my DIU Pulse account and data.\n',
                    details: true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Support email: ${Env.supportEmail}\n$reply',
              textAlign: TextAlign.center, style: TextStyle(color: p.mutedText, fontSize: 12.5)),
        ],
      ),
    );
  }

  static String _details(Profile p) => [
        '',
        '',
        'Name: ${p.fullName}',
        'Email: ${p.email}',
        if ((p.idNumber ?? '').isNotEmpty) '${p.idLabel}: ${p.idNumber}',
        if ((p.departmentName ?? p.officeOrDepartment ?? '').isNotEmpty)
          'Department / office: ${p.departmentName ?? p.officeOrDepartment}',
        if ((p.designation ?? '').isNotEmpty) 'Designation: ${p.designation}',
        if ((p.mobile ?? '').isNotEmpty) 'Mobile: ${p.mobile}',
        if (p.organizerName != null) 'Organizer: ${p.organizerName}',
        'Role: ${p.role.label}',
      ].join('\n');
}

class _Faq extends StatelessWidget {
  const _Faq(this.q, this.a);

  final String q;
  final String a;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: context.palette.link,
        title: Text(q, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(a, style: TextStyle(color: context.palette.mutedText, height: 1.4))],
      );
}
