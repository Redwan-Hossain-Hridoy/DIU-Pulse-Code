import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/link_opener.dart';
import '../theme/app_theme.dart';
import '../utils/links.dart';
import '../widgets/common.dart';
import 'rich_doc.dart';

/// Shows a description the way students see it (CR-09.5.3, CR-09.4):
/// headings, lists, alignment, colours and highlight from the document, and
/// every link, email address and mobile number clickable — also in plain
/// text and in descriptions written before 1.1 (CR-09.4.3).
class RichDescriptionView extends StatefulWidget {
  const RichDescriptionView({super.key, required this.ops, this.maxLines, this.fontSize = 15});

  /// Rich-text document (see [RichDoc.forEvent]).
  final List<dynamic> ops;

  /// Only the first lines (form preview, CR-09.5.1); null shows everything.
  final int? maxLines;
  final double fontSize;

  @override
  State<RichDescriptionView> createState() => _RichDescriptionViewState();
}

class _RichDescriptionViewState extends State<RichDescriptionView> {
  final _recognizers = <GestureRecognizer>[];

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  Future<void> _open(LinkMatch m) async {
    if (m.kind == LinkKind.web) {
      await LinkOpener.open(context, m.target);
    } else {
      // CR-09.4.5 – emails and phone numbers open directly.
      final ok = await launchUrl(Uri.parse(m.target), mode: LaunchMode.externalApplication);
      if (!ok && mounted) showSnack(context, 'No app on this phone can open this.', error: true);
    }
  }

  Future<void> _copyMenu(String target) async {
    final label = target.startsWith('tel:')
        ? 'Copy number'
        : target.startsWith('mailto:')
            ? 'Copy email address'
            : 'Copy link';
    final picked = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(target.replaceFirst(RegExp(r'^(mailto|tel):'), ''),
                  maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall),
            ),
            ListTile(leading: const Icon(LucideIcons.copy), title: Text(label), onTap: () => Navigator.pop(c, true)),
          ],
        ),
      ),
    );
    if (picked == true && mounted) {
      await Clipboard.setData(ClipboardData(text: target.replaceFirst(RegExp(r'^(mailto|tel):'), '')));
      if (mounted) showSnack(context, 'Copied');
    }
  }

  InlineSpan _linkSpan(String text, LinkMatch m, TextStyle style, Color linkColor) {
    final gesture = _TapOrHold(() => _open(m), () => _copyMenu(m.target));
    _recognizers.add(gesture);
    return TextSpan(
      text: text,
      style: style.copyWith(color: linkColor, decoration: TextDecoration.underline, decorationColor: linkColor),
      recognizer: gesture,
      semanticsLabel: m.kind == LinkKind.web ? 'Link: $text' : text,
    );
  }

  List<InlineSpan> _pieceSpans(RichPiece p, TextStyle base, AppPalette pal, Color linkColor) {
    var style = base;
    if (p.bold) style = style.copyWith(fontWeight: FontWeight.w800);
    if (p.italic) style = style.copyWith(fontStyle: FontStyle.italic);
    if (p.underline) style = style.copyWith(decoration: TextDecoration.underline);
    if (p.color case final c?) style = style.copyWith(color: Color(c.forTheme(pal.isDark)));
    if (p.background case final c?) {
      style = style.copyWith(
        backgroundColor: Color(c.forTheme(pal.isDark)),
        color: p.color == null ? (pal.isDark ? Colors.white : const Color(0xFF1C2622)) : null,
      );
    }
    if (p.link case final url?) {
      return [_linkSpan(p.text, LinkMatch(0, p.text.length, LinkKind.web, url), style, linkColor)];
    }
    // CR-09.4.3 – plain text: links are recognized when shown.
    final found = LinkFinder.find(p.text);
    if (found.isEmpty) return [TextSpan(text: p.text, style: style)];
    final out = <InlineSpan>[];
    var pos = 0;
    for (final m in found) {
      if (m.start > pos) out.add(TextSpan(text: p.text.substring(pos, m.start), style: style));
      final raw = p.text.substring(m.start, m.end);
      // CR-09.4.2 – long web addresses are shortened.
      final shown = m.kind == LinkKind.web && raw.length > 40 ? LinkRules.shortLabel(m.target) : raw;
      out.add(_linkSpan(shown, m, style, linkColor));
      pos = m.end;
    }
    if (pos < p.text.length) out.add(TextSpan(text: p.text.substring(pos), style: style));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final pal = context.palette;
    final theme = Theme.of(context);
    final linkColor = pal.isDark ? const Color(0xFF7FC8F8) : const Color(0xFF1F6FA8);
    final base = TextStyle(color: pal.text, fontSize: widget.fontSize, height: 1.45);
    var lines = RichDoc.lines(widget.ops);
    var cut = false;
    if (widget.maxLines != null && lines.length > widget.maxLines!) {
      lines = lines.take(widget.maxLines!).toList();
      cut = true;
    }
    final children = <Widget>[];
    var number = 0;
    String? prevList;
    for (final line in lines) {
      final list = line.list;
      number = list == 'ordered' ? (prevList == 'ordered' ? number + 1 : 1) : 0;
      prevList = list;
      final style = switch (line.header) {
        1 => base.copyWith(fontSize: widget.fontSize + 7, fontWeight: FontWeight.w800, height: 1.3),
        2 => base.copyWith(fontSize: widget.fontSize + 3.5, fontWeight: FontWeight.w700, height: 1.3),
        3 => base.copyWith(fontSize: widget.fontSize + 1.5, fontWeight: FontWeight.w700),
        _ => base,
      };
      final spans = [for (final p in line.pieces) ..._pieceSpans(p, style, pal, linkColor)];
      final align = switch (line.align) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        'justify' => TextAlign.justify,
        _ => TextAlign.left,
      };
      Widget text = Text.rich(TextSpan(children: spans.isEmpty ? [TextSpan(text: ' ', style: style)] : spans),
          textAlign: align);
      if (list != null) {
        text = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 26,
              child: Text(list == 'ordered' ? '$number.' : '•',
                  style: style.copyWith(fontWeight: FontWeight.w700), textAlign: TextAlign.center),
            ),
            Expanded(child: text),
          ],
        );
      }
      children.add(Padding(
        padding: EdgeInsets.only(top: line.header != null && children.isNotEmpty ? 8 : 0, bottom: 2),
        child: SizedBox(width: double.infinity, child: text),
      ));
    }
    if (cut) {
      children.add(Text('…', style: base.copyWith(color: theme.hintColor)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// Tap opens a link; a long press offers Copy link (CR-09.4.2). A TextSpan
/// takes a single recognizer, so the long press is told apart by its length.
class _TapOrHold extends TapGestureRecognizer {
  _TapOrHold(VoidCallback? onTapCb, VoidCallback? onHoldCb) {
    onTapDown = (_) => _down = DateTime.now();
    onTap = () {
      final held = _down != null && DateTime.now().difference(_down!) >= const Duration(milliseconds: 450);
      _down = null;
      (held ? onHoldCb : onTapCb)?.call();
    };
  }

  DateTime? _down;
}
