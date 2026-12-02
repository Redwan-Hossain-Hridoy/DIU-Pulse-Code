import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/env.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../dev/developer_tools.dart';
import '../legal/legal_screen.dart';

/// About (B1.4 credits, app version for support).
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: 'About',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Center(child: ClipRRect(borderRadius: BorderRadius.circular(26), child: const AppLogo(size: 96))),
          const SizedBox(height: 12),
          const Text('DIU Pulse',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          Text('Smart Events and Club Activities Hub',
              textAlign: TextAlign.center, style: TextStyle(color: p.mutedText)),
          const SizedBox(height: 6),
          // CR-14.2.2: 7 taps on the version open the Developer tools.
          SecretTapDetector(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (_, s) => Text(
                  s.hasData
                      ? 'Version ${s.data!.version} (${s.data!.buildNumber})${Env.isProd ? '' : ' · ${Env.name}'}'
                      : ' ',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.mutedText, fontSize: 12.5),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SectionCard(
            title: 'FINAL YEAR DESIGN PROJECT',
            children: [
              ListTile(
                leading: IconTile(icon: LucideIcons.code, tone: p.success, size: 40),
                title: const Text('Md. Redwan Hossain Hridoy', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Developer · ID 0242310005101727'),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.graduationCap, tone: p.info, size: 40),
                title: const Text('Ms. Nazmun Nessa Moon', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Supervisor · Associate Professor, Dept. of CSE'),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.graduationCap, tone: p.info, size: 40),
                title: const Text('Abdullah Al-Amin', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Co-supervisor · Lecturer, Dept. of CSE'),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.landmark, tone: p.extra, size: 40),
                title: const Text('Department of Computer Science and Engineering', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Daffodil International University, Dhaka'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SectionCard(
            children: [
              ListTile(
                leading: IconTile(icon: LucideIcons.gavel, tone: p.info, size: 40),
                title: const Text('Terms & Conditions'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.terms))),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.shieldAlert, tone: p.info, size: 40),
                title: const Text('Privacy Policy'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.privacy))),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.mail, tone: p.success, size: 40),
                title: const Text('Contact'),
                subtitle: const Text(Env.supportEmail),
                onTap: () => LinkOpener.email(context, subject: 'DIU Pulse'),
              ),
              ListTile(
                leading: IconTile(icon: LucideIcons.fileText, tone: p.extra, size: 40),
                title: const Text('Open-source licences'),
                trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'DIU Pulse',
                  applicationIcon: const Padding(padding: EdgeInsets.all(8), child: AppLogo(size: 56)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'DIU Pulse is a student project. Unless Daffodil International University announces '
            'otherwise, it is not an official service of DIU.',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.mutedText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
