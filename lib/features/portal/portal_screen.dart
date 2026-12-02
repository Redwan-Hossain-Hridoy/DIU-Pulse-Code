import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../dev/developer_tools.dart';
import '../legal/legal_screen.dart';

/// R1.2 – two sign-in portals. The Admin Portal opens the Admin or Super
/// Admin UI from the account's role.
///
/// CR-14.1: only the logo and name, one short line, two large buttons and
/// the Terms · Privacy links. The data switch and System check moved to the
/// hidden Developer tools (7 taps on the logo, CR-14.2).
class PortalScreen extends ConsumerWidget {
  const PortalScreen({super.key, this.onUserPortal, this.onAdminPortal});

  final VoidCallback? onUserPortal;
  final VoidCallback? onAdminPortal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    void legal(LegalDoc doc) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => LegalScreen(doc: doc)));
    final top = MediaQuery.paddingOf(context).top;
    // Guide v2, section 9 – deep-gradient header with the logo and name, a
    // page-gradient sheet with the two portals, Terms · Privacy (CR-14.1:
    // the data switch and System check stay in the hidden Developer tools).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: p.overlay.copyWith(statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark),
      child: Scaffold(
        // The end colour of the sheet's gradient, under the sheet's overlap.
        backgroundColor: p.gradient.last,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header – grows with the phone's font size.
              Container(
                constraints: BoxConstraints(minHeight: 440 + top),
                decoration: const BoxDecoration(gradient: AppGradients.deep),
                child: Stack(
                  children: [
                    Positioned(right: -60, top: top - 40, child: const _Circle(size: 220, opacity: 0.06)),
                    Positioned(left: -50, top: top + 180, child: const _Circle(size: 160, opacity: 0.05)),
                    Positioned(left: 0, right: 0, top: top + 210, height: 90, child: const HeartbeatLine(opacity: 0.16)),
                    Padding(
                      padding: EdgeInsets.fromLTRB(24, top + 40, 24, 72),
                      child: Column(
                        children: [
                          const Text('DAFFODIL INTERNATIONAL UNIVERSITY',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: AppColors.leafLight, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                          const SizedBox(height: 22),
                          SecretTapDetector(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(30),
                              child: const AppLogo(size: 108, heroTag: 'app-logo'),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text('DIU Pulse',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1)),
                          const SizedBox(height: 6),
                          Text('Smart Events and Club Activities Hub',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15, fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Sheet – rises 40 px over the header.
              Transform.translate(
                offset: const Offset(0, -40),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: p.pageGradient,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 16),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Overline('Continue as', padding: EdgeInsets.only(left: 4, bottom: 12)),
                        _PortalButton(
                          icon: LucideIcons.graduationCap,
                          title: 'User Portal',
                          line: 'Students & employees — discover events, get reminders',
                          highlighted: true,
                          onTap: () {
                            Haptics.tap();
                            onUserPortal?.call();
                          },
                        ),
                        const SizedBox(height: 14),
                        _PortalButton(
                          icon: LucideIcons.shieldCheck,
                          title: 'Admin Portal',
                          line: 'Organizer admins and Super Admins',
                          onTap: () {
                            Haptics.tap();
                            onAdminPortal?.call();
                          },
                        ),
                        const SizedBox(height: 24),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(onPressed: () => legal(LegalDoc.terms), child: const Text('Terms')),
                            Text('·', style: TextStyle(color: p.mutedText)),
                            TextButton(onPressed: () => legal(LegalDoc.privacy), child: const Text('Privacy')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: opacity), width: 28),
        ),
      );
}

/// A portal choice: an icon tile, the name and one line; the User Portal is
/// highlighted with a gradient border and a gradient icon tile.
class _PortalButton extends StatelessWidget {
  const _PortalButton({
    required this.icon,
    required this.title,
    required this.line,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String title;
  final String line;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        children: [
          highlighted ? GradientIconTile(icon: icon, size: 48) : IconTile(icon: icon, tone: p.success, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(line, style: TextStyle(fontSize: 13, color: p.mutedText, fontWeight: FontWeight.w500)),
            ]),
          ),
          Icon(LucideIcons.chevronRight, color: p.mutedText),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: highlighted
          ? Container(
              padding: const EdgeInsets.all(1.6),
              decoration: BoxDecoration(
                gradient: AppGradients.brand,
                borderRadius: BorderRadius.circular(21.6),
                boxShadow: p.cardShadow,
              ),
              child: Material(
                color: p.isDark ? const Color(0xFF16211E) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: onTap, child: content),
              ),
            )
          : FrostedCard(padding: EdgeInsets.zero, onTap: onTap, child: content),
    );
  }
}
