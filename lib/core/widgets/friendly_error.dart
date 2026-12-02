import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../services/crash_report.dart';
import 'common.dart';

/// CR-22.5.3 – in release builds a broken screen part never shows Flutter's
/// red or grey error screen. It shows "Something went wrong" with
/// **Go back**, and the error goes to the crash report.
class FriendlyError {
  FriendlyError._();

  /// Installed from main() in release builds only, so mistakes stay visible
  /// while developing.
  static void install(GlobalKey<NavigatorState> navigator) {
    ErrorWidget.builder = (details) {
      CrashReport.record(details.exception, details.stack, reason: 'widget build');
      return FriendlyErrorView(onBack: () => navigator.currentState?.maybePop());
    };
  }
}

class FriendlyErrorView extends StatelessWidget {
  const FriendlyErrorView({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        child: LayoutBuilder(
          builder: (context, box) {
            final roomy = box.maxHeight > 200 && box.maxWidth > 220;
            final content = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (roomy) ...[
                  Icon(LucideIcons.frown, size: 48, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12),
                ],
                const Text(
                  'Something went wrong',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: onBack,
                  icon: const Icon(LucideIcons.arrowLeft),
                  label: const Text('Go back'),
                ),
              ],
            );
            return Center(
              child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: content),
            );
          },
        ),
      );
}

/// Shown when a screen cannot even start (used by the app root).
class FriendlyErrorScreen extends StatelessWidget {
  const FriendlyErrorScreen({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: onRetry == null
            ? FriendlyErrorView(onBack: () => Navigator.of(context).maybePop())
            : ErrorRetry(message: 'Something went wrong', onRetry: onRetry!),
      );
}
