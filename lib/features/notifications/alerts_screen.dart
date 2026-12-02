import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/services/link_opener.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/skeletons.dart';
import '../../data/models/notification.dart';
import '../../state/notifications_state.dart';
import '../events/event_details_screen.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../core/widgets/pulse_loader.dart';

/// B5 / B6 / B7 – Alerts: the notification list. Tapping an item opens its
/// event; "Mark all as read" clears the badge. No settings button here
/// (Notification settings live in Settings).
///
/// v1.1 (CR-18): read and unread alerts look different; swipe left to
/// delete with Undo; long-press to select several (Delete / Mark as read);
/// ⋮ → Clear all. Deletions are stored on the server and affect only this
/// person.
class AlertsScreen extends ConsumerStatefulWidget {
  const AlertsScreen({super.key});

  @override
  ConsumerState<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends ConsumerState<AlertsScreen> {
  final _scroll = ScrollController();
  final _selected = <String>{};

  /// Guide v2, section 13 – the All / Unread chips.
  bool _unreadOnly = false;

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) ref.read(inboxProvider.notifier).loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _markAll() async {
    Haptics.tap();
    try {
      await ref.read(inboxProvider.notifier).markAllRead();
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  void _toggle(String id) {
    Haptics.tap();
    setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));
  }

  /// CR-18.3.1 / 18.3.2 – delete with Undo for 5 seconds.
  Future<void> _delete(Set<String> ids) async {
    if (ids.isEmpty) return;
    final controller = ref.read(inboxProvider.notifier);
    setState(_selected.clear);
    try {
      final removed = await controller.delete(ids);
      if (!mounted || removed.isEmpty) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Text(removed.length == 1 ? 'Alert deleted.' : '${removed.length} alerts deleted.'),
        duration: const Duration(seconds: 5),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(label: 'Undo', onPressed: () => controller.undoDelete(removed)),
      ));
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  Future<void> _markSelectedRead() async {
    final ids = {..._selected};
    setState(_selected.clear);
    await ref.read(inboxProvider.notifier).markSelectedRead(ids);
  }

