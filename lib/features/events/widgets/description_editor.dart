import 'dart:convert';

import 'package:fleather/fleather.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/rich/parchment_bridge.dart';
import '../../../core/rich/rich_description_view.dart';
import '../../../core/rich/rich_doc.dart';
import '../../../core/services/link_opener.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/utils/links.dart';
import '../../../core/widgets/common.dart';

/// CR-09.5.1 – the description on the form: a formatted preview card (first
/// 8 lines, "Show more") with an **Edit description** button. Tapping the
/// card opens the full-screen editor.
class DescriptionField extends StatefulWidget {
  const DescriptionField({
    super.key,
    required this.doc,
    required this.onChanged,
    this.errorText,
    this.focusNode,
  });

  final List<DeltaOp> doc;
  final ValueChanged<List<DeltaOp>> onChanged;

  /// CR-09.6.4: the card is marked red with this message under it.
  final String? errorText;

  /// Lets the form jump to the field (CR-09.6.5).
  final FocusNode? focusNode;

  @override
  State<DescriptionField> createState() => _DescriptionFieldState();
}

class _DescriptionFieldState extends State<DescriptionField> {
  bool _all = false;

  Future<void> _edit() async {
    Haptics.tap();
    final result = await Navigator.of(context).push<List<DeltaOp>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => DescriptionEditorScreen(initial: widget.doc)),
    );
    if (result != null && mounted) widget.onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context);
    final empty = RichDoc.isEmpty(widget.doc);
    final len = RichDoc.visibleLength(widget.doc);
    final lines = RichDoc.lines(widget.doc).length;
    final error = widget.errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(
          'Description',
          error: error,
          info: 'Tap the card to write. Bold, colours, headings, lists and links are shown the way students will '
              'see them. ${RichDoc.minChars}–3,000 characters.',
          trailing: Text('$len / 3,000',
              style: TextStyle(fontSize: 12, color: len > RichDoc.maxChars ? theme.colorScheme.error : p.mutedText)),
        ),
        Focus(
          focusNode: widget.focusNode,
          child: Material(
            color: p.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: error ? theme.colorScheme.error : theme.dividerColor, width: error ? 1.6 : 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _edit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (empty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text('Tap to write the description (at least ${RichDoc.minChars} characters)',
                            style: TextStyle(color: p.mutedText)),
                      )
                    else
                      RichDescriptionView(ops: widget.doc, maxLines: _all ? null : 8),
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: _edit,
                          icon: const Icon(LucideIcons.notebookPen, size: 20),
                          label: const Text('Edit description'),
                        ),
                        if (!empty && lines > 8)
                          TextButton(
                            onPressed: () => setState(() => _all = !_all),
                            child: Text(_all ? 'Show less' : 'Show more'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (error)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(widget.errorText!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
          ),
      ],
    );
  }
}

/// CR-09.5.2 – the full-screen editor: the text fills the screen, the
/// toolbar sits directly above the keyboard, ✕ / counter / Done on top.
/// Nothing is sent to the server here (CR-09.5.9).
class DescriptionEditorScreen extends StatefulWidget {
  const DescriptionEditorScreen({super.key, required this.initial});

  final List<DeltaOp> initial;

  @override
  State<DescriptionEditorScreen> createState() => _DescriptionEditorScreenState();
}

