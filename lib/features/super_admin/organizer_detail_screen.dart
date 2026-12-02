import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/common.dart';
import '../../data/models/organizer_page.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../data/models/admin.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/admin_state.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_widgets.dart';
import '../organizers/organizer_page_screen.dart';
import '../organizers/organizer_profile_screen.dart';
import 'staff_detail_screen.dart';
import 'staff_form_screen.dart';
import '../../core/widgets/pulse_refresh.dart';
import '../../core/widgets/pulse_loader.dart';

/// B7: open an organizer to see its admins (student/employee icon), view and
/// edit their details, remove the admin role or "Add Admin".
class OrganizerDetailScreen extends ConsumerWidget {
  const OrganizerDetailScreen({super.key, required this.organizer});

  final Organizer organizer;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete ${organizer.name}?',
      message:
          'This is only possible when it has no active events. Its admins become User accounts and its '
          'drafts and ended events are removed. This cannot be undone.',
      confirmLabel: 'Delete organizer',
      destructive: true,
      typeToConfirm: organizer.name,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(adminRepositoryProvider).deleteOrganizer(organizer.id, organizer.name);
      ref.invalidate(referenceDataProvider);
      ref.read(staffVersionProvider.notifier).bump();
      ref.read(eventsVersionProvider.notifier).bump();
      if (context.mounted) {
        showSnack(context, '${organizer.name} deleted.', success: true);
        Navigator.of(context).pop();
      }
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  /// CR-22.2.1 – two button-style options; the form comes next.
  Future<void> _addAdmin(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    final choice = await showActionSheet<String>(
      context,
      title: 'Add Admin to ${organizer.name}',
      options: (sheet) => [
        ActionOption(
          icon: LucideIcons.userPlus,
          title: 'Create new Admin',
          onTap: () => Navigator.pop(sheet, 'create'),
        ),
        ActionOption(icon: LucideIcons.circleArrowUp, title: 'Promote existing User', onTap: () => Navigator.pop(sheet, 'promote')),
      ],
    );
    if (choice == null || !context.mounted) return;
    UserLookup? found;
    if (choice == 'promote') {
      found = await findAccountToPromote(context, ref, target: UserRole.admin);
      if (found == null || !context.mounted) return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StaffFormScreen(role: UserRole.admin, organizer: organizer, promote: found),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admins = ref.watch(organizerAdminsProvider(organizer.id));
    final events = ref.watch(organizerEventsProvider(organizer.id));
    final p = context.palette;
    return GradientScaffold(
      title: organizer.type.label,
      actions: [
        // CR-03.5.4.1 – Organizers → organizer → Edit profile.
        RoundIconButton(
          tooltip: 'Edit profile',
          icon: LucideIcons.pencil,
          onPressed: () async {
            try {
              final page = await ref.read(referenceRepositoryProvider).organizerPage(organizer.id);
              if (!context.mounted) return;
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrganizerProfileScreen(page: page)));
            } on AppException catch (e) {
              if (context.mounted) showSnack(context, e.message, error: true);
            }
          },
        ),
        const SizedBox(width: 6),
        RoundIconButton(
          tooltip: 'View page',
          icon: LucideIcons.eye,
          onPressed: () => openOrganizerPage(context, organizer.id),
        ),
        const SizedBox(width: 6),
        RoundIconButton(
          tooltip: 'Delete organizer',
          icon: LucideIcons.trash2,
          onPressed: () => _delete(context, ref),
        ),
      ],
      floatingActionButton: GradientFab(
        onPressed: () => _addAdmin(context, ref),
        icon: LucideIcons.userPlus,
        label: 'Add Admin',
      ),
      body: PulseRefresh(
        onRefresh: () async {
          ref.invalidate(organizerAdminsProvider(organizer.id));
          ref.invalidate(organizerEventsProvider(organizer.id));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
          children: [
            // Guide v2, section 12 – the organizer page's hero card with
            // the counts, then ADMINS and EVENTS with overlines.
            HeroCard(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                    child: OrganizerLogo(
                      page: OrganizerPage(id: organizer.id, name: organizer.name, type: organizer.type, logoPath: organizer.logoPath),
                      size: 60,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(organizer.name,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            HeroPill(
                              icon: organizer.type == OrganizerType.club ? LucideIcons.usersRound : LucideIcons.landmark,
                              label: organizer.type.label,
                            ),
                            if (admins.hasValue)
                              HeroPill(
                                icon: LucideIcons.shieldCheck,
                                label: admins.value!.length == 1 ? '1 admin' : '${admins.value!.length} admins',
                              ),
                            if (events.hasValue)
                              HeroPill(
                                icon: LucideIcons.calendarDays,
                                label: events.value!.length == 1 ? '1 event' : '${events.value!.length} events',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Overline(admins.hasValue ? 'Admins · ${admins.value!.length}' : 'Admins',
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 10)),
            admins.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: PulseLoader()),
              ),
              error: (e, _) =>
                  ErrorRetry(message: '$e', onRetry: () => ref.invalidate(organizerAdminsProvider(organizer.id))),
              data: (list) => list.isEmpty
                  ? EmptyStateBox(
                      icon: LucideIcons.userX,
                      tone: p.warning,
                      title: 'No admins yet',
                      message: 'Tap "Add Admin" to promote a User or create an account.',
                    )
                  : ListGroup(
                      margin: EdgeInsets.zero,
                      children: [
                        for (final a in list)
                          ListRowTile(
                            leading: ProfileAvatar(personType: a.personType, role: UserRole.admin, size: 42),
                            title: a.fullName,
                            subtitle: '${a.personType.label} · ${a.departmentOrOffice}\n${a.email}',
                            trailing: a.suspended ? StatusTag('Suspended', tone: p.danger) : null,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => StaffDetailScreen(member: a, organizer: organizer),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            Overline(events.hasValue ? 'Events · ${events.value!.length}' : 'Events',
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 10)),
            for (final e in events.value ?? const [])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: EventTile(
                  event: e,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => EventDetailsScreen(eventId: e.id, initial: e),
                    ),
                  ),
                ),
              ),
            if ((events.value ?? const []).isEmpty) Text('No events.', style: TextStyle(color: p.mutedText)),
          ],
        ),
      ),
    );
  }
}

