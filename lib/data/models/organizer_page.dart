import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/links.dart';
import 'profile.dart';
import 'reference.dart';

/// CR-03.5.2 – one link on an organizer page.
class OrganizerLink {
  const OrganizerLink({required this.label, required this.url});

  final String label;

  /// The cleaned link (CR-09.3).
  final String url;

  factory OrganizerLink.fromJson(Map<String, dynamic> j) =>
      OrganizerLink(label: (j['label'] ?? '') as String, url: (j['url'] ?? '') as String);

  Map<String, dynamic> toJson() => {'label': label, 'url': url};

  /// The icon chosen from the address (CR-03.5.2).
  IconData get icon => iconFor(url);

  static IconData iconFor(String url) {
    final host = LinkRules.hostOf(url);
    final path = url.toLowerCase();
    if (url.startsWith('mailto:')) return LucideIcons.mail;
    if (host == 'm.me' || host.contains('messenger.com')) return LucideIcons.messageCircle;
    if (host.contains('facebook.com') || host == 'fb.com' || host == 'fb.me') return LucideIcons.link;
    if (host == 'wa.me' || host.contains('whatsapp.com')) return LucideIcons.messagesSquare;
    if (host == 't.me' || host.contains('telegram')) return LucideIcons.send;
    if (host.contains('youtube.com') || host == 'youtu.be') return LucideIcons.monitorPlay;
    if (host.contains('instagram.com')) return LucideIcons.camera;
    if (host.contains('linkedin.com')) return LucideIcons.briefcase;
    if (host == 'x.com' || host.contains('twitter.com')) return LucideIcons.atSign;
    if (path.contains('mailto')) return LucideIcons.mail;
    return LucideIcons.globe;
  }
}

/// CR-03.5.2 – a contact person (shown with the person's agreement,
/// CR-03.5.5).
class OrganizerContact {
  const OrganizerContact({required this.name, this.position, this.department, this.mobile, this.email});

  final String name;
  final String? position;
  final String? department;
  final String? mobile;
  final String? email;

  bool get hasDetails => (mobile ?? '').isNotEmpty || (email ?? '').isNotEmpty;

  factory OrganizerContact.fromJson(Map<String, dynamic> j) => OrganizerContact(
        name: (j['name'] ?? '') as String,
        position: j['position'] as String?,
        department: j['department'] as String?,
        mobile: j['mobile'] as String?,
        email: j['email'] as String?,
      );

  Map<String, dynamic> toJson() =>
      {'name': name, 'position': position, 'department': department, 'mobile': mobile, 'email': email};
}

/// CR-03.5 – everything an organizer page shows.
class OrganizerPage {
  const OrganizerPage({
    required this.id,
    required this.name,
    required this.type,
    this.description = '',
    this.logoPath,
    this.links = const [],
    this.contacts = const [],
  });

  final String id;
  final String name;
  final OrganizerType type;
  final String description;
  final String? logoPath;
  final List<OrganizerLink> links;
  final List<OrganizerContact> contacts;

  Organizer get organizer => Organizer(id: id, name: name, type: type);

  /// "CPC" from "Computer and Programming Club" (default logo card).
  String get initials {
    final words = name.split(RegExp(r'[\s&-]+')).where((w) => w.isNotEmpty && w[0].toUpperCase() == w[0]).toList();
    final letters = (words.isEmpty ? name.split(' ') : words).take(3).map((w) => w[0]).join();
    return letters.toUpperCase();
  }
}

/// What the Edit profile form saves (CR-03.5.4).
class OrganizerProfileInput {
  const OrganizerProfileInput({
    required this.description,
    required this.links,
    required this.contacts,
    required this.consented,
    this.newLogoPath,
    this.removeLogo = false,
  });

  final String description;
  final List<OrganizerLink> links;
  final List<OrganizerContact> contacts;

  /// Per contact: the admin ticked the consent box (CR-03.5.5.1).
  final List<bool> consented;

  /// A picked picture (local file) to become the logo.
  final String? newLogoPath;
  final bool removeLogo;
}
