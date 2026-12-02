import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/services/photo_processor.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/ds.dart';
import '../../../data/models/event.dart';
import 'event_widgets.dart';

/// CR-08.1 / CR-08.2 – up to [maxPhotos] photos (setting max_photos, 5), each
/// at most [maxMb] MB (setting max_photo_mb, 15), picked with the system
/// photo picker (no media permission) and compressed on the phone before
/// upload. The first photo is the cover; **Make cover** moves a photo to the
/// first place and a long press drags photos into any order.
class PhotoPickerField extends StatelessWidget {
  const PhotoPickerField({
    super.key,
    required this.photos,
    required this.onChanged,
    this.maxPhotos = 5,
    this.maxMb = 15,
    this.failed = const {},
    this.onRetry,
    this.errorText,
  });

  final List<PhotoSlot> photos;
  final ValueChanged<List<PhotoSlot>> onChanged;
  final int maxPhotos;
  final int maxMb;

  /// CR-09.2.4 / CR-08.2.5: local paths of photos that did not upload; they
  /// are marked with Retry.
  final Set<String> failed;
  final VoidCallback? onRetry;
  final String? errorText;

  Future<void> _add(BuildContext context) async {
    Haptics.tap();
    final remaining = maxPhotos - photos.length;
    if (remaining <= 0) return;
    final picker = ImagePicker();
    final List<XFile> files;
    try {
      files = remaining == 1
          ? [?(await picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false))]
          : await picker.pickMultiImage(requestFullMetadata: false);
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open the photo picker: $e', error: true);
      return;
    }
    final added = <PhotoSlot>[];
    final tooBig = <String>[];
    for (final f in files) {
      if (added.length >= remaining) break;
      final size = await File(f.path).length();
      if (size > maxMb * 1024 * 1024) {
        tooBig.add(PhotoProcessor.tooBigMessage(size, maxMb));
        continue;
      }
      added.add(PhotoSlot.local(f.path, bytes: size));
    }
    if (!context.mounted) return;
    final skipped = files.length - added.length - tooBig.length;
    if (tooBig.isNotEmpty) {
      showSnack(context, tooBig.length == 1 ? tooBig.first : '${tooBig.length} photos were too big. ${tooBig.first}',
          error: true);
    } else if (skipped > 0) {
      // CR-08.2.1.
      showSnack(context, 'An event can have $maxPhotos photos — the first ${added.length} were added.');
    }
    if (added.isNotEmpty) onChanged([...photos, ...added]);
  }

  void _move(int from, int to) {
    final list = [...photos];
    final x = list.removeAt(from);
    list.insert(to.clamp(0, list.length), x);
    onChanged(list);
  }

  Widget _tile(BuildContext context, int i) {
    final slot = photos[i];
    final isFailed = slot.isNew && failed.contains(slot.localPath);
    return Padding(
      key: ValueKey(slot.existing?.id ?? slot.localPath),
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        label: 'Photo ${i + 1} of ${photos.length}${i == 0 ? ', cover' : ''}. Long press and drag to reorder.',
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 132,
                height: 100,
                child: FramedImage(path: slot.displayPath),
              ),
            ),
            if (i == 0)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                  child: const Text('Cover', style: TextStyle(color: Colors.white, fontSize: 11)),
                ),
              ),
            if (i > 0)
              Positioned(
                left: 2,
                top: 2,
                child: _RoundButton(icon: LucideIcons.star, tooltip: 'Make cover', onTap: () => _move(i, 0)),
              ),
            if (isFailed)
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.55),
                    child: Center(
                      child: FilledButton.icon(
                        style: solidButton(
                          AppColors.rose,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: onRetry,
                        icon: const Icon(LucideIcons.refreshCw, size: 18),
                        label: const Text('Retry'),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 2,
              top: 2,
              child: _RoundButton(
                icon: LucideIcons.x,
                tooltip: 'Remove photo',
                onTap: () => onChanged([...photos]..removeAt(i)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final full = photos.length >= maxPhotos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(
          'Photos (${photos.length} of $maxPhotos)',
          error: errorText != null || failed.isNotEmpty,
          info: 'Up to $maxPhotos photos, each at most $maxMb MB (JPG, PNG, WebP or HEIC). They are resized and '
              'compressed on your phone (under 1 MB) and never cropped. The first photo is the cover: tap '
              '★ Make cover, or long-press a photo and drag it.',
        ),
        SizedBox(
          height: 104,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            itemCount: photos.length,
            onReorder: (from, to) => _move(from, to > from ? to - 1 : to),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ValueKey('drag-${photos[i].existing?.id ?? photos[i].localPath}'),
              index: i,
              child: _tile(context, i),
            ),
            footer: full
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _add(context),
                      child: SizedBox(
                        width: photos.isEmpty ? 220 : 132,
                        height: 100,
                        child: DashedBox(
                          radius: 14,
                          color: p.link.withValues(alpha: 0.6),
                          fill: p.info.bg.withValues(alpha: 0.45),
                          // Large text shrinks to fit the tile (CR-06.4).
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const GradientIconTile(icon: LucideIcons.imagePlus, size: 36),
                                  const SizedBox(height: 6),
                                  Text('Add photos',
                                      style: TextStyle(color: p.text, fontSize: 13, fontWeight: FontWeight.w700)),
                                  Text(photos.isEmpty ? '16:9 works best · up to $maxMb MB each' : 'max $maxMb MB each',
                                      style: TextStyle(color: p.mutedText, fontSize: 11)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        if (full && photos.length > maxPhotos)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text('This event has more photos than the current limit of $maxPhotos. Remove some to add new ones.',
                style: TextStyle(color: p.mutedText, fontSize: 12)),
          ),
        if (errorText != null || failed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              errorText ??
                  (failed.length == 1
                      ? '1 photo did not upload. Tap Retry.'
                      : '${failed.length} photos did not upload. Tap Retry.'),
              style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Tooltip(
              message: tooltip,
              child: Padding(padding: const EdgeInsets.all(7), child: Icon(icon, size: 18, color: Colors.white)),
            ),
          ),
        ),
      );
}
