import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/env.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/pulse_loader.dart';

enum LegalDoc {
  terms('Terms & Conditions', 'assets/legal/terms-and-conditions.md'),
  privacy('Privacy Policy', 'assets/legal/privacy-policy.md');

  const LegalDoc(this.title, this.asset);
  final String title;
  final String asset;

  String get url => this == LegalDoc.terms ? Env.termsUrl : Env.privacyUrl;
}

/// Shows the Terms or the Privacy Policy inside the app (R1.3) with a link
/// to the public web version on GitHub Pages.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.doc});

  final LegalDoc doc;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GradientScaffold(
      title: doc.title,
      actions: [
        IconButton(
          tooltip: 'Open the web version',
          icon: const Icon(LucideIcons.externalLink),
          onPressed: () => LinkOpener.open(context, doc.url, confirm: false),
        ),
      ],
      body: FutureBuilder<String>(
        future: rootBundle.loadString(doc.asset),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: PulseLoader());
          return Markdown(
            data: snap.data!,
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            selectable: true,
            styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
              p: TextStyle(color: p.text, fontSize: 14.5, height: 1.45),
              h1: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w800),
              h2: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 18, fontWeight: FontWeight.w700),
              tableBody: TextStyle(color: p.text, fontSize: 13),
            ),
            onTapLink: (text, href, title) {
              if (href == null) return;
              if (href.endsWith('terms-and-conditions.html')) {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.terms)));
              } else if (href.endsWith('privacy-policy.html')) {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LegalScreen(doc: LegalDoc.privacy)));
              } else {
                LinkOpener.open(context, href, confirm: !href.startsWith('mailto:'));
              }
            },
          );
        },
      ),
    );
  }
}
