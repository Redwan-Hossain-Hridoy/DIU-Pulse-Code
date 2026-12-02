import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/video_platforms.dart';
import '../../../core/widgets/common.dart';
import '../widgets/event_widgets.dart';
import 'video_playback.dart';

/// CR-10.4.1 – the video card: 16:9, picture (a vertical picture centred on
/// a blurred copy of itself), large ▶, "Facebook · Reel" bottom-left,
/// duration bottom-right, ⋮ menu, title under the card. Without a picture it
/// is the standard card: platform colour and icon, event title and ▶ – never
/// an empty grey box (CR-10.3.1).
class VideoCard extends ConsumerWidget {
  const VideoCard({
    super.key,
    required this.url,
    required this.eventTitle,
    this.platform,
    this.kind,
    this.title,
    this.durationS,
    this.picture,
    this.playable,
    this.onPlay,
  });

  final String url;
  final String eventTitle;
  final String? platform;
  final String? kind;
  final String? title;
  final int? durationS;

  /// Stored cover path, a picked file, or a picture address (form preview).
  final String? picture;

  /// From the link check; null: decided from the link itself.
  final bool? playable;

  /// Overrides playing (the form's Test button uses the default).
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detected = VideoPlatforms.detect(url);
    final shownPlatform = platform ?? detected.platform;
    final shownKind = kind ?? detected.kind;
    final (color, icon) = VideoPlatforms.style(shownPlatform);
    final label = '$shownPlatform · ${VideoTarget.kindLabel(shownKind)}';
    final hasPicture = (picture ?? '').isNotEmpty;
    void play() => onPlay != null
        ? onPlay!()
        : VideoPlayback.play(context, ref, url: url, platform: shownPlatform, playable: playable);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasPicture)
                  FramedImage(path: picture)
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [color, Color.lerp(color, Colors.black, 0.45)!],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 56, 40),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, color: Colors.white, size: 26),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(eventTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                          ),
                        ],
                      ),
                    ),
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0x99000000)],
                      stops: [0.55, 1],
                    ),
                  ),
                ),
                Center(
                  child: Semantics(
                    button: true,
                    label: 'Play video, $label',
                    excludeSemantics: true,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.62),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: play,
                        child: const Padding(
                          padding: EdgeInsets.all(14),
                          child: Icon(LucideIcons.play, color: Colors.white, size: 44),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  bottom: 8,
                  right: 70,
                  child: Row(children: [
                    Icon(icon, color: Colors.white, size: 16),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ),
                  ]),
                ),
                if (durationS != null && durationS! > 0)
                  Positioned(
                    right: 10,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                      child: Text(VideoPlatforms.duration(durationS!),
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                Positioned(
                  right: 2,
                  top: 2,
                  child: PopupMenuButton<String>(
                    tooltip: 'Video options',
                    icon: const Icon(LucideIcons.ellipsisVertical, color: Colors.white, shadows: [Shadow(blurRadius: 6)]),
                    onSelected: (v) async {
                      switch (v) {
                        case 'app':
                          await VideoPlayback.openOutside(context, ref, url, inApp: true);
                        case 'browser':
                          await VideoPlayback.openOutside(context, ref, url, inApp: false);
                        case 'copy':
                          await Clipboard.setData(ClipboardData(text: url));
                          if (context.mounted) showSnack(context, 'Link copied');
                      }
                    },
                    itemBuilder: (_) => [
                      if (shownPlatform != 'Website' && shownPlatform != 'Video file')
                        PopupMenuItem(value: 'app', child: Text('Open in $shownPlatform app')),
                      const PopupMenuItem(value: 'browser', child: Text('Open in browser')),
                      const PopupMenuItem(value: 'copy', child: Text('Copy link')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if ((title ?? '').trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(title!.trim(), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
      ],
    );
  }
}
