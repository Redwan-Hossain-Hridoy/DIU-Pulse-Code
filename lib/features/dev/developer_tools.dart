import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/env.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../state/app_state.dart';
import '../system_check/system_check_screen.dart';

/// CR-14.2.1 – counts taps on a hidden spot (the portal logo, the version in
/// About). [taps] taps within [window] open the Developer tools sheet;
/// fewer do nothing.
class SecretTapDetector extends StatefulWidget {
  const SecretTapDetector({
    super.key,
    required this.child,
    this.taps = 7,
    this.window = const Duration(seconds: 5),
    this.onUnlocked,
  });

  final Widget child;
  final int taps;
  final Duration window;

  /// Defaults to opening [showDeveloperTools].
  final VoidCallback? onUnlocked;

  @override
  State<SecretTapDetector> createState() => _SecretTapDetectorState();
}

class _SecretTapDetectorState extends State<SecretTapDetector> {
  final _times = <DateTime>[];

  void _tap() {
    final now = DateTime.now();
    _times
      ..add(now)
      ..removeWhere((t) => now.difference(t) > widget.window);
    if (_times.length >= widget.taps) {
      _times.clear();
      Haptics.success();
      (widget.onUnlocked ?? () => showDeveloperTools(context))();
    }
  }

  @override
  Widget build(BuildContext context) =>
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: _tap, excludeFromSemantics: true, child: widget.child);
}

/// Developer tools: Data Live / Demo switch, System check, version, build
/// number and environment (CR-14.2.1).
Future<void> showDeveloperTools(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const DeveloperToolsSheet(),
    );

class DeveloperToolsSheet extends ConsumerWidget {
  const DeveloperToolsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(dataModeProvider);
    final live = mode == DataMode.live;
    final p = context.palette;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Developer tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            ActionOption(
              icon: live ? LucideIcons.cloudCheck : LucideIcons.flaskConical,
              title: live ? 'Data: Live (${Env.name}) — switch to Demo' : 'Data: Demo — switch to Live',
              onTap: () => _switchMode(context, live ? DataMode.demo : DataMode.live),
            ),
            const SizedBox(height: 10),
            ActionOption(
              icon: LucideIcons.heartPulse,
              title: 'System check',
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SystemCheckScreen()));
              },
            ),
            const SizedBox(height: 16),
            FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (_, s) => Text(
                s.hasData
                    ? 'Version ${s.data!.version} · build ${s.data!.buildNumber} · environment ${Env.name}'
                    : 'Environment ${Env.name}',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.mutedText, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _switchMode(BuildContext context, DataMode next) async {
    if (next == DataMode.live && !Env.hasBackend) {
      showSnack(context, 'This build has no Supabase project, so only demo data is available.');
      return;
    }
    final toDemo = next == DataMode.demo;
    final ok = await confirmDialog(
      context,
      title: toDemo ? 'Switch to demo data?' : 'Switch to live data?',
      message: toDemo
          ? 'Demo data works without internet and uses sample accounts. '
              'Nothing you do in demo mode reaches the real database.'
          : 'The app will connect to the real DIU Pulse database.',
      confirmLabel: 'Switch',
    );
    if (ok && context.mounted) await AppRestarter.switchMode(context, next);
  }
}

/// CR-14.2.3 – a small DEMO badge stays visible at the top of every screen
/// in demo mode, so demo data is never mistaken for real data.
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: Semantics(
              label: 'Demo mode: sample data',
              child: Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.badge,
                  border: Border.all(color: Colors.white, width: 1.5),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
                ),
                child: const Text(
                  'DEMO',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: kAppFont,
                    color: AppColors.badgeText,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