class _DescriptionEditorScreenState extends State<DescriptionEditorScreen> {
  FleatherController? _c;
  final _focus = FocusNode();
  late String _start;
  bool? _dark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = context.palette.isDark;
    if (_c == null || _dark != dark) {
      final ops = _c == null ? widget.initial : ParchmentBridge.fromParchment(_c!.document);
      _c?.removeListener(_changed);
      _c?.dispose();
      _dark = dark;
      _c = FleatherController(
        document: ParchmentBridge.toParchment(ops, dark: dark),
        autoFormats: AutoFormats(autoFormats: [const _CleanAutoLinks()]),
      )..addListener(_changed);
    }
    _start = jsonEncode(RichDoc.normalize(widget.initial));
  }

  @override
  void dispose() {
    _c?.removeListener(_changed);
    _c?.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  FleatherController get c => _c!;

  List<DeltaOp> get _result => ParchmentBridge.fromParchment(c.document);

  int get _count => RichDoc.trimDb(c.document.toPlainText()).runes.length;

  Future<void> _close() async {
    if (jsonEncode(_result) == _start) {
      Navigator.pop(context);
      return;
    }
    final discard = await confirmDialog(
      context,
      title: 'Discard changes to the description?',
      message: 'Your changes to the description will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (discard && mounted) Navigator.pop(context);
  }

  // ── Formatting ──────────────────────────────────────────────────────

  ParchmentStyle get _style => c.getSelectionStyle();

  void _toggle(ParchmentAttribute attr) {
    Haptics.tap();
    c.formatSelection(_style.containsSame(attr) ? attr.unset : attr);
  }

  void _heading(int level) {
    Haptics.tap();
    final attr = switch (level) {
      1 => ParchmentAttribute.heading.level1,
      2 => ParchmentAttribute.heading.level2,
      3 => ParchmentAttribute.heading.level3,
      _ => ParchmentAttribute.heading.unset,
    };
    c.formatSelection(attr);
    // CR-09.5.13 – justify only on paragraphs.
    if (level > 0 && _style.value(ParchmentAttribute.alignment) == 'justify') {
      c.formatSelection(ParchmentAttribute.alignment.unset);
    }
  }

  void _list(ParchmentAttribute attr) {
    Haptics.tap();
    final on = _style.containsSame(attr);
    c.formatSelection(on ? ParchmentAttribute.block.unset : attr);
    if (!on && _style.value(ParchmentAttribute.alignment) == 'justify') {
      c.formatSelection(ParchmentAttribute.alignment.unset);
    }
  }

  void _align(String? value) {
    Haptics.tap();
    if (value == 'justify' &&
        (_style.contains(ParchmentAttribute.heading) || _style.contains(ParchmentAttribute.block))) {
      showSnack(context, 'Justify works on paragraphs only.');
      return;
    }
    c.formatSelection(switch (value) {
      'center' => ParchmentAttribute.alignment.center,
      'right' => ParchmentAttribute.alignment.right,
      'justify' => ParchmentAttribute.alignment.justify,
      _ => ParchmentAttribute.alignment.unset,
    });
  }

  void _color(bool highlight, RichColor? color) {
    Haptics.tap();
    final b = highlight ? ParchmentAttribute.backgroundColor : ParchmentAttribute.foregroundColor;
    c.formatSelection(color == null ? b.unset : b.withColor(color.forTheme(_dark ?? false)));
  }

  void _clear() {
    Haptics.tap();
    for (final a in [
      ParchmentAttribute.bold.unset,
      ParchmentAttribute.italic.unset,
      ParchmentAttribute.underline.unset,
      ParchmentAttribute.foregroundColor.unset,
      ParchmentAttribute.backgroundColor.unset,
    ]) {
      c.formatSelection(a);
    }
  }

  void _insertText(String text) {
    final sel = c.selection;
    final start = sel.start < 0 ? c.document.length - 1 : sel.start;
    final len = sel.start < 0 ? 0 : sel.end - sel.start;
    c.replaceText(start, len, text, selection: TextSelection.collapsed(offset: start + text.length));
  }

  /// CR-09.5.7 – headings at the cursor.
  void _outline() {
    final sel = c.selection;
    var at = sel.start < 0 ? c.document.length - 1 : sel.start;
    final plain = c.document.toPlainText();
    if (at > 0 && plain[at - 1] != '\n') {
      c.replaceText(at, 0, '\n');
      at++;
    }
    var pos = at;
    for (final h in RichDoc.outline) {
      c.replaceText(pos, 0, '$h\n\n');
      c.formatText(pos, h.length, ParchmentAttribute.heading.level2);
      pos += h.length + 2;
    }
    c.updateSelection(TextSelection.collapsed(offset: at + RichDoc.outline.first.length + 1));
  }

  // ── Links (CR-09.5.5) ────────────────────────────────────────────────

  /// The range of the link around [offset] (or the first one with [url]).
  TextRange? _linkRange(String url, int offset) {
    var pos = 0;
    TextRange? first;
    int? runStart;
    for (final op in c.document.toDelta().toList()) {
      final len = op.length;
      final isLink = op.attributes?['a'] == url;
      if (isLink) {
        runStart ??= pos;
      } else if (runStart != null) {
        final r = TextRange(start: runStart, end: pos);
        if (offset >= r.start && offset <= r.end) return r;
        first ??= r;
        runStart = null;
      }
      pos += len;
    }
    if (runStart != null) {
      final r = TextRange(start: runStart, end: pos);
      if (offset >= r.start && offset <= r.end) return r;
      first ??= r;
    }
    return first;
  }

  Future<void> _linkButton() async {
    final current = _style.value(ParchmentAttribute.link);
    if (current != null) {
      await _linkMenu(current);
      return;
    }
    await _editLink(null, null);
  }

  Future<void> _editLink(String? url, TextRange? range) async {
    final sel = c.selection;
    final start = range?.start ?? (sel.start < 0 ? c.document.length - 1 : sel.start);
    final end = range?.end ?? (sel.start < 0 ? start : sel.end);
    final plain = c.document.toPlainText();
    final selected = plain.substring(start, end).replaceAll('\n', ' ');
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (_) => LinkDialog(initialLabel: selected, initialUrl: url),
    );
    if (picked == null || !mounted) return;
    final (label, link) = picked;
    if (label.isEmpty && start != end) {
      // Keep the selected text, make it a link.
      c.formatText(start, end - start, ParchmentAttribute.link.fromString(link));
      c.updateSelection(TextSelection.collapsed(offset: end));
      return;
    }
    var text = label.isEmpty ? LinkRules.shortLabel(link) : label;
    // A space keeps the link from sticking to the word before or after it.
    final before = start > 0 ? plain[start - 1] : '\n';
    final after = end < plain.length ? plain[end] : '\n';
    final lead = RegExp(r'[\s(\[]').hasMatch(before) ? '' : ' ';
    final trail = RegExp(r'[\s.,;:!?)\]]').hasMatch(after) ? '' : ' ';
    c.replaceText(start, end - start, '$lead$text$trail');
    c.formatText(start + lead.length, text.length, ParchmentAttribute.link.fromString(link));
    if (trail.isNotEmpty) c.formatText(start + lead.length + text.length, 1, ParchmentAttribute.link.unset);
    c.updateSelection(TextSelection.collapsed(offset: start + lead.length + text.length + trail.length));
    text = '';
  }

  Future<LinkMenuAction> _linkMenu(String url) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(url, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(s).textTheme.bodySmall),
            ),
            ListTile(
                leading: const Icon(LucideIcons.pencil),
                title: const Text('Edit link'),
                onTap: () => Navigator.pop(s, 'edit')),
            ListTile(
                leading: const Icon(LucideIcons.unlink),
                title: const Text('Remove link'),
                onTap: () => Navigator.pop(s, 'remove')),
            ListTile(
                leading: const Icon(LucideIcons.externalLink),
                title: const Text('Open'),
                onTap: () => Navigator.pop(s, 'open')),
          ],
        ),
      ),
    );
    if (!mounted) return LinkMenuAction.none;
    final range = _linkRange(url, c.selection.baseOffset);
    switch (choice) {
      case 'edit':
        await _editLink(url, range);
      case 'remove':
        if (range != null) c.formatText(range.start, range.end - range.start, ParchmentAttribute.link.unset);
      case 'open':
        await LinkOpener.open(context, url);
    }
    return LinkMenuAction.none;
  }

  static const _emojis = [
    '🎉', '🎓', '📢', '📅', '📍', '⏰', '✅', '⭐', '🔥', '💡', '🏆', '🎤', '🎶', '🎨', '📸', '⚽',
    '🏏', '🏸', '💻', '🤖', '🔬', '📚', '✍️', '🧠', '🤝', '❤️', '🩸', '🌱', '🍽️', '☕', '🚌', '🎁',
    '👏', '🙌', '😊', '😃', '🥳', '🇧🇩', '🕌', '🌙',
  ];

  Future<void> _emoji() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Wrap(
            children: [
              for (final e in _emojis)
                InkWell(
                  onTap: () => Navigator.pop(s, e),
                  child: Padding(padding: const EdgeInsets.all(8), child: Text(e, style: const TextStyle(fontSize: 26))),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) _insertText(picked);
  }

  Future<void> _palette(bool highlight) async {
    final colors = highlight ? RichPalette.highlight : RichPalette.text;
    final dark = context.palette.isDark;
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(highlight ? 'Highlight' : 'Text colour', style: Theme.of(s).textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final col in colors)
                    Semantics(
                      button: true,
                      label: '${col.name}${highlight ? ' highlight' : ' text'}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () => Navigator.pop(s, col),
                        child: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: highlight ? Color(col.forTheme(dark)) : null,
                            shape: BoxShape.circle,
                            border: Border.all(color: Theme.of(s).dividerColor),
                          ),
                          child: Text('A',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: highlight ? null : Color(col.forTheme(dark)),
                              )),
                        ),
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(LucideIcons.paintbrush, size: 18),
                    label: Text(highlight ? 'None' : 'Default'),
                    onPressed: () => Navigator.pop(s, 'none'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _color(highlight, picked is RichColor ? picked : null);
  }

  // ── Building ────────────────────────────────────────────────────────

  Widget _toolbar(BuildContext context) {
    final s = _style;
    final scheme = Theme.of(context).colorScheme;
    Widget btn(IconData icon, String tip, VoidCallback? onTap, {bool on = false}) => Tooltip(
          message: tip,
          child: Semantics(
            button: true,
            toggled: on,
            label: tip,
            excludeSemantics: true,
            child: IconButton(
              isSelected: on,
              style: IconButton.styleFrom(
                backgroundColor: on ? scheme.primaryContainer : null,
                foregroundColor: on ? scheme.onPrimaryContainer : null,
              ),
              icon: Icon(icon, size: 22),
              onPressed: onTap,
            ),
          ),
        );
    final heading = s.value(ParchmentAttribute.heading) ?? 0;
    final align = s.value(ParchmentAttribute.alignment);
    return Material(
      color: context.palette.surface,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              PopupMenuButton<int>(
                tooltip: 'Text style',
                onSelected: _heading,
                itemBuilder: (_) => [
                  for (final (v, l) in const [(0, 'Paragraph'), (1, 'Heading 1'), (2, 'Heading 2'), (3, 'Heading 3')])
                    CheckedPopupMenuItem(value: v, checked: heading == v, child: Text(l)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(LucideIcons.heading, size: 22),
                    Text(heading == 0 ? ' Text' : ' H$heading'),
                    const Icon(LucideIcons.chevronDown),
                  ]),
                ),
              ),
              btn(LucideIcons.bold, 'Bold', () => _toggle(ParchmentAttribute.bold),
                  on: s.containsSame(ParchmentAttribute.bold)),
              btn(LucideIcons.italic, 'Italic', () => _toggle(ParchmentAttribute.italic),
                  on: s.containsSame(ParchmentAttribute.italic)),
              btn(LucideIcons.underline, 'Underline', () => _toggle(ParchmentAttribute.underline),
                  on: s.containsSame(ParchmentAttribute.underline)),
              btn(LucideIcons.highlighter, 'Highlight', () => _palette(true),
                  on: s.contains(ParchmentAttribute.backgroundColor)),
              btn(LucideIcons.baseline, 'Text colour', () => _palette(false),
                  on: s.contains(ParchmentAttribute.foregroundColor)),
              PopupMenuButton<String>(
                tooltip: 'Alignment',
                onSelected: (v) => _align(v == 'left' ? null : v),
                itemBuilder: (_) => [
                  for (final (v, l) in const [('left', 'Left'), ('center', 'Centre'), ('right', 'Right'), ('justify', 'Justify')])
                    CheckedPopupMenuItem(value: v, checked: (align ?? 'left') == v, child: Text(l)),
                ],
                icon: Icon(switch (align) {
                  'center' => LucideIcons.alignCenter,
                  'right' => LucideIcons.alignRight,
                  'justify' => LucideIcons.alignJustify,
                  _ => LucideIcons.alignLeft,
                }),
              ),
              btn(LucideIcons.list, 'Bulleted list', () => _list(ParchmentAttribute.block.bulletList),
                  on: s.containsSame(ParchmentAttribute.block.bulletList)),
              btn(LucideIcons.listOrdered, 'Numbered list', () => _list(ParchmentAttribute.block.numberList),
                  on: s.containsSame(ParchmentAttribute.block.numberList)),
              btn(LucideIcons.link, 'Link', _linkButton, on: s.contains(ParchmentAttribute.link)),
              btn(LucideIcons.smile, 'Emoji', _emoji),
              btn(LucideIcons.undo2, 'Undo', c.canUndo ? c.undo : null),
              btn(LucideIcons.redo2, 'Redo', c.canRedo ? c.redo : null),
              btn(LucideIcons.removeFormatting, 'Clear formatting', _clear),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'outline') _outline();
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'outline', child: Text('Insert outline'))],
                icon: const Icon(LucideIcons.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context);
    final n = _count;
    final over = n > RichDoc.maxChars;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          leading: IconButton(tooltip: 'Close', icon: const Icon(LucideIcons.x), onPressed: _close),
          // CR-09.5.2 – ✕, the counter and Done on top.
          titleSpacing: 0,
          title: Semantics(
            label: 'Description, $n of 3,000 characters',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('$n / 3,000',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: over || (n > 0 && n < RichDoc.minChars) ? theme.colorScheme.error : p.mutedText)),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, _result), child: const Text('Done')),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: FleatherTheme(
                data: _editorTheme(context),
                child: FleatherEditor(
                  controller: c,
                  focusNode: _focus,
                  autofocus: RichDoc.isEmpty(widget.initial),
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 80),
                  textCapitalization: TextCapitalization.sentences,
                  clipboardManager: const FleatherCustomClipboardManager(getData: _paste, setData: _copy),
                  linkActionPickerDelegate: (_, url) => _linkMenu(url),
                  onLaunchUrl: (url) {
                    if (url != null) LinkOpener.open(context, url);
                  },
                ),
              ),
            ),
            _toolbar(context),
          ],
        ),
      ),
    );
  }

  /// CR-09.5.6 – pasted text keeps line breaks and lists, loses colours and
  /// fonts, and web addresses become cleaned links.
  static Future<FleatherClipboardData?> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return null;
    return FleatherClipboardData(delta: ParchmentBridge.pasteDelta(text));
  }

  static Future<void> _copy(FleatherClipboardData data) async {
    if (data.hasPlainText) await Clipboard.setData(ClipboardData(text: data.plainText!));
  }

  FleatherThemeData _editorTheme(BuildContext context) {
    final base = FleatherThemeData.fallback(context);
    final p = context.palette;
    final link = p.isDark ? const Color(0xFF7FC8F8) : const Color(0xFF1F6FA8);
    final body = TextStyle(color: p.text, fontSize: 16, height: 1.45);
    TextBlockTheme head(double size, FontWeight w) => TextBlockTheme(
          style: body.copyWith(fontSize: size, fontWeight: w, height: 1.3),
          spacing: const VerticalSpacing(top: 10, bottom: 2),
        );
    return base.copyWith(
      paragraph: TextBlockTheme(style: body, spacing: const VerticalSpacing(top: 2, bottom: 2)),
      heading1: head(23, FontWeight.w800),
      heading2: head(19.5, FontWeight.w700),
      heading3: head(17.5, FontWeight.w700),
      bold: const TextStyle(fontWeight: FontWeight.w800),
      link: TextStyle(color: link, decoration: TextDecoration.underline, decorationColor: link),
      lists: TextBlockTheme(style: body, spacing: const VerticalSpacing(top: 2, bottom: 2)),
    );
  }
}

