import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/profile.dart';
import '../../state/app_state.dart';
import '../../state/session.dart';
import '../auth/change_password_screen.dart';
import '../auth/forgot_password_screen.dart';
import '../legal/legal_screen.dart';
import 'about_screen.dart';
import 'help_support_screen.dart';
import 'settings_extensions.dart';

/// Settings for all roles (B5, B6, B7). Role-specific entries are added by
/// [SettingsExtensions] so later features can plug in their screens.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    if (profile == null) return const SizedBox.shrink();
    final ext = SettingsExtensions.of(context, ref, profile);
    return GradientScaffold(
      title: 'Settings',
      largeTitle: true,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          _ProfileCard(profile: profile),
          const SizedBox(height: 14),
          SectionCard(
            title: 'ACCOUNT',
            children: [
              // CR-12.5.2 / 12.5.3: Users change their name; staff their mobile.
              if (profile.isStaff)
                ListTile(
                  leading: IconTile(icon: LucideIcons.smartphone, tone: context.palette.success),
                  title: const Text('Mobile number'),
                  subtitle: Text(profile.mobile ?? '—'),
                  trailing: Icon(LucideIcons.pencil, size: 18, color: context.palette.link),
                  onTap: () => _editMobile(context, ref, profile),
                )
              else
                ListTile(
                  leading: IconTile(icon: LucideIcons.idCard, tone: context.palette.success),
                  title: const Text('Name'),
                  subtitle: Text(profile.fullName),
                  trailing: Icon(LucideIcons.pencil, size: 18, color: context.palette.link),
                  onTap: () => _editName(context, ref, profile),
                ),
              ...ext.account,
              ListTile(
                leading: IconTile(icon: LucideIcons.keyRound, tone: context.palette.info),
                title: const Text('Change password'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChangePasswordScreen())),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.keyRound, tone: context.palette.extra),
                title: const Text('Forgot password'),
                subtitle: const Text('Reset it with a code sent to your email'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(initialEmail: profile.email))),
              ),
            ],
          ),
          if (ext.management.isNotEmpty) ...[
            const SizedBox(height: 14),
            SectionCard(title: profile.isSuperAdmin ? 'SUPER ADMIN' : 'ADMIN', children: ext.management),
          ],
          const SizedBox(height: 14),
          SectionCard(
            title: 'PREFERENCES',
            children: [
              ...ext.preferences,
              ListTile(
                leading: IconTile(icon: LucideIcons.palette, tone: context.palette.extra),
                title: const Text('Appearance'),
                subtitle: Text(ref.watch(themeProvider).label),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => _chooseTheme(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'ABOUT AND HELP',
            children: [
              ListTile(
                leading: IconTile(icon: LucideIcons.gavel, tone: context.palette.info),
                title: const Text('Terms & Conditions'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.terms))),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.shieldAlert, tone: context.palette.info),
                title: const Text('Privacy Policy'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.privacy))),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.headset, tone: context.palette.success),
                title: const Text('Help & Support'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpSupportScreen())),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.info, tone: context.palette.info),
                title: const Text('About DIU Pulse'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: context.palette.mutedText),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutScreen())),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // CR-24.1: account actions are button-style options.
          for (final w in ext.danger) ...[w, const SizedBox(height: 10)],
          ActionOption(
            icon: LucideIcons.monitorSmartphone,
            tone: context.palette.info,
            title: 'Sign out of all devices',
            onTap: () async {
              final ok = await confirmDialog(
                context,
                title: 'Sign out everywhere?',
                message: 'You will be signed out on every phone where you use DIU Pulse.',
                confirmLabel: 'Sign out all',
                destructive: true,
              );
              if (ok) {
                Haptics.heavy();
                await ref.read(sessionProvider.notifier).signOut(everywhere: true);
              }
            },
          ),
          const SizedBox(height: 10),
          ActionOption(
            icon: LucideIcons.logOut,
            title: 'Sign out',
            destructive: true,
            showChevron: false,
            onTap: () async {
              final ok = await confirmDialog(
                context,
                title: 'Sign out?',
                message: 'You can sign in again at any time.',
                confirmLabel: 'Sign out',
              );
              if (ok) await ref.read(sessionProvider.notifier).signOut();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _editMobile(BuildContext context, WidgetRef ref, Profile profile) async {
    final saved = await showTextPrompt(
      context,
      title: 'Edit mobile number',
      initial: profile.mobile ?? '',
      hint: '01XXXXXXXXX',
      keyboardType: TextInputType.phone,
      maxLength: 11,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: Validators.mobile,
      onSubmit: (v) => ref.read(sessionProvider.notifier).updateMobile(v),
    );
    if (saved != null && context.mounted) {
      Haptics.success();
      showSnack(context, 'Mobile number updated.', success: true);
    }
  }

  /// CR-12.5.2 – Users change their own name (rules of CR-12.1.1).
  Future<void> _editName(BuildContext context, WidgetRef ref, Profile profile) async {
    final saved = await showTextPrompt(
      context,
      title: 'Change your name',
      label: 'Your name',
      initial: profile.fullName,
      maxLength: AppRules.userNameMax,
      capitalization: TextCapitalization.words,
      validator: Validators.personName,
      onSubmit: (v) => ref.read(sessionProvider.notifier).updateName(Validators.cleanName(v)),
    );
    if (saved != null && context.mounted) {
      Haptics.success();
      showSnack(context, 'Name updated.', success: true);
    }
  }

  Future<void> _chooseTheme(BuildContext context, WidgetRef ref) async {
    final current = ref.read(themeProvider);
    final picked = await showModalBottomSheet<ThemeChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Appearance', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              // CR-24.5.3: a small preview picture of each theme.
              for (final t in ThemeChoice.values)
                Semantics(
                  inMutuallyExclusiveGroup: true,
                  selected: t == current,
                  button: true,
                  label: t.label,
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => Navigator.pop(c, t),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      child: Row(
                        children: [
                          ThemePreview(choice: t, selected: t == current),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(t.label, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                          ),
                          if (t == current) Icon(LucideIcons.circleCheck, color: Theme.of(c).colorScheme.primary),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      Haptics.tap();
      await ref.read(themeProvider.notifier).set(picked);
    }
  }
}

/// A tiny picture of a theme: top bar, body with a card, bottom bar.
class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key, required this.choice, this.selected = false});

  final ThemeChoice choice;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = AppPalette.of(choice);
    final primary = Theme.of(context).colorScheme.primary;
    Widget line(double w, Color c) => Container(
          width: w,
          height: 4,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
        );
    return Container(
      width: 54,
      height: 84,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? primary : context.palette.mutedText.withValues(alpha: 0.4), width: selected ? 2 : 1),
      ),
      child: Column(
        children: [
          Container(
            height: 16,
            color: t.bar,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerLeft,
            child: line(22, t.onBar),
          ),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: t.gradient),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Container(
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: t.cardBorder, width: 0.5),
                  ),
                  padding: const EdgeInsets.all(5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [line(24, t.text), const SizedBox(height: 4), line(16, t.mutedText)],
                  ),
                ),
              ),
            ),
          ),
          Container(
            height: 14,
            decoration: BoxDecoration(gradient: t.tabBarGradient),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: i == 0 ? 12 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == 0 ? t.pillBackground : Colors.white.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final staff = profile.isStaff;
    final type = profile.personType;
    final soft = Colors.white.withValues(alpha: 0.85);
    Widget box(String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: soft, fontSize: 11.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
            ]),
          ),
        );
    // Guide v2, section 13 – the profile card on the deep gradient.
    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(clipBehavior: Clip.none, children: [
                InitialsAvatar(name: profile.fullName, size: 56, onDark: true),
                if (profile.isStaff)
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: profile.isSuperAdmin ? AppColors.badge : AppColors.ocean,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Icon(profile.isSuperAdmin ? LucideIcons.shield : LucideIcons.shieldCheck,
                          size: 12, color: profile.isSuperAdmin ? AppColors.badgeText : Colors.white),
                    ),
                  ),
              ]),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.fullName,
                        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2)),
                    const SizedBox(height: 2),
                    Text(profile.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: soft, fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _Tag(profile.isOriginalSuperAdmin ? '${profile.role.label} · Original' : profile.role.label, strong: true),
            if (staff && type != null) _Tag(type.label),
            if (profile.organizerName != null) _Tag(profile.organizerName!),
          ]),
          // CR-12.5.1: Users see their name and email; staff also their details.
          if (staff) ...[
            const SizedBox(height: 12),
            Row(children: [
              if (profile.idNumber != null) ...[box(profile.idLabel, profile.idNumber!), const SizedBox(width: 8)],
              box(type == PersonType.employee ? 'Office' : 'Department', profile.departmentOrOffice),
            ]),
            if (profile.designation != null) ...[
              const SizedBox(height: 8),
              Row(children: [box('Designation', profile.designation!)]),
            ],
          ],
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(LucideIcons.lock, size: 14, color: soft),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                staff
                    ? 'Your email is locked. Name, ID, department or office and designation are changed by a Super Admin.'
                    : 'Your email cannot be changed. You can change your name below.',
                style: TextStyle(color: soft, fontSize: 12),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: strong ? AppColors.leafLight : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: strong ? AppColors.ink : Colors.white,
            )),
      );
}
