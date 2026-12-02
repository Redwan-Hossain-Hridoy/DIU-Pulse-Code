import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'links.dart';

/// CR-10.1.2 – what kind of video link this is. The server function
/// link-preview uses the same rules (supabase/functions/link-preview/lib.ts);
/// the app uses them when the check failed and for playing.
class VideoTarget {
  const VideoTarget({
    required this.platform,
    required this.kind,
    this.id,
    this.playable = false,
    this.postLink = false,
  });

  final String platform;

  /// video, reel, short, live, post, file or page (CR-10.2.1).
  final String kind;
  final String? id;
  final bool playable;
  final bool postLink;

  /// "Facebook · Reel".
  String get label => '$platform · ${kindLabel(kind)}';

  bool get vertical => kind == 'reel' || kind == 'short' || platform == 'TikTok';

  static String kindLabel(String? kind) => switch (kind) {
        'reel' => 'Reel',
        'short' => 'Short',
        'live' => 'Live',
        'post' => 'Post',
        'file' => 'File',
        'page' => 'Page',
        _ => 'Video',
      };
}

class VideoPlatforms {
  VideoPlatforms._();

  static VideoTarget detect(String url) {
    final host = LinkRules.hostOf(url).replaceFirst(RegExp(r'^(m\.|mobile\.|web\.)'), '');
    final uri = Uri.tryParse(url);
    final path = uri?.path ?? '';
    final q = uri?.queryParameters ?? const <String, String>{};
    final file = RegExp(r'\.(mp4|webm|m4v|mov|m3u8)$', caseSensitive: false).hasMatch(path);

    if (host == 'youtu.be') {
      final id = path.length > 1 ? path.substring(1).split('/').first : null;
      return VideoTarget(platform: 'YouTube', kind: 'video', id: id, playable: id != null);
    }
    if (host.endsWith('youtube.com') || host == 'youtube-nocookie.com') {
      final m = RegExp(r'^/(shorts|live|embed)/([\w-]{6,})').firstMatch(path);
      if (m != null) {
        return VideoTarget(
          platform: 'YouTube',
          kind: m[1] == 'shorts' ? 'short' : (m[1] == 'live' ? 'live' : 'video'),
          id: m[2],
          playable: true,
        );
      }
      return VideoTarget(platform: 'YouTube', kind: 'video', id: q['v'], playable: q['v'] != null);
    }
    if (host == 'fb.watch' || host.endsWith('facebook.com')) {
      final post = RegExp(r'/(posts|permalink\.php|share/p)\b').hasMatch(path) || RegExp(r'/photos?/').hasMatch(path);
      final reel = RegExp(r'/(reel|reels|share/r)\b').hasMatch(path);
      final live = RegExp(r'/live\b').hasMatch(path);
      return VideoTarget(
        platform: 'Facebook',
        kind: post ? 'post' : (reel ? 'reel' : (live ? 'live' : 'video')),
        playable: !post,
        postLink: post,
      );
    }
    if (host.endsWith('instagram.com')) {
      final m = RegExp(r'^/(reel|reels|p|tv)/([\w-]+)').firstMatch(path);
      final post = m?[1] == 'p';
      return VideoTarget(platform: 'Instagram', kind: post ? 'post' : 'reel', id: m?[2], playable: m != null && !post, postLink: post);
    }
    if (host.endsWith('tiktok.com')) {
      final m = RegExp(r'/video/(\d+)').firstMatch(path);
      return VideoTarget(platform: 'TikTok', kind: 'short', id: m?[1], playable: m != null);
    }
    if (host.endsWith('vimeo.com')) {
      final m = RegExp(r'/(\d{5,})').firstMatch(path);
      return VideoTarget(platform: 'Vimeo', kind: 'video', id: m?[1], playable: m != null);
    }
    if (host.endsWith('dailymotion.com') || host == 'dai.ly') {
      final m = RegExp(r'/video/([a-z0-9]+)', caseSensitive: false).firstMatch(path) ??
          (host == 'dai.ly' ? RegExp(r'^/([a-z0-9]+)', caseSensitive: false).firstMatch(path) : null);
      return VideoTarget(platform: 'Dailymotion', kind: 'video', id: m?[1], playable: m != null);
    }
    if (host == 'drive.google.com') {
      final id = RegExp(r'/file/d/([\w-]+)').firstMatch(path)?[1] ?? q['id'];
      return VideoTarget(platform: 'Google Drive', kind: 'file', id: id, playable: id != null);
    }
    if (host == 'x.com' || host == 'twitter.com') return const VideoTarget(platform: 'X', kind: 'post');
    if (host.endsWith('linkedin.com')) return const VideoTarget(platform: 'LinkedIn', kind: 'post');
    if (host == 'streamable.com') {
      final id = RegExp(r'^/(?:e/)?([a-z0-9]+)', caseSensitive: false).firstMatch(path)?[1];
      return VideoTarget(platform: 'Streamable', kind: 'video', id: id, playable: id != null);
    }
    if (file) return const VideoTarget(platform: 'Video file', kind: 'file', playable: true);
    return const VideoTarget(platform: 'Website', kind: 'page');
  }

