import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/widgets/common.dart';
import 'data/models/profile.dart';
import 'data/repositories/auth_repository.dart';
import 'features/auth/complete_profile_screen.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/auth/terms_update_screen.dart';
import 'features/dev/developer_tools.dart';
import 'features/notifications/notifications_binder.dart';
import 'features/portal/portal_screen.dart';
import 'features/shell/shells.dart';
import 'features/splash/gate_splash.dart';
import 'features/splash/update_required_screen.dart';
import 'state/app_state.dart';
import 'state/live_state.dart';
import 'state/session.dart';

class DiuPulseApp extends ConsumerWidget {
  const DiuPulseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(themeProvider);
    final demo = ref.watch(dataModeProvider) == DataMode.demo;
    return MaterialApp(
      title: 'DIU Pulse',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.of(choice),
      // CR-14.2.3: the DEMO badge stays on top of every screen in demo mode.
      // CR-24.5.1: status and navigation bar colours follow the theme.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppPalette.of(choice).overlay,
        child: demo
            ? Stack(children: [child ?? const SizedBox.shrink(), const DemoBadge()])
            : (child ?? const SizedBox.shrink()),
      ),
      home: const AppRoot(),
    );
  }
}

/// Shows the DIU gate splash while start-up runs, then the auth gate.
class AppRoot extends ConsumerWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boot = ref.watch(bootProvider);
    return boot.when(
      loading: () => const GateSplash(),
      error: (e, _) => Scaffold(
        body: ErrorRetry(
          message: 'DIU Pulse could not start.\n$e',
          onRetry: () => ref.invalidate(bootProvider),
        ),
      ),
      data: (r) => r.updateRequired ? UpdateRequiredScreen(report: r) : const AuthGate(),
    );
  }
}

/// R1.5 / spec 4.4 – the session decides what is shown. The person stays
/// signed in until they sign out or uninstall.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(sessionProvider, (prev, next) {
      final s = next.value;
      if (s is SignedOut && s.message != null && prev?.value is! SignedOut) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = navigatorKey.currentContext;
          if (ctx != null && ctx.mounted) showSnack(ctx, s.message!);
        });
      }
      // Any change of who is signed in closes screens that were open on top.
      if (prev?.value.runtimeType != s.runtimeType || _roleChanged(prev?.value, s)) {
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
    });

    final session = ref.watch(sessionProvider);
    final Widget child = switch (session) {
      AsyncData(value: final s) => switch (s) {
          SignedOut() => PortalScreen(
              onUserPortal: () => _openPortal(context, Portal.user),
              onAdminPortal: () => _openPortal(context, Portal.admin),
            ),
          NeedsProfile(:final email) => CompleteProfileScreen(email: email),
          NeedsTerms(:final profile) => TermsUpdateScreen(profile: profile),
          Ready(:final profile) => LiveUpdates(
              key: ValueKey('live-${profile.id}-${profile.role.db}'),
              child: NotificationsBinder(
                child: switch (profile.role) {
                  UserRole.user => const UserShell(),
                  UserRole.admin => const AdminShell(),
                  UserRole.superAdmin => const SuperShell(),
                },
              ),
            ),
        },
      AsyncError(:final error) => Scaffold(
          body: ErrorRetry(message: '$error', onRetry: () => ref.invalidate(sessionProvider)),
        ),
      _ => const GateSplash(),
    };
    return AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: child);
  }

  static bool _roleChanged(Session? a, Session? b) {
    if (a is Ready && b is Ready) {
      return a.profile.id != b.profile.id || a.profile.role != b.profile.role;
    }
    return false;
  }

  void _openPortal(BuildContext context, Portal portal) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => SignInScreen(portal: portal)));
}
