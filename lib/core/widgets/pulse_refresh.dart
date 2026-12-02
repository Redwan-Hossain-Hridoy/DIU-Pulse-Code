import 'package:flutter/material.dart';

import 'pulse_loader.dart';

/// CR-24.4.1 – pull-to-refresh with the DIU Pulse pulse instead of the
/// standard spinner: while pulling, the heartbeat line draws itself in step
/// with the pull distance; after release it pulses until loading ends, then
/// fades out. With "Remove animations" on, a static pulse and "Loading…" are
/// shown (CR-24.4.4). Drop-in replacement for [RefreshIndicator].
class PulseRefresh extends StatefulWidget {
  const PulseRefresh({super.key, required this.onRefresh, required this.child, this.top = 12});

  final Future<void> Function() onRefresh;
  final Widget child;

  /// Distance of the pulse from the top of the list.
  final double top;

  @override
  State<PulseRefresh> createState() => _PulseRefreshState();
}

class _PulseRefreshState extends State<PulseRefresh> {
  RefreshIndicatorStatus? _status;
  double _pulled = 0; // logical pixels pulled past the top
  double _armAt = 160;

  bool get _refreshing => _status == RefreshIndicatorStatus.snap || _status == RefreshIndicatorStatus.refresh;

  bool get _visible =>
      _refreshing ||
      _status == RefreshIndicatorStatus.armed ||
      (_status == RefreshIndicatorStatus.drag && _pulled > 4);

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    _armAt = n.metrics.viewportDimension * 0.25; // RefreshIndicator arms at about this distance
    if (n is ScrollStartNotification) {
      _pulled = 0;
    } else if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) {
      setState(() => _pulled -= n.overscroll);
    } else if (n is ScrollUpdateNotification && _pulled > 0 && n.dragDetails != null) {
      setState(() => _pulled = (_pulled - (n.scrollDelta ?? 0)).clamp(0, double.infinity));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final pulled = (_pulled / _armAt).clamp(0.0, 1.0);
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: (s) {
            if (!mounted || s == _status) return;
            setState(() {
              _status = s;
              if (s == RefreshIndicatorStatus.done || s == RefreshIndicatorStatus.canceled || s == null) _pulled = 0;
            });
          },
          child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child),
        ),
        Positioned(
          top: widget.top,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: still ? Duration.zero : const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              opacity: _visible ? 1 : 0,
              child: Center(
                child: !_visible
                    ? const SizedBox(height: 40)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PulseMark(size: 40, progress: _refreshing ? null : (still ? 1 : pulled)),
                          if (still && _refreshing)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text('Loading…', style: TextStyle(fontSize: 12.5)),
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// CR-24.4.2 – small pulse shown while more items load at the end of a list.
class LoadMorePulse extends StatelessWidget {
  const LoadMorePulse({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: PulseMark(size: 24, semanticLabel: 'Loading more')),
      );
}
