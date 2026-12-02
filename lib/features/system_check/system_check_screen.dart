import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/env.dart';
import '../../core/services/bootstrap.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../state/app_state.dart';
import '../../core/widgets/pulse_loader.dart';

enum _Status { ok, warn, fail, info }

class _Check {
  const _Check(this.title, this.status, this.detail);

  final String title;
  final _Status status;
  final String detail;
}

/// Lets you confirm each part of the setup from the phone: build config,
/// Supabase connection and database, Firebase and the FCM token.
class SystemCheckScreen extends ConsumerStatefulWidget {
  const SystemCheckScreen({super.key});

  @override
  ConsumerState<SystemCheckScreen> createState() => _SystemCheckScreenState();
}

class _SystemCheckScreenState extends ConsumerState<SystemCheckScreen> {
  late Future<List<_Check>> _future = _run();

  Future<List<_Check>> _run() async {
    final checks = <_Check>[];
    final info = await PackageInfo.fromPlatform();
    final mode = ref.read(dataModeProvider);
    checks.add(_Check(
      'App',
      _Status.info,
      '${info.appName} ${info.version} (${info.buildNumber}) · ${info.packageName}',
    ));
    checks.add(_Check(
      'Build configuration',
      Env.hasBackend ? _Status.ok : _Status.warn,
      Env.hasBackend
          ? 'env: ${Env.name} · ${Uri.parse(Env.supabaseUrl).host}'
          : 'No env file passed – run with --dart-define-from-file=env/dev.json',
    ));
    checks.add(_Check('Data source', _Status.info, mode == DataMode.live ? 'Live (Supabase)' : 'Demo data'));

    if (mode == DataMode.live && Bootstrap.supabaseInitialized) {
      try {
        final rows = await Supabase.instance.client
            .from('app_config')
            .select('key, value')
            .timeout(const Duration(seconds: 12));
        final map = {for (final r in rows as List) r['key']: r['value']};
        checks.add(_Check(
          'Supabase database',
          _Status.ok,
          'Connected · terms v${map['terms_version'] ?? '?'} · min app ${map['min_app_version'] ?? '?'}',
        ));
      } on PostgrestException catch (e) {
        final missing = e.code == 'PGRST205' || e.code == '42P01' || e.message.contains('does not exist');
        checks.add(_Check(
          'Supabase database',
          missing ? _Status.warn : _Status.fail,
          missing
              ? 'Connected, but the tables are not created yet – run the Stage 2 migrations.'
              : '${e.code}: ${e.message}',
        ));
      } catch (e) {
        checks.add(_Check('Supabase database', _Status.fail, 'Not reachable: $e'));
      }
    } else if (mode == DataMode.live) {
      checks.add(const _Check('Supabase', _Status.fail, 'Not initialised – check the env file values.'));
    }

    if (mode == DataMode.live) {
      final fbReady = Firebase.apps.isNotEmpty;
      checks.add(_Check(
        'Firebase',
        fbReady ? _Status.ok : _Status.fail,
        fbReady ? 'Project ${Firebase.app().options.projectId}' : 'Not initialised',
      ));
      if (fbReady) {
        try {
          // ignore: deprecated_member_use
          final token = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 15));
          checks.add(_Check(
            'Push token (FCM)',
            token == null ? _Status.warn : _Status.ok,
            token == null ? 'No token yet' : 'Received (${token.substring(0, 16)}…)',
          ));
        } catch (e) {
          checks.add(_Check('Push token (FCM)', _Status.fail, '$e'));
        }
      }
    }
    return checks;
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      title: 'System check',
      actions: [
        IconButton(
          tooltip: 'Run again',
          icon: const Icon(LucideIcons.refreshCw),
          onPressed: () => setState(() => _future = _run()),
        ),
      ],
      body: FutureBuilder<List<_Check>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: PulseLoader());
          final items = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final c in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      leading: _icon(c.status),
                      title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(c.detail),
                      onLongPress: () {
                        Clipboard.setData(ClipboardData(text: '${c.title}: ${c.detail}'));
                        showSnack(context, 'Copied');
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Long-press a line to copy it into a problem report.',
                style: TextStyle(color: context.palette.mutedText, fontSize: 12.5),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _icon(_Status s) => switch (s) {
        _Status.ok => const Icon(LucideIcons.circleCheck, color: AppColors.success),
        _Status.warn => const Icon(LucideIcons.triangleAlert, color: AppColors.warning),
        _Status.fail => const Icon(LucideIcons.circleX, color: AppColors.error),
        _Status.info => const Icon(LucideIcons.info),
      };
}
