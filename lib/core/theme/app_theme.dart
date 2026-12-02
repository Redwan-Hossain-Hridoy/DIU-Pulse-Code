import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The app font (UI & Visual Design Guide v2, section 5). Stored in the app
/// (assets/fonts), so it works offline.
const String kAppFont = 'PlusJakartaSans';

/// DIU Pulse colours – UI & Visual Design Guide v2, section 3: leaf green and
/// ocean blue, neutrals and five semantic tints. The older names (primary,
/// secondary, …) stay as aliases, so every screen picks up the new identity.
/// Text/background pairs reach a contrast of 4.5:1.
class AppColors {
  AppColors._();

  // ── Brand ──────────────────────────────────────────────────────────────
  static const Color leaf = Color(0xFF2E9E4F);

  /// Start of the brand gradient, deepened so white labels reach 4.5:1.
  static const Color brandStart = Color(0xFF238A45);
  static const Color leafDark = Color(0xFF18723A);
  static const Color leafLight = Color(0xFF9BE6B0);
  static const Color leafTint = Color(0xFFDCF3E2);
  static const Color ocean = Color(0xFF0E6BA8);
  static const Color oceanLight = Color(0xFF7CC0EE);

  /// Ocean for links and text actions, slightly deeper so it reaches 4.5:1
  /// on the blue end of the page gradient.
  static const Color oceanText = Color(0xFF0C66A0);
  static const Color oceanDark = Color(0xFF0A4E80);
  static const Color oceanTint = Color(0xFFDAEAF7);

  // ── Text and neutrals ──────────────────────────────────────────────────
  static const Color ink = Color(0xFF0F2027);
  static const Color body = Color(0xFF33464F);
  static const Color muted = Color(0xFF4B5D66);
  static const Color placeholder = Color(0xFF62737A);
  static const Color inputBorder = Color(0xFFCADBD8);
  static const Color scrim = Color(0x80061E28);

  // ── Semantic foregrounds and tints ─────────────────────────────────────
  static const Color amber = Color(0xFF7A4900);
  static const Color amberTint = Color(0xFFFDEFD6);
  static const Color rose = Color(0xFFB42335);
  static const Color roseTint = Color(0xFFFCE6E9);
  static const Color roseBorder = Color(0xFFF2BFC6);
  static const Color violet = Color(0xFF5E2E91);
  static const Color violetTint = Color(0xFFEFE6FB);

  /// Alert badge on the tab bar (dark text, white border) and filled stars.
  static const Color badge = Color(0xFFFFB020);
  static const Color badgeText = Color(0xFF3A2400);

  // ── Older names, mapped to the guide ───────────────────────────────────
  /// Brand text, icons and outlines on light surfaces.
  static const Color primary = leafDark;

  /// The "All" frequency card (CR-24.3.1), now in the brand green.
  static const Color teal = leafDark;
  static const Color primaryBright = leaf; // decorative only
  static const Color secondary = ocean;
  static const Color lightGreen = leafTint;
  static const Color lightBlue = oceanTint;
  static const Color offWhite = Color(0xFFF5F8F1);
  static const Color error = rose;
  static const Color success = leafDark;
  static const Color warning = amber;
  static const Color cancelled = rose;
  static const Color postponed = amber;

  /// Category and organizer colours (guide 3: leaf, ocean, amber, violet,
  /// rose), always paired with text, never colour alone.
  static const List<Color> categoryPalette = [leafDark, ocean, amber, violet, rose];

  static Color forKey(String key) => categoryPalette[key.hashCode.abs() % categoryPalette.length];
}

/// The guide's gradients (section 3). Theme-dependent ones are on [AppPalette].
class AppGradients {
  AppGradients._();

  /// Leaf → ocean: what you can tap or what is selected.
  static const LinearGradient brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.brandStart, AppColors.ocean],
  );

  /// Deep forest → deep ocean: one hero card per screen.
  static const LinearGradient deep = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF135E33), Color(0xFF0A3F6B)],
  );
}

/// The two appearance choices offered in Settings (guide v2, D-1.1-10:
/// Semi dark removed).
enum ThemeChoice {
  light('Light'),
  dark('Dark');

  const ThemeChoice(this.label);
  final String label;

  /// A saved "semiDark" (builds up to 1.1 phase 3) opens as Light: Semi dark
  /// had light screens.
  static ThemeChoice fromName(String? name) => name == 'dark' ? ThemeChoice.dark : ThemeChoice.light;
}

/// A pale background with a darker foreground of the same hue (guide 3/4).
@immutable
class Tone {
  const Tone(this.bg, this.fg);
  final Color bg;
  final Color fg;

