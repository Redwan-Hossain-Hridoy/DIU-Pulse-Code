/// CR-09.5.10 – event descriptions are stored as a rich-text document: a
/// Quill Delta, i.e. a list of `{"insert": text, "attributes": {...}}`.
///
/// * Inline formatting: bold, italic, underline, color, background, link.
/// * Line formatting (on the "\n" that ends a line): header 1–3,
///   list bullet/ordered, align center/right/justify.
/// * Colours only from the fixed palettes below; the light-theme value is
///   stored and the app shows its dark twin in dark themes (CR-09.5.12).
///
/// The database checks the same rules (`description_doc_problem`) and makes
/// the plain-text copy itself (`description_doc_text`).
library;

import '../utils/links.dart';

typedef DeltaOp = Map<String, dynamic>;

/// One colour of a fixed palette (CR-09.5.12).
class RichColor {
  const RichColor(this.name, this.hex, this.light, this.dark);

  final String name;

  /// Stored value (light theme).
  final String hex;
  final int light;

  /// Shown in the dark themes; contrast at least 4.5:1 with the text.
  final int dark;

  int forTheme(bool isDark) => isDark ? dark : light;
}

class RichPalette {
  RichPalette._();

  /// Text colours (6) – plus "Default", which removes the colour.
  static const text = [
    RichColor('Red', '#C62828', 0xFFC62828, 0xFFEF9A9A),
    RichColor('Orange', '#B45309', 0xFFB45309, 0xFFFBBF24),
    RichColor('Green', '#2E7D32', 0xFF2E7D32, 0xFF81C784),
    RichColor('Blue', '#1565C0', 0xFF1565C0, 0xFF90CAF9),
    RichColor('Purple', '#6A1B9A', 0xFF6A1B9A, 0xFFCE93D8),
    RichColor('Grey', '#455A64', 0xFF455A64, 0xFFB0BEC5),
  ];

  /// Highlight colours (4).
  static const highlight = [
    RichColor('Yellow', '#FFF176', 0xFFFFF176, 0xFF6B5B00),
    RichColor('Green', '#C8E6C9', 0xFFC8E6C9, 0xFF1E4D2B),
    RichColor('Blue', '#BBDEFB', 0xFFBBDEFB, 0xFF173F66),
    RichColor('Pink', '#F8BBD0', 0xFFF8BBD0, 0xFF6A1B3D),
  ];

  static RichColor? textByHex(String? hex) => _find(text, hex);
  static RichColor? highlightByHex(String? hex) => _find(highlight, hex);

  static RichColor? textByValue(int v) => _findValue(text, v);
  static RichColor? highlightByValue(int v) => _findValue(highlight, v);

  static RichColor? _find(List<RichColor> list, String? hex) {
    if (hex == null) return null;
    final h = hex.toUpperCase();
    for (final c in list) {
      if (c.hex == h) return c;
    }
    return null;
  }

  static RichColor? _findValue(List<RichColor> list, int v) {
    for (final c in list) {
      if (c.light == v || c.dark == v) return c;
    }
    return null;
  }
}

class RichDoc {
  RichDoc._();

  /// CR-09.5.8.
  static const minChars = 20, maxChars = 3000;

  /// CR-09.5.10 – at most 40 KB stored.
  static const maxBytes = 40960;

  /// CR-09.5.14.
  static const notAllowed = "The description contains formatting that isn't allowed.";

  static const _inlineFlags = {'bold', 'italic', 'underline'};

  // ── Plain text and counting ──────────────────────────────────────────

  /// What students see without formatting, trimmed like the database's
  /// `btrim(…, E' \n\t')`.
  static String plainText(List<dynamic>? ops) {
    final b = StringBuffer();
    for (final op in ops ?? const []) {
      final ins = (op as Map)['insert'];
      if (ins is String) b.write(ins);
    }
    return trimDb(b.toString());
  }

  static String trimDb(String s) {
    const ws = ' \n\t';
    var a = 0, z = s.length;
    while (a < z && ws.contains(s[a])) {
      a++;
    }
    while (z > a && ws.contains(s[z - 1])) {
      z--;
    }
    return s.substring(a, z);
  }

  /// CR-09.5.8 – characters students see (a link counts as its shown text),
  /// counted like PostgreSQL's char_length (code points).
  static int visibleLength(List<dynamic>? ops) => plainText(ops).runes.length;

  static bool isEmpty(List<dynamic>? ops) => plainText(ops).isEmpty;

  // ── Checking (same rules as description_doc_problem) ─────────────────

