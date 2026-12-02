import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../data/models/profile.dart';

/// CR-19 – the app tour: coach marks over the real screens.
///
/// * Starts after the first sign-in of an account on a phone
///   ([markSignedIn]); never again by itself after Skip or Done.
/// * Settings → App tour starts it again.
/// * Closing the app during the tour offers "Continue the tour?" once.
class AppTour {
  AppTour._();

  static String _pending(String id) => 'tour.pending.$id';
  static String _done(String id) => 'tour.done.$id';
  static String _step(String id) => 'tour.step.$id';

  /// Widget tests of other features switch the automatic start off.
  static bool autoStart = true;

  static bool _signingIn = false;

  /// Called just before a sign-in or account creation: the signed-in shell
  /// may appear before the sign-in screen gets control back.
  static void signInStarted() => _signingIn = autoStart;
  static void signInFailed() => _signingIn = false;

  /// The shell calls this first: a sign-in that just happened marks the
  /// tour as pending for that account.
  static Future<void> consumeSignIn(SharedPreferences prefs, String userId) async {
    if (!_signingIn) return;
    _signingIn = false;
    await markSignedIn(prefs, userId);
  }

  /// Called after a successful sign-in or account creation (CR-19.1.1).
  static Future<void> markSignedIn(SharedPreferences prefs, String? userId) async {
    if (!autoStart || userId == null || (prefs.getBool(_done(userId)) ?? false)) return;
    await prefs.setBool(_pending(userId), true);
  }

  /// The tour will run (or continue) for this account on this phone.
  static bool isPending(SharedPreferences prefs, String userId) =>
      (prefs.getBool(_pending(userId)) ?? false) && !(prefs.getBool(_done(userId)) ?? false);

  static int savedStep(SharedPreferences prefs, String userId) => prefs.getInt(_step(userId)) ?? 0;

  static Future<void> saveStep(SharedPreferences prefs, String userId, int step) => prefs.setInt(_step(userId), step);

  /// After Skip or Done (CR-19.1.3).
  static Future<void> finish(SharedPreferences prefs, String userId) async {
    await prefs.setBool(_done(userId), true);
    await prefs.remove(_pending(userId));
    await prefs.remove(_step(userId));
  }

  /// Targets of the coach marks, by name.
  static final _keys = <String, GlobalKey>{};
  static GlobalKey key(String name) => _keys.putIfAbsent(name, () => GlobalKey(debugLabel: 'tour.$name'));

  /// Wraps [child] so the tour can point at it.
  static Widget target(String name, Widget child) => KeyedSubtree(key: key(name), child: child);

  /// CR-19.3 – steps per role. [tab] is the bottom tab shown for the step.
  static List<TourStep> stepsFor(UserRole role) {
    const search = TourStep('feed.search', 'Feed and search', 'Find events: search or scroll the Feed.', tab: 0);
    const filters = TourStep('feed.filters', 'Filter by club or category', 'Filter by club or category. Tap ✕ to clear.', tab: 0);
    const star = TourStep('feed.star', 'Mark events Interested', "Tap ☆ to get reminders and updates. It doesn't register you.", tab: 0);
    const insights = TourStep('feed.insights', 'Insights', "See what's coming up at DIU.", tab: 0);
    switch (role) {
      case UserRole.user:
        return const [
          search,
          filters,
          star,
          insights,
          TourStep('tab.Calendar', 'Calendar', 'See events by day.'),
          TourStep('tab.My Events', 'My Events', 'Your events, follows and all clubs in one place.'),
          TourStep('tab.Alerts', 'Alerts', 'Updates and reminders arrive here.'),
          TourStep('tab.Settings', 'Notification settings', "Choose what you're notified about: Settings → Notification settings."),
        ];
      case UserRole.admin:
        return const [
          search,
          star,
          insights,
          TourStep('tab.My Club', 'My Club', "Your organizer's events, drafts and reports."),
          TourStep('myclub.create', 'Create Event', 'Post an event — save a draft any time.', tab: 2),
          TourStep('myclub.reports', 'Reports', 'Problems reported about your events.', tab: 2),
          TourStep('myclub.profile', 'Edit profile', 'Add your logo, links and contacts.', tab: 2),
          TourStep('tab.Settings', 'Contact a Super Admin', 'Need help? Settings → Super Admins.'),
        ];
      case UserRole.superAdmin:
        return const [
          TourStep('overview.stats', 'The app at a glance', 'The app at a glance.', tab: 0),
          TourStep('overview.reports', 'Needs attention', 'Reports and other work waiting for you.', tab: 0),
          TourStep('tab.Events', 'Events and Post Event', 'All events; post for any organizer.'),
          TourStep('tab.Organizers', 'Organizers', 'Clubs, institutes, categories and their Admins.'),
          TourStep('tab.Alerts', 'Alerts', 'Reports and admin changes arrive here.'),
          TourStep('tab.Settings', 'Settings', 'Rules, history and staff list.'),
        ];
    }
  }
}

class TourStep {
  const TourStep(this.target, this.title, this.text, {this.tab});

  final String target;
  final String title;
  final String text;

