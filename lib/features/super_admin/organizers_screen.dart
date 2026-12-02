import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pill_tabs.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/admin_state.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../events/widgets/event_widgets.dart';
import 'organizer_detail_screen.dart';
import '../../core/widgets/pulse_loader.dart';

/// B7 Organizers: Clubs | Institutes | Categories, each searchable A–Z,
/// with add and delete (R3.2, R3.3).
class OrganizersScreen extends ConsumerStatefulWidget {
  const OrganizersScreen({super.key});

  @override
  ConsumerState<OrganizersScreen> createState() => _OrganizersScreenState();
}

class _OrganizersScreenState extends ConsumerState<OrganizersScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this, animationDuration: PillTabBar.duration)
    ..addListener(() => setState(() {}));
  String _q = '';

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final isCategory = _tabs.index == 2;
    final type = _tabs.index == 0 ? OrganizerType.club : OrganizerType.institute;
    final name = await _askName(
      context,
      title: isCategory ? 'Add category' : 'Add ${type.label.toLowerCase()}',
      hint: isCategory ? 'e.g. Hackathon' : (type == OrganizerType.club ? 'e.g. Quiz Club' : 'e.g. Library'),
    );
    if (name == null) return;
    try {
      final repo = ref.read(referenceRepositoryProvider);
      isCategory ? await repo.addCategory(name) : await repo.addOrganizer(name, type);
      Haptics.success();
      ref.invalidate(referenceDataProvider);
      ref.read(staffVersionProvider.notifier).bump();
      if (mounted) showSnack(context, '"$name" added.', success: true);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summaries = ref.watch(organizerSummariesProvider);
    final refData = ref.watch(referenceDataProvider);
    final q = _q.trim().toLowerCase();
    final orgs = summaries.value ?? const <Organizer>[];
    final clubs = orgs.where((o) => o.type == OrganizerType.club && o.name.toLowerCase().contains(q)).toList();
    final institutes = orgs
        .where((o) => o.type == OrganizerType.institute && o.name.toLowerCase().contains(q))
        .toList();
    final categories =
        [...(refData.value?.categories ?? const <Category>[])].where((c) => c.name.toLowerCase().contains(q)).toList()
          ..sort(
            (a, b) =>
                a.isSystem != b.isSystem ? (a.isSystem ? 1 : -1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    return GradientScaffold(
      title: 'Organizers',
      largeTitle: true,
      floatingActionButton: GradientFab(
        onPressed: _add,
        icon: LucideIcons.plus,
        label: switch (_tabs.index) {
          0 => 'Add club',
          1 => 'Add institute',
          _ => 'Add category',
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(
                hintText: 'Search clubs and institutes',
                prefixIcon: Icon(LucideIcons.search, size: 20),
                isDense: true,
              ),
            ),
          ),
          // CR-22.1: equal pills with the count on a second line; swipe to change.
          PillTabBar(
            controller: _tabs,
            tabs: [
              PillTab('Clubs', count: clubs.length),
              PillTab('Institutes', count: institutes.length),
              PillTab('Categories', count: categories.length),
            ],
          ),
          Expanded(
            child: summaries.hasError && orgs.isEmpty
                ? ErrorRetry(message: '${summaries.error}', onRetry: () => ref.invalidate(organizerSummariesProvider))
                : TabBarView(
                    controller: _tabs,
                    children: [
                      _OrganizerList(list: clubs, loading: summaries.isLoading),
                      _OrganizerList(list: institutes, loading: summaries.isLoading),
                      _CategoryList(list: categories),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _OrganizerList extends StatelessWidget {
  const _OrganizerList({required this.list, required this.loading});

  final List<Organizer> list;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading && list.isEmpty) return const Center(child: PulseLoader());
    if (list.isEmpty) return const EmptyState(icon: LucideIcons.searchX, title: 'No organizers');
    final p = context.palette;
    // Guide v2, section 12 – all rows in one card: initials avatar, name, an
    // amber "0 admins" tag and the active-event count.
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final o = list[i];
        return GroupedRow(
          first: i == 0,
          last: i == list.length - 1,
          child: ListRowTile(
            leading: InitialsAvatar(name: o.name, size: 42),
            title: o.name,
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrganizerDetailScreen(organizer: o))),
            trailing: null,
            subtitle: null,
            titleColor: p.text,
          ).withMeta(
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 2, children: [
              if (o.adminCount == 0)
                StatusTag('0 admins', tone: p.warning)
              else
                Text('${o.adminCount} ${o.adminCount == 1 ? 'admin' : 'admins'}',
                    style: TextStyle(color: p.mutedText, fontSize: 12.5, fontWeight: FontWeight.w500)),
              Text(' · ${o.activeEventCount} active ${o.activeEventCount == 1 ? 'event' : 'events'}',
                  style: TextStyle(color: p.mutedText, fontSize: 12.5, fontWeight: FontWeight.w500)),
            ]),
          ),
        );
      },
    );
  }
}

class _CategoryList extends ConsumerWidget {
  const _CategoryList({required this.list});

  final List<Category> list;

  /// CR-22.4 – always confirm; say how many active events move to Others.
  Future<void> _delete(BuildContext context, WidgetRef ref, Category c) async {
    final repo = ref.read(referenceRepositoryProvider);
    int active;
    try {
      active = await repo.categoryActiveEvents(c.id);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
      return;
    }
    if (!context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: "Delete the category '${c.name}'?",
      message: active == 0
          ? 'People following this category stop getting its alerts.'
          : active == 1
          ? "This category has 1 active event. It will move to 'Others'."
          : "This category has $active active events. They will move to 'Others'.",
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    try {
      await repo.deleteCategory(c.id);
      ref.invalidate(referenceDataProvider);
      ref.read(eventsVersionProvider.notifier).bump();
      if (context.mounted) showSnack(context, 'Category deleted.', success: true);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (list.isEmpty) return const EmptyState(icon: LucideIcons.searchX, title: 'No categories');
    final p = context.palette;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final c = list[i];
        return GroupedRow(
          first: i == 0,
          last: i == list.length - 1,
          child: ListRowTile(
            leading: IconTile.of(context, categoryIcon(c.name), AppColors.forKey(c.name), size: 42),
            title: c.name,
            trailing: c.isSystem
                ? StatusTag('Built in', tone: p.info)
                : IconButton(
                    tooltip: 'Delete category',
                    icon: Icon(LucideIcons.trash2, size: 20, color: p.danger.fg),
                    onPressed: () => _delete(context, ref, c),
                  ),
          ),
        );
      },
    );
  }
}

Future<String?> _askName(BuildContext context, {required String title, required String hint}) => showTextPrompt(
  context,
  title: title,
  label: 'Name',
  hint: hint,
  actionLabel: 'Add',
  maxLength: 100,
  capitalization: TextCapitalization.words,
  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter a name' : null,
);
