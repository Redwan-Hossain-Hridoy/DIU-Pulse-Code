import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_theme.dart';
import '../utils/haptics.dart';
import 'common.dart';

/// One choice in a [SearchPickerField] or [showMultiPicker]. Options with a
/// [group] are shown in collapsible groups (e.g. "Clubs" / "Institutes",
/// CR-02.1). [count] is the number of upcoming events (pulse icon,
/// CR-02.6.4); [kind] is shown under the name in search results so
/// look-alike names can be told apart (CR-16.2.2).
class PickerOption<T> {
  const PickerOption({
    required this.value,
    required this.label,
    this.group,
    this.icon,
    this.count = 0,
    this.kind,
  });

  final T value;
  final String label;
  final String? group;
  final IconData? icon;
  final int count;
  final String? kind;

  PickerOption<T> withCount(int n) =>
      PickerOption(value: value, label: label, group: group, icon: icon, count: n, kind: kind);
}

/// A dropdown-like field that opens a searchable list (B5 filters, R3.1,
/// CR-02). With a selection and [allowClear] it shows a ✕ that clears the
/// choice without opening the list (CR-02.3); with nothing chosen it shows
/// [hint] and ▾.
class SearchPickerField<T> extends StatelessWidget {
  const SearchPickerField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.hint = 'Any',
    this.allowClear = true,
    this.info,
    this.enabled = true,
    this.showLabel = true,
    this.dense = false,
    this.errorText,
    this.noun,
    this.clearLabel,
  });

  final String label;
  final List<PickerOption<T>> options;
  final T? value;
  final ValueChanged<T?> onChanged;
  final String hint;
  final bool allowClear;
  final String? info;
  final bool enabled;
  final bool showLabel;
  final bool dense;
  final String? errorText;

  /// Used in "No organizer matches '…'." (defaults to the label).
  final String? noun;

  /// Screen-reader label of ✕, e.g. "Clear organizer filter" (CR-02.6.1).
  final String? clearLabel;

  Future<void> _open(BuildContext context) async {
    Haptics.tap();
    final picked = await showModalBottomSheet<_Picked<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PickerSheet<T>(
        title: label,
        options: options,
        selected: {?value},
        multi: false,
        noun: noun ?? label.toLowerCase(),
      ),
    );
    if (picked != null) onChanged(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    PickerOption<T>? current;
    for (final o in options) {
      if (o.value == value) current = o;
    }
    final canClear = allowClear && current != null && enabled;
    final field = InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: enabled ? () => _open(context) : null,
      child: InputDecorator(
        isEmpty: current == null,
        decoration: InputDecoration(
          isDense: dense,
          enabled: enabled,
          errorText: errorText,
          contentPadding: dense
              ? const EdgeInsets.only(left: 12, right: 2, top: 4, bottom: 4)
              : const EdgeInsets.only(left: 14, right: 4, top: 6, bottom: 6),
        ),
        child: Row(
          children: [
            if (current?.icon != null) ...[
              Icon(current!.icon, size: 18, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                current?.label ?? hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: current == null ? p.mutedText : p.text, fontSize: dense ? 13.5 : 14.5),
              ),
            ),
            if (canClear)
              IconButton(
                tooltip: clearLabel ?? 'Clear ${label.toLowerCase()}',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(LucideIcons.x, size: 20, color: p.mutedText),
                onPressed: () {
                  Haptics.light();
                  onChanged(null);
                },
              )
            else
              SizedBox(
                width: 40,
                height: 40,
                child: Icon(LucideIcons.chevronDown, color: p.mutedText, semanticLabel: 'Open list'),
              ),
          ],
        ),
      ),
    );
    if (!showLabel) return Semantics(label: label, button: true, child: field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [FieldLabel(label, info: info), field],
    );
  }
}

/// CR-02.7 – multi-select (Follow organizers / categories): the same groups,
/// search, pulse icon, scroll bar and alternating rows, with a checkbox per
/// row, chosen items as chips with ✕ above the list and "Clear all".
/// Returns the new selection, or null when closed without saving.
Future<Set<T>?> showMultiPicker<T>(
  BuildContext context, {
  required String title,
  required List<PickerOption<T>> options,
  required Set<T> selected,
  String noun = 'item',
}) =>
    showModalBottomSheet<Set<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PickerSheet<T>(title: title, options: options, selected: selected, multi: true, noun: noun),
    ).then((r) => r);

/// Result wrapper so "cleared" can be told apart from "closed without choosing".
class _Picked<T> {
  const _Picked(this.value);
  final T? value;
}

