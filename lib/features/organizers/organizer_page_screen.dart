import 'package:cached_network_image/cached_network_image.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors/app_exception.dart';
import '../../core/rich/rich_description_view.dart';
import '../../core/rich/rich_doc.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/links.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/event.dart';
import '../../data/models/organizer_page.dart';
import '../../data/models/profile.dart';
import '../../state/events_state.dart';
import '../../state/notifications_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../events/event_details_screen.dart';
import '../events/widgets/event_widgets.dart';
import 'organizer_profile_screen.dart';

final organizerPageProvider = FutureProvider.autoDispose.family<OrganizerPage, String>((ref, id) async {
  ref.watch(referenceDataProvider);
  return ref.watch(referenceRepositoryProvider).organizerPage(id);
});

/// CR-03.5.1 – tapping an organizer name anywhere opens its page.
void openOrganizerPage(BuildContext context, String organizerId) {
  Haptics.tap();
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrganizerPageScreen(organizerId: organizerId)));
}

/// CR-03.5 – organizer page, visible to everyone signed in.
class OrganizerPageScreen extends ConsumerWidget {
  const OrganizerPageScreen({super.key, required this.organizerId});

  final String organizerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(organizerPageProvider(organizerId));
    final profile = ref.watch(currentProfileProvider);
    final canEdit = profile != null &&
        (profile.isSuperAdmin || (profile.isAdmin && profile.organizerId == organizerId));
    return GradientScaffold(
      actions: [
        if (canEdit && async.hasValue)
          RoundIconButton(
            tooltip: 'Edit profile',
            icon: LucideIcons.pencil,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => OrganizerProfileScreen(page: async.value!),
            )),
          ),
      ],
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(
          message: e is AppException ? e.message : '$e',
          onRetry: () => ref.invalidate(organizerPageProvider(organizerId)),
        ),
        data: (page) => OrganizerPageView(page: page),
      ),
    );
  }
}

/// The page itself; also used by **Preview** before saving (CR-03.5.4.4).
class OrganizerPageView extends ConsumerWidget {
  const OrganizerPageView({super.key, required this.page, this.preview = false});

  final OrganizerPage page;
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(organizerEventsProvider(page.id)).value ?? const <EventItem>[];
    final upcoming = [
      for (final e in events)
        if ((e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.hasEnded) e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final p = context.palette;
    Widget section(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Overline(title, padding: const EdgeInsets.fromLTRB(4, 0, 4, 10)),
            ...children,
          ]),
        );

    // Guide v2, section 11 – deep-hero header with the logo, name, type
    // tag and Follow; sections below with overlines.
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        HeroCard(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(27)),
                child: OrganizerLogo(page: page, size: 84),
              ),
              const SizedBox(height: 14),
              Text(page.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2)),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  HeroPill(icon: page.type == OrganizerType.club ? LucideIcons.usersRound : LucideIcons.landmark, label: page.type.label),
                  Text(upcoming.length == 1 ? '1 upcoming event' : '${upcoming.length} upcoming events',
                      style: const TextStyle(color: AppColors.leafLight, fontWeight: FontWeight.w700, fontSize: 13)),
                ],
              ),
              if (!preview) ...[
                const SizedBox(height: 14),
                FollowButton(organizerId: page.id),
              ],
            ],
          ),
        ),
        if (page.description.trim().isNotEmpty)
          section('About', [
            FrostedCard(
              child: RichDescriptionView(ops: RichDoc.fromPlain(page.description.trim())),
            ),
          ]),
        if (page.links.isNotEmpty)
          section('Links', [
            ListGroup(
              margin: EdgeInsets.zero,
              children: [
                for (final l in page.links)
                  ListRowTile(
                    leading: IconTile(icon: l.icon, tone: p.info),
                    title: l.label,
                    subtitle: LinkRules.shortLabel(l.url),
                    trailing: Icon(LucideIcons.externalLink, size: 18, color: p.mutedText),
                    showChevron: false,
                    onTap: () => LinkOpener.open(context, l.url),
                  ),
              ],
            ),
          ]),
        if (page.contacts.isNotEmpty)
          section('Contact persons', [
            ListGroup(
              margin: EdgeInsets.zero,
              children: [
                for (final c in page.contacts)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      InitialsAvatar(name: c.name, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          if ((c.position ?? '').isNotEmpty || (c.department ?? '').isNotEmpty)
                            Text([c.position, c.department].where((x) => (x ?? '').isNotEmpty).join(' · '),
                                style: TextStyle(color: p.mutedText, fontSize: 13)),
                          Wrap(spacing: 4, children: [
                            if ((c.mobile ?? '').isNotEmpty)
                              TextButton.icon(
                                onPressed: () => launchUrl(Uri.parse('tel:${c.mobile}')),
                                icon: const Icon(LucideIcons.phone, size: 18),
                                label: Text(c.mobile!),
                              ),
                            if ((c.email ?? '').isNotEmpty)
                              TextButton.icon(
                                onPressed: () => launchUrl(Uri.parse('mailto:${c.email}')),
                                icon: const Icon(LucideIcons.mail, size: 18),
                                label: Text(c.email!),
                              ),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
              ],
            ),
          ]),
        if (upcoming.isNotEmpty)
          section('Upcoming events', [
            for (final e in upcoming)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: EventCard(
                  event: e,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => EventDetailsScreen(eventId: e.id, initial: e)),
                  ),
                ),
              ),
          ]),
      ],
    );
  }
}