/// Typing a space or line break after a web address makes it a cleaned
/// link (CR-09.3) – only real addresses, so "e.g." or "10.30" stay text.
class _CleanAutoLinks extends AutoFormat {
  const _CleanAutoLinks();

  @override
  AutoFormatResult? apply(ParchmentDocument document, int position, String data) {
    if (data != ' ' && data != '\n') return null;
    final delta = document.toDelta();
    final previous = DeltaIterator(delta).skip(position);
    if (previous == null || previous.data is! String) return null;
    final candidate = (previous.data as String).split('\n').last.split(' ').last;
    if (candidate.length < 4) return null;
    final attrs = previous.attributes ?? <String, dynamic>{};
    if (attrs.containsKey(ParchmentAttribute.link.key)) return null;
    final found = LinkFinder.find(candidate);
    if (found.length != 1 || found.first.kind != LinkKind.web || found.first.start != 0) return null;
    final m = found.first;
    final change = Delta()
      ..retain(position - candidate.length)
      ..retain(m.end, {...attrs, ...ParchmentAttribute.link.fromString(m.target).toJson()});
    final undo = change.invert(delta);
    document.compose(change, ChangeSource.local);
    return AutoFormatResult(change: change, undo: undo, undoPositionCandidate: position);
  }
}

/// CR-09.5.5 – "Text to show" is optional; "Link" takes every form of
/// CR-09.3 and has a Paste button. Returns (text, cleaned link).
class LinkDialog extends StatefulWidget {
  const LinkDialog({super.key, this.initialLabel = '', this.initialUrl, this.showLabel = true});

