import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/rich/rich_description_view.dart';
import '../../../core/rich/rich_doc.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/ds.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../../data/models/event.dart';
import '../../../state/providers.dart';
import '../../organizers/organizer_page_screen.dart';
import '../../tour/app_tour.dart';
import 'event_schedule.dart';
import 'interest_button.dart';

/// A stored event photo: CDN (cached once on the phone), a bundled demo
/// asset ("asset:…") or a freshly picked local file.
class EventImage extends ConsumerWidget {
  const EventImage({
    super.key,
    required this.path,
    this.fit = BoxFit.cover,
    this.categoryName,
    this.semanticLabel,
  });

  final String? path;
  final BoxFit fit;
  final String? categoryName;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = path;
    if (p == null || p.isEmpty) return _Placeholder(categoryName: categoryName);
    if (p.startsWith('asset:')) {
      return Image.asset(p.substring(6), fit: fit, semanticLabel: semanticLabel);
    }
    if (p.startsWith('/')) {
      return Image.file(File(p), fit: fit, semanticLabel: semanticLabel,
          errorBuilder: (_, _, _) => _Placeholder(categoryName: categoryName));
    }
    final url = p.startsWith('https://') ? p : ref.watch(eventRepositoryProvider).photoUrl(p);
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => _Placeholder(categoryName: categoryName, loading: true),
      errorWidget: (_, _, _) => _Placeholder(categoryName: categoryName),
    );
  }
}

/// CR-08.5.1 / CR-08.5.2 – the whole photo in a fixed frame: the empty
/// space around a tall or wide photo is filled with a blurred, slightly
/// darkened copy of the same photo. Nothing is cut off.
class FramedImage extends StatelessWidget {
  const FramedImage({super.key, required this.path, this.categoryName, this.semanticLabel});

  final String? path;
  final String? categoryName;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (path == null || path!.isEmpty) return EventImage(path: null, categoryName: categoryName);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16, tileMode: TileMode.decal),
            child: EventImage(path: path, categoryName: categoryName),
          ),
        ),
        const ColoredBox(color: Color(0x47000000)),
        EventImage(path: path, fit: BoxFit.contain, categoryName: categoryName, semanticLabel: semanticLabel),
      ],
    );
  }
}

/// Small dark label on a picture ("▶ Video", "5 photos").
class ImageBadge extends StatelessWidget {
  const ImageBadge({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: Colors.white),
          const SizedBox(width: 3),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.categoryName, this.loading = false});

  final String? categoryName;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.forKey(categoryName ?? 'event');
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [c.withValues(alpha: 0.85), AppColors.secondary.withValues(alpha: 0.75)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: loading
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Icon(categoryIcon(categoryName), color: Colors.white.withValues(alpha: 0.9), size: 40),
      ),
    );
  }
}

/// Icon per category name (used on placeholders and chips).
IconData categoryIcon(String? name) {
  final n = (name ?? '').toLowerCase();
  if (n.contains('tech')) return LucideIcons.cpu;
  if (n.contains('sport')) return LucideIcons.volleyball;
  if (n.contains('music')) return LucideIcons.music;
  if (n.contains('cultur') || n.contains('festival')) return LucideIcons.partyPopper;
  if (n.contains('career') || n.contains('recruit')) return LucideIcons.briefcase;
  if (n.contains('seminar') || n.contains('webinar')) return LucideIcons.mic;
  if (n.contains('workshop') || n.contains('training')) return LucideIcons.wrench;
  if (n.contains('competition')) return LucideIcons.trophy;
  if (n.contains('research')) return LucideIcons.flaskConical;
  if (n.contains('health')) return LucideIcons.heart;
  if (n.contains('volunteer')) return LucideIcons.handHeart;
  if (n.contains('art')) return LucideIcons.palette;
  if (n.contains('business')) return LucideIcons.store;
  if (n.contains('fair')) return LucideIcons.store;
  if (n.contains('district')) return LucideIcons.users;
  return LucideIcons.calendar;
}

/// Category chip: icon + text, never colour alone (B8).
class CategoryChip extends StatelessWidget {
  const CategoryChip({super.key, required this.name, this.onDark = false, this.small = false});

  final String name;
  final bool onDark;
  final bool small;