  static Tone lerp(Tone a, Tone b, double t) => Tone(Color.lerp(a.bg, b.bg, t)!, Color.lerp(a.fg, b.fg, t)!);
}

/// Colours that Material's ColorScheme does not cover. Read with
/// `context.palette`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.isDark,
    required this.gradient,
    required this.card,
    required this.cardBorder,
    required this.surface,
    required this.text,
    required this.bodyText,
    required this.mutedText,
    required this.placeholder,
    required this.fieldFill,
    required this.fieldBorder,
    required this.divider,
    required this.accent,
    required this.link,
    required this.errorText,
    required this.chipBackground,
    required this.tabBar,
    required this.bottomBar,
    required this.pillBackground,
    required this.toggleOff,
    required this.shadowStrength,
    required this.success,
    required this.info,
    required this.warning,
    required this.danger,
    required this.extra,
  });

  final bool isDark;

  /// Page background, top → middle → bottom (180°).
  final List<Color> gradient;

  /// Frosted card fill and its 1 px border.
  final Color card;
  final Color cardBorder;

  /// Solid surface for dialogs and menus.
  final Color surface;
  final Color text;
  final Color bodyText;
  final Color mutedText;
  final Color placeholder;
  final Color fieldFill;
  final Color fieldBorder;
  final Color divider;

  /// Brand text and icons (leafDark in Light, leafLight in Dark).
  final Color accent;

  /// Links and text actions.
  final Color link;
  final Color errorText;

  /// Idle chips and segment tracks.
  final Color chipBackground;

  /// Bottom tab bar gradient, left → right.
  final List<Color> tabBar;

  /// Sticky bottom action bars, top → bottom.
  final List<Color> bottomBar;

  /// The open tab's pill.
  final Color pillBackground;
  final Color toggleOff;

  /// 1 in Light; shadows are weaker on dark pages.
  final double shadowStrength;

  final Tone success;
  final Tone info;
  final Tone warning;
  final Tone danger;
  final Tone extra;

  // ── Kept for older code ────────────────────────────────────────────────
  /// Top of the page (behind the transparent top bar).
  Color get bar => gradient.first;

  /// Text and icons on the top bar.
  Color get onBar => text;
  Color get onBarMuted => mutedText;

  /// The selected item on the bars.
  Color get barAccent => accent;

  /// Android navigation bar colour when the app is not drawn behind it.
  Color get navBar => gradient.last;

  /// Bars are dark: light status-bar and navigation-bar icons.
  bool get darkBars => isDark;

  /// Light text on the page gradient.
  LinearGradient get pageGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: gradient,
    stops: const [0.0, 0.5, 1.0],
  );

  LinearGradient get tabBarGradient => LinearGradient(colors: tabBar);

  LinearGradient get bottomBarGradient =>
      LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: bottomBar);

  /// The card shadow of guide section 6.
  List<BoxShadow> get cardShadow => [
    BoxShadow(
      color: (isDark ? Colors.black : const Color(0xFF0C3C50)).withValues(alpha: isDark ? 0.20 : 0.08),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  static const light = AppPalette(
    isDark: false,
    gradient: [Color(0xFFD3EFDA), Color(0xFFF5F8F1), Color(0xFFD1E5F6)],
    card: Color(0xB8FFFFFF), // white at 72 %
    cardBorder: Color(0xF2FFFFFF), // white at 95 %
    surface: Colors.white,
    text: AppColors.ink,
    bodyText: AppColors.body,
    mutedText: AppColors.muted,
    placeholder: AppColors.placeholder,
    fieldFill: Colors.white,
    fieldBorder: AppColors.inputBorder,
    divider: Color(0x140F2027),
    accent: AppColors.leafDark,
    link: AppColors.oceanText,
    errorText: AppColors.rose,
    chipBackground: Color(0xB3FFFFFF), // white at 70 %
    tabBar: [Color(0xFF1A7E3E), Color(0xFF0B5E95)],
    bottomBar: [Color(0xF0E7F1F8), Color(0xFFD3E5F5)],
    pillBackground: Colors.white,
    toggleOff: Color(0xFFC9D6D2),
    shadowStrength: 1,
    success: Tone(AppColors.leafTint, AppColors.leafDark),
    info: Tone(AppColors.oceanTint, AppColors.oceanDark),
    warning: Tone(AppColors.amberTint, AppColors.amber),
    danger: Tone(AppColors.roseTint, AppColors.rose),
    extra: Tone(AppColors.violetTint, AppColors.violet),
  );

  static const dark = AppPalette(
    isDark: true,
    gradient: [Color(0xFF0C1A13), Color(0xFF0F1416), Color(0xFF0A1622)],
    card: Color(0xEB17231F), // #17231F at 92 %
    cardBorder: Color(0x12FFFFFF), // white at 7 %
    surface: Color(0xFF16211E),
    text: Color(0xFFE8EFEC),
    bodyText: Color(0xFFC9D5D1),
    mutedText: Color(0xFFA7B6B0),
    placeholder: Color(0xFF8A9A94),
    fieldFill: Color(0xFF101A17),
    fieldBorder: Color(0xFF2E403A),
    divider: Color(0x14FFFFFF),
    accent: AppColors.leafLight,
    link: AppColors.oceanLight,
    errorText: Color(0xFFF4A3AE),
    chipBackground: Color(0x14FFFFFF),
    tabBar: [Color(0xFF155C30), Color(0xFF0A4570)],
    bottomBar: [Color(0xF0131E1B), Color(0xFF0F1A22)],
    pillBackground: AppColors.leafTint,
    toggleOff: Color(0xFF3A4A45),
    shadowStrength: 0.5,
    success: Tone(Color(0xFF1F3A2A), Color(0xFF8FDCA5)),
    info: Tone(Color(0xFF16324A), Color(0xFF8CC4F0)),
    warning: Tone(Color(0xFF3A2E14), Color(0xFFF2C77A)),
    danger: Tone(Color(0xFF3D1C22), Color(0xFFF4A3AE)),
    extra: Tone(Color(0xFF2D2140), Color(0xFFC9A8F0)),
  );

  static AppPalette of(ThemeChoice c) => switch (c) {
    ThemeChoice.light => light,
    ThemeChoice.dark => dark,
  };

  /// The tone that goes with one of the [AppColors.categoryPalette] colours.
  Tone toneOf(Color c) => switch (c.toARGB32()) {
    0xFF18723A || 0xFF2E9E4F || 0xFF238A45 => success,
    0xFF0E6BA8 || 0xFF0A4E80 => info,
    0xFF7A4900 => warning,
    0xFFB42335 => danger,
    0xFF5E2E91 => extra,
    _ => Tone(c.withValues(alpha: isDark ? 0.22 : 0.14), isDark ? Color.lerp(c, Colors.white, 0.55)! : c),
  };

  /// Status bar and Android navigation bar: drawn behind by the app.
  SystemUiOverlayStyle get overlay => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  );

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    List<Color> l(List<Color> a, List<Color> b) => [for (var i = 0; i < a.length; i++) c(a[i], b[i])];
    return AppPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      gradient: l(gradient, other.gradient),
      card: c(card, other.card),
      cardBorder: c(cardBorder, other.cardBorder),
      surface: c(surface, other.surface),
      text: c(text, other.text),
      bodyText: c(bodyText, other.bodyText),
      mutedText: c(mutedText, other.mutedText),
      placeholder: c(placeholder, other.placeholder),
      fieldFill: c(fieldFill, other.fieldFill),
      fieldBorder: c(fieldBorder, other.fieldBorder),
      divider: c(divider, other.divider),
      accent: c(accent, other.accent),
      link: c(link, other.link),
      errorText: c(errorText, other.errorText),
      chipBackground: c(chipBackground, other.chipBackground),
      tabBar: l(tabBar, other.tabBar),
      bottomBar: l(bottomBar, other.bottomBar),
      pillBackground: c(pillBackground, other.pillBackground),
      toggleOff: c(toggleOff, other.toggleOff),
      shadowStrength: shadowStrength + (other.shadowStrength - shadowStrength) * t,
      success: Tone.lerp(success, other.success, t),
      info: Tone.lerp(info, other.info, t),
      warning: Tone.lerp(warning, other.warning, t),
      danger: Tone.lerp(danger, other.danger, t),
      extra: Tone.lerp(extra, other.extra, t),
    );
  }
}