  /// Null when the document follows the rules; otherwise a short reason.
  static String? problem(List<dynamic>? ops) {
    if (ops == null) return null;
    if (ops.isEmpty || ops.length > 5000) return 'shape';
    final text = StringBuffer();
    for (final raw in ops) {
      if (raw is! Map) return 'insert';
      final ins = raw['insert'];
      if (ins is! String) return 'insert';
      for (final k in raw.keys) {
        if (k != 'insert' && k != 'attributes') return 'key $k';
      }
      final attrs = raw['attributes'];
      if (attrs != null) {
        if (attrs is! Map) return 'attributes';
        for (final e in attrs.entries) {
          final k = e.key, v = e.value;
          if (_inlineFlags.contains(k)) {
            if (v != true) return k as String;
          } else if (k == 'color') {
            if (RichPalette.textByHex(v as String?) == null || v != (v as String).toUpperCase()) return 'color';
          } else if (k == 'background') {
            if (RichPalette.highlightByHex(v as String?) == null || v != (v as String).toUpperCase()) {
              return 'background';
            }
          } else if (k == 'header') {
            if (v is! int || v < 1 || v > 3) return 'header';
          } else if (k == 'align') {
            if (!const ['center', 'right', 'justify'].contains(v)) return 'align';
          } else if (k == 'list') {
            if (!const ['bullet', 'ordered'].contains(v)) return 'list';
          } else if (k == 'link') {
            if (v is! String || !LinkRules.isSafe(v)) return 'link';
          } else {
            return 'attribute $k';
          }
        }
      }
      text.write(ins);
    }
    if (!text.toString().endsWith('\n')) return 'end';
    return null;
  }

  // ── Building ─────────────────────────────────────────────────────────

  /// A document holding plain text (paragraphs only).
  static List<DeltaOp> fromPlain(String text) {
    final t = text.replaceAll('\r\n', '\n');
    return normalize([
      if (t.isNotEmpty) {'insert': t},
      {'insert': '\n'},
    ]);
  }

  /// Merges neighbours with the same formatting, drops empty inserts and
  /// makes sure the document ends with a line break.
  static List<DeltaOp> normalize(List<dynamic> ops) {
    final out = <DeltaOp>[];
    for (final raw in ops) {
      final m = raw as Map;
      final ins = m['insert'];
      if (ins is! String || ins.isEmpty) continue;
      final attrs = m['attributes'] is Map && (m['attributes'] as Map).isNotEmpty
          ? Map<String, dynamic>.from(m['attributes'] as Map)
          : null;
      if (out.isNotEmpty && _sameAttrs(out.last['attributes'] as Map?, attrs) && !_isLineEnd(out.last, attrs)) {
        out.last['insert'] = (out.last['insert'] as String) + ins;
      } else {
        out.add({'insert': ins, 'attributes': ?attrs});
      }
    }
    final text = out.map((o) => o['insert'] as String).join();
    if (!text.endsWith('\n')) out.add({'insert': '\n'});
    return out;
  }

  // Line attributes live on single "\n" inserts; never merge those.
  static bool _isLineEnd(DeltaOp last, Map<String, dynamic>? attrs) =>
      attrs != null && attrs.keys.any(_lineKeys.contains);

  static const _lineKeys = {'header', 'list', 'align'};

  static bool _sameAttrs(Map? a, Map? b) {
    if ((a == null || a.isEmpty) && (b == null || b.isEmpty)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  // ── Lines (for showing the document) ─────────────────────────────────

  /// Splits the document into lines: each with its inline pieces and the
  /// line formatting found on its "\n".
  static List<RichLine> lines(List<dynamic>? ops) {
    final out = <RichLine>[];
    var pieces = <RichPiece>[];
    for (final raw in ops ?? const []) {
      final m = raw as Map;
      final ins = m['insert'];
      if (ins is! String) continue;
      final attrs = m['attributes'] is Map ? Map<String, dynamic>.from(m['attributes'] as Map) : const <String, dynamic>{};
      final parts = ins.split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) pieces.add(RichPiece(parts[i], attrs));
        if (i < parts.length - 1) {
          out.add(RichLine(pieces, attrs));
          pieces = <RichPiece>[];
        }
      }
    }
    if (pieces.isNotEmpty) out.add(RichLine(pieces, const {}));
    // Trailing empty lines are not shown.
    while (out.isNotEmpty && out.last.isBlank && out.last.list == null) {
      out.removeLast();
    }
    return out;
  }

  // ── Old Markdown descriptions (before 1.1) ───────────────────────────