  @override
  Widget build(BuildContext context) {
    // Guide v2, section 8 – category tag: fully round, category tint + icon.
    final tone = context.palette.toneOf(AppColors.forKey(name));
    final fg = onDark ? Colors.white : tone.fg;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 10, vertical: small ? 3.5 : 5),
      decoration: BoxDecoration(
        color: onDark ? Colors.black.withValues(alpha: 0.5) : tone.bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(name), size: small ? 12 : 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: small ? 11.5 : 12.5, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// R4.3 – banner for cancelled / postponed events (and drafts for admins).
class StatusBanner extends StatelessWidget {
  const StatusBanner({super.key, required this.event, this.compact = false});

  final EventItem event;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final (Tone tone, IconData icon, String text) = switch (event.status) {
      EventStatus.cancelled => (pal.danger, LucideIcons.circleX, 'Cancelled'),
      EventStatus.postponed => (pal.warning, LucideIcons.calendarClock, 'Postponed to ${Fmt.dateTime(event.startsAt)}'),
      EventStatus.draft => (pal.warning, LucideIcons.penLine, 'Draft — not visible to users'),
      EventStatus.published => (pal.success, LucideIcons.circleCheck, 'Published'),
    };
    final color = tone.fg;
    if (event.status == EventStatus.published) return const SizedBox.shrink();
    // Guide v2, section 10 – change banner in the warning or danger tint.
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 7 : 12),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(compact ? 10 : 14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: compact ? 16 : 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: color, fontSize: compact ? 12.5 : 14)),
                if (!compact && (event.statusNote ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(event.statusNote!, style: TextStyle(color: tone.fg, fontSize: 13.5, fontWeight: FontWeight.w500)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Event card for the Feed and lists (B5): photo, organizer with
/// club/institute icon, category chip, title, date, venue, countdown and
/// the Interested star (CR-13.1; the number is never shown on cards).
class EventCard extends StatelessWidget {
  const EventCard(
      {super.key, required this.event, required this.onTap, this.trailing, this.tourStar = false, this.preview = false});

  final EventItem event;
  final VoidCallback onTap;
  final Widget? trailing;

  /// CR-04.3 – the creator's preview: the star does nothing.
  final bool preview;

  /// The app tour points at this card's star (CR-19.3).
  final bool tourStar;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final muted = TextStyle(color: p.mutedText, fontSize: 13, fontWeight: FontWeight.w600);
    final wall = DhakaTime.wall(event.startsAt);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final star = preview
        ? const Padding(padding: EdgeInsets.all(10), child: Icon(LucideIcons.star, size: 20, color: AppColors.ink))
        : tourStar
            ? AppTour.target('feed.star', InterestStar(event: event))
            : InterestStar(event: event);
    // Guide v2, section 10 – the event card: 16:9 photo with a date badge
    // and the Interested star, tags, title, time and venue rows, then the
    // organizer row. Never a count of interested people (D-1.1-5).
    return Semantics(
      button: true,
      label: '${event.title}, ${event.organizerName}, ${Fmt.dateTime(event.startsAt)}',
      child: FrostedCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: 'event-image-${event.id}',
                    child: FramedImage(path: event.cardImage, categoryName: event.categoryName),
                  ),
                  // Date badge: day over month.
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      width: 48,
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 8)],
                      ),
                      child: Column(children: [
                        Text('${wall.day}',
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink, height: 1.1)),
                        Text(months[wall.month - 1].toUpperCase(),
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.leafDark, letterSpacing: 0.5)),
                      ]),
                    ),
                  ),
                  if (event.canChangeInterest || preview)
                    Positioned(
                      right: 10,
                      top: 10,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 8)],
                        ),
                        child: Theme(
                          data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(primary: AppColors.ink)),
                          child: Center(child: star),
                        ),
                      ),
                    ),
                  // CR-10.4.2 / CR-08.3.3.
                  if (event.hasVideo || event.photoTotal >= 2)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Wrap(spacing: 6, children: [
                        if (event.hasVideo) const ImageBadge(icon: LucideIcons.circlePlay, text: 'Video'),
                        if (event.photoTotal >= 2) ImageBadge(icon: LucideIcons.images, text: '${event.photoTotal} photos'),
                      ]),
                    ),
                  if (event.isOngoing && !event.isCancelled)
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: BorderRadius.circular(99)),
                        child: const Text('LIVE NOW',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    CategoryChip(name: event.categoryName, small: true),
                    ?trailing,
                  ]),
                  if (event.status != EventStatus.published) ...[
                    const SizedBox(height: 8),
                    StatusBanner(event: event, compact: true),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      decoration: event.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Builder(builder: (_) {
                    final (icon, text) = EventSchedule.cardDate(event);
                    return _IconLine(icon: icon, text: text);
                  }),
                  const SizedBox(height: 4),
                  _IconLine(icon: LucideIcons.mapPin, text: event.venue),
                  if (EventSchedule.cardRegistration(event) case final reg?) ...[
                    const SizedBox(height: 4),
                    _IconLine(icon: LucideIcons.clipboardList, text: reg),
                  ],
                  const SizedBox(height: 4),
                  _IconLine(
                    icon: LucideIcons.hourglass,
                    text: event.isCancelled ? 'Cancelled' : Fmt.countdown(event.startsAt, event.endsAt),
                  ),
                ],
              ),
            ),
            Divider(height: 16, indent: 16, endIndent: 16, color: p.divider),
            // CR-03.5.1 – the organizer name opens its page.
            InkWell(
              onTap: () => openOrganizerPage(context, event.organizerId),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(children: [
                  InitialsAvatar(name: event.organizerName, size: 26),
                  const SizedBox(width: 8),
                  OrganizerIcon(type: event.organizerType, size: 14),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(event.organizerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: p.mutedText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.text)),
        ),
      ],
    );
  }
}

/// Compact row used in My Club, Interested and calendar day lists.
class EventTile extends StatelessWidget {
  const EventTile({super.key, required this.event, required this.onTap, this.trailing, this.subtitle});

  final EventItem event;
  final VoidCallback onTap;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FrostedCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: FramedImage(path: event.cardImage, categoryName: event.categoryName),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          decoration: event.isCancelled ? TextDecoration.lineThrough : null,
                        )),
                    const SizedBox(height: 3),
                    Text(subtitle ?? '${Fmt.dateTime(event.startsAt)} · ${event.venue}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.mutedText)),
                    // CR-01.2.7 – registration state (My Club and lists).
                    if (EventSchedule.cardRegistration(event) case final reg?)
                      Text(reg, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: p.mutedText, fontWeight: FontWeight.w600)),
                    if (event.status != EventStatus.published) ...[
                      const SizedBox(height: 5),
                      StatusTag(
                        event.status.label,
                        tone: switch (event.status) {
                          EventStatus.cancelled => p.danger,
                          _ => p.warning,
                        },
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
    );
  }
}

/// The event's description, formatted and with every link clickable
/// (CR-09.4, CR-09.5.3). Descriptions written before 1.1 (Markdown) are
/// converted when shown (CR-09.4.3, CR-09.5.10).
class EventDescription extends StatelessWidget {
  const EventDescription({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) =>
      RichDescriptionView(ops: RichDoc.forEvent(doc: event.descriptionDoc, markdown: event.descriptionMd));
}
