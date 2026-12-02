import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_theme.dart';

/// Full-screen wait indicator: an expanding ring around a teal dot (B8).
class PulseLoader extends StatefulWidget {
  const PulseLoader({super.key, this.size = 64, this.label});

  final double size;
  final String? label;

  @override
  State<PulseLoader> createState() => _PulseLoaderState();
}

class _PulseLoaderState extends State<PulseLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: widget.label ?? 'Loading',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: widget.size,
            height: widget.size,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = _c.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Opacity(
                      opacity: (1 - t).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.55 + t * 0.9,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: primary, width: 2.5),
                          ),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: 0.55,
                      child: Container(
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [AppColors.brandStart, AppColors.ocean],
                          ),
                        ),
                        child: const Icon(LucideIcons.activity, color: Colors.white),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (widget.label != null) ...[
            const SizedBox(height: 14),
            Text(
              widget.label!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.palette.mutedText,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small white spinner used inside buttons while a request runs.
class ButtonSpinner extends StatelessWidget {
  const ButtonSpinner({super.key, this.size = 20, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          color: color ?? Theme.of(context).colorScheme.onPrimary,
        ),
      );
}

/// Animated heartbeat line, drawn under the logo on the gate splash.
class PulseLine extends StatefulWidget {
  const PulseLine({super.key, this.width = 220, this.height = 48, this.color = Colors.white});

  final double width;
  final double height;
  final Color color;

  @override
  State<PulseLine> createState() => _PulseLineState();
}

class _PulseLineState extends State<PulseLine> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _PulsePainter(_c.value, widget.color)),
        ),
      );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, mid = h * 0.6;
    final path = Path()
      ..moveTo(0, mid)
      ..lineTo(w * 0.32, mid)
      ..lineTo(w * 0.38, h * 0.35)
      ..lineTo(w * 0.45, h * 0.95)
      ..lineTo(w * 0.52, h * 0.05)
      ..lineTo(w * 0.58, h * 0.8)
      ..lineTo(w * 0.63, mid)
      ..lineTo(w, mid);
    final metric = path.computeMetrics().first;
    final len = metric.length;
    // A bright segment travels along a faint full line.
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final head = len * t;
    final seg = metric.extractPath((head - len * 0.35).clamp(0, len), head);
    canvas.drawPath(
      seg,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t;
}

/// CR-24.4 – the DIU Pulse "pulse": a short heartbeat line in the teal-to-
/// brand gradient (leaf → ocean, guide v2) inside a small circle, drawn by the app (vector).
///
/// With [progress] the line is drawn up to that fraction (pull distance);
/// without it the line pulses continuously. With the phone's "Remove
/// animations" setting on, a static line is shown (CR-24.4.4).
class PulseMark extends StatefulWidget {
  const PulseMark({super.key, this.size = 40, this.progress, this.semanticLabel = 'Loading'});

  final double size;
  final double? progress;
  final String? semanticLabel;

  @override
  State<PulseMark> createState() => _PulseMarkState();
}

class _PulseMarkState extends State<PulseMark> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  bool get _still => widget.progress != null || MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant PulseMark old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_still) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final disable = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: widget.semanticLabel,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(color: Color(0x29000000), blurRadius: 6, offset: Offset(0, 1))],
          ),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => CustomPaint(
              painter: _MarkPainter(
                progress: widget.progress ?? (disable ? 1 : null),
                phase: _c.value,
                stroke: widget.size >= 32 ? 2.6 : 2.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({required this.progress, required this.phase, required this.stroke});

  /// Fraction of the line drawn (null → travelling pulse at [phase]).
  final double? progress;
  final double phase;
  final double stroke;

  static Path line(Size s) {
    final w = s.width, h = s.height;
    final x0 = w * 0.2, x1 = w * 0.8, mid = h * 0.52;
    double x(double f) => x0 + (x1 - x0) * f;
    return Path()
      ..moveTo(x(0), mid)
      ..lineTo(x(0.28), mid)
      ..lineTo(x(0.38), mid - h * 0.10)
      ..lineTo(x(0.46), mid + h * 0.08)
      ..lineTo(x(0.56), mid - h * 0.26)
      ..lineTo(x(0.66), mid + h * 0.16)
      ..lineTo(x(0.74), mid)
      ..lineTo(x(1), mid);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = line(size);
    final shader = ui.Gradient.linear(
      Offset(size.width * 0.2, 0),
      Offset(size.width * 0.8, 0),
      const [AppColors.brandStart, AppColors.ocean],
    );
    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final metric = path.computeMetrics().first;
    final len = metric.length;
    final p = progress;
    if (p != null) {
      if (p <= 0) return;
      canvas.drawPath(metric.extractPath(0, len * p.clamp(0.0, 1.0)), paint);
      return;
    }
    // Faint full line with a bright segment running along it.
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.secondary.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final head = len * (phase * 1.35);
    final tail = head - len * 0.45;
    canvas.drawPath(metric.extractPath(tail.clamp(0, len), head.clamp(0, len)), paint);
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) =>
      old.progress != progress || old.phase != phase || old.stroke != stroke;
}
