import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_theme.dart';
import '../utils/haptics.dart';

// Shared parts of the UI & Visual Design Guide v2, section 8. Screens build
// from these instead of their own boxes and colours.

/// Frosted card: card fill, white border, radius 20, card shadow.
class FrostedCard extends StatelessWidget {
  const FrostedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.onTap,
    this.border,
    this.color,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  /// A coloured edge (report cards: rose).
  final Color? border;
  final Color? color;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border ?? p.cardBorder, width: border == null ? 1 : 1.5),
    );
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = InkWell(
        customBorder: shape,
        onTap: () {
          Haptics.tap();
          onTap!();
        },
        child: content,
      );
    }
    return Container(
      margin: margin,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: p.cardShadow),
      child: Material(
        color: color ?? p.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }
}

/// Overline: 12.5 / 800, upper case, letter-spacing 1, brand colour.
class Overline extends StatelessWidget {
  const Overline(this.text, {super.key, this.color, this.padding = EdgeInsets.zero});

  final String text;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Semantics(
          header: true,
          child: Text(
            text.toUpperCase(),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
              color: color ?? context.palette.accent,
            ),
          ),
        ),
      );
}

/// Section heading: 16–17 / 800, with an optional trailing widget.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.icon, this.trailing, this.padding});

  final String text;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(20, 18, 20, 10),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 18, color: context.palette.accent), const SizedBox(width: 8)],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Screen title of a tab root: 28 / 800, letter-spacing −0.5, with at most
/// one action on the right (guide 7).
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key, this.action, this.padding});

  final String text;
  final Widget? action;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(20, 12, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                ),
              ),
            ),
            ?action,
          ],
        ),
      );
}

/// Icon tile: a square in a semantic tint with the icon in its foreground.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.tone, this.size = 40, this.iconSize});

  final IconData icon;
  final Tone tone;
  final double size;
  final double? iconSize;

  /// A tile coloured by one of the category colours.
  factory IconTile.of(BuildContext context, IconData icon, Color color, {double size = 40}) =>
      IconTile(icon: icon, tone: context.palette.toneOf(color), size: size);

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(size >= 44 ? 14 : 12)),
        child: Icon(icon, size: iconSize ?? (size * 0.5).clamp(16, 22), color: tone.fg),
      );
}

/// Gradient icon tile (highlighted choices, upload boxes).
class GradientIconTile extends StatelessWidget {
  const GradientIconTile({super.key, required this.icon, this.size = 44});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(icon, size: size * 0.48, color: Colors.white),
      );
}

/// Status tag: height 20, radius 6, 11.5 / 700, tint colours.
class StatusTag extends StatelessWidget {
  const StatusTag(this.label, {super.key, required this.tone, this.icon, this.dot = false});

  final String label;
  final Tone tone;
  final IconData? icon;

  /// A leading dot ("Upcoming").
  final bool dot;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(6)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot) ...[
              Container(width: 6, height: 6, decoration: BoxDecoration(color: tone.fg, shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ] else if (icon != null) ...[
              Icon(icon, size: 12, color: tone.fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tone.fg),
              ),
            ),
          ],
        ),
      );
}

/// Category tag: height 28, fully round, category tint + 14 px icon.
class CategoryTag extends StatelessWidget {
  const CategoryTag(this.label, {super.key, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tone = context.palette.toneOf(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: tone.fg), const SizedBox(width: 5)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tone.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Initials avatar: rounded square, two letters, tint rotating leaf →
/// ocean → amber → violet by name. [image] (a logo) replaces it.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 42, this.image, this.onDark = false});

  final String name;
  final double size;
  final ImageProvider? image;

  /// On a deep-gradient card: leafLight background with dark text.
  final bool onDark;

  static String initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final words = parts.where((p) => p.replaceAll('.', '').toLowerCase() != 'md').toList();
    final use = words.isEmpty ? parts : words;
    if (use.isEmpty) return '?';
    String first(String w) => String.fromCharCodes(w.runes.take(1)).toUpperCase();
    return use.length == 1 ? first(use.first) : '${first(use.first)}${first(use.last)}';
  }

  static Tone toneFor(BuildContext context, String name) {
    final p = context.palette;
    var h = 0;
    for (final c in name.toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return [p.success, p.info, p.warning, p.extra][h % 4];
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size >= 56 ? 18 : (size >= 40 ? 13 : 9));
    if (image != null) {
      return ClipRRect(
        borderRadius: radius,
        child: Image(image: image!, width: size, height: size, fit: BoxFit.cover, semanticLabel: '$name logo'),
      );
    }
    final tone = onDark ? const Tone(AppColors.leafLight, AppColors.ink) : toneFor(context, name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tone.bg, borderRadius: radius),
      child: Text(
        initialsOf(name),
        textScaler: TextScaler.noScaling,
        semanticsLabel: name,
        style: TextStyle(fontSize: size * 0.33, fontWeight: FontWeight.w800, color: tone.fg),
      ),
    );
  }
}