  final String initialLabel;
  final String? initialUrl;
  final bool showLabel;

  @override
  State<LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<LinkDialog> {
  late final _label = TextEditingController(text: widget.initialLabel);
  late final _url = TextEditingController(text: widget.initialUrl ?? '');
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _pasteLink() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text?.trim();
    if (t != null && t.isNotEmpty && mounted) {
      setState(() {
        _url.text = t;
        _error = null;
      });
    }
  }

  void _submit() {
    final check = LinkRules.check(_url.text);
    if (!check.ok) {
      setState(() => _error = check.isEmpty ? 'Enter the link' : check.error);
      return;
    }
    Navigator.pop(context, (_label.text.trim(), check.url!));
  }

  @override
  Widget build(BuildContext context) {
    final check = LinkRules.check(_url.text);
    return AlertDialog(
      title: Text(widget.initialUrl == null ? 'Add a link' : 'Edit link'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showLabel) ...[
            TextField(
              controller: _label,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Text to show (optional)',
                hintText: 'e.g. Registration form',
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Link',
              hintText: 'forms.gle/abc or https://example.com',
              errorText: _error,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: 'Paste',
                icon: const Icon(LucideIcons.clipboardPaste),
                onPressed: _pasteLink,
              ),
            ),
          ),
          if (check.ok) ...[
            const SizedBox(height: 6),
            Text('Opens: ${check.url}', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            if (check.insecure)
              Text(LinkRules.insecureNote, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: _submit, child: Text(widget.initialUrl == null ? 'Add' : 'Save')),
      ],
    );
  }
}
