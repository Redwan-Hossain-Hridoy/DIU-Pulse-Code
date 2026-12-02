import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/widgets/ds.dart';
import '../../core/services/app_update.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../state/app_state.dart';
import '../../state/providers.dart';

/// CR-25.3 – "Update available": at start, at most once every 24 hours,
/// after the other first-run items (never during the tour, CR-25.3.4).
Future<void> maybeOfferUpdate(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  final now = DateTime.now().toUtc();
  if (!UpdateNotice.checkDue(prefs, now)) return;
  String installed;
  try {
    installed = (await PackageInfo.fromPlatform()).version;
  } catch (_) {
    return;
  }
  final config = await ref.read(referenceRepositoryProvider).updateConfig();
  if (config == null) return; // offline: try again next start
  await UpdateNotice.markChecked(prefs, now);
  unawaited(ApkUpdater.cleanUp(installed: installed));
  final version = UpdateNotice.offer(config, installed, prefs, now);
  if (version == null || !context.mounted) return;
  final later = await showUpdateSheet(context, config, version);
  if (later) await UpdateNotice.later(prefs, version, DateTime.now().toUtc());
}

/// Returns true when the person chose Later.
Future<bool> showUpdateSheet(BuildContext context, UpdateConfig config, String version) async {
  final moveToPlay = !Distribution.isPlay && config.playReleaseExists;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (s) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Guide v2, section 9 – update notice.
            Row(
              children: [
                const GradientIconTile(icon: LucideIcons.download, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Text('Update available — version $version',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final line in config.noteLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3, right: 10),
                    child: Icon(LucideIcons.check, size: 16, color: s.palette.success.fg),
                  ),
                  Expanded(child: Text(line, style: TextStyle(color: s.palette.bodyText, height: 1.4))),
                ]),
              ),
            if (moveToPlay) ...[
              const SizedBox(height: 8),
              // CR-25.1.3.
              Text(
                'DIU Pulse is now on Google Play. Uninstall this version once, then install DIU Pulse from Google Play. '
                'Your account and settings stay on the server; sign in again after installing.',
                style: TextStyle(color: s.palette.text),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.pop(s, 'update'),
              icon: Icon(moveToPlay ? LucideIcons.shoppingBag : LucideIcons.download),
              label: Text(moveToPlay ? 'Open Google Play' : 'Update now'),
            ),
            const SizedBox(height: 6),
            TextButton(onPressed: () => Navigator.pop(s, 'later'), child: const Text('Later')),
          ],
        ),
      ),
    ),
  );
  if (choice == 'update' && context.mounted) {
    if (moveToPlay) {
      await LinkOpener.open(context, config.playStoreUrl ?? Distribution.playPage, confirm: false);
    } else {
      await startUpdate(context, config, immediate: false);
    }
    return false;
  }
  return choice == 'later' || choice == null;
}

/// "Update now" in both builds (CR-25.4.2, CR-25.5, CR-25.7).
Future<void> startUpdate(BuildContext context, UpdateConfig config, {required bool immediate}) async {
  if (Distribution.isPlay) {
    final started = await PlayUpdater.start(immediate: immediate);
    if (!started && context.mounted) {
      await LinkOpener.open(context, config.playStoreUrl ?? Distribution.playPage, confirm: false);
    }
    return;
  }
  final file = await showDialog<Object?>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DownloadDialog(config: config),
  );
  if (file == null || !context.mounted) return;
  if (file is String) {
    _message(context, file);
    return;
  }
  if (file is! File) return;
  // CR-25.5.4 – before the first install, explain Android's question.
  if (!await ApkUpdater.canInstall()) {
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Allow updates'),
        content: const Text('Android will ask you to allow DIU Pulse to install updates. This is needed only once.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Continue')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final resumed = _nextResume();
    await ApkUpdater.openInstallSettings();
    await resumed;
    if (!context.mounted) return;
    if (!await ApkUpdater.canInstall()) {
      if (context.mounted) await _refused(context);
      return;
    }
  }
  final opened = await ApkUpdater.install(file);
  if (!opened && context.mounted) await _refused(context);
}

Future<void> _nextResume() {
  final done = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(onResume: () {
    listener.dispose();
    if (!done.isCompleted) done.complete();
  });
  return done.future.timeout(const Duration(minutes: 5), onTimeout: () => listener.dispose());
}

/// CR-25.5.5.
Future<void> _refused(BuildContext context) => showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text("Couldn't install the update"),
        content: const Text('Allow DIU Pulse to install updates in Android settings, or download the update from GitHub.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              ApkUpdater.openInstallSettings();
            },
            child: const Text('Open settings'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(d);
              LinkOpener.open(context, Distribution.githubPage, confirm: false);
            },
            child: const Text('Open GitHub page'),
          ),
        ],
      ),
    );

void _message(BuildContext context, String text) => showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        content: Text(text),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
      ),
    );

/// CR-25.5.1 – progress bar and Cancel; returns the file, or an error
/// message (String), or null when cancelled.
class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({required this.config});

  final UpdateConfig config;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  final _cancel = Completer<void>();
  double? _progress = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final file = await ApkUpdater.download(
        widget.config,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        cancel: _cancel.future,
      );
      if (mounted) Navigator.pop(context, file);
    } on UpdateDownloadException catch (e) {
      if (mounted) Navigator.pop(context, _cancel.isCompleted ? null : e.message);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('Downloading version ${widget.config.latestVersion}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GradientProgressBar(value: _progress, semanticsLabel: 'Download progress'),
            const SizedBox(height: 8),
            Text(_progress == null ? 'Downloading…' : '${((_progress ?? 0) * 100).round()} %'),
          ]),
          actions: [
            TextButton(
              onPressed: () {
                if (!_cancel.isCompleted) _cancel.complete();
              },
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
}