/// Stat tile: card with an icon tile, a big number and a muted label.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.icon, required this.tone, required this.value, required this.label, this.onTap});

  final IconData icon;
  final Tone tone;
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        label: '$label: $value',
        excludeSemantics: true,
        child: FrostedCard(
          onTap: onTap,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: icon, tone: tone, size: 40),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.1)),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.palette.mutedText),
              ),
            ],
          ),
        ),
      );
}

/// Hero card on the deep gradient, with the faint heartbeat line on the
/// right. At most one per screen.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap, this.radius = 26});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        gradient: AppGradients.deep,
        borderRadius: BorderRadius.circular(radius),
        border: p.isDark ? Border.all(color: Colors.white.withValues(alpha: 0.08)) : null,
        boxShadow: [
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF0A3F6B)).withValues(alpha: p.isDark ? 0.30 : 0.18),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  Haptics.tap();
                  onTap!();
                },
          child: Stack(
            children: [
              const Positioned(right: -10, top: 18, width: 190, height: 80, child: HeartbeatLine()),
              Padding(
                padding: padding,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The faint heartbeat line from the logo – the only decoration allowed.
class HeartbeatLine extends StatelessWidget {
  const HeartbeatLine({super.key, this.opacity = 0.2});

  final double opacity;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(painter: _HeartbeatPainter(AppColors.leafLight.withValues(alpha: opacity))));
}

class _HeartbeatPainter extends CustomPainter {
  _HeartbeatPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, m = h / 2;
    final path = Path()
      ..moveTo(0, m)
      ..lineTo(w * 0.30, m)
      ..lineTo(w * 0.38, h * 0.30)
      ..lineTo(w * 0.46, h * 0.95)
      ..lineTo(w * 0.55, h * 0.05)
      ..lineTo(w * 0.63, h * 0.70)
      ..lineTo(w * 0.70, m)
      ..lineTo(w, m);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_HeartbeatPainter old) => old.color != color;
}

/// Countdown boxes for hero cards: days · hrs · min.
class CountdownBoxes extends StatelessWidget {
  const CountdownBoxes({super.key, required this.until, this.now});

  final DateTime until;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final left = until.difference(now ?? DateTime.now());
    final d = left.isNegative ? Duration.zero : left;
    final parts = [
      (d.inDays, 'days'),
      (d.inHours % 24, 'hrs'),
      (d.inMinutes % 60, 'min'),
    ];
    return Semantics(
      label: '${parts[0].$1} days ${parts[1].$1} hours ${parts[2].$1} minutes',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, (v, unit)) in parts.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Container(
              width: 54,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: i == 0 ? AppColors.leafLight : Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text(
                    v.toString().padLeft(2, '0'),
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: i == 0 ? AppColors.ink : Colors.white,
                    ),
                  ),
                  Text(
                    unit,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: i == 0 ? AppColors.ink : Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A pill on hero cards (date, venue): white at 14 %, leafLight icon.
class HeroPill extends StatelessWidget {
  const HeroPill({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(99)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.leafLight),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
          ],
        ),
      );
}

/// Sticky bottom bar: bottom-action gradient, top radius 24, upward shadow,
/// pads itself with the phone's bottom inset.
class StickyBottomBar extends StatelessWidget {
  const StickyBottomBar({super.key, required this.child, this.note});

  final Widget child;

  /// One line under the buttons (Event detail privacy note).
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        gradient: p.bottomBarGradient,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: (p.isDark ? Colors.black : const Color(0xFF0A3C5A)).withValues(alpha: p.isDark ? 0.3 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              child,
              if (note != null) ...[
                const SizedBox(height: 8),
                DefaultTextStyle.merge(
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.mutedText),
                  child: note!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty state: dashed box, white at 50 %, icon tile, bold line, a next
/// step or a button.
class EmptyStateBox extends StatelessWidget {
  const EmptyStateBox({super.key, required this.icon, required this.title, this.message, this.action, this.tone});

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CustomPaint(
      painter: _DashedBorder(p.isDark ? Colors.white.withValues(alpha: 0.18) : const Color(0xFFA8C7DB)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
        decoration: BoxDecoration(
          color: p.isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon: icon, tone: tone ?? p.info, size: 46),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(message!, textAlign: TextAlign.center, style: TextStyle(color: p.mutedText, height: 1.4)),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

/// A dashed 1.5 px outline (empty states, "Add photos").
class DashedBox extends StatelessWidget {
  const DashedBox({super.key, required this.child, required this.color, this.radius = 20, this.fill});

  final Widget child;
  final Color color;
  final double radius;
  final Color? fill;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DashedBorder(color, radius: radius),
        child: Container(
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(radius)),
          child: child,
        ),
      );
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color, {this.radius = 20});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(0.75);
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color || old.radius != radius;
}

/// A group of list rows in one frosted card, separated by 8 % dividers.
class ListGroup extends StatelessWidget {
  const ListGroup({super.key, required this.children, this.title, this.margin, this.dividerIndent = 70});

  final List<Widget> children;
  final String? title;
  final EdgeInsetsGeometry? margin;

  /// 70 lines the dividers up with the text after a 44 px icon tile; use 14
  /// for rows without one.
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: margin ?? const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) Overline(title!, padding: const EdgeInsets.fromLTRB(4, 8, 4, 8)),
          FrostedCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: dividerIndent, color: p.divider),
                  c,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of a long list drawn as one card (guide v2: "all rows in one
/// card"): rounded on the first and last row, dividers between.
class GroupedRow extends StatelessWidget {
  const GroupedRow({super.key, required this.child, required this.first, required this.last});

  final Widget child;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.vertical(
      top: first ? const Radius.circular(20) : Radius.zero,
      bottom: last ? const Radius.circular(20) : Radius.zero,
    );
    // One visible border colour only: Flutter can round a border only when
    // all its visible sides share a colour, so the divider is its own line.
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: radius,
        border: Border(
          left: BorderSide(color: p.cardBorder),
          right: BorderSide(color: p.cardBorder),
          top: first ? BorderSide(color: p.cardBorder) : BorderSide.none,
          bottom: last ? BorderSide(color: p.cardBorder) : BorderSide.none,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(type: MaterialType.transparency, borderRadius: radius, clipBehavior: Clip.antiAlias, child: child),
          if (!last) Divider(height: 1, thickness: 1, indent: 14, endIndent: 14, color: p.divider),
        ],
      ),
    );
  }
}

/// List row: icon tile or avatar, title 15 / 700, meta 12.5 muted, chevron.
class ListRowTile extends StatelessWidget {
  const ListRowTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.showChevron = true,
    this.meta,
  });

  /// A widget in place of [subtitle] (tags and counts).
  final Widget? meta;

  ListRowTile withMeta(Widget meta) => ListRowTile(
        key: key,
        title: title,
        subtitle: subtitle,
        leading: leading,
        trailing: trailing,
        onTap: onTap,
        titleColor: titleColor,
        showChevron: showChevron,
        meta: meta,
      );

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              Haptics.tap();
              onTap!();
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: titleColor ?? p.text),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: p.mutedText)),
                    ],
                    if (meta != null) ...[const SizedBox(height: 4), meta!],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              if (showChevron && onTap != null) ...[
                const SizedBox(width: 4),
                Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round 44 px icon button: white 75 % on the page, white 94 % with a soft
/// shadow on photos. Always has a tooltip.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed, this.onPhoto = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = onPhoto
        ? Colors.white.withValues(alpha: 0.94)
        : (p.isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.75));
    final fg = onPhoto ? AppColors.ink : p.text;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: onPhoto
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 3))]
                : null,
          ),
          child: Material(
            color: bg,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Icon(icon, size: 20, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

/// Extended FAB in the brand gradient (Post Event, Add club).
class GradientFab extends StatelessWidget {
  const GradientFab({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Container(
          height: 56,
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 40),
          decoration: BoxDecoration(
            gradient: AppGradients.brand,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: AppColors.ocean.withValues(alpha: 0.28 * context.palette.shadowStrength),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed == null
                  ? null
                  : () {
                      Haptics.tap();
                      onPressed!();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// Danger button: primary shape, solid rose (final step of destructive
/// actions only).
class DangerButton extends StatelessWidget {
  const DangerButton({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
        style: solidButton(AppColors.rose, minimumSize: const Size.fromHeight(52)).copyWith(
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18)))),
        ),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                  Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
      );
}

/// Guide v2, section 9 – the progress line of a three-step flow (Create
/// account, Forgot password): the step's name on the left, "Step 1 of 3"
/// on the right and one segment per step, filled with the brand gradient.
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.step, required this.label, this.total = 3});

  /// 1-based.
  final int step;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: '$label, step $step of $total',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              ),
              Text('Step $step of $total',
                  style: TextStyle(fontSize: 12.5, color: p.mutedText, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 1; i <= total; i++) ...[
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      gradient: i <= step ? AppGradients.brand : null,
                      color: i <= step ? null : p.toggleOff,
                    ),
                  ),
                ),
                if (i < total) const SizedBox(width: 6),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// An 8 px progress bar in the brand gradient (photo storage, downloads).
/// [value] null shows a moving bar.
class GradientProgressBar extends StatelessWidget {
  const GradientProgressBar({super.key, required this.value, this.semanticsLabel, this.height = 8, this.warning = false});

  final double? value;
  final String? semanticsLabel;
  final double height;

  /// Warning tint instead of the gradient (storage above its limit).
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (value == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: LinearProgressIndicator(
          minHeight: height,
          semanticsLabel: semanticsLabel,
          color: AppColors.ocean,
          backgroundColor: p.toggleOff,
        ),
      );
    }
    final v = value!.clamp(0.0, 1.0);
    return Semantics(
      label: semanticsLabel,
      value: '${(v * 100).round()} %',
      child: Container(
        height: height,
        decoration: BoxDecoration(color: p.toggleOff, borderRadius: BorderRadius.circular(height / 2)),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v,
          child: Container(
            decoration: BoxDecoration(
              gradient: warning ? null : AppGradients.brand,
              color: warning ? AppColors.amber : null,
              borderRadius: BorderRadius.circular(height / 2),
            ),
          ),
        ),
      ),
    );
  }
}
