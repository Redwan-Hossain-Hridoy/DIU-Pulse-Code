import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_theme.dart';
import 'ds.dart';

/// Scaffold that paints the page gradient (guide v2, sections 3–4) behind the
/// whole screen, top bar included. The top bar is transparent, so the
/// gradient runs up behind the status bar; the gradient is opaque, so a page
/// never shows the one below it during a transition.
class GradientScaffold extends StatelessWidget {
  const GradientScaffold({
    super.key,
    this.title,
    this.titleWidget,
    this.actions,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.appBarBottom,
    this.showAppBar = true,
    this.leading,
    this.safeTop = false,
    this.largeTitle = false,
  });

  /// Tab roots (guide v2, section 7): a 28 / 800 title on the left, at most
  /// one action on the right, no back button.
  final bool largeTitle;

  final String? title;
  final Widget? titleWidget;
  final List<Widget>? actions;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final PreferredSizeWidget? appBarBottom;
  final bool showAppBar;
  final Widget? leading;
  final bool safeTop;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final route = ModalRoute.of(context);
    final canPop = route?.canPop ?? false;
    // Guide v2, section 7 – pushed screens: a 44 px round back button.
    final back = leading ??
        (canPop
            ? Center(
                child: RoundIconButton(
                  icon: route is PageRoute && route.fullscreenDialog ? LucideIcons.x : LucideIcons.arrowLeft,
                  tooltip: route is PageRoute && route.fullscreenDialog ? 'Close' : 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
              )
            : null);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: p.overlay,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: p.pageGradient),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: Colors.transparent,
          appBar: showAppBar
              ? AppBar(
                  leading: back,
                  leadingWidth: back == null ? null : 64,
                  automaticallyImplyLeading: false,
                  toolbarHeight: largeTitle ? 64 : null,
                  titleSpacing: largeTitle ? 20 : (back == null ? 20 : 0),
                  titleTextStyle: largeTitle
                      ? TextStyle(
                          fontFamily: kAppFont,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: p.text,
                        )
                      : null,
                  actionsPadding: const EdgeInsets.only(right: 8),
                  title: titleWidget ?? (title != null ? Text(title!) : null),
                  actions: actions,
                  bottom: appBarBottom,
                )
              : null,
          body: SafeArea(top: safeTop || !showAppBar, bottom: false, child: body),
          bottomNavigationBar: bottomNavigationBar,
          floatingActionButton: floatingActionButton,
        ),
      ),
    );
  }
}
