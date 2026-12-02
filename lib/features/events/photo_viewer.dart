import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/services/photo_saver.dart';
import '../../state/live_state.dart';
import '../../state/providers.dart';
import 'widgets/event_widgets.dart';

/// CR-08.3.2 – full-screen photos: pinch and double-tap to zoom, swipe to
/// the next photo, "3 / 5", Download and Close. Only the photo on screen is
/// loaded (CR-08.3.4).
class PhotoViewer extends ConsumerStatefulWidget {
  const PhotoViewer({super.key, required this.paths, this.initial = 0, this.eventTitle = 'DIU Pulse'});

  final List<String> paths;
  final int initial;
  final String eventTitle;

  @override
  ConsumerState<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<PhotoViewer> {
  late final _controller = PageController(initialPage: widget.initial);
  late int _page = widget.initial;
  final _zoom = <int, TransformationController>{};
  bool _zoomed = false;

  @override
  void dispose() {
    _controller.dispose();
    for (final z in _zoom.values) {
      z.dispose();
    }
    super.dispose();
  }

  TransformationController _zoomOf(int i) => _zoom.putIfAbsent(i, () {
        final c = TransformationController();
        c.addListener(() {
          final z = c.value.getMaxScaleOnAxis() > 1.01;
          if (z != _zoomed && mounted) setState(() => _zoomed = z);
        });
        return c;
      });

  void _doubleTap(int i, TapDownDetails d) {
    final c = _zoomOf(i);
    if (c.value.getMaxScaleOnAxis() > 1.01) {
      c.value = Matrix4.identity();
    } else {
      final p = d.localPosition;
      c.value = Matrix4.identity()
        ..translateByDouble(-p.dx * 1.5, -p.dy * 1.5, 0, 1)
        ..scaleByDouble(2.5, 2.5, 1, 1);
    }
  }

  Future<Uint8List> _load(String path) async {
    if (path.startsWith('asset:')) return (await rootBundle.load(path.substring(6))).buffer.asUint8List();
    if (path.startsWith('/')) return File(path).readAsBytes();
    final url = path.startsWith('https://') ? path : ref.read(eventRepositoryProvider).photoUrl(path);
    return PhotoSaver.download(url);
  }

  Future<void> _download() {
    final path = widget.paths[_page];
    return PhotoSaver.save(
      context,
      load: () => _load(path),
      eventTitle: widget.eventTitle,
      number: _page + 1,
      online: ref.read(onlineProvider).value ?? true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.paths.length;
    final online = ref.watch(onlineProvider).value ?? true;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(LucideIcons.x),
          onPressed: () => Navigator.pop(context),
        ),
        title: Semantics(
          liveRegion: true,
          label: 'Photo ${_page + 1} of $n',
          excludeSemantics: true,
          child: Text('${_page + 1} / $n', style: const TextStyle(color: Colors.white)),
        ),
        actions: [
          Tooltip(
            message: online ? 'Download' : 'Connect to the internet to download',
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white, disabledForegroundColor: Colors.white38),
              onPressed: online ? _download : null,
              icon: const Icon(LucideIcons.download),
              label: const Text('Download'),
            ),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: n,
        physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
        onPageChanged: (i) => setState(() {
          _page = i;
          _zoomOf(i).value = Matrix4.identity();
        }),
        itemBuilder: (_, i) => GestureDetector(
          onDoubleTapDown: (d) => _doubleTap(i, d),
          onDoubleTap: () {},
          child: InteractiveViewer(
            transformationController: _zoomOf(i),
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: EventImage(path: widget.paths[i], fit: BoxFit.contain, semanticLabel: 'Photo ${i + 1} of $n'),
            ),
          ),
        ),
      ),
    );
  }
}
