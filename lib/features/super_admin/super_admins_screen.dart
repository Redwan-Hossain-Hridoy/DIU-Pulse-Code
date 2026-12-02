import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../data/models/admin.dart';
import '../../data/models/profile.dart';
import '../../state/admin_state.dart';
import '../../state/session.dart';
import 'organizer_detail_screen.dart' show findAccountToPromote;
import 'staff_detail_screen.dart';
import 'staff_form_screen.dart';
import '../../core/widgets/pulse_loader.dart';

/// B7 Settings → Super Admins: list and details for every Super Admin; the
/// Original can add, edit, remove and transfer Original status (R2.9, New-7).
class SuperAdminsScreen extends ConsumerWidget {
  const SuperAdminsScreen({super.key});

  /// CR-22.3.1 – two button-style options, then the type-first form.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final choice = await showActionSheet<String>(
      context,
      title: 'Add Super Admin',
      options: (sheet) => [
        ActionOption(
          icon: LucideIcons.userPlus,
          title: 'Create new Super Admin',
          onTap: () => Navigator.pop(sheet, 'create'),
        ),
        ActionOption(
          icon: LucideIcons.circleArrowUp,
          title: 'Promote existing account',
          onTap: () => Navigator.pop(sheet, 'promote'),
        ),
      ],
    );
    if (!context.mounted || choice == null) return;
    UserLookup? found;
    if (choice == 'promote') {
      found = await findAccountToPromote(context, ref, target: UserRole.superAdmin);
      if (found == null || !context.mounted) return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StaffFormScreen(role: UserRole.superAdmin, promote: found),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(superAdminsProvider);
    final me = ref.watch(currentProfileProvider);
    final original = me?.isOriginalSuperAdmin ?? false;
    final p = context.palette;
    return GradientScaffold(
      title: 'Super Admins',
      floatingActionButton: original
          ? GradientFab(
              onPressed: () => _add(context, ref),
              icon: LucideIcons.plus,
              label: 'Add Super Admin',
            )
          : null,
      body: list.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(message: '$e', onRetry: () => ref.invalidate(superAdminsProvider)),
        data: (items) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            if (!original)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Only the Original Super Admin can add or remove Super Admins.',
                  style: TextStyle(color: p.mutedText),
                ),
              ),
            for (final m in items)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: ProfileAvatar(personType: m.personType, role: UserRole.superAdmin, size: 42),
                  title: Text(
                    m.fullName + (m.id == me?.id ? ' (you)' : ''),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text([m.email, if (m.isOriginal) 'Original', if (m.suspended) 'Suspended'].join(' · ')),
                  trailing: m.isOriginal
                      ? const Icon(LucideIcons.award, color: AppColors.warning)
                      : const Icon(LucideIcons.chevronRight),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StaffDetailScreen(member: m))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