/// CR-03.5.2 – the logo, or a card in the club / institute colour with the
/// organizer's initials.
class OrganizerLogo extends ConsumerWidget {
  const OrganizerLogo({super.key, required this.page, this.size = 48, this.localPath});

  final OrganizerPage page;
  final double size;

  /// A picked picture not saved yet (Edit profile).
  final String? localPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = localPath ?? page.logoPath;
    final radius = BorderRadius.circular(size * 0.28);
    // Guide v2, section 8 – no logo: the initials on the name's tint.
    final tone = InitialsAvatar.toneFor(context, page.name);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: radius, color: tone.bg),
      child: Text(page.initials,
          textScaler: TextScaler.noScaling,
          style: TextStyle(color: tone.fg, fontWeight: FontWeight.w800, fontSize: size * 0.32)),
    );
    if (path == null || path.isEmpty) return Semantics(label: '${page.name} logo', child: fallback);
    final Widget image = path.startsWith('/')
        ? Image.file(File(path), width: size, height: size, fit: BoxFit.cover)
        : CachedNetworkImage(
            imageUrl: ref.watch(referenceRepositoryProvider).logoUrl(path),
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => fallback,
            placeholder: (_, _) => fallback,
          );
    return Semantics(label: '${page.name} logo', child: ClipRRect(borderRadius: radius, child: image));
  }
}

/// Follow / Following for one organizer; the same follows as Notification
/// settings and My Events → Following (CR-03.1.5).
class FollowButton extends ConsumerWidget {
  const FollowButton({super.key, required this.organizerId, this.compact = false});

  final String organizerId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notificationSettingsProvider).value;
    if (settings == null) return const SizedBox(height: 40);
    final following = settings.follows.organizers.contains(organizerId);
    Future<void> toggle() async {
      Haptics.tap();
      final set = {...settings.follows.organizers};
      following ? set.remove(organizerId) : set.add(organizerId);
      try {
        await ref.read(notificationSettingsProvider.notifier).updateFollows(settings.follows.copyWith(organizers: set));
      } on AppException catch (e) {
        if (context.mounted) showSnack(context, e.message, error: true);
      }
    }

    final style = compact
        ? const ButtonStyle(
            visualDensity: VisualDensity.compact,
            minimumSize: WidgetStatePropertyAll(Size(48, 40)),
            padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
          )
        : null;
    return following
        ? OutlinedButton.icon(
            style: style,
            onPressed: toggle,
            icon: const Icon(LucideIcons.check, size: 18),
            label: const Text('Following'),
          )
        : FilledButton.icon(
            style: style,
            onPressed: toggle,
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('Follow'),
          );
  }
}
