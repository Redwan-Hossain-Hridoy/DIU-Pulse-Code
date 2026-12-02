import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/profile.dart';
import '../../state/session.dart';
import '../legal/legal_screen.dart';

/// Shown when the person has not accepted the current Terms / Privacy
/// version – at an admin's first sign-in (R2.9) or after an update (spec 14.2).
class TermsUpdateScreen extends ConsumerStatefulWidget {
  const TermsUpdateScreen({super.key, required this.profile});

  final Profile profile;

  @override
  ConsumerState<TermsUpdateScreen> createState() => _TermsUpdateScreenState();
}

class _TermsUpdateScreenState extends ConsumerState<TermsUpdateScreen> {
  bool _agree = false;
  bool _busy = false;

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).acceptTerms();
      Haptics.success();
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final first = widget.profile.termsAccepted == null;
    void open(LegalDoc doc) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => LegalScreen(doc: doc)));
    // Guide v2, section 9 – deep-hero card, the two legal documents as list
    // rows, the tick-box and a sticky bar with both choices.
    return GradientScaffold(
      showAppBar: false,
      safeTop: true,
      bottomNavigationBar: StickyBottomBar(
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: OutlinedButton(
                onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                child: const Text('Not now — sign out', textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 5,
              child: BusyButton(label: 'Accept and continue', busy: _busy, onPressed: _agree ? _accept : null),
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(14), child: const AppLogo(size: 48)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Overline(first ? 'BEFORE YOU START' : 'WE UPDATED OUR TERMS',
                            color: AppColors.leafLight),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    first
                        ? 'Welcome, ${widget.profile.firstName}'
                        : 'Version ${widget.profile.termsVersion}',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    first
                        ? 'Before you start as ${widget.profile.role.label}, please read and accept the '
                            'Terms & Conditions and the Privacy Policy.'
                        : 'Please read the new Terms & Conditions (v${widget.profile.termsVersion}) and '
                            'Privacy Policy (v${widget.profile.privacyVersion}) and accept them to continue.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.86), height: 1.4, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            ListGroup(
              margin: EdgeInsets.zero,
              children: [
                ListRowTile(
                  leading: IconTile(icon: LucideIcons.fileText, tone: p.info),
                  title: 'Terms & Conditions',
                  subtitle: 'Version ${widget.profile.termsVersion}',
                  onTap: () => open(LegalDoc.terms),
                ),
                ListRowTile(
                  leading: IconTile(icon: LucideIcons.fileText, tone: p.info),
                  title: 'Privacy Policy',
                  subtitle: 'Version ${widget.profile.privacyVersion}',
                  onTap: () => open(LegalDoc.privacy),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FrostedCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: CheckboxListTile(
                value: _agree,
                onChanged: (v) => setState(() => _agree = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('I agree to the Terms & Conditions and Privacy Policy',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
