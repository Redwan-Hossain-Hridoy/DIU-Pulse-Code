import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/services/push_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/skeletons.dart';
import '../../data/models/event.dart';
import '../../data/models/notification.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/app_state.dart';
import '../../state/events_state.dart';
import '../../state/notifications_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../common/pickers.dart';
import 'frequency_cards.dart';
import '../../core/widgets/search_picker.dart';

/// Settings → Notification settings (B5 "Notification settings (all roles)",
/// B3 defaults, spec 9.6, 9.12, 10).
class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(notificationSettingsProvider);
    final profile = ref.watch(currentProfileProvider);
    return GradientScaffold(
      title: 'Notification settings',
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () =>
            const SingleChildScrollView(padding: EdgeInsets.all(16), child: CardSkeletonList(compact: true, count: 4)),
        error: (e, _) => ErrorRetry(
          message: e is AppException ? e.message : '$e',
          onRetry: () => ref.invalidate(notificationSettingsProvider),
        ),
        data: (s) => profile == null ? const SizedBox.shrink() : _Body(settings: s, profile: profile),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.settings, required this.profile});

  final NotificationSettings settings;
  final Profile profile;

  NotificationPrefs get p => settings.prefs;

  Future<void> _save(BuildContext context, WidgetRef ref, NotificationPrefs next) async {
    Haptics.tap();
    try {
      await ref.read(notificationSettingsProvider.notifier).updatePrefs(next);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _saveFollows(BuildContext context, WidgetRef ref, Follows next) async {
    try {
      await ref.read(notificationSettingsProvider.notifier).updateFollows(next);
      if (context.mounted) {
        showSnack(
          context,
          next.isEmpty
              ? 'You will hear about every new event.'
              : 'Saved. New events now come only from what you follow.',
          success: true,
        );
      }
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = p.master;
    final muted = context.palette.mutedText;
    Widget toggle(
      String title,
      String? subtitle,
      bool value,
      NotificationPrefs Function(bool v) change, {
      bool enabled = true,
      IconData? icon,
    }) => SwitchListTile(
      secondary: icon == null ? null : IconTile(icon: icon, tone: context.palette.info, size: 40),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: value,
      onChanged: enabled ? (v) => _save(context, ref, change(v)) : null,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        if (ref.watch(dataModeProvider) == DataMode.live) const _PermissionBanner(),
        SectionCard(
          title: 'GENERAL',
          children: [
            toggle(
              'Notifications',
              on ? 'On — choose below what you hear about' : 'Off — only the Alerts list is kept',
              on,
              (v) => p.copyWith(master: v),
              icon: on ? LucideIcons.bellRing : LucideIcons.bellOff,
            ),
            toggle(
              'Notification vibration',
              'Notifications vibrate the phone',
              p.vibration,
              (v) => p.copyWith(vibration: v),
              enabled: on,
              icon: LucideIcons.vibrate,
            ),
            toggle(
              'Touch haptics',
              'Short taps you feel while using the app',
              p.touchHaptics,
              (v) => p.copyWith(touchHaptics: v),
              icon: LucideIcons.pointer,
            ),
          ],
        ),
        const SizedBox(height: 14),
        // CR-24.3: three coloured cards instead of a list.
        SectionCard(
          title: 'FREQUENCY',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: FrequencyCards(
                value: p.frequency,
                enabled: on,
                onChanged: (f) => _save(context, ref, p.copyWith(frequency: f)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _FollowSection(settings: settings, enabled: on, onSave: (f) => _saveFollows(context, ref, f)),
        const SizedBox(height: 14),
        SectionCard(
          title: 'REMINDERS',
          children: [
            toggle(
              '1 day before',
              null,
              p.reminder1d,
              (v) => p.copyWith(reminder1d: v),
              enabled: on,
              icon: LucideIcons.calendarCheck,
            ),
            toggle(
              '1 hour before',
              null,
              p.reminder1h,
              (v) => p.copyWith(reminder1h: v),
              enabled: on,
              icon: LucideIcons.alarmClock,
            ),
          ],
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'ALERTS',
          children: [
            toggle(
              'New events',
              'From organizers and categories you follow',
              p.newEvents,
              (v) => p.copyWith(newEvents: v),
              enabled: on,
              icon: LucideIcons.sparkles,
            ),
            toggle(
              'Event updates',
              'Date, time, venue or title changes of events you marked Interested',
              p.updates,
              (v) => p.copyWith(updates: v),
              enabled: on,
              icon: LucideIcons.calendarCog,
            ),
            toggle(
              'Cancellations and postponements',
              'Always sent, even during quiet hours',
              p.cancellations,
              (v) => p.copyWith(cancellations: v),
              enabled: on,
              icon: LucideIcons.calendarX,
            ),
            // CR-01.2.10.
            toggle(
              'Registration deadlines',
              '"Registration closes tomorrow" for events you marked Interested',
              p.registrationDeadlines,
              (v) => p.copyWith(registrationDeadlines: v),
              enabled: on,
              icon: LucideIcons.hourglass,
            ),
          ],
        ),
        const SizedBox(height: 14),
        // CR-17.2.1 – optional email, off by default.
        SectionCard(
          title: 'EMAIL',
          children: [
            toggle(
              'Email me about major changes',
              "Email me when an event I'm interested in is cancelled, postponed, or changes its date, "
                  'time or venue',
              p.emailMajorChanges,
              (v) => p.copyWith(emailMajorChanges: v),
              icon: LucideIcons.mail,
            ),
          ],
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'QUIET HOURS',
          children: [
            toggle(
              'Quiet hours',
              'New events and reminders wait until quiet hours end',
              p.quietEnabled,
              (v) => p.copyWith(quietEnabled: v),
              enabled: on,
              icon: LucideIcons.moon,
            ),
            ListTile(
              enabled: on && p.quietEnabled,
              leading: IconTile(icon: LucideIcons.moon, tone: context.palette.info, size: 40),
              title: const Text('From'),
              trailing: Text(_clock(p.quietStart), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => _pickTime(context, ref, p.quietStart, (m) => p.copyWith(quietStart: m)),
            ),
            ListTile(
              enabled: on && p.quietEnabled,
              leading: IconTile(icon: LucideIcons.sunset, tone: context.palette.info, size: 40),
              title: const Text('To'),
              trailing: Text(_clock(p.quietEnd), style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => _pickTime(context, ref, p.quietEnd, (m) => p.copyWith(quietEnd: m)),
            ),
          ],
        ),
        if (profile.isAdmin) ...[
          const SizedBox(height: 14),
          SectionCard(
            title: 'ADMIN',
            children: [
              toggle(
                'Changes by co-admins',
                'When another admin edits, cancels or deletes an event',
                p.adminCoadminChanges,
                (v) => p.copyWith(adminCoadminChanges: v),
                enabled: on,
                icon: LucideIcons.userCog,
              ),
              // CR-20.
              toggle(
                'Reports about our events',
                'When someone reports one of your organizer\'s events',
                p.adminReports,
                (v) => p.copyWith(adminReports: v),
                enabled: on,
                icon: LucideIcons.flag,
              ),
            ],
          ),
        ],
        if (profile.isSuperAdmin) ...[
          const SizedBox(height: 14),
          SectionCard(
            title: 'SUPER ADMIN',
            children: [
              toggle(
                'New reports',
                'When someone reports an event',
                p.superNewReports,
                (v) => p.copyWith(superNewReports: v),
                enabled: on,
                icon: LucideIcons.flag,
              ),
              toggle(
                'Admin and organizer changes',
                'Admins added, removed or suspended',
                p.superAdminChanges,
                (v) => p.copyWith(superAdminChanges: v),
                enabled: on,
                icon: LucideIcons.shieldCheck,
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Every notification is also kept in Alerts for 30 days, even if notifications are off. '
          'Times are Dhaka time.',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    );
  }

  static String _clock(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    int current,
    NotificationPrefs Function(int minutes) change,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: 'Dhaka time',
    );
    if (picked == null || !context.mounted) return;
    await _save(context, ref, change(picked.hour * 60 + picked.minute));
  }
}

class _FollowSection extends ConsumerWidget {
  const _FollowSection({required this.settings, required this.enabled, required this.onSave});

  final NotificationSettings settings;
  final bool enabled;
  final Future<void> Function(Follows f) onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ref0 = ref.watch(referenceDataProvider).value ?? ReferenceData.empty;
    final counts = ref.watch(upcomingCountsProvider).value ?? UpcomingCounts.none;
    final f = settings.follows;
    String names(Set<String> ids, Iterable<({String id, String name})> all) {
      if (ids.isEmpty) return 'None';
      final list = [
        for (final x in all)
          if (ids.contains(x.id)) x.name,
      ];
      final shown = list.take(2).join(', ');
      return list.length > 2 ? '$shown and ${list.length - 2} more' : shown;
    }

    final orgs = [for (final o in ref0.organizers) (id: o.id, name: o.name)];
    final cats = [for (final c in ref0.categories) (id: c.id, name: c.name)];
    return SectionCard(
      title: 'FOLLOW',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            f.isEmpty
                ? 'You follow nothing, so you hear about every new event. Follow organizers or categories to '
                      'hear only about those.'
                : 'You hear about new events only from what you follow.'
                      '${settings.prefs.frequency == NotifFrequency.important ? ' "Important only" uses followed organizers.' : ''}',
            style: TextStyle(color: context.palette.mutedText, fontSize: 12.5),
          ),
        ),
        ListTile(
          enabled: enabled,
          leading: IconTile(icon: LucideIcons.usersRound, tone: context.palette.info, size: 40),
          title: const Text('Organizers'),
          subtitle: Text(names(f.organizers, orgs)),
          trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
          onTap: () async {
            Haptics.tap();
            final picked = await showMultiPicker<String>(
              context,
              title: 'Follow organizers',
              options: organizerOptions(ref0, counts: counts),
              selected: f.organizers,
              noun: 'organizer',
            );
            if (picked != null) await onSave(f.copyWith(organizers: picked));
          },
        ),
        ListTile(
          enabled: enabled,
          leading: IconTile(icon: LucideIcons.shapes, tone: context.palette.info, size: 40),
          title: const Text('Categories'),
          subtitle: Text(names(f.categories, cats)),
          trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
          onTap: () async {
            Haptics.tap();
            final picked = await showMultiPicker<String>(
              context,
              title: 'Follow categories',
              options: categoryOptions(ref0, counts: counts),
              selected: f.categories,
              noun: 'category',
            );
            if (picked != null) await onSave(f.copyWith(categories: picked));
          },
        ),
      ],
    );
  }
}

/// Spec 9.6 step 4: if permission was refused, the inbox still works and
/// this banner offers to turn notifications on.
class _PermissionBanner extends StatefulWidget {
  const _PermissionBanner();

  @override
  State<_PermissionBanner> createState() => _PermissionBannerState();
}

class _PermissionBannerState extends State<_PermissionBanner> with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings screen.
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final g = await PushService.permissionGranted();
    if (mounted) setState(() => _granted = g);
  }

  Future<void> _allow() async {
    final ok = await PushService.requestPermission();
    if (!ok) await PushService.openSystemSettings();
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        color: context.palette.warning.bg,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(LucideIcons.bellOff, color: AppColors.amber),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Notifications are blocked on this phone',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Alerts still collects everything, but nothing will pop up. '
                'Allow notifications to get reminders and cancellations on time.',
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _allow,
                icon: const Icon(LucideIcons.bellRing),
                label: const Text('Allow notifications'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