  /// Bottom tab to show first (null: stay).
  final int? tab;
}

/// CR-19.2 – the screen dims, the control shows through a rounded spotlight
/// with a short arrow, and a card shows the title, text, "3 of 8" with
/// dots, Back, Next / Done and Skip tour. Tapping the spotlight moves on
/// without using the control.
class TourOverlay extends StatefulWidget {
  const TourOverlay({
    super.key,
    required this.steps,
    required this.initial,
    required this.onStep,
    required this.onFinish,
    required this.showTab,
  });

  final List<TourStep> steps;
  final int initial;
  final ValueChanged<int> onStep;

  /// [skipped] is true for Skip tour.
  final void Function(bool skipped) onFinish;
  final ValueChanged<int> showTab;

  @override
  State<TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<TourOverlay> {
  late int _i = widget.initial.clamp(0, widget.steps.length - 1);
  Rect? _rect;
  int _misses = 0;

  @override
  void initState() {
    super.initState();
    _enter();
  }

  void _enter() {
    final step = widget.steps[_i];
    widget.onStep(_i);
    _rect = null;
    _misses = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Switch tabs after the frame (never while building).
      if (step.tab != null && mounted) widget.showTab(step.tab!);
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    });
  }

  void _measure() {
    if (!mounted) return;
    final ctx = AppTour.key(widget.steps[_i].target).currentContext;
    final box = ctx?.findRenderObject();
    final overlay = context.findRenderObject();
    if (box is RenderBox && box.hasSize && box.attached && overlay is RenderBox) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
      setState(() => _rect = (topLeft & box.size).inflate(6));
      final s = widget.steps[_i];
      SemanticsService.sendAnnouncement(View.of(context), '${s.title}. ${s.text}. Step ${_i + 1} of ${widget.steps.length}',
          Directionality.of(context));
      return;
    }
    // The target is not on screen yet (a tab still building): try again,
    // then move on – a missing control never blocks the tour.
    if (++_misses < 20) {
      Future<void>.delayed(const Duration(milliseconds: 60), _measure);
    } else {
      _go(1, auto: true);
    }
  }

  void _go(int delta, {bool auto = false}) {
    if (!auto) Haptics.tap();
    final next = _i + delta;
    if (next >= widget.steps.length) {
      widget.onFinish(false);
      return;
    }
    if (next < 0) return;
    setState(() => _i = next);
    _enter();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final rect = _rect;
    final step = widget.steps[_i];
    final n = widget.steps.length;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 250);
    final below = rect == null || rect.center.dy < size.height / 2;
    final scheme = Theme.of(context).colorScheme;
    final pad = MediaQuery.paddingOf(context);

    final card = Material(
      color: context.palette.surface,
      elevation: 8,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height * 0.45),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(step.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(step.text, style: const TextStyle(fontSize: 14.5)),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text('${_i + 1} of $n', style: TextStyle(color: context.palette.mutedText, fontWeight: FontWeight.w700)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var d = 0; d < n; d++)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: d == _i ? 14 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: d == _i ? scheme.primary : scheme.primary.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ]),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    TextButton(onPressed: () => widget.onFinish(true), child: const Text('Skip tour')),
                    Wrap(spacing: 4, children: [
                      if (_i > 0) TextButton(onPressed: () => _go(-1), child: const Text('Back')),
                      FilledButton(onPressed: () => _go(1), child: Text(_i == n - 1 ? 'Done' : 'Next')),
                    ]),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        // Dim everything; the control shows through the spotlight.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (rect != null && rect.contains(d.localPosition)) _go(1);
            },
            child: AnimatedSwitcher(
              duration: duration,
              child: CustomPaint(
                key: ValueKey(rect),
                size: Size.infinite,
                painter: _SpotlightPainter(rect, below),
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: duration,
          curve: Curves.easeOut,
          left: 12,
          right: 12,
          top: below ? ((rect?.bottom ?? size.height * 0.3) + 22).clamp(pad.top + 8, size.height * 0.5) : null,
          bottom: below ? null : (size.height - rect.top + 22).clamp(pad.bottom + 8, size.height * 0.6),
          child: card,
        ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter(this.rect, this.below);

  final Rect? rect;
  final bool below;

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = const Color(0xB3000000);
    final r = rect;
    if (r == null) {
      canvas.drawRect(Offset.zero & size, dim);
      return;
    }
    final hole = RRect.fromRectAndRadius(r, const Radius.circular(16));
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole)),
      dim,
    );
    final ring = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawRRect(hole, ring);
    // A short arrow from the card to the control.
    final x = r.center.dx.clamp(24.0, size.width - 24);
    final y0 = below ? r.bottom + 4 : r.top - 4;
    final y1 = below ? y0 + 16 : y0 - 16;
    final arrow = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, y1), Offset(x, y0), arrow);
    canvas.drawLine(Offset(x, y0), Offset(x - 6, y0 + (below ? 6 : -6)), arrow);
    canvas.drawLine(Offset(x, y0), Offset(x + 6, y0 + (below ? 6 : -6)), arrow);
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) => old.rect != rect || old.below != below;
}
