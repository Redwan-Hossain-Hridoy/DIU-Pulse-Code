import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Extra buttons in the Feed toolbar. The Super Admin **Reported** chip was
/// removed in Phase 3: reports are opened from Overview → "x Reports"
/// (CR-05.7.1). The Insights text button moved to the top bar (CR-07.1).
class FeedExtensions {
  FeedExtensions._();

  static List<Widget> toolbar(BuildContext context, WidgetRef ref, {required bool manage}) => const [];
}
