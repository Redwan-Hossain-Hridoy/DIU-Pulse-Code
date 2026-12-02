import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/models/profile.dart';
import '../theme/app_theme.dart';
import 'ds.dart';

/// CR-12.1.3 – a User's avatar shows their initials on a coloured circle.
/// Staff keep the graduation cap (students) or ID badge (employees) with a
/// small role badge on top (B6, B7).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    this.personType,
    this.role = UserRole.user,
    this.name,
    this.size = 56,
  });

  final PersonType? personType;
  final UserRole role;

  /// Used for the initials (Users, or anyone without a type).
  final String? name;
  final double size;

  /// Calm, high-contrast colours for initials (white text ≥ 4.5:1).
  static const _initialColors = [
    Color(0xFF0E7D6A), Color(0xFF1F6FA8), Color(0xFF6A4C93), Color(0xFFB0472A),
    Color(0xFF2E6B3A), Color(0xFF4A5D73), Color(0xFF8A5A00), Color(0xFF9C2F5E),
  ];

  static String initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final words = parts.where((p) => p.replaceAll('.', '').toLowerCase() != 'md').toList();
    final use = words.isEmpty ? parts : words;
    if (use.isEmpty) return '?';
    String first(String w) => String.fromCharCodes(w.runes.take(1)).toUpperCase();
    return use.length == 1 ? first(use.first) : '${first(use.first)}${first(use.last)}';
  }

  static Color colorOf(String name) {
    var h = 0;
    for (final c in name.toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return _initialColors[h % _initialColors.length];
  }

  @override
  Widget build(BuildContext context) {
    final type = personType;
    final useInitials = role == UserRole.user || type == null;
    final label = useInitials
        ? '${name ?? 'User'}${role == UserRole.user ? '' : ', ${role.label}'}'
        : '${type.label}${role == UserRole.user ? '' : ', ${role.label}'}';
    final radius = BorderRadius.circular(size >= 56 ? 18 : (size >= 40 ? 13 : 9));
    // Guide v2, section 8 – initials avatar: rounded square, tint by name.
    final tone = InitialsAvatar.toneFor(context, name ?? '');
    final tile = useInitials
        ? Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: radius, color: tone.bg),
            child: Text(
              initialsOf(name ?? ''),
              textScaler: TextScaler.noScaling,
              style: TextStyle(color: tone.fg, fontSize: size * 0.36, fontWeight: FontWeight.w800),
            ),
          )
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(borderRadius: radius, gradient: AppGradients.brand),
            child: Icon(type == PersonType.student ? LucideIcons.graduationCap : LucideIcons.idCard,
                color: Colors.white, size: size * 0.48),
          );
    return Semantics(
      label: label,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            tile,
            if (role != UserRole.user)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: role == UserRole.superAdmin ? AppColors.badge : AppColors.ocean,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Icon(
                    role == UserRole.superAdmin ? LucideIcons.shield : LucideIcons.shieldCheck,
                    color: role == UserRole.superAdmin ? AppColors.badgeText : Colors.white,
                    size: size * 0.22,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Club / institute icon used beside organizer names (B5 cards, R3.1).
class OrganizerIcon extends StatelessWidget {
  const OrganizerIcon({super.key, required this.type, this.size = 16, this.color});

  final OrganizerType type;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
        type == OrganizerType.club ? LucideIcons.usersRound : LucideIcons.landmark,
        size: size,
        color: color ?? context.palette.mutedText,
        semanticLabel: type.label,
      );
}
