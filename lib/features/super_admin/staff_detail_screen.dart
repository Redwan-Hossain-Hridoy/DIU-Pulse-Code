import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../data/models/admin.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/admin_state.dart';
import '../../state/session.dart';
import 'staff_form_screen.dart';

/// Details of an Admin or Super Admin with the actions a Super Admin may
/// take (spec 4.8): edit, remove role, suspend / reactivate, transfer Original.
class StaffDetailScreen extends ConsumerWidget {
  const StaffDetailScreen({super.key, required this.member, this.organizer});

  final StaffMember member;
  final Organizer? organizer;

  Future<void> _run(BuildContext context, WidgetRef ref, String done, Future<void> Function() action,
      {bool pop = true}) async {
    try {
      await action();
      Haptics.success();
      ref.read(staffVersionProvider.notifier).bump();
      if (!context.mounted) return;
      showSnack(context, done, success: true);
      if (pop) Navigator.of(context).pop();
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentProfileProvider);
    final repo = ref.read(adminRepositoryProvider);
    final p = context.palette;
    final isMe = me?.id == member.id;
    final iAmOriginal = me?.isOriginalSuperAdmin ?? false;
    final targetIsSuper = member.role == UserRole.superAdmin;
    final canEdit = !targetIsSuper || iAmOriginal || isMe;
    final canSuspend = !member.isOriginal && !isMe && (!targetIsSuper || iAmOriginal);

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(label, style: TextStyle(color: p.mutedText))),
            Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

    return GradientScaffold(
      title: member.role.label,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    ProfileAvatar(personType: member.personType, role: member.role, size: 56),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(member.fullName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text(
                          [
                            member.personType.label,
                            if (member.isOriginal) 'Original Super Admin',
                            if (member.suspended) 'SUSPENDED',
                          ].join(' · '),
                          style: TextStyle(color: member.suspended ? AppColors.error : p.mutedText),
                        ),
                      ]),
                    ),
                  ]),
                  const Divider(height: 24),
                  row('Email', member.email),
                  row('Mobile', member.mobile),
                  row(member.personType == PersonType.student ? 'Student ID' : 'Employee ID', member.idNumber),
                  row(member.personType == PersonType.student ? 'Department' : 'Office or department', member.departmentOrOffice),
                  if (member.designation != null) row('Designation', member.designation!),
                  if (organizer != null || member.organizerName != null)
                    row('Organizer', organizer?.name ?? member.organizerName!),
                  if (member.since != null) row(member.role == UserRole.admin ? 'Admin since' : 'Since', Fmt.date(member.since!)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // CR-24.1: every action is a button-style option.
          ...[
            if (canEdit)
              ActionOption(
                icon: LucideIcons.pencil,
                title: 'Edit details',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => StaffFormScreen(role: member.role, existing: member, organizer: organizer),
                )),
              ),
            if (member.role == UserRole.admin)
              ActionOption(
                icon: LucideIcons.userMinus,
                title: 'Remove Admin role',
                subtitle: 'The account becomes a User account with only name and email',
                destructive: true,
                onTap: () async {
                  final ok = await confirmDialog(context,
                      title: 'Remove Admin role?',
                      message: '${member.fullName} will no longer manage '
                          '${organizer?.name ?? member.organizerName ?? 'this organizer'}. '
                          'Their staff details are deleted; name and email stay.',
                      confirmLabel: 'Remove',
                      destructive: true);
                  if (ok && context.mounted) {
                    await _run(context, ref, 'Admin role removed.', () => repo.removeAdminRole(member.id));
                  }
                },
              ),
            if (targetIsSuper && iAmOriginal && !isMe) ...[
              ActionOption(
                icon: LucideIcons.award,
                tone: context.palette.extra,
                title: 'Transfer Original status',
                subtitle: 'They become the Original Super Admin; you stay a Super Admin',
                onTap: () async {
                  final ok = await confirmDialog(context,
                      title: 'Transfer Original status?',
                      message: '${member.fullName} will become the system owner and the only one who can manage '
                          'Super Admins. You cannot undo this yourself.',
                      confirmLabel: 'Transfer',
                      destructive: true,
                      typeToConfirm: 'TRANSFER');
                  if (ok && context.mounted) {
                    await _run(context, ref, 'Original status transferred.', () async {
                      await repo.transferOriginal(member.id);
                      await ref.read(sessionProvider.notifier).refreshProfile();
                    });
                  }
                },
              ),
              ActionOption(
                icon: LucideIcons.shieldOff,
                title: 'Remove Super Admin role',
                destructive: true,
                onTap: () async {
                  final ok = await confirmDialog(context,
                      title: 'Remove Super Admin role?',
                      message: '${member.fullName} becomes a User account. Their staff details are deleted; '
                          'name and email stay.',
                      confirmLabel: 'Remove',
                      destructive: true);
                  if (ok && context.mounted) {
                    await _run(context, ref, 'Super Admin role removed.', () => repo.removeSuperAdmin(member.id));
                  }
                },
              ),
            ],
            if (canSuspend)
              ActionOption(
                icon: member.suspended ? LucideIcons.lockOpen : LucideIcons.ban,
                title: member.suspended ? 'Reactivate account' : 'Suspend account',
                subtitle: member.suspended
                    ? 'They can sign in again'
                    : 'They cannot sign in or change anything until reactivated',
                destructive: !member.suspended,
                onTap: () async {
                  final ok = await confirmDialog(context,
                      title: member.suspended ? 'Reactivate?' : 'Suspend ${member.fullName}?',
                      message: member.suspended
                          ? 'The account can be used again.'
                          : 'The account is blocked immediately on every phone.',
                      confirmLabel: member.suspended ? 'Reactivate' : 'Suspend',
                      destructive: !member.suspended);
                  if (ok && context.mounted) {
                    await _run(context, ref, member.suspended ? 'Account reactivated.' : 'Account suspended.',
                        () => repo.setSuspended(member.id, !member.suspended));
                  }
                },
              ),
          ].expand((w) => [w, const SizedBox(height: 10)]),
          const SizedBox(height: 10),
          Text(
            'Every change is recorded in the Activity Log.',
            style: TextStyle(color: p.mutedText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
