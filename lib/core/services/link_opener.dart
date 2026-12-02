import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../widgets/common.dart';

/// Opens outside links safely (spec 14.1): only http(s) and mailto, and
/// event links first show "You are leaving DIU Pulse" with the domain.
class LinkOpener {
  LinkOpener._();

  static const _trustedHosts = {
    'redwan-hossain-hridoy.github.io',
    'play.google.com',
  };

  static Future<void> open(BuildContext context, String url, {bool confirm = true}) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http' || uri.scheme == 'mailto')) {
      showSnack(context, 'This link cannot be opened.', error: true);
      return;
    }
    final trusted = uri.scheme == 'mailto' || _trustedHosts.contains(uri.host);
    if (confirm && !trusted) {
      final ok = await confirmDialog(
        context,
        title: 'You are leaving DIU Pulse',
        message: 'This link opens ${uri.host} in another app.\n\n${uri.toString()}',
        confirmLabel: 'Open',
      );
      if (!ok) return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      showSnack(context, 'No app on this phone can open this link.', error: true);
    }
  }

  static Future<void> email(BuildContext context, {String? subject, String? body}) {
    final uri = Uri(
      scheme: 'mailto',
      path: Env.supportEmail,
      query: _encode({'subject': ?subject, 'body': ?body}),
    );
    return open(context, uri.toString(), confirm: false);
  }

  static String _encode(Map<String, String> params) => params.entries
      .map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
      .join('&');
}