extension PaletteContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

/// Paints the brand gradient behind a Material button (guide 8: primary
/// button). Disabled: 40 % opacity, no shadow.
Widget _brandBackground(BuildContext context, Set<WidgetState> states, Widget? child, double radius) {
  final disabled = states.contains(WidgetState.disabled);
  final pressed = states.contains(WidgetState.pressed);
  return AnimatedScale(
    scale: pressed ? 0.97 : 1,
    duration: const Duration(milliseconds: 120),
    child: Opacity(
      opacity: disabled ? 0.4 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppGradients.brand,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: disabled
              ? null
              : [
                  BoxShadow(
                    color: AppColors.ocean.withValues(alpha: 0.22 * context.palette.shadowStrength),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
        ),
        child: child,
      ),
    ),
  );
}

/// A filled-button style in one solid colour (danger buttons), replacing
/// the theme's brand gradient.
ButtonStyle solidButton(Color background, {Color foreground = Colors.white, Size? minimumSize, EdgeInsetsGeometry? padding}) =>
    FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      iconColor: foreground,
      disabledBackgroundColor: background.withValues(alpha: 0.4),
      disabledForegroundColor: foreground.withValues(alpha: 0.8),
      minimumSize: minimumSize,
      padding: padding,
    ).copyWith(backgroundBuilder: (_, _, child) => child!);