  /// CR-09.5.10 – converts a description written before 1.1 (a small
  /// Markdown subset: **bold**, *italic*, ==highlight==, # headings,
  /// [text](link) and lists) into a document. Used to show old
  /// descriptions and when they are opened in the editor.
  static List<DeltaOp> fromMarkdown(String md) {
    final ops = <DeltaOp>[];
    final lines = md.replaceAll('\r\n', '\n').split('\n');
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    for (final raw in lines) {
      var line = raw;
      Map<String, dynamic>? lineAttrs;
      final h = RegExp(r'^\s{0,3}(#{1,6})\s+').firstMatch(line);
      final bullet = RegExp(r'^\s*[-*•+]\s+').firstMatch(line);
      final ordered = RegExp(r'^\s*\d{1,3}[.)]\s+').firstMatch(line);
      if (h != null) {
        final level = h[1]!.length;
        lineAttrs = {'header': level > 3 ? 3 : level};
        line = line.substring(h.end).replaceFirst(RegExp(r'\s+#+\s*$'), '');
      } else if (bullet != null) {
        lineAttrs = {'list': 'bullet'};
        line = line.substring(bullet.end);
      } else if (ordered != null) {
        lineAttrs = {'list': 'ordered'};
        line = line.substring(ordered.end);
      }
      _inline(line, const {}, ops);
      ops.add({'insert': '\n', 'attributes': ?lineAttrs});
    }
    return normalize(ops);
  }

  static final _inlineRx = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|==(.+?)==|\[([^\]\n]+)\]\(([^)\s]+)\)|(?<![\w*])\*(?!\s)([^*\n]+?)\*(?![\w*])|(?<!\w)_(?!\s)([^_\n]+?)_(?!\w)',
  );

  static void _inline(String text, Map<String, dynamic> attrs, List<DeltaOp> out) {
    var pos = 0;
    void plain(String s) {
      if (s.isEmpty) return;
      out.add({'insert': s, if (attrs.isNotEmpty) 'attributes': Map<String, dynamic>.from(attrs)});
    }

    for (final m in _inlineRx.allMatches(text)) {
      plain(text.substring(pos, m.start));
      pos = m.end;
      if (m[1] != null || m[2] != null) {
        _inline(m[1] ?? m[2]!, {...attrs, 'bold': true}, out);
      } else if (m[3] != null) {
        _inline(m[3]!, {...attrs, 'background': RichPalette.highlight.first.hex}, out);
      } else if (m[4] != null) {
        final url = LinkRules.clean(m[5]);
        _inline(m[4]!, url == null ? attrs : {...attrs, 'link': url}, out);
      } else {
        _inline(m[6] ?? m[7]!, {...attrs, 'italic': true}, out);
      }
    }
    plain(text.substring(pos));
  }

  /// The document to show for an event: its rich text, or the old
  /// Markdown description converted.
  static List<DeltaOp> forEvent({List<dynamic>? doc, String markdown = ''}) {
    if (doc != null && doc.isNotEmpty) {
      return [for (final o in doc) Map<String, dynamic>.from(o as Map)];
    }
    return fromMarkdown(markdown);
  }

  /// CR-09.5.7 – headings added by "Insert outline".
  static const outline = ['About the event', 'Who can join', 'Schedule', 'What to bring', 'Contact'];
}

/// A run of text with one set of inline formatting.
class RichPiece {
  const RichPiece(this.text, this.attrs);

  final String text;
  final Map<String, dynamic> attrs;

  bool get bold => attrs['bold'] == true;
  bool get italic => attrs['italic'] == true;
  bool get underline => attrs['underline'] == true;
  String? get link => attrs['link'] as String?;
  RichColor? get color => RichPalette.textByHex(attrs['color'] as String?);
  RichColor? get background => RichPalette.highlightByHex(attrs['background'] as String?);
}

/// One line of a document.
class RichLine {
  const RichLine(this.pieces, this.attrs);

  final List<RichPiece> pieces;
  final Map<String, dynamic> attrs;

  int? get header {
    final h = attrs['header'];
    return h is int && h >= 1 && h <= 3 ? h : null;
  }

  String? get list {
    final l = attrs['list'];
    return l == 'bullet' || l == 'ordered' ? l as String : null;
  }

  /// CR-09.5.13 – justify only on paragraphs.
  String? get align {
    final a = attrs['align'] as String?;
    if (a == 'justify' && (header != null || list != null)) return null;
    return a;
  }

  bool get isBlank => pieces.every((p) => p.text.trim().isEmpty);

  String get text => pieces.map((p) => p.text).join();
}
