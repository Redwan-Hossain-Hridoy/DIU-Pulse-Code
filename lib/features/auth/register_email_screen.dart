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
import '../../state/session.dart';
import 'otp_screen.dart';

/// Registration step 1 (spec 4.3): enter a DIU email and receive a code.
/// After the code is verified the root shows "Complete your profile".
class RegisterEmailScreen extends ConsumerStatefulWidget {
  const RegisterEmailScreen({super.key});

  @override
  ConsumerState<RegisterEmailScreen> createState() => _RegisterEmailScreenState();
}

class _RegisterEmailScreenState extends ConsumerState<RegisterEmailScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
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
    final session = ref.read(sessionProvider.notifier);
    final demo = ref.read(dataModeProvider) == DataMode.demo;
    setState(() => _busy = true);
    try {
      await session.sendSignUpCode(email);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => OtpScreen(
          email: email,
          title: 'Verify your email',
          demoHint: demo ? 'Demo mode: the code is ${DemoStore.demoCode}' : null,
          onResend: () => session.sendSignUpCode(email),
          onVerify: (code) async {
            final note = await session.verifySignUpCode(email, code);
            Haptics.success();
            final nav = navigatorKey.currentState;
            nav?.popUntil((r) => r.isFirst);
            final ctx = navigatorKey.currentContext;
            if (note != null && ctx != null && ctx.mounted) showSnack(ctx, note);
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
      title: 'Create account',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 1, label: 'Verify your email'),
              const SizedBox(height: 20),
              FrostedCard(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                child: AppTextField(
                  controller: _email,
                  label: 'Official DIU email',
                  hint: 'yourname@s.diu.edu.bd',
                  keyboardType: TextInputType.emailAddress,
                  prefixIcon: LucideIcons.atSign,
                  autofillHints: const [AutofillHints.email],
                  helper: 'Allowed: @diu.edu.bd, @s.diu.edu.bd, @daffodilvarsity.edu.bd, @hrdi.ac.',
                  info: 'Allowed: @diu.edu.bd, @s.diu.edu.bd, @daffodilvarsity.edu.bd and @hrdi.ac. '
                      'One email belongs to one account.',
                  validator: Validators.diuEmail,
                  onSubmitted: (_) => _send(),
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