class AppTheme {
  AppTheme._();

  static ThemeData of(ThemeChoice choice) => _build(AppPalette.of(choice));

  static TextStyle _t(double size, FontWeight w, [Color? color, double? height]) =>
      TextStyle(fontFamily: kAppFont, fontSize: size, fontWeight: w, color: color, height: height);

  static ThemeData _build(AppPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.leaf,
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.isDark ? AppColors.ink : Colors.white,
      primaryContainer: p.success.bg,
      onPrimaryContainer: p.success.fg,
      secondary: p.link,
      onSecondary: p.isDark ? AppColors.ink : Colors.white,
      secondaryContainer: p.info.bg,
      onSecondaryContainer: p.info.fg,
      tertiary: p.warning.fg,
      error: p.errorText,
      onError: p.isDark ? AppColors.ink : Colors.white,
      errorContainer: p.danger.bg,
      onErrorContainer: p.danger.fg,
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.mutedText,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surface,
      surfaceContainerHighest: p.isDark ? const Color(0xFF1E2B27) : const Color(0xFFEFF4F1),
      outline: p.fieldBorder,
      outlineVariant: p.divider,
      shadow: Colors.black,
      scrim: AppColors.scrim,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: kAppFont,
      // Opaque, so a page never shows the one below it during a transition;
      // GradientScaffold paints the page gradient on top.
      scaffoldBackgroundColor: p.gradient[1],
      canvasColor: p.gradient[1],
      extensions: [p],
    );
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    final textTheme = base.textTheme
        .apply(fontFamily: kAppFont, bodyColor: p.text, displayColor: p.text)
        .copyWith(
          headlineMedium: _t(28, FontWeight.w800, p.text),
          headlineSmall: _t(23, FontWeight.w800, p.text),
          titleLarge: _t(20, FontWeight.w800, p.text),
          titleMedium: _t(16, FontWeight.w700, p.text),
          titleSmall: _t(14, FontWeight.w700, p.text),
          bodyLarge: _t(15, FontWeight.w500, p.text),
          bodyMedium: _t(14, FontWeight.w500, p.text),
          bodySmall: _t(12.5, FontWeight.w500, p.mutedText),
          labelLarge: _t(15, FontWeight.w700, p.text),
          labelMedium: _t(13, FontWeight.w600, p.text),
          labelSmall: _t(11.5, FontWeight.w600, p.mutedText),
        );
    const buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18)));
    return base.copyWith(
      textTheme: textTheme,
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: kAppFont),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.text,
        iconTheme: IconThemeData(color: p.text, size: 22),
        actionsIconTheme: IconThemeData(color: p.text, size: 22),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: p.overlay,
        titleTextStyle: _t(20, FontWeight.w800, p.text),
        toolbarTextStyle: _t(15, FontWeight.w600, p.text),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.cardBorder),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.fieldFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        hintStyle: _t(14.5, FontWeight.w500, p.placeholder),
        labelStyle: _t(14.5, FontWeight.w600, p.mutedText),
        floatingLabelStyle: _t(14, FontWeight.w700, p.link),
        helperStyle: _t(12.5, FontWeight.w500, p.mutedText),
        errorStyle: _t(12.5, FontWeight.w600, p.errorText),
        prefixIconColor: p.mutedText,
        suffixIconColor: p.mutedText,
        border: border(p.fieldBorder, 1.5),
        enabledBorder: border(p.fieldBorder, 1.5),
        disabledBorder: border(p.fieldBorder.withValues(alpha: 0.5), 1.5),
        focusedBorder: border(p.link, 2),
        errorBorder: border(p.errorText, 2),
        focusedErrorBorder: border(p.errorText, 2),
      ),
      // Guide 8 – primary buttons paint the brand gradient.
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          foregroundColor: const WidgetStatePropertyAll(Colors.white),
          iconColor: const WidgetStatePropertyAll(Colors.white),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
          shape: const WidgetStatePropertyAll(buttonShape),
          textStyle: WidgetStatePropertyAll(_t(16, FontWeight.w800)),
          overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.12)),
          backgroundBuilder: (context, states, child) => _brandBackground(context, states, child, 18),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          foregroundColor: const WidgetStatePropertyAll(Colors.white),
          iconColor: const WidgetStatePropertyAll(Colors.white),
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18)),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
          ),
          textStyle: WidgetStatePropertyAll(_t(15, FontWeight.w800)),
          overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.12)),
          backgroundBuilder: (context, states, child) => _brandBackground(context, states, child, 14),
        ),
      ),
      // Guide 8 – secondary button.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          backgroundColor: p.isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.75),
          disabledForegroundColor: p.text.withValues(alpha: 0.4),
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: p.link.withValues(alpha: p.isDark ? 0.45 : 0.25), width: 1.5),
          shape: buttonShape,
          textStyle: _t(15.5, FontWeight.w800),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.link, textStyle: _t(14, FontWeight.w700)),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: p.text)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.brandStart,
        foregroundColor: Colors.white,
        elevation: 4,
        highlightElevation: 6,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
        extendedTextStyle: _t(15, FontWeight.w800, Colors.white),
        extendedSizeConstraints: const BoxConstraints.tightFor(height: 56),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.tabBar.last,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.pillBackground,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => _t(12, s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600, Colors.white),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 21,
            color: s.contains(WidgetState.selected) ? AppColors.leafDark : Colors.white.withValues(alpha: 0.86),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.accent,
        unselectedLabelColor: p.mutedText,
        indicatorColor: p.accent,
        labelStyle: _t(13.5, FontWeight.w800),
        unselectedLabelStyle: _t(13.5, FontWeight.w600),
        dividerColor: Colors.transparent,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.chipBackground,
        selectedColor: AppColors.brandStart,
        disabledColor: p.chipBackground.withValues(alpha: 0.4),
        checkmarkColor: Colors.white,
        labelStyle: _t(13, FontWeight.w600, p.text),
        secondaryLabelStyle: _t(13, FontWeight.w700, Colors.white),
        iconTheme: IconThemeData(color: p.mutedText, size: 16),
        shape: const StadiumBorder(),
        side: BorderSide(color: p.cardBorder),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.brandStart : p.toggleOff,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.brandStart : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: p.mutedText, width: 1.6),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6))),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.mutedText),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.divider,
        circularTrackColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: p.divider, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: p.accent,
        textColor: p.text,
        titleTextStyle: _t(15, FontWeight.w700, p.text),
        subtitleTextStyle: _t(12.5, FontWeight.w500, p.mutedText),
        minVerticalPadding: 10,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? const Color(0xFFE8EFEC) : AppColors.ink.withValues(alpha: 0.92),
        contentTextStyle: _t(14, FontWeight.w600, p.isDark ? AppColors.ink : Colors.white),
        actionTextColor: p.isDark ? AppColors.leafDark : AppColors.leafLight,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: _t(20, FontWeight.w800, p.text),
        contentTextStyle: _t(15, FontWeight.w500, p.bodyText, 1.45),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.gradient[1],
        modalBackgroundColor: p.gradient[1],
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.mutedText.withValues(alpha: 0.45),
        dragHandleSize: const Size(40, 5),
        modalBarrierColor: AppColors.scrim,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: _t(14.5, FontWeight.w600, p.text),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      ),
      tooltipTheme: TooltipThemeData(
        textStyle: _t(12.5, FontWeight.w600, p.isDark ? AppColors.ink : Colors.white),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFFE8EFEC) : AppColors.ink.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      badgeTheme: const BadgeThemeData(backgroundColor: AppColors.badge, textColor: AppColors.badgeText),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        headerHeadlineStyle: _t(24, FontWeight.w800, p.text),
        dayStyle: _t(14, FontWeight.w600),
        yearStyle: _t(14, FontWeight.w600),
        weekdayStyle: _t(12.5, FontWeight.w700, p.mutedText),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: p.surface,
        helpTextStyle: _t(13, FontWeight.w700, p.mutedText),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
      ),
      searchBarTheme: SearchBarThemeData(
        textStyle: WidgetStatePropertyAll(_t(15, FontWeight.w500, p.text)),
        hintStyle: WidgetStatePropertyAll(_t(15, FontWeight.w500, p.placeholder)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(textStyle: WidgetStatePropertyAll(_t(13, FontWeight.w700))),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: p.accent,
        collapsedIconColor: p.mutedText,
        textColor: p.text,
        collapsedTextColor: p.text,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
    );
  }
}
