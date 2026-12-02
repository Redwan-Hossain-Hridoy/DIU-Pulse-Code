import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/errors/app_exception.dart';
import '../../core/services/photo_processor.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';

/// Your decision on P2-2: Admins choose the logo's square themselves — drag
/// to move, pinch to zoom — before it is made 512 × 512 (WebP ≤ 200 KB,
/// CR-03.5.2). Returns the path of the cropped picture, or null.
class LogoCropScreen extends StatefulWidget {
  const LogoCropScreen({super.key, required this.path});

  final String path;

  @override
  State<LogoCropScreen> createState() => _LogoCropScreenState();
}

class _LogoCropScreenState extends State<LogoCropScreen> {
  final _controller = TransformationController();
  (int, int)? _size;
  double _side = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final size = await PhotoProcessor.dimensions(await File(widget.path).readAsBytes());
      if (mounted) setState(() => _size = size);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Scale from picture pixels to the screen at zoom 1 (the shorter side
  /// fills the square).
  double get _k => _side / (_size!.$1 < _size!.$2 ? _size!.$1 : _size!.$2);

  void _center(double side) {
    if (_side == side || _size == null) return;
    _side = side;
    final (w, h) = _size!;
    _controller.value = Matrix4.translationValues((side - w * _k) / 2, (side - h * _k) / 2, 0);
  }

  /// The square on screen, in picture pixels.
  ui.Rect cropRect() {
    final inv = Matrix4.inverted(_controller.value);
    final tl = MatrixUtils.transformPoint(inv, Offset.zero);
    final br = MatrixUtils.transformPoint(inv, Offset(_side, _side));
    return ui.Rect.fromPoints(tl / _k, br / _k);
  }

  Future<void> _use() async {
    setState(() => _busy = true);
    try {
      final bytes = await PhotoProcessor.processLogo(await File(widget.path).readAsBytes(), crop: cropRect());
      final dir = await getTemporaryDirectory();
      final out = File('${dir.path}/logo_${DateTime.now().microsecondsSinceEpoch}.webp');
      await out.writeAsBytes(bytes, flush: true);
      if (mounted) Navigator.pop(context, out.path);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: 'Crop the logo',
      body: _error != null
          ? EmptyState(icon: LucideIcons.imageOff, title: "Couldn't open this picture", message: _error)
          : _size == null
              ? const Center(child: PulseLoader())
              : LayoutBuilder(builder: (context, c) {
                  final side = (c.maxWidth - 32).clamp(120.0, c.maxHeight - 160 > 120 ? c.maxHeight - 160 : 120.0);
                  _center(side);
                  final (w, h) = _size!;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      Text('Drag to move and pinch to zoom. The square is your logo.',
                          style: TextStyle(color: p.mutedText)),
                      const SizedBox(height: 12),
                      Center(
                        child: SizedBox(
                          width: side,
                          height: side,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(fit: StackFit.expand, children: [
                              InteractiveViewer(
                                transformationController: _controller,
                                constrained: false,
                                minScale: 1,
                                maxScale: 5,
                                boundaryMargin: EdgeInsets.zero,
                                child: SizedBox(
                                  width: w * _k,
                                  height: h * _k,
                                  child: Image.file(File(widget.path), fit: BoxFit.fill, cacheWidth: 1600),
                                ),
                              ),
                              IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white, width: 2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      BusyButton(label: 'Use this square', icon: LucideIcons.crop, busy: _busy, onPressed: _use),
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    ],
                  );
                }),
    );
  }
}