  /// CR-10.5.1 – the address of the in-app player (null: open outside).
  /// YouTube uses privacy-enhanced mode (youtube-nocookie.com).
  static String? embedUrl(String url, VideoTarget t) {
    final id = t.id;
    switch (t.platform) {
      case 'YouTube':
        return id == null ? null : 'https://www.youtube-nocookie.com/embed/$id?autoplay=1&playsinline=1&rel=0&modestbranding=1';
      case 'Vimeo':
        return id == null ? null : 'https://player.vimeo.com/video/$id?autoplay=1';
      case 'Facebook':
        return t.postLink
            ? null
            : 'https://www.facebook.com/plugins/video.php?href=${Uri.encodeComponent(url)}&show_text=false&autoplay=true';
      case 'Instagram':
        return id == null || t.postLink ? null : 'https://www.instagram.com/reel/$id/embed';
      case 'TikTok':
        return id == null ? null : 'https://www.tiktok.com/player/v1/$id?autoplay=1';
      case 'Google Drive':
        return id == null ? null : 'https://drive.google.com/file/d/$id/preview';
      case 'Dailymotion':
        return id == null ? null : 'https://geo.dailymotion.com/player.html?video=$id&autoplay=1';
      case 'Streamable':
        return id == null ? null : 'https://streamable.com/e/$id?autoplay=1';
    }
    return null;
  }

  /// Colour and icon of the standard card (CR-10.3.1, step 5).
  static (Color, IconData) style(String? platform) => switch (platform) {
        'YouTube' => (const Color(0xFFCC0000), LucideIcons.monitorPlay),
        'Facebook' => (const Color(0xFF1877F2), LucideIcons.circlePlay),
        'Instagram' => (const Color(0xFFC13584), LucideIcons.camera),
        'TikTok' => (const Color(0xFF111111), LucideIcons.music),
        'Vimeo' => (const Color(0xFF1AB7EA), LucideIcons.video),
        'Dailymotion' => (const Color(0xFF0066DC), LucideIcons.monitorPlay),
        'Google Drive' => (const Color(0xFF188038), LucideIcons.hardDriveUpload),
        'X' => (const Color(0xFF14171A), LucideIcons.atSign),
        'LinkedIn' => (const Color(0xFF0A66C2), LucideIcons.briefcase),
        'Streamable' => (const Color(0xFF0F90FA), LucideIcons.circlePlay),
        'Video file' => (const Color(0xFF455A64), LucideIcons.film),
        _ => (const Color(0xFF37474F), LucideIcons.globe),
      };

  /// "4:05" / "1:02:03".
  static String duration(int seconds) {
    final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }
}