  /// CR-18.3.3
  Future<void> _clearAll() async {
    final ok = await confirmDialog(
      context,
      title: 'Clear all alerts?',
      message: 'This removes them from your Alerts on all your phones.',
      confirmLabel: 'Clear all',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(inboxProvider.notifier).clearAll();
      if (mounted) showSnack(context, 'All alerts cleared.', success: true);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  /// Guide v2, section 13 – chips, TODAY / EARLIER groups, alert cards.
  Widget _list(BuildContext context, InboxState s) {
    final p = context.palette;
    final unreadCount = s.items.where((i) => !i.isRead).length;
    final shown = _unreadOnly ? s.items.where((i) => !i.isRead).toList() : s.items;
    final today = DhakaTime.wall(DateTime.now());
    bool isToday(InboxItem i) {
      final w = DhakaTime.wall(i.createdAt);
      return w.year == today.year && w.month == today.month && w.day == today.day;
    }

    final rows = <Object>[];
    final todays = shown.where(isToday).toList();
    final earlier = shown.where((i) => !isToday(i)).toList();
    if (todays.isNotEmpty) rows..add('TODAY')..addAll(todays);
    if (earlier.isNotEmpty) rows..add('EARLIER')..addAll(earlier);

    Widget chip(String label, bool selected, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilterPill(label: label, selected: selected, onTap: onTap),
        );

    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      itemCount: rows.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              chip(unreadCount > 0 ? 'All · $unreadCount' : 'All', !_unreadOnly, () => setState(() => _unreadOnly = false)),
              chip('Unread', _unreadOnly, () => setState(() => _unreadOnly = true)),
            ]),
          );
        }
        if (i == rows.length + 1) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: s.loadingMore
                  ? const PulseMark(size: 24, semanticLabel: 'Loading more')
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.clock, size: 14, color: p.mutedText),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          s.offline
                              ? 'Offline — showing the alerts saved on this phone.'
                              : (_unreadOnly && shown.isEmpty
                                  ? 'No unread alerts.'
                                  : 'Alerts are kept for 30 days. Swipe left to delete one.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.mutedText, fontSize: 12.5),
                        ),
                      ),
                    ]),
            ),
          );
        }
        final row = rows[i - 1];
        if (row is String) return Overline(row, padding: const EdgeInsets.fromLTRB(4, 14, 4, 8));
        final item = row as InboxItem;
        final tile = AlertTile(
          item: item,
          selecting: _selecting,
          selected: _selected.contains(item.id),
          onLongPress: () => _toggle(item.id),
          onSelectTap: () => _toggle(item.id),
        );
        final spaced = Padding(padding: const EdgeInsets.only(bottom: 10), child: tile);
        if (_selecting || s.offline) return spaced;
        return Dismissible(
          key: ValueKey('alert-${item.id}'),
          direction: DismissDirection.endToStart,
          background: const Padding(padding: EdgeInsets.only(bottom: 10), child: _DeleteBackground()),
          onDismissed: (_) => _delete({item.id}),
          child: spaced,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inboxProvider);
    final unread = ref.watch(unreadCountProvider);
    final items = async.value?.items ?? const <InboxItem>[];
    final hasUnread = unread > 0 || (async.value?.unread ?? 0) > 0;
    // Items that disappeared (refresh, deletion) leave the selection.
    _selected.retainWhere((id) => items.any((i) => i.id == id));

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(_selected.clear);
      },
      child: GradientScaffold(
        title: _selecting ? '${_selected.length} selected' : 'Alerts',
        largeTitle: !_selecting,
        leading: _selecting
            ? IconButton(
                tooltip: 'Cancel selection',
                icon: const Icon(LucideIcons.x),
                onPressed: () => setState(_selected.clear),
              )
            : null,
        actions: _selecting
            ? [
                IconButton(
                  tooltip: 'Mark as read',
                  icon: const Icon(LucideIcons.mailCheck),
                  onPressed: _markSelectedRead,
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(LucideIcons.trash2),
                  onPressed: () => _delete({..._selected}),
                ),
              ]
            : [
                Tooltip(
                  message: 'Mark all as read',
                  excludeFromSemantics: true,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: context.palette.chipBackground,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: hasUnread ? _markAll : null,
                    icon: const Icon(LucideIcons.checkCheck, size: 16),
                    label: const Text('Mark all as read', style: TextStyle(fontSize: 13)),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More options',
                  enabled: items.isNotEmpty,
                  onSelected: (v) {
                    if (v == 'clear') _clearAll();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'clear',
                      child: ListTile(
                        leading: Icon(LucideIcons.trash),
                        title: Text('Clear all'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
        body: PulseRefresh(
          onRefresh: () {
            Haptics.tap();
            ref.read(unreadCountProvider.notifier).refresh();
            return ref.read(inboxProvider.notifier).refresh();
          },
          child: async.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: CardSkeletonList(compact: true, count: 5),
            ),
            error: (e, _) => ListView(children: [
              const SizedBox(height: 60),
              ErrorRetry(
                message: e is AppException ? e.message : '$e',
                onRetry: () => ref.invalidate(inboxProvider),
              ),
            ]),
            data: (s) => s.items.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 60),
                    EmptyState(
                      icon: LucideIcons.bell,
                      title: 'No alerts',
                      message: 'New events, changes to events you are interested in and reminders will appear here.',
                    ),
                  ])
                : _list(context, s),
          ),
        ),
      ),
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) => Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        decoration: BoxDecoration(color: AppColors.rose, borderRadius: BorderRadius.circular(20)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          SizedBox(width: 8),
          Icon(LucideIcons.trash2, color: Colors.white),
        ]),
      );
}

