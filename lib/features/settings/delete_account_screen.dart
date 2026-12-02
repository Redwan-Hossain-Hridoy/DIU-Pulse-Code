import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/env.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../state/session.dart';
import '../super_admin/super_admins_screen.dart';

/// R2.12 / spec 4.10 – Settings → Delete account (all roles). The person
/// types DELETE to confirm. The Original Super Admin must transfer that
/// status first.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _typed => _confirm.text.trim() == 'DELETE';

  Future<void> _delete() async {
    if (!_typed) {
      Haptics.error();
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Delete your account?',
      message: 'This cannot be undone. You will be signed out on every phone.',
      confirmLabel: 'Delete for good',
      destructive: true,
    );
    if (!ok || !mounted) return;
    Haptics.heavy();
    setState(() => _busy = true);
    try {
      // On success the root shows the portal with "Your account has been deleted."
      await ref.read(sessionProvider.notifier).deleteAccount();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      Haptics.error();
      showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final p = context.palette;
    final error = Theme.of(context).colorScheme.error;
    if (profile == null) return const SizedBox.shrink();

    Widget bullet(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.circleMinus, size: 16, color: error),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
            ],
          ),
        );

    return GradientScaffold(
      title: 'Delete account',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (profile.isOriginalSuperAdmin)
            Card(
              color: AppColors.warning.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(LucideIcons.shield, color: AppColors.warning),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text('Transfer the Original status first',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text('You are the Original Super Admin. Make another Super Admin the Original '
                        '(Settings → Super Admins → open a Super Admin → Transfer Original status), '
                        'then you can delete this account.'),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => const SuperAdminsScreen())),
                      icon: const Icon(LucideIcons.shield),
                      label: const Text('Open Super Admins'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('What is deleted', style: TextStyle(fontWeight: FontWeight.w800, color: error)),
                    const SizedBox(height: 10),
                    bullet('Your account: name, email, ID, department or office, mobile number and password'),
                    bullet('Your Interested marks, ratings and comments, and deleted alerts'),
                    bullet('Your follows, notification settings, alerts and this phone\'s registration'),
                    bullet('Your record of accepting the Terms and Privacy Policy'),
                    if (profile.role.isStaff)
                      bullet('Your ${profile.isSuperAdmin ? 'Super Admin' : 'Admin'} role. Events you posted stay '
                          'until they end and are then removed automatically.'),
                    const SizedBox(height: 6),
                    Text(
                      'It is removed from the app immediately, and from the encrypted backups within 8 weeks. '
                      'You can register again later with the same DIU email.',
                      style: TextStyle(color: p.mutedText, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const FieldLabel('Type DELETE to confirm'),
            TextField(
              controller: _confirm,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: 'DELETE'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: solidButton(AppColors.rose, minimumSize: const Size.fromHeight(52)),
                onPressed: _busy || !_typed ? null : _delete,
                icon: _busy ? const ButtonSpinnerSmall(color: Colors.white) : const Icon(LucideIcons.trash2),
                label: const Text('Delete my account'),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            'Cannot open the app? Email ${Env.supportEmail} from your registered address with the subject '
            '"Delete my DIU Pulse account". Requests are handled within 30 days.',
            style: TextStyle(color: p.mutedText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
