import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../data/models/admin.dart';
import '../../data/models/engagement.dart';
import '../../state/admin_state.dart';
import '../../state/session.dart';
import 'admin_pdfs.dart';

/// B7 / CR-05.6 Activity Log: who changed what (kept 180 days), filtered by
/// type, person and dates plus a text search; **Export** saves the filtered
/// list as a PDF and records the export.
class ActivityLogScreen extends ConsumerStatefulWidget {
  const ActivityLogScreen({super.key});

  @override
  ConsumerState<ActivityLogScreen> createState() => _ActivityLogScreenState();
}

class _ActivityLogScreenState extends ConsumerState<ActivityLogScreen> {
  final _items = <ActivityEntry>[];
  final _search = TextEditingController();
  Timer? _debounce;
  ActivityFilter _filter = const ActivityFilter();
  List<ActivityPerson> _people = const [];
  bool _loading = true;
  bool _more = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    ref.read(adminRepositoryProvider).activityPeople().then((p) {
      if (mounted) setState(() => _people = p);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _items.clear();
      _more = true;
    }
    final filter = _filter;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(adminRepositoryProvider)
          .activityLog(limit: 50, beforeId: _items.isEmpty ? null : _items.last.id, filter: filter);
      if (!mounted || filter != _filter) return;
      setState(() {
        _items.addAll(page);
        _more = page.length == 50;
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setFilter(ActivityFilter f) {
    setState(() => _filter = f);
    _load(reset: true);
  }

  // CR-26.3.7 – search waits 300 ms after the last keystroke.
  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _setFilter(_filter.copyWith(query: v)));
  }

  Future<void> _pickDates() async {
    final now = DhakaTime.wall(DateTime.now().toUtc());
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 180)),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _filter.from == null ? null : DateTimeRange(start: _filter.from!, end: _filter.to ?? _filter.from!),
      helpText: 'Activity between',
    );
    if (range != null) _setFilter(_filter.copyWith(from: () => range.start, to: () => range.end));
  }

  Future<void> _pickPerson() async {
    final picked = await showModalBottomSheet<ActivityPerson?>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (s) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(s).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Person', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            ListTile(title: const Text('Everyone'), onTap: () => Navigator.pop(s, const ActivityPerson('', ''))),
            for (final p in _people) ListTile(title: Text(p.name), onTap: () => Navigator.pop(s, p)),
          ]),
        ),
      ),
    );
    if (picked == null) return;
    _setFilter(_filter.copyWith(actor: picked.id.isEmpty ? (null, null) : (picked.id, picked.name)));
  }

  String _filterText() {
    final f = _filter;
    final parts = [
      if (f.type != null) f.type!.label,
      if (f.actorName != null) f.actorName!,
      if (f.from != null) '${Fmt.shortDate(f.from!)}–${Fmt.shortDate(f.to ?? f.from!)}',
      if (f.query.trim().isNotEmpty) '"${f.query.trim()}"',
    ];
    return parts.isEmpty ? 'none' : parts.join(', ');
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    final repo = ref.read(adminRepositoryProvider);
    try {
      final rows = await repo.activityLog(limit: 1000, filter: _filter);
      await ActivityLogPdf.share(rows, _filterText(), createdBy: ref.read(currentProfileProvider)?.fullName ?? 'Super Admin');
      await repo.logActivityExport(rows.length, _filter);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Tone _tone(AppPalette p, String action) => switch (ActivityType.of(action)) {
        ActivityType.events => p.success,
        ActivityType.admins => p.info,
        ActivityType.organizers => p.extra,
        ActivityType.reports => p.danger,
        ActivityType.settings => p.warning,
        ActivityType.system => p.info,
      };

  IconData _icon(String action) => switch (ActivityType.of(action)) {
        ActivityType.events => LucideIcons.notepadText,
        ActivityType.admins => LucideIcons.shieldCheck,
        ActivityType.organizers => LucideIcons.network,
        ActivityType.reports => LucideIcons.flag,
        ActivityType.settings => LucideIcons.slidersHorizontal,
        ActivityType.system => LucideIcons.history,
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final f = _filter;
    final filters = Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _search,
          onChanged: _onSearch,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Search the log', prefixIcon: Icon(LucideIcons.search), isDense: true),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final t in ActivityType.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(t.label),
                  selected: f.type == t,
                  onSelected: (on) => _setFilter(f.copyWith(type: () => on ? t : null)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ActionChip(
            avatar: const Icon(LucideIcons.user, size: 18),
            label: Text(f.actorName ?? 'Person'),
            onPressed: _pickPerson,
          ),
          ActionChip(
            avatar: const Icon(LucideIcons.calendarRange, size: 18),
            label: Text(f.from == null ? 'Dates' : '${Fmt.shortDate(f.from!)}–${Fmt.shortDate(f.to ?? f.from!)}'),
            onPressed: _pickDates,
          ),
          if (!f.isEmpty)
            TextButton(
              onPressed: () {
                _search.clear();
                _setFilter(const ActivityFilter());
              },
              child: const Text('Clear filters'),
            ),
        ]),
      ]),
    );
    return GradientScaffold(
      title: 'Activity Log',
      actions: [
        _exporting
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: p.link)),
              )
            : RoundIconButton(
                tooltip: 'Export as PDF',
                icon: LucideIcons.fileDown,
                onPressed: _items.isEmpty ? null : _export,
              ),
      ],
      body: PulseRefresh(
        onRefresh: () => _load(reset: true),
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
          itemCount: _items.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return filters;
            if (i == _items.length + 1) {
              if (_error != null && _items.isEmpty) return ErrorRetry(message: _error!, onRetry: () => _load(reset: true));
              if (_loading) return const LoadMorePulse();
              if (_items.isEmpty) {
                return EmptyState(icon: LucideIcons.history, title: f.isEmpty ? 'Nothing recorded yet' : 'No entries match these filters');
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: _more
                    ? OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        onPressed: _load,
                        child: const Text('Load older entries'),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Entries older than 180 days are removed automatically.',
                            textAlign: TextAlign.center, style: TextStyle(color: p.mutedText, fontSize: 12)),
                      ),
              );
            }
            final e = _items[i - 1];
            // Guide v2, section 12 – one card, a tinted tile per type.
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: GroupedRow(
                first: i == 1,
                last: i == _items.length,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    IconTile(icon: _icon(e.action), tone: _tone(p, e.action), size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.sentence, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35)),
                        const SizedBox(height: 3),
                        Text('${Fmt.dateTime(e.createdAt)} · ${e.action}',
                            style: TextStyle(color: p.mutedText, fontSize: 12)),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
