import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/demo/demo_store.dart';
import '../../data/repositories/auth_repository.dart';
import '../../state/app_state.dart';
import '../../state/session.dart';
import '../tour/app_tour.dart';
import 'forgot_password_screen.dart';
import 'register_email_screen.dart';

/// User Portal / Admin Portal sign-in (R1.2, spec 4.4). CR-14.3 / 14.4: only
/// the title, the fields, Sign in, Forgot password? and Create account.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, required this.portal});

  final Portal portal;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  /// Guide v2, section 9 – a wrong email, password or portal shows as one
  /// rose helper line under the password field, not a popup.
  String? _error;

  bool get _admin => widget.portal == Portal.admin;

  /// CR-15.7 – the last email used on this phone (never the password).
  static const lastEmailKey = 'auth.lastEmail';

  @override
  void initState() {
    super.initState();
    _email.text = ref.read(sharedPrefsProvider).getString(lastEmailKey) ?? '';
    _email.addListener(() => setState(() => _error = null));
    _password.addListener(() {
      if (_error != null) setState(() => _error = null);
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      Haptics.error();
      return;
    }
    setState(() => _busy = true);
    AppTour.signInStarted();
    try {
      await ref.read(sessionProvider.notifier).signIn(_email.text, _password.text, widget.portal);
      // CR-15.2 – tell Android the sign-in is complete: the phone's
      // password manager may offer to save it (its own prompt).
      TextInput.finishAutofillContext();
      await ref.read(sharedPrefsProvider).setString(lastEmailKey, _email.text.trim().toLowerCase());
      // CR-19.1.1 – the tour follows the first sign-in on this phone.
      await AppTour.markSignedIn(ref.read(sharedPrefsProvider), ref.read(currentProfileProvider)?.id);
      if (!mounted) return;
      Haptics.success();
      // R2.7 – show the right home screen immediately, no Back press needed.
      Navigator.of(context).popUntil((r) => r.isFirst);
    } on AppException catch (e) {
      AppTour.signInFailed();
      Haptics.error();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(dataModeProvider) == DataMode.demo;
    final p = context.palette;
    return GradientScaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Form(
          key: _form,
          // A failed sign-in is never offered for saving (CR-15.2).
          child: AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: const AppLogo(size: 68, heroTag: 'app-logo'),
                  ),
                ),
                const SizedBox(height: 18),
                const Text('Welcome back',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, height: 1.15)),
                const SizedBox(height: 4),
                Text(
                  _admin ? 'Sign in to the Admin Portal' : 'Sign in to the User Portal',
                  style: TextStyle(fontSize: 15, color: p.mutedText, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 22),
                FrostedCard(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppTextField(
                        controller: _email,
                        label: 'Email',
                        hint: _admin ? 'name@diu.edu.bd' : 'yourname@s.diu.edu.bd',
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username, AutofillHints.email],
                        prefixIcon: LucideIcons.atSign,
                        suffix: _email.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear email',
                                icon: const Icon(LucideIcons.x, size: 20),
                                onPressed: () {
                                  _email.clear();
                                  ref.read(sharedPrefsProvider).remove(lastEmailKey);
                                },
                              ),
                        info: _admin
                            ? 'Use the email your Super Admin registered for you.'
                            : 'Use your official DIU email: @diu.edu.bd, @s.diu.edu.bd, '
                                '@daffodilvarsity.edu.bd or @hrdi.ac.',
                        validator: (v) => Validators.signInEmail(v, adminPortal: _admin),
                      ),
                      const SizedBox(height: 14),
                      AppTextField(
                        controller: _password,
                        label: 'Password',
                        hint: 'Your password',
                        obscure: true,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        prefixIcon: LucideIcons.lock,
                        errorText: _error,
                        onSubmitted: (_) => _submit(),
                        validator: (v) => (v ?? '').isEmpty ? 'Password is required' : null,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim()),
                          )),
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                BusyButton(label: 'Sign in', icon: LucideIcons.logIn, busy: _busy, onPressed: _submit),
                if (!_admin) ...[
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(child: Divider(color: p.divider)),
                      Flexible(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text('New to DIU Pulse?',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.mutedText, fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ),
                      Expanded(child: Divider(color: p.divider)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const RegisterEmailScreen()),
                    ),
                    icon: const Icon(LucideIcons.userPlus, size: 20),
                    label: const Text('Create account'),
                  ),
                ],
                if (demo) ...[const SizedBox(height: 24), _DemoAccounts(admin: _admin, onPick: _fill)],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _fill(String email) {
    _email.text = email;
    _password.text = DemoStore.demoPassword;
    Haptics.tap();
  }
}

/// Demo mode only: one-tap sample accounts for the showcase.
class _DemoAccounts extends StatelessWidget {
  const _DemoAccounts({required this.admin, required this.onPick});

  final bool admin;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final accounts = admin
        ? const [
            ('Admin · Computer and Programming Club', 'demo.admin@diu.edu.bd'),
            ('Super Admin (Original)', 'demo.super@diu.edu.bd'),
            ('Super Admin', 'demo.super2@diu.edu.bd'),
          ]
        : const [
            ('User · Ayesha Rahman', 'demo.student@diu.edu.bd'),
            ('User · Nasrin Sultana', 'demo.employee@daffodilvarsity.edu.bd'),
          ];
    final p = context.palette;
    return FrostedCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Overline('DEMO ACCOUNTS · password ${DemoStore.demoPassword} · code ${DemoStore.demoCode}',
              padding: EdgeInsets.fromLTRB(16, 8, 16, 6)),
          for (final a in accounts)
            InkWell(
              onTap: () => onPick(a.$2),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                child: Row(
                  children: [
                    InitialsAvatar(name: a.$1.split('·').last.trim(), size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.$1, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                        Text(a.$2, style: TextStyle(fontSize: 12.5, color: p.mutedText)),
                      ]),
                    ),
                    Icon(LucideIcons.arrowUpLeft, size: 18, color: p.mutedText),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
