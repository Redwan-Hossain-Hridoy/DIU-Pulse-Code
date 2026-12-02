import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/services/push_service.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../state/app_state.dart';
import '../../state/notifications_state.dart';
import '../../state/session.dart';
import '../events/event_details_screen.dart';
import '../tour/app_tour.dart';

/// Lives around the signed-in shells and connects push messages to the app:
/// opens the event of a tapped notification (spec 9.10), refreshes the
/// Alerts badge when a message arrives, reloads the profile after an
/// account change, and shows the permission explainer once (spec 9.6).
class NotificationsBinder extends ConsumerStatefulWidget {
  const NotificationsBinder({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationsBinder> createState() => _NotificationsBinderState();
}

class _NotificationsBinderState extends ConsumerState<NotificationsBinder> {
  StreamSubscription<Map<String, dynamic>>? _messages;

  @override
  void initState() {
    super.initState();
    PushService.pendingOpen.addListener(_openPending);
    _messages = PushService.foregroundMessages.listen(_onMessage);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPending();
      // CR-19.4: on a first sign-in the explainer ends the tour instead.
      final me = ref.read(currentProfileProvider);
      if (me != null && AppTour.isPending(ref.read(sharedPrefsProvider), me.id)) return;
      maybeShowNotificationExplainer(ref);
    });
  }

  @override
  void dispose() {
    PushService.pendingOpen.removeListener(_openPending);
    _messages?.cancel();
    super.dispose();
  }

  void _onMessage(Map<String, dynamic> data) {
    if (!mounted) return;
    ref.read(inboxVersionProvider.notifier).bump();
    if (data['type'] == 'account_change') {
      // Role or status changed by a Super Admin: load the new profile.
      ref.read(sessionProvider.notifier).refreshProfile();
    }
  }

  Future<void> _openPending() async {
    final tap = PushService.pendingOpen.value;
    if (tap == null || !mounted) return;
    PushService.pendingOpen.value = null;
    if (tap.notificationId != null) unawaited(markNotificationRead(ref, tap.notificationId!));
    if (tap.type == 'account_change') unawaited(ref.read(sessionProvider.notifier).refreshProfile());
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    if (tap.eventId != null) {
      await nav.push(MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: tap.eventId!)));
    } else if (tap.type == 'event_cancelled') {
      final ctx = navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) showSnack(ctx, 'This event is no longer available.');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "Do not ask at first launch. After the first successful sign-in show a
/// short explainer" – once per account on this phone (spec 9.6). After a
/// first sign-in it is the end of the app tour (CR-19.4).
Future<void> maybeShowNotificationExplainer(WidgetRef ref) async {
  if (ref.read(dataModeProvider) != DataMode.live || !PushService.firebaseReady) return;
  final profile = ref.read(currentProfileProvider);
  if (profile == null) return;
  final prefs = ref.read(sharedPrefsProvider);
  final key = 'push.explained.${profile.id}';
  if (prefs.getBool(key) ?? false) return;
  if (await PushService.permissionGranted()) {
    await prefs.setBool(key, true);
    return;
  }
  await Future<void>.delayed(const Duration(milliseconds: 900));
  final ctx = navigatorKey.currentContext;
  if (ctx == null || !ctx.mounted) return;
  final allow = await showNotificationExplainer(ctx);
  await prefs.setBool(key, true);
  if (allow == true) {
    Haptics.tap();
    final ok = await PushService.requestPermission();
    final c2 = navigatorKey.currentContext;
    if (!ok && c2 != null && c2.mounted) {
      showSnack(c2, 'Notifications stay off. You can turn them on in Settings → Notification settings.');
    }
  }
}

/// Spec 9.6 explainer. The sheet grows with the text and scrolls, so it
/// fits small screens and large phone font sizes.
Future<bool?> showNotificationExplainer(BuildContext context) => showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => const NotificationExplainer(),
    );

class NotificationExplainer extends StatelessWidget {
  const NotificationExplainer({super.key});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: primary.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(LucideIcons.bellRing, size: 38, color: primary),
            ),
            const SizedBox(height: 14),
            const Text(
              'Get reminders for events you marked Interested',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'DIU Pulse can tell you about new events, changes and cancellations, and remind you '
              '1 day and 1 hour before. You choose what you get in Settings → Notification settings.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Allow'),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Not now'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
