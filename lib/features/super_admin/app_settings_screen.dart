import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/engagement.dart';
import '../../state/admin_state.dart';
import '../../state/engagement_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';

/// CR-05.5 – Settings → App settings (Super Admins): each setting with its
/// meaning and allowed values. The minimum app version only for the
/// Original Super Admin; raising a legal version or the minimum version
/// asks first; every change is logged with the old and new value.
class AppSettingsScreen extends ConsumerWidget {
  const AppSettingsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, SettingSpec spec, Object? current) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _SettingDialog(spec: spec, current: AppSettingsSpec.display(current)),
    );
    if (value == null || !context.mounted) return;
    if (spec.confirm != null && value.trim() != AppSettingsSpec.display(current)) {
      final ok = await confirmDialog(context, title: 'Change ${spec.label}?', message: spec.confirm!, confirmLabel: 'Change');
      if (!ok || !context.mounted) return;
    }
    try {
      final v = spec.kind == SettingKind.number ? int.parse(value.trim()) : value.trim();
      await ref.read(adminRepositoryProvider).updateAppSetting(spec.key, v);
      Haptics.success();
      ref.read(engagementVersionProvider.notifier).bump();
      ref.invalidate(appLimitsProvider);
      if (context.mounted) showSnack(context, '${spec.label} saved.', success: true);
    } on AppException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(appSettingsProvider);
    final me = ref.watch(currentProfileProvider);
    final p = context.palette;
    return GradientScaffold(
      title: 'App settings',
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(message: '$e', onRetry: () => ref.invalidate(appSettingsProvider)),
        data: (values) {
          final mayEditAll = me?.isOriginalSuperAdmin ?? false;
          Widget row(SettingSpec spec) {
            final value = AppSettingsSpec.display(values[spec.key]);
            final enabled = !spec.originalOnly || mayEditAll;
            return ListRowTile(
              title: spec.label,
              subtitle: '${spec.meaning} · ${spec.allowed}${spec.originalOnly ? ' · Original Super Admin only' : ''}',
              meta: Text(value.isEmpty ? '(empty)' : value,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: enabled ? p.link : p.mutedText, fontWeight: FontWeight.w700, fontSize: 14)),
              trailing: Icon(enabled ? LucideIcons.pencil : LucideIcons.lock, size: 18, color: enabled ? p.link : p.mutedText),
              showChevron: false,
              onTap: enabled ? () => _edit(context, ref, spec, values[spec.key]) : null,
            );
          }

          final groups = <(String, List<String>)>[
            ('Events and photos', ['max_lead_days', 'max_photos', 'max_photo_mb', 'storage_quota_mb']),
            ('Email and Help', ['email_daily_budget', 'support_reply_text']),
            ('App updates', ['min_app_version', 'latest_app_version', 'latest_app_notes', 'apk_url', 'apk_sha256', 'play_store_url']),
            ('Terms and Privacy', ['terms_version', 'privacy_version']),
          ];
          final grouped = {for (final g in groups) ...g.$2};
          final others = [for (final spec in AppSettingsSpec.all) if (!grouped.contains(spec.key)) spec];
          // Guide v2, section 12 – the settings in groups, one card each.
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Text('Every change is recorded in the Activity Log with the old and the new value.',
                    style: TextStyle(color: p.mutedText, fontSize: 12.5)),
              ),
              for (final g in groups)
                ListGroup(
                  title: g.$1,
                  margin: const EdgeInsets.only(top: 10),
                  dividerIndent: 14,
                  children: [
                    for (final key in g.$2)
                      for (final spec in AppSettingsSpec.all)
                        if (spec.key == key) row(spec),
                  ],
                ),
              if (others.isNotEmpty)
                ListGroup(
                  title: 'Other',
                  margin: const EdgeInsets.only(top: 10),
                  dividerIndent: 14,
                  children: [for (final spec in others) row(spec)],
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SettingDialog extends StatefulWidget {
  const _SettingDialog({required this.spec, required this.current});

  final SettingSpec spec;
  final String current;

  @override
  State<_SettingDialog> createState() => _SettingDialogState();
}

class _SettingDialogState extends State<_SettingDialog> {
  late final _c = TextEditingController(text: widget.current);
  String? _problem;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final problem = widget.spec.problem(_c.text);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.pop(context, _c.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final number = s.kind == SettingKind.number;
    return AlertDialog(
      title: Text(s.label),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${s.meaning}. Allowed: ${s.allowed}.', style: TextStyle(color: context.palette.mutedText, fontSize: 12.5)),
        const SizedBox(height: 10),
        TextField(
          controller: _c,
          autofocus: true,
          keyboardType: number
              ? TextInputType.number
              : (s.kind == SettingKind.link ? TextInputType.url : (s.kind == SettingKind.notes ? TextInputType.multiline : null)),
          inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
          maxLines: s.kind == SettingKind.notes ? 5 : 1,
          maxLength: s.maxLength ?? (s.kind == SettingKind.notes ? 500 : (s.kind == SettingKind.hash ? 64 : null)),
          decoration: InputDecoration(errorText: _problem, hintText: s.hint),
          onChanged: (_) {
            if (_problem != null) setState(() => _problem = null);
          },
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