/// R2.10 / CR-22.2.3 – find the account to promote by email. Returns it
/// when it can become [target]; the staff details are filled in next, in
/// the type-first staff form (CR-12.3.1).
Future<UserLookup?> findAccountToPromote(BuildContext context, WidgetRef ref, {required UserRole target}) =>
    showDialog<UserLookup>(
      context: context,
      builder: (_) => _FindAccountDialog(target: target),
    );

/// Owns its controller (CR-22.5.2).
class _FindAccountDialog extends ConsumerStatefulWidget {
  const _FindAccountDialog({required this.target});

  final UserRole target;

  @override
  ConsumerState<_FindAccountDialog> createState() => _FindAccountDialogState();
}

class _FindAccountDialogState extends ConsumerState<_FindAccountDialog> {
  final _email = TextEditingController();
  UserLookup? _found;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final address = _email.text.trim();
    if (address.isEmpty) {
      setState(() => _error = 'Enter their email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
    });
    try {
      final r = await ref.read(adminRepositoryProvider).lookupUser(address);
      if (!mounted) return;
      setState(() {
        _found = r;
        if (r == null) {
          _error = 'No account exists for this email. Ask the person to register first.';
        } else if (widget.target == UserRole.admin && r.role != UserRole.user) {
          _error = 'This account is already ${r.role == UserRole.admin ? 'an Admin' : 'a Super Admin'}.';
        } else if (widget.target == UserRole.superAdmin && r.role == UserRole.superAdmin) {
          _error = 'This account is already a Super Admin.';
        }
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return AlertDialog(
      title: Text(widget.target == UserRole.admin ? 'Promote existing User' : 'Promote existing account'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _email,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Their email',
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(LucideIcons.search),
                onPressed: _busy ? null : _lookup,
              ),
            ),
            onSubmitted: (_) => _lookup(),
          ),
          const SizedBox(height: 10),
          if (_busy) const LinearProgressIndicator(),
          if (found != null && _error == null)
            Card(
              child: ListTile(
                leading: ProfileAvatar(personType: found.personType, role: found.role, name: found.fullName, size: 40),
                title: Text(found.fullName),
                subtitle: Text('${found.email} · ${found.role.label}'),
              ),
            ),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: found != null && _error == null ? () => Navigator.pop(context, found) : null,
          child: const Text('Next'),
        ),
      ],
    );
  }
}