/// CR-18.2.3 / guide v2, section 13 – tint and icon of each alert type.
(Tone, IconData) alertLook(AppPalette p, NotifType t) => switch (t) {
      NotifType.newEvent => (p.success, LucideIcons.calendarPlus),
      NotifType.eventReminder => (p.success, LucideIcons.alarmClock),
      NotifType.registrationOpen => (p.success, LucideIcons.clipboardList),
      NotifType.eventUpdated => (p.warning, LucideIcons.calendarCog),
      NotifType.eventPostponed => (p.warning, LucideIcons.calendarClock),
      NotifType.registrationClosing => (p.warning, LucideIcons.clipboardList),
      NotifType.eventCancelled => (p.danger, LucideIcons.calendarX),
      NotifType.newReport || NotifType.reportOnEvent => (p.danger, LucideIcons.flag),
      NotifType.reportOutcome => (p.info, LucideIcons.listChecks),
      NotifType.organizerMessage => (p.info, LucideIcons.messageSquareText),
      NotifType.announcement => (p.info, LucideIcons.megaphone),
      NotifType.feedbackRequest => (p.extra, LucideIcons.star),
      NotifType.coadminChange || NotifType.accountChange || NotifType.adminChange => (p.extra, LucideIcons.userCog),
      NotifType.general => (p.info, LucideIcons.bell),
    };

/// A filter chip (guide v2, section 8): frosted, or the brand gradient when
/// selected.
class FilterPill extends StatelessWidget {
  const FilterPill({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: selected ? AppGradients.brand : null,
            color: selected ? null : p.chipBackground,
            borderRadius: BorderRadius.circular(99),
            border: selected ? null : Border.all(color: p.cardBorder),
          ),
          child: Text(label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? Colors.white : p.text,
              )),
        ),
      ),
    );
  }
}

class AlertTile extends ConsumerWidget {
  const AlertTile({
    super.key,
    required this.item,
    this.selecting = false,
    this.selected = false,
    this.onLongPress,
    this.onSelectTap,
  });

  final InboxItem item;
  final bool selecting;
  final bool selected;
  final VoidCallback? onLongPress;
  final VoidCallback? onSelectTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final (tone, icon) = alertLook(p, item.type);
    final unread = !item.isRead;
    final report = item.type == NotifType.newReport || item.type == NotifType.reportOnEvent;
    // Guide v2, section 13 – alert card: icon tile, coloured meta line,
    // title 15.5 / 800 (unread) and body; unread has the gradient dot.
    return Semantics(
      button: true,
      selected: selecting ? selected : null,
      label: '${unread ? 'Unread. ' : ''}${item.title}. ${item.body}. ${Fmt.relative(item.createdAt)}',
      hint: selecting ? 'Double tap to ${selected ? 'unselect' : 'select'}' : 'Long press to select',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: unread ? p.cardShadow : null),
        child: Material(
          color: unread ? p.card : p.card.withValues(alpha: p.isDark ? 0.55 : 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: selected
                ? BorderSide(color: p.link, width: 2)
                : (report && unread ? const BorderSide(color: AppColors.roseBorder, width: 1.5) : BorderSide(color: p.cardBorder)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: selecting ? onSelectTap : () => _open(context, ref),
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  selecting && selected
                      ? IconTile(icon: LucideIcons.circleCheck, tone: p.info, size: 46)
                      : IconTile(icon: icon, tone: tone, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Fmt.relative(item.createdAt),
                          style: TextStyle(color: tone.fg, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                            color: unread ? p.text : p.mutedText,
                            height: 1.3,
                          ),
                        ),
                        if (item.body.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            item.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.mutedText, fontSize: 13.5, height: 1.35),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (unread)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 4),
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(gradient: AppGradients.brand, shape: BoxShape.circle),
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

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    if (!item.isRead) ref.read(inboxProvider.notifier).markRead(item.id);
    final eventId = item.eventId;
    // CR-05.3.1 – an announcement's link opens with the usual warning.
    final link = item.data['link'];
    if (item.type == NotifType.announcement && link is String && link.isNotEmpty) {
      await LinkOpener.open(context, link);
      return;
    }
    if (eventId == null) {
      // Event alerts lose their link when the event is deleted (spec 9.10).
      if (item.type.isEventAlert) showSnack(context, 'This event is no longer available.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: eventId)));
  }
}
