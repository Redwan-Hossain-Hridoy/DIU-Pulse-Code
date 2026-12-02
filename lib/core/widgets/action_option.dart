import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_theme.dart';
import '../utils/haptics.dart';

/// CR-24.1 – an option in a sheet, dialog or menu that starts an action
/// looks like a button (at least 56 dp tall, ripple, chevron). Destructive
/// options use the danger tint and a rose title (CR-24.1.3).
///
/// D-1.1-18 – each option is a tinted card in its own colour, so it reads as
/// a button: in a sheet the colours alternate (leaf, ocean, violet, amber);
/// a white icon tile, title 15 / 800, a muted line and a chevron in a circle.
class ActionOption extends StatelessWidget {
  const ActionOption({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
    this.showChevron = true,
    this.enabled = true,
    this.tone,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;
  final bool showChevron;
  final bool enabled;

  /// The option's colour; by default it alternates with its place in the
  /// sheet (see [showActionSheet]).
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final i = _OptionIndex.of(context);
    final t = destructive ? p.danger : (tone ?? [p.success, p.info, p.extra, p.warning][i % 4]);
    final active = enabled && onTap != null;
    final fg = active ? (destructive ? p.danger.fg : p.text) : p.mutedText;
    return Semantics(
      button: true,
      enabled: active,
      child: Opacity(
        opacity: active ? 1 : 0.6,
        child: Material(
          color: p.isDark ? t.bg.withValues(alpha: 0.75) : t.bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: t.fg.withValues(alpha: p.isDark ? 0.45 : 0.28), width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            splashColor: t.fg.withValues(alpha: 0.12),
            highlightColor: t.fg.withValues(alpha: 0.06),
            onTap: active
                ? () {
                    Haptics.tap();
                    onTap!();
                  }
                : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p.isDark ? p.surface : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: p.isDark
                            ? null
                            : [BoxShadow(color: t.fg.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, 2))],
                      ),
                      child: Icon(icon, size: 22, color: t.fg),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg)),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(subtitle!, style: TextStyle(fontSize: 12.5, color: p.bodyText, height: 1.3)),
                          ],
                        ],
                      ),
                    ),
                    if (showChevron) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: t.fg.withValues(alpha: 0.12), shape: BoxShape.circle),
                        child: Icon(LucideIcons.chevronRight, size: 17, color: t.fg),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The place of an option in its sheet, for the alternating colours.
class _OptionIndex extends InheritedWidget {
  const _OptionIndex({required this.index, required super.child});

  final int index;

  static int of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_OptionIndex>()?.index ?? 0;

  @override
  bool updateShouldNotify(_OptionIndex old) => old.index != index;
}

/// A bottom sheet with a title and a column of [ActionOption]s in
/// alternating colours.
Future<T?> showActionSheet<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext sheet) options,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              for (final (i, o) in options(sheet).indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                _OptionIndex(index: i, child: o),
              ],
            ],
          ),
        ),
      ),
    );
