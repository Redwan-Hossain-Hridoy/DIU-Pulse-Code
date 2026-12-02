import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/widgets/action_option.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../state/admin_state.dart';
import '../../data/models/profile.dart';
import '../my_events/my_events_screen.dart';
import '../notifications/notification_settings_screen.dart';
import '../super_admin/activity_log_screen.dart';
import '../super_admin/app_settings_screen.dart';
import '../super_admin/super_admins_screen.dart';
import '../shell/role_shell.dart';
import '../staff/staff_directory_pdf.dart';
import '../staff/super_admin_contacts_screen.dart';
import 'delete_account_screen.dart';

/// Settings entries that belong to other features (My Events, Notification
/// settings, Super Admin lists, Delete account). Grows with each stage.
class SettingsExtensions {
  const SettingsExtensions({
    this.account = const [],
    this.management = const [],
    this.preferences = const [],
    this.danger = const [],
  });

  final List<Widget> account;
  final List<Widget> management;
  final List<Widget> preferences;
  final List<Widget> danger;

  static SettingsExtensions of(BuildContext context, WidgetRef ref, Profile profile) {
    void push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return SettingsExtensions(
      account: [
        // CR-03.1.10 – Users have the My Events tab; Admins and Super
        // Admins keep their tab bars and find the same screen here.
        if (profile.role != UserRole.user)
          ListTile(
            leading: IconTile(icon: LucideIcons.bookmark, tone: context.palette.warning),
            title: const Text('My Events'),
            subtitle: const Text('Interested, Following and Organizers'),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
            onTap: () => push(const MyEventsScreen()),
          ),
      ],
      management: [
        // CR-21 – whom Admins contact.
        if (profile.isAdmin)
          ListTile(
            leading: IconTile(icon: LucideIcons.headset, tone: context.palette.extra),
            title: const Text('Super Admins'),
            subtitle: const Text('Contacts of the Super Admins'),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
            onTap: () => push(const SuperAdminContactsScreen()),
          ),
        if (profile.isSuperAdmin) ...[
          // CR-23.
          ListTile(
            leading: IconTile(icon: LucideIcons.fileText, tone: context.palette.info),
            title: const Text('Staff directory (PDF)'),
            subtitle: const Text('Super Admins and Admins, for administration only'),
            trailing: const Icon(LucideIcons.share2),
            onTap: () => _staffDirectory(context, ref, profile),
          ),
          // CR-21.4.
          const _ShowMobileSwitch(),
          ListTile(
            leading: IconTile(icon: LucideIcons.shield, tone: context.palette.extra),
            title: const Text('Super Admins'),
            subtitle: Text(profile.isOriginalSuperAdmin
                ? 'Add, edit, remove, transfer Original status'
                : 'List and details'),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
            onTap: () => push(const SuperAdminsScreen()),
          ),
          // CR-05.5.
          ListTile(
            leading: IconTile(icon: LucideIcons.slidersHorizontal, tone: context.palette.extra),
            title: const Text('App settings'),
            subtitle: const Text('Limits, update notice, legal versions'),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
            onTap: () => push(const AppSettingsScreen()),
          ),
          ListTile(
            leading: IconTile(icon: LucideIcons.history, tone: context.palette.info),
            title: const Text('Activity Log'),
            subtitle: const Text('Who changed what (kept 180 days) · filters and export'),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
            onTap: () => push(const ActivityLogScreen()),
          ),
        ],
      ],
      preferences: [
        // CR-19.1.2.
        ListTile(
          leading: IconTile(icon: LucideIcons.flag, tone: context.palette.success),
          title: const Text('App tour'),
          subtitle: const Text('A one-minute tour of the main screens'),
          trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
          onTap: () => RoleShell.startTour(context),
        ),
        ListTile(
          leading: IconTile(icon: LucideIcons.bell, tone: context.palette.warning),
          title: const Text('Notification settings'),
          subtitle: const Text('Alerts, follows, reminders, quiet hours, haptics'),
          trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
          onTap: () => push(const NotificationSettingsScreen()),
        ),
      ],
      danger: [
        ActionOption(
          icon: LucideIcons.trash2,
          title: 'Delete account',
          subtitle: 'Removes your account and personal data',
          destructive: true,
          onTap: () => push(const DeleteAccountScreen()),
        ),
      ],
    );
  }
}

Future<void> _staffDirectory(BuildContext context, WidgetRef ref, Profile me) async {
  showSnack(context, 'Creating the staff directory…');
  try {
    final rows = await ref.read(adminRepositoryProvider).staffDirectory();
    await StaffDirectoryPdf.share(rows, createdBy: '${me.fullName} (${me.email})');
  } on AppException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) showSnack(context, "Couldn't create the PDF: $e", error: true);
  }
}

/// CR-21.4 – a Super Admin's own switch (default on).
class _ShowMobileSwitch extends ConsumerStatefulWidget {
  const _ShowMobileSwitch();

  @override
  ConsumerState<_ShowMobileSwitch> createState() => _ShowMobileSwitchState();
}

class _ShowMobileSwitchState extends ConsumerState<_ShowMobileSwitch> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    ref.read(adminRepositoryProvider).showMyMobileToAdmins().then((v) {
      if (mounted) setState(() => _on = v);
    }).catchError((Object _) {
      if (mounted) setState(() => _on = true);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
        secondary: const Icon(LucideIcons.phone),
        title: const Text('Show my mobile number to Admins'),
        subtitle: const Text('When off, Admins see your email only'),
        value: _on ?? true,
        onChanged: _on == null
            ? null
            : (v) async {
                setState(() => _on = v);
                try {
                  await ref.read(adminRepositoryProvider).setShowMyMobileToAdmins(v);
                } on AppException catch (e) {
                  if (!context.mounted) return;
                  setState(() => _on = !v);
                  showSnack(context, e.message, error: true);
                }
              },
      );
}
