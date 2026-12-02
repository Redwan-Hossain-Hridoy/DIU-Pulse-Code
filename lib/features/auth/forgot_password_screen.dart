import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/demo/demo_store.dart';
import '../../state/app_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import 'otp_screen.dart';

/// Forgot password for every role (R2.8, spec 4.6): email → code → new password.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      Haptics.error();
      return;
    }
    final email = Validators.normalizeEmail(_email.text);
    final repo = ref.read(authRepositoryProvider);
    final demo = ref.read(dataModeProvider) == DataMode.demo;
    setState(() => _busy = true);
    try {
      await repo.sendPasswordResetCode(email);
      if (!mounted) return;
      // Spec 4.6 – the same neutral message whether or not the account exists.
      showSnack(context, 'If an account exists for $email, a code has been sent.');
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (ctx) => OtpScreen(
          email: email,
          title: 'Reset password',
          demoHint: demo ? 'Demo mode: the code is ${DemoStore.demoCode}' : null,
          onResend: () => repo.sendPasswordResetCode(email),
          onVerify: (code) async {
            await repo.verifyPasswordResetCode(email, code);
            if (!ctx.mounted) return;
            await Navigator.of(ctx).pushReplacement(
              MaterialPageRoute(builder: (_) => const _NewPasswordScreen()),
            );
          },
        ),
      ));
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      title: 'Forgot password',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 1, label: 'Your email'),
              const SizedBox(height: 20),
              FrostedCard(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        GradientIconTile(icon: LucideIcons.keyRound, size: 44),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text('We will email you a code to choose a new password.',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _email,
                      label: 'Email',
                      hint: 'name@diu.edu.bd',
                      keyboardType: TextInputType.emailAddress,
                      prefixIcon: LucideIcons.atSign,
                      validator: (v) => Validators.signInEmail(v, adminPortal: true),
                      onSubmitted: (_) => _send(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              BusyButton(label: 'Send code', icon: LucideIcons.send, busy: _busy, onPressed: _send),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewPasswordScreen extends ConsumerStatefulWidget {
  const _NewPasswordScreen();

  @override
  ConsumerState<_NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<_NewPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      Haptics.error();
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).setNewPassword(_password.text);
      // Spec 4.6 step 3 – sign out and ask the person to sign in again.
      await ref.read(sessionProvider.notifier).signOut(
            message: 'Password changed. Please sign in with your new password.',
          );
      Haptics.success();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      title: 'Choose a new password',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 3, label: 'Choose a new password'),
              const SizedBox(height: 20),
              FrostedCard(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppTextField(
                      controller: _password,
                      label: 'New password',
                      hint: '8+ characters with letters and digits (symbols allowed)',
                      obscure: true,
                      autofillHints: const [AutofillHints.newPassword],
                      validator: Validators.password,
                      helper: 'At least 8 characters with at least one letter and one digit.',
                    ),
                    const SizedBox(height: 14),
                    AppTextField(
                      controller: _confirm,
                      label: 'Confirm new password',
                      hint: 'Type it again',
                      obscure: true,
                      validator: (v) => Validators.confirmPassword(v, _password.text),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              BusyButton(label: 'Save password', icon: LucideIcons.check, busy: _busy, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}
