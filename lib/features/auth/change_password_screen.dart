import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../state/providers.dart';

/// Change password from Settings (R2.8, spec 4.7).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      Haptics.error();
      return;
    }
    if (_current.text == _next.text) {
      showSnack(context, 'The new password must be different from the current one.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).changePassword(_current.text, _next.text);
      // CR-15.1 / CR-15.2 – the password manager may update the saved one.
      TextInput.finishAutofillContext();
      Haptics.success();
      if (!mounted) return;
      showSnack(context, 'Password changed.', success: true);
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      title: 'Change password',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Form(
          key: _form,
          child: AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: _current,
                  label: 'Current password',
                  hint: 'Your current password',
                  obscure: true,
                  autofillHints: const [AutofillHints.password],
                  validator: (v) => (v ?? '').isEmpty ? 'Enter your current password' : null,
                ),
                const SizedBox(height: 14),
                AppTextField(
                  controller: _next,
                  label: 'New password',
                  hint: '8+ characters with letters and digits (symbols allowed)',
                  obscure: true,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: Validators.password,
                  info: 'At least 8 characters with letters and digits. Special characters are allowed.',
                ),
                const SizedBox(height: 14),
                AppTextField(
                  controller: _confirm,
                  label: 'Confirm new password',
                  hint: 'Type it again',
                  obscure: true,
                  validator: (v) => Validators.confirmPassword(v, _next.text),
                ),
                const SizedBox(height: 22),
                BusyButton(label: 'Change password', icon: LucideIcons.check, busy: _busy, onPressed: _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
