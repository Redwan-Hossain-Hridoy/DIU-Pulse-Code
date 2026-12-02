import 'package:parchment/parchment.dart';

import '../utils/links.dart';
import 'rich_doc.dart';

/// Converts between the stored description (Quill Delta, [RichDoc]) and the
/// editor's document (Parchment, used by Fleather). Only the formatting of
/// the toolbar survives the conversion, so the editor can never produce a
/// document the server would refuse (CR-09.5.14).
class ParchmentBridge {
  ParchmentBridge._();

  /// Stored document → editor document. Colours become the [dark] or light
  /// version of the palette (CR-09.5.12).
  static ParchmentDocument toParchment(List<dynamic>? ops, {required bool dark}) {
    final delta = Delta();
    for (final raw in RichDoc.normalize(ops ?? const [])) {
      final ins = raw['insert'] as String;
      final a = (raw['attributes'] as Map?) ?? const {};
      final inline = <String, dynamic>{
        if (a['bold'] == true) 'b': true,
        if (a['italic'] == true) 'i': true,
        if (a['underline'] == true) 'u': true,
        if (RichPalette.textByHex(a['color'] as String?) case final c?) 'fg': c.forTheme(dark),
        if (RichPalette.highlightByHex(a['background'] as String?) case final c?) 'bg': c.forTheme(dark),
        if (a['link'] is String && LinkRules.isSafe(a['link'] as String)) 'a': a['link'],
      };
      final line = <String, dynamic>{
        if (a['header'] case final int h when h >= 1 && h <= 3) 'heading': h,
        if (a['list'] == 'bullet') 'block': 'ul',
        if (a['list'] == 'ordered') 'block': 'ol',
        if (const ['center', 'right', 'justify'].contains(a['align'])) 'alignment': a['align'],
      };
      // Text and line breaks are inserted separately: inline formatting on
      // text, line formatting on its "\n".
      final parts = ins.split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) delta.insert(parts[i], inline.isEmpty ? null : inline);
        if (i < parts.length - 1) delta.insert('\n', line.isEmpty ? null : line);
      }
    }
    if (delta.isEmpty) delta.insert('\n');
    return ParchmentDocument.fromDelta(delta);
  }

  /// Editor document → stored document.
  static List<DeltaOp> fromParchment(ParchmentDocument doc) {
    final out = <DeltaOp>[];
    for (final op in doc.toDelta().toList()) {
      final data = op.data;
      if (data is! String) continue; // embeds are never stored
      final a = op.attributes ?? const <String, dynamic>{};
      final attrs = <String, dynamic>{};
      if (data.contains('\n')) {
        final h = a['heading'];
        if (h is int && h >= 1) attrs['header'] = h > 3 ? 3 : h;
        if (a['block'] == 'ul') attrs['list'] = 'bullet';
        if (a['block'] == 'ol') attrs['list'] = 'ordered';
        final al = a['alignment'];
        if (al == 'center' || al == 'right' || (al == 'justify' && attrs.isEmpty)) attrs['align'] = al;
        // Text in the same op (rare) keeps no line formatting of its own.
        final idx = data.lastIndexOf('\n');
        final before = data.substring(0, idx);
        if (before.replaceAll('\n', '').isNotEmpty) {
          out.add({'insert': before, 'attributes': ?_inline(a)});
          out.add({'insert': '\n', if (attrs.isNotEmpty) 'attributes': attrs});
        } else {
          out.add({'insert': data, if (attrs.isNotEmpty) 'attributes': attrs});
        }
        continue;
      }
      out.add({'insert': data, 'attributes': ?_inline(a)});
    }
    return RichDoc.normalize(out);
  }

  static Map<String, dynamic>? _inline(Map<String, dynamic> a) {
    final attrs = <String, dynamic>{
      if (a['b'] == true) 'bold': true,
      if (a['i'] == true) 'italic': true,
      if (a['u'] == true) 'underline': true,
      if (a['fg'] is int)
        if (RichPalette.textByValue(a['fg'] as int) case final c?) 'color': c.hex,
      if (a['bg'] is int)
        if (RichPalette.highlightByValue(a['bg'] as int) case final c?) 'background': c.hex,
      if (a['a'] is String) 'link': ?LinkRules.clean(a['a'] as String),
    };
    return attrs.isEmpty ? null : attrs;
  }

  /// CR-09.5.6 – pasted text: line breaks and lists kept, web addresses
  /// become cleaned links, no colours or fonts.
  static Delta pasteDelta(String text) {
    final delta = Delta();
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].replaceAll('\t', ' ');
      Map<String, dynamic>? lineAttrs;
      final bullet = RegExp(r'^\s*[-*•●▪◦]\s+').firstMatch(line);
      final ordered = RegExp(r'^\s*\d{1,3}[.)]\s+').firstMatch(line);
      if (bullet != null) {
        lineAttrs = {'block': 'ul'};
        line = line.substring(bullet.end);
      } else if (ordered != null) {
        lineAttrs = {'block': 'ol'};
        line = line.substring(ordered.end);
      }
      var pos = 0;
      for (final m in LinkFinder.find(line)) {
        if (m.kind != LinkKind.web) continue;
        if (m.start > pos) delta.insert(line.substring(pos, m.start));
        delta.insert(line.substring(m.start, m.end), {'a': m.target});
        pos = m.end;
      }
      if (pos < line.length) delta.insert(line.substring(pos));
      if (i < lines.length - 1 || lineAttrs != null) delta.insert('\n', lineAttrs);
    }
    return delta;
  }
}
