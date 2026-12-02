import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_tab_bar.dart';
import '../../state/app_state.dart';
import '../../state/live_state.dart';
import '../../state/session.dart';
import '../notifications/notifications_binder.dart';
import '../tour/app_tour.dart';
import '../update/app_update_flow.dart';
import '../tour/whats_new.dart';

/// One bottom-navigation tab.
class ShellTab {
  const ShellTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
    this.badge,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final WidgetBuilder builder;

  /// Optional unread counter (Alerts tab).
  final ProviderListenable<int>? badge;
}

/// Bottom-navigation shell shared by the three roles (B5, B6, B7). Tabs are
/// built when first opened and then kept alive.
class RoleShell extends ConsumerStatefulWidget {
  const RoleShell({super.key, required this.tabs});

  final List<ShellTab> tabs;

  /// Switches to tab [index] (e.g. "Explore events" opens the Feed).
  static void select(BuildContext context, int index) =>
      context.findAncestorStateOfType<_RoleShellState>()?._select(index);

  /// CR-19.1.2 – Settings → App tour.
  static void startTour(BuildContext context) =>
      context.findAncestorStateOfType<_RoleShellState>()?._startTour(0);

  @override
  ConsumerState<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends ConsumerState<RoleShell> {
  int _index = 0;
  final _built = <int>{0};
  late final _tabKeys = [for (final _ in widget.tabs) GlobalKey()];

  void _select(int i) {
    // Guide v2, section 7: tapping the open tab again scrolls it to the top.
    if (i == _index && _built.contains(i)) {
      _scrollToTop(_tabKeys[i].currentContext);
      return;
    }
    setState(() {
      _index = i;
      _built.add(i);
    });
    _liveFor(i);
  }

  void _scrollToTop(BuildContext? context) {
    if (context == null) return;
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (s.position.axis == Axis.vertical) {
          found = s;
          return;
        }
      }
      e.visitChildElements(visit);
    }

    (context as Element).visitChildElements(visit);
    final position = found?.position;
    if (position == null || !position.hasPixels || position.pixels <= position.minScrollExtent) return;
    position.animateTo(position.minScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  /// CR-26.3.10 – Realtime only on tabs that show events.
  void _liveFor(int i) {
    const quiet = {'Alerts', 'Settings', 'Organizers'};
    ref.read(liveTabProvider.notifier).set(!quiet.contains(widget.tabs[i].label));
  }

  /// Step the tour starts at; null while no tour runs.
  int? _tourFrom;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstRun());
  }

  /// CR-19.4 – one thing at a time: the tour (first sign-in on this phone),
  /// then the notification explainer; What's new only after an update and
  /// never in the same session as the tour.
  Future<void> _firstRun() async {
    if (!mounted) return;
    final prefs = ref.read(sharedPrefsProvider);
    final me = ref.read(currentProfileProvider);
    String? version;
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      version = null;
    }
    if (me == null || !mounted) return;
    await AppTour.consumeSignIn(prefs, me.id);
    if (!mounted) return;
    if (AppTour.isPending(prefs, me.id)) {
      if (version != null) await WhatsNew.markSeen(prefs, version);
      final step = AppTour.savedStep(prefs, me.id);
      if (step > 0) {
        if (!mounted) return;
        // CR-19.1.4.
        final go = await confirmDialog(
          context,
          title: 'Continue the tour?',
          message: 'You stopped the app tour at step ${step + 1}.',
          confirmLabel: 'Continue',
          cancelLabel: 'No thanks',
        );
        if (!mounted) return;
        if (go) {
          _startTour(step);
        } else {
          await AppTour.finish(prefs, me.id);
          if (mounted) await maybeShowNotificationExplainer(ref);
        }
      } else {
        _startTour(0);
      }
      return;
    }
    if (version != null && WhatsNew.due(prefs, version) && mounted) {
      await WhatsNew.show(context, prefs, version);
    }
    // CR-25.3.4 – the update notice comes last and never during the tour.
    if (mounted && AppTour.autoStart) await maybeOfferUpdate(context, ref);
  }

  void _startTour(int from) => setState(() => _tourFrom = from);

  Future<void> _endTour(bool skipped) async {
    final prefs = ref.read(sharedPrefsProvider);
    final me = ref.read(currentProfileProvider);
    setState(() {
      _tourFrom = null;
      _index = 0;
    });
    if (me != null) await AppTour.finish(prefs, me.id);
    // CR-19.4.1 (5) – the notification explainer ends the tour.
    if (mounted) await maybeShowNotificationExplainer(ref);
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentProfileProvider)?.role;
    final shell = PopScope(
      canPop: _index == 0 && _tourFrom == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tourFrom != null) {
          _endTour(true);
        } else {
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
        // The bar's rounded corners show the page gradient's bottom colour,
        // so the bar sits seamlessly on every page (guide 7).
        backgroundColor: context.palette.gradient.last,
        body: IndexedStack(
          index: _index,
          children: [
            for (var i = 0; i < widget.tabs.length; i++)
              KeyedSubtree(
                key: _tabKeys[i],
                child: _built.contains(i) ? Builder(builder: widget.tabs[i].builder) : const SizedBox.shrink(),
              ),
          ],
        ),
        bottomNavigationBar: GradientTabBar(
          currentIndex: _index,
          onTap: (i) {
            if (i != _index) Haptics.tap();
            _select(i);
          },
          items: [
            for (final t in widget.tabs)
              TabBarItem(
                icon: t.icon,
                label: t.label,
                badge: t.badge == null ? 0 : ref.watch(t.badge!),
                iconWrapper: (icon) => AppTour.target('tab.${t.label}', icon),
              ),
          ],
        ),
      ),
    );
    if (_tourFrom == null || role == null) return shell;
    final prefs = ref.read(sharedPrefsProvider);
    final me = ref.read(currentProfileProvider);
    return Stack(children: [
      shell,
      Positioned.fill(
        child: TourOverlay(
          steps: AppTour.stepsFor(role),
          initial: _tourFrom!,
          onStep: (i) {
            if (me != null) AppTour.saveStep(prefs, me.id, i);
          },
          onFinish: _endTour,
          showTab: (i) {
            if (i >= 0 && i != _index) _select(i);
          },
        ),
      ),
    ]);
  }
}