/// A row of the flattened list: a group header or an option.
class _Row<T> {
  const _Row.header(this.group, this.count, this.expanded) : option = null;
  const _Row.option(PickerOption<T> this.option)
      : group = null,
        count = 0,
        expanded = false;

  final String? group;
  final int count;
  final bool expanded;
  final PickerOption<T>? option;
}

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.multi,
    required this.noun,
  });

  final String title;
  final List<PickerOption<T>> options;
  final Set<T> selected;
  final bool multi;
  final String noun;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  static const _rowHeight = 56.0;
  static const _headerHeight = 56.0;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final Set<T> _picked = {...widget.selected};
  String? _open; // the expanded group (only one at a time, CR-02.1.3)
  bool _didScroll = false;

  bool get _grouped => widget.options.any((o) => o.group != null);

  List<String> get _groups => <String>{
        for (final o in widget.options)
          if (o.group != null) o.group!,
      }.toList();

  @override
  void initState() {
    super.initState();
    // CR-02.1.5: the selected organizer's group opens, scrolled to it.
    if (!widget.multi && widget.selected.isNotEmpty) {
      for (final o in widget.options) {
        if (o.value == widget.selected.first) _open = o.group;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToSelected() {
    if (_didScroll || widget.multi || widget.selected.isEmpty || !_scroll.hasClients) return;
    _didScroll = true;
    final rows = _rows();
    final i = rows.indexWhere((r) => r.option != null && r.option!.value == widget.selected.first);
    if (i < 0) return;
    // Rows grow with the phone's font size: estimate, jump, then let the
    // built row bring itself into view.
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    var offset = 0.0;
    for (final r in rows.take(i)) {
      offset += (r.option == null ? _headerHeight : _rowHeight) * scale;
    }
    final target = (offset - _rowHeight * scale).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _selectedKey.currentContext;
      if (ctx != null && ctx.mounted) Scrollable.ensureVisible(ctx, alignment: 0.3);
    });
  }

  final _selectedKey = GlobalKey();

  String get _q => _search.text.trim().toLowerCase();

  bool _matches(PickerOption<T> o) => _q.isEmpty || o.label.toLowerCase().contains(_q);

  List<_Row<T>> _rows() {
    final matches = widget.options.where(_matches).toList();
    if (!_grouped) return [for (final o in matches) _Row.option(o)];
    final searching = _q.isNotEmpty;
    final rows = <_Row<T>>[];
    for (final g in _groups) {
      final inGroup = matches.where((o) => o.group == g).toList();
      if (searching && inGroup.isEmpty) continue; // CR-02.2.2: groups without matches are hidden
      final expanded = searching || _open == g;
      rows.add(_Row.header(g, inGroup.length, expanded));
      if (expanded) rows.addAll(inGroup.map(_Row<T>.option));
    }
    return rows;
  }

  void _toggleGroup(String g) {
    Haptics.tap();
    setState(() => _open = _open == g ? null : g);
  }

  void _choose(PickerOption<T> o) {
    Haptics.tap();
    if (!widget.multi) {
      Navigator.pop(context, _Picked<T>(o.value));
      return;
    }
    setState(() => _picked.contains(o.value) ? _picked.remove(o.value) : _picked.add(o.value));
  }

  Future<void> _clearAll() async {
    final ok = await confirmDialog(
      context,
      title: 'Clear all?',
      message: 'Remove all ${_picked.length} chosen items?',
      confirmLabel: 'Clear all',
      destructive: true,
    );
    if (ok && mounted) setState(_picked.clear);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scheme = Theme.of(context).colorScheme;
    final rows = _rows();
    final searching = _q.isNotEmpty;
    final optionRows = rows.where((r) => r.option != null).length;
    final byValue = {for (final o in widget.options) o.value: o};

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
              // Wraps instead of squeezing the title at large text sizes.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (widget.multi && _picked.isNotEmpty)
                    TextButton(onPressed: _clearAll, child: const Text('Clear all')),
                ],
              ),
            ),
            if (widget.multi && _picked.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 112),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final v in _picked)
                        if (byValue[v] != null)
                          InputChip(
                            label: Text(byValue[v]!.label, overflow: TextOverflow.ellipsis),
                            avatar: byValue[v]!.icon == null ? null : Icon(byValue[v]!.icon, size: 16),
                            deleteButtonTooltipMessage: 'Remove ${byValue[v]!.label}',
                            onDeleted: () {
                              Haptics.light();
                              setState(() => _picked.remove(v));
                            },
                          ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {
                  if (_q.isEmpty) _open = null; // CR-02.2.4: back to collapsed groups
                }),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search…',
                  prefixIcon: const Icon(LucideIcons.search, size: 20),
                  isDense: true,
                  suffixIcon: searching
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: () => setState(() {
                            _search.clear();
                            _open = null;
                          }),
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: searching && optionRows == 0
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('No ${widget.noun} matches ‘${_search.text.trim()}’.',
                            textAlign: TextAlign.center, style: TextStyle(color: p.mutedText)),
                      ),
                    )
                  : Scrollbar(
                      controller: _scroll,
                      interactive: true, // CR-02.6.5: the thumb can be dragged
                      thickness: 8,
                      radius: const Radius.circular(8),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          if (r.option == null) {
                            return _GroupHeader(
                              title: r.group!,
                              count: r.count,
                              expanded: r.expanded,
                              searching: searching,
                              onTap: searching ? null : () => _toggleGroup(r.group!),
                            );
                          }
                          final o = r.option!;
                          // CR-02.6.6: alternating rows; the selected row uses the primary tint.
                          final index = i - rows.take(i).where((x) => x.option == null).length;
                          final selected = widget.multi ? _picked.contains(o.value) : widget.selected.contains(o.value);
                          final tint = selected
                              ? scheme.primary.withValues(alpha: p.isDark ? 0.24 : 0.12)
                              : (index.isOdd ? p.text.withValues(alpha: p.isDark ? 0.06 : 0.035) : Colors.transparent);
                          return _OptionRow<T>(
                            key: !widget.multi && selected ? _selectedKey : null,
                            option: o,
                            selected: selected,
                            multi: widget.multi,
                            showKind: searching,
                            background: tint,
                            minHeight: _rowHeight,
                            onTap: () => _choose(o),
                          );
                        },
                      ),
                    ),
            ),
            if (widget.multi)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, _picked),
                      child: Text(_picked.isEmpty ? 'Save (follow none)' : 'Save (${_picked.length} selected)'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.searching,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool expanded;
  final bool searching;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: !searching,
      expanded: expanded,
      label: '$title, $count',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                // CR-02.1.4: ▸ collapsed, ▾ expanded.
                Icon(expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight, color: primary),
                const SizedBox(width: 6),
                Icon(title == 'Institutes' ? LucideIcons.landmark : LucideIcons.usersRound,
                    size: 20, color: primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('$title ($count)',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: primary)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.option,
    required this.selected,
    required this.multi,
    required this.showKind,
    required this.background,
    required this.minHeight,
    required this.onTap,
  });

  final PickerOption<T> option;
  final bool selected;
  final bool multi;
  final bool showKind;
  final Color background;
  final double minHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final primary = Theme.of(context).colorScheme.primary;
    final o = option;
    return Semantics(
      selected: selected,
      button: true,
      label: '${o.label}${o.kind != null && showKind ? ', ${o.kind}' : ''}'
          '${o.count > 0 ? ', ${o.count} upcoming ${o.count == 1 ? 'event' : 'events'}' : ''}',
      excludeSemantics: true,
      child: Material(
        color: background,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 14, 6),
              child: Row(
                children: [
                  if (multi) ...[
                    IgnorePointer(child: Checkbox(value: selected, onChanged: (_) {})),
                    const SizedBox(width: 2),
                  ],
                  if (o.icon != null) ...[
                    Icon(o.icon, size: 20, color: selected ? primary : p.mutedText),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(o.label,
                            style: TextStyle(fontSize: 14.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                        if (showKind && o.kind != null)
                          Text(o.kind!, style: TextStyle(fontSize: 12, color: p.mutedText)),
                      ],
                    ),
                  ),
                  if (o.count > 0) ...[const SizedBox(width: 8), PulseCount(count: o.count)],
                  if (!multi && selected) ...[
                    const SizedBox(width: 8),
                    Icon(LucideIcons.circleCheck, color: primary, size: 22),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// CR-02.6.4 – "◉ 3": a small static blue-green pulse icon with the number
/// of upcoming events.
class PulseCount extends StatelessWidget {
  const PulseCount({super.key, required this.count});

  final int count;

  static const color = Color(0xFF138A8A);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = p.isDark ? const Color(0xFF5FD0C8) : color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.circleDot, size: 14, color: c),
        const SizedBox(width: 3),
        Text('$count', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c)),
      ],
    );
  }
}
