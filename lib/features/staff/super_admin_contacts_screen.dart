import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/admin.dart';
import '../../data/models/profile.dart';
import '../../state/admin_state.dart';
import '../../state/session.dart';

final superAdminContactsProvider = FutureProvider.autoDispose<List<SuperAdminContact>>((ref) async {
  return ref.watch(adminRepositoryProvider).superAdminContacts();
});

/// CR-21 – Admin Settings → Super Admins: whom to contact. Users never see
/// this list (CR-21.5).
class SuperAdminContactsScreen extends ConsumerWidget {
  const SuperAdminContactsScreen({super.key});

  /// CR-21.3 – To, Subject and a body ending with who sent it.
  static Uri mailFor(SuperAdminContact s, {required String adminName, required String organizer, required String adminEmail}) =>
      Uri(
        scheme: 'mailto',
        path: s.email,
        query: [
          'subject=${Uri.encodeComponent('DIU Pulse — $organizer')}',
          'body=${Uri.encodeComponent('\n\n—\nSent by $adminName, $organizer, $adminEmail')}',
        ].join('&'),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(superAdminContactsProvider);
    final me = ref.watch(currentProfileProvider);
    final p = context.palette;
    return GradientScaffold(
      title: 'Super Admins',
      body: async.when(
        loading: () => const Center(child: PulseLoader()),
        error: (e, _) => ErrorRetry(
          message: e is AppException ? e.message : '$e',
          onRetry: () => ref.invalidate(superAdminContactsProvider),
        ),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                'Send from your registered email (${me?.email ?? ''}) if your mail app has more than one account.',
                style: TextStyle(color: p.mutedText, fontSize: 13),
              ),
            ),
            for (final s in list)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      ProfileAvatar(name: s.name, personType: s.personType, role: UserRole.superAdmin, size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                          if (s.isOriginal)
                            const Text('Original Super Admin',
                                style: TextStyle(color: AppColors.secondary, fontWeight: FontWeight.w600, fontSize: 12.5)),
                          if ((s.designation ?? '').isNotEmpty || (s.departmentOrOffice ?? '').isNotEmpty)
                            Text([s.designation, s.departmentOrOffice].where((x) => (x ?? '').isNotEmpty).join(' · '),
                                style: TextStyle(color: p.mutedText, fontSize: 13)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Wrap(spacing: 4, children: [
                      TextButton.icon(
                        onPressed: () => launchUrl(mailFor(
                          s,
                          adminName: me?.fullName ?? '',
                          organizer: me?.organizerName ?? 'DIU Pulse',
                          adminEmail: me?.email ?? '',
                        )),
                        icon: const Icon(LucideIcons.mail, size: 18),
                        label: Text(s.email),
                      ),
                      if (s.mobile != null)
                        GestureDetector(
                          // CR-21.2 – a long press copies the number.
                          onLongPress: () async {
                            Haptics.tap();
                            await Clipboard.setData(ClipboardData(text: s.mobile!));
                            if (context.mounted) showSnack(context, 'Number copied');
                          },
                          child: TextButton.icon(
                            // The dial pad opens with the number; nothing is called automatically.
                            onPressed: () => launchUrl(Uri(scheme: 'tel', path: s.mobile)),
                            icon: const Icon(LucideIcons.phone, size: 18),
                            label: Text(s.mobile!),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
