import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/services/app_update.dart';
import '../../core/services/bootstrap.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../state/app_state.dart';
import '../update/app_update_flow.dart';

/// Spec 8.3 / CR-25.4 – blocking screen when the installed version is below
/// app_config.min_app_version: the reason line from the notes, **Update
/// now** (GitHub download or Google Play's immediate update) and **Retry**.
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key, required this.report});

  final BootReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = report.update ?? UpdateConfig(minVersion: report.minVersion, playStoreUrl: report.storeUrl);
    final reason = config.reason;
    return GradientScaffold(
      showAppBar: false,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: ClipRRect(borderRadius: BorderRadius.circular(22), child: const AppLogo(size: 72))),
              const SizedBox(height: 20),
              const Text('Update required',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                'This version of DIU Pulse is no longer supported. Please install version '
                '${report.minVersion ?? 'the latest'} or newer to continue.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.palette.mutedText, height: 1.4),
              ),
              if (reason.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(reason, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height: 22),
              ElevatedButton.icon(
                onPressed: () => startUpdate(context, config, immediate: true),
                icon: const Icon(LucideIcons.download),
                label: const Text('Update now'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => ref.invalidate(bootProvider),
                icon: const Icon(LucideIcons.refreshCw, size: 20),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
