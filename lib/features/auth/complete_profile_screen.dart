import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/profile.dart';
import '../../state/app_state.dart';
import '../../state/session.dart';
import '../legal/legal_screen.dart';
import '../tour/app_tour.dart';

/// Registration step 3 (CR-12.1.1): name, password, confirm password and the
/// Terms and Privacy tick-box → Create account. Users are no longer asked
/// for type, ID, department, designation or mobile (CR-12.1.2). Also shown
/// when a registration was interrupted.
class CompleteProfileScreen extends ConsumerStatefulWidget {
  const CompleteProfileScreen({super.key, required this.email});

  final String email;

  @override
  ConsumerState<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends ConsumerState<CompleteProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _emailField = TextEditingController(text: widget.email);
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _agree = false;
  bool _busy = false;
  bool _triedSubmit = false;

  @override
  void dispose() {
    for (final c in [_name, _password, _confirm, _emailField]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _triedSubmit = true);
    if (!_form.currentState!.validate()) {
      Haptics.error();
      showSnack(context, 'Please correct the highlighted fields.', error: true);
      return;
    }
    setState(() => _busy = true);
    AppTour.signInStarted();
    try {
      await ref
          .read(sessionProvider.notifier)
          .completeRegistration(RegistrationInput(fullName: Validators.cleanName(_name.text)), _password.text);
      // CR-15.2 – the phone's password manager may offer to save it.
      TextInput.finishAutofillContext();
      await ref.read(sharedPrefsProvider).setString('auth.lastEmail', widget.email.trim().toLowerCase());
      await AppTour.markSignedIn(ref.read(sharedPrefsProvider), ref.read(currentProfileProvider)?.id);
      Haptics.success();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on AppException catch (e) {
      AppTour.signInFailed();
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: 'Create your account',
      leading: Center(
        child: RoundIconButton(
          tooltip: 'Use another email',
          icon: LucideIcons.x,
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Use another email?',
              message: 'Your account is not created yet. You can register again later with any DIU email.',
              confirmLabel: 'Leave',
            );
            if (ok) await ref.read(sessionProvider.notifier).abandonRegistration();
          },
        ),
      ),
      // R2.4 – "Create account" stays disabled until the box is ticked.
      bottomNavigationBar: StickyBottomBar(
        child: BusyButton(
          label: 'Create account',
          icon: LucideIcons.userPlus,
          busy: _busy,
          onPressed: _agree ? _submit : null,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Form(
          key: _form,
          autovalidateMode: _triedSubmit ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
          child: AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StepProgress(step: 3, label: 'Create your account'),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: p.success.bg, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      Icon(LucideIcons.badgeCheck, color: p.success.fg, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Email verified',
                                style: TextStyle(color: p.success.fg, fontWeight: FontWeight.w800, fontSize: 14)),
                            // CR-15.1 – the account's user name for Android autofill.
                            TextField(
                              controller: _emailField,
                              readOnly: true,
                              enableInteractiveSelection: false,
                              autofillHints: const [AutofillHints.username, AutofillHints.email],
                              style: TextStyle(color: p.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                              decoration: const InputDecoration(
                                isCollapsed: true,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                contentPadding: EdgeInsets.only(top: 2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FrostedCard(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppTextField(
                        controller: _name,
                        label: 'Your name',
                        hint: 'e.g. Ayesha Rahman',
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        maxLength: AppRules.userNameMax,
                        validator: Validators.personName,
                        info:
                            '3–60 characters: letters, spaces, dots, hyphens and apostrophes. '
                            'You can change it later in Settings.',
                      ),
                      const SizedBox(height: 14),
                      AppTextField(
                        controller: _password,
                        label: 'Password',
                        hint: '8+ characters with letters and digits (symbols allowed)',
                        obscure: true,
                        autofillHints: const [AutofillHints.newPassword],
                        validator: Validators.password,
                        info:
                            'At least 8 characters with at least one letter and one digit. '
                            'Uppercase, lowercase and special characters (e.g. !?<>@#\$%) make it stronger.',
                      ),
                      const SizedBox(height: 14),
                      AppTextField(
                        controller: _confirm,
                        label: 'Confirm password',
                        hint: 'Type the password again',
                        obscure: true,
                        validator: (v) => Validators.confirmPassword(v, _password.text),
                      ),
                      const SizedBox(height: 10),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _agree,
                        onChanged: (v) {
                          Haptics.tap();
                          setState(() => _agree = v ?? false);
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text.rich(
                          TextSpan(
                            text: 'I agree to the ',
                            style: TextStyle(color: p.text, fontSize: 14),
                            children: [
                              _link(context, 'Terms & Conditions', LegalDoc.terms),
                              const TextSpan(text: ' and '),
                              _link(context, 'Privacy Policy', LegalDoc.privacy),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  TextSpan _link(BuildContext context, String text, LegalDoc doc) => TextSpan(
    text: text,
    style: TextStyle(
      color: Theme.of(context).colorScheme.secondary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    ),
    recognizer: TapGestureRecognizer()
      ..onTap = () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LegalScreen(doc: doc))),
  );
}
