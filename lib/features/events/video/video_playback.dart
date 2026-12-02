import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../../core/utils/links.dart';
import '../../../core/utils/video_platforms.dart';
import '../../../core/widgets/common.dart';
import '../../../state/session_hooks.dart';

/// CR-10.5 – playing an event video. Nothing is loaded from the platform
/// before ▶ is tapped; the player never starts on its own.
class VideoPlayback {
  VideoPlayback._();

  /// After this the video opens outside the app (CR-10.5.3).
  static const startLimit = Duration(seconds: 10);

  static const _noAskKey = 'video.noLeaveQuestion';
  static const _dataNoteKey = 'video.mobileDataNoteShown';

  static Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    required String url,
    String? platform,
    bool? playable,
  }) async {
    final target = VideoPlatforms.detect(url);
    final canPlay = (playable ?? target.playable) && target.playable && !target.postLink;
    final embed = target.platform == 'Video file' ? url : VideoPlatforms.embedUrl(url, target);
    if (!canPlay || embed == null || !url.startsWith('https://')) {
      await openOutside(context, ref, url, inApp: true);
      return;
    }
    await _mobileDataNote(context, ref);
    if (!context.mounted) return;
    final started = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => target.platform == 'Video file'
          ? _FilePlayerScreen(url: url)
          : _EmbedPlayerScreen(embedUrl: embed, target: target),
    ));
    if (started == false && context.mounted) {
      showSnack(context, "This video can't play inside DIU Pulse. Opening it in ${target.platform}…");
      await openOutside(context, ref, url, inApp: true, ask: false);
    }
  }

  /// CR-10.5.6 – once, the first time a video is played on mobile data.
  static Future<void> _mobileDataNote(BuildContext context, WidgetRef ref) async {
    final cache = ref.read(localCacheProvider);
    if (cache.readJson(_dataNoteKey) == true) return;
    List<ConnectivityResult> now;
    try {
      now = await Connectivity().checkConnectivity();
    } catch (_) {
      return;
    }
    if (!now.contains(ConnectivityResult.mobile) || now.contains(ConnectivityResult.wifi)) return;
    await cache.writeJson(_dataNoteKey, true);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Videos use mobile data.'),
        content: const Text('You are on mobile data. Playing a video streams it from the video platform.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
      ),
    );
  }

  /// CR-10.5.3 / CR-10.5.4 – opens the exact saved address in the
  /// platform's app ([inApp]) or the browser. "You are leaving DIU Pulse"
  /// is asked, with "Don't ask again for video links" (CR-10.5.5).
  static Future<void> openOutside(BuildContext context, WidgetRef ref, String url,
      {required bool inApp, bool ask = true}) async {
    final cache = ref.read(localCacheProvider);
    if (ask && cache.readJson(_noAskKey) != true) {
      final answer = await showDialog<bool>(context: context, builder: (_) => _LeaveDialog(url: url));
      if (answer == null) return;
      if (answer) await cache.writeJson(_noAskKey, true);
    }
    final uri = Uri.parse(url);
    var ok = false;
    try {
      if (inApp) ok = await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication);
      if (!ok) ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && context.mounted) showSnack(context, 'No app on this phone can open this link.', error: true);
  }
}

class _LeaveDialog extends StatefulWidget {
  const _LeaveDialog({required this.url});

  final String url;

  @override
  State<_LeaveDialog> createState() => _LeaveDialogState();
}

class _LeaveDialogState extends State<_LeaveDialog> {
  bool _noAsk = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('You are leaving DIU Pulse'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('This video opens ${LinkRules.hostOf(widget.url)} in another app.'),
            const SizedBox(height: 8),
            Text(widget.url, style: Theme.of(context).textTheme.bodySmall),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _noAsk,
              onChanged: (v) => setState(() => _noAsk = v ?? false),
              title: const Text("Don't ask again for video links"),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _noAsk), child: const Text('Open')),
        ],
      );
}

/// Full screen with rotation while the player is open (CR-10.5.2).
mixin _FullScreen<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Widget frame(BuildContext context, Widget player) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: player),
              Positioned(
                left: 4,
                top: 4,
                child: IconButton(
                  tooltip: 'Close video',
                  style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  icon: const Icon(LucideIcons.x, color: Colors.white),
                  onPressed: () => Navigator.pop(context, true),
                ),
              ),
            ],
          ),
        ),
      );
}

/// Platform players (YouTube privacy-enhanced mode, Vimeo, Facebook,
/// Instagram, TikTok, Google Drive, Dailymotion, Streamable).
class _EmbedPlayerScreen extends StatefulWidget {
  const _EmbedPlayerScreen({required this.embedUrl, required this.target});

  final String embedUrl;
  final VideoTarget target;

  @override
  State<_EmbedPlayerScreen> createState() => _EmbedPlayerScreenState();
}

class _EmbedPlayerScreenState extends State<_EmbedPlayerScreen> with _FullScreen {
  late final WebViewController _web;
  Timer? _limit;
  bool _started = false;
  bool _loading = true;

  bool get _youtube => widget.target.platform == 'YouTube';

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('Pulse', onMessageReceived: (m) {
        if (m.message == 'playing') _start();
        if (m.message.startsWith('error')) _fail();
      })
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
          // Other platforms give no signal: a loaded player counts as started.
          if (!_youtube) _start();
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? false) _fail();
        },
        // Links inside the player (e.g. "Watch on YouTube") open outside.
        onNavigationRequest: (r) {
          final host = LinkRules.hostOf(r.url);
          final own = host.isEmpty ||
              const ['youtube-nocookie.com', 'youtube.com', 'player.vimeo.com', 'vimeo.com', 'facebook.com',
                      'instagram.com', 'tiktok.com', 'drive.google.com', 'dailymotion.com', 'geo.dailymotion.com',
                      'streamable.com', 'about:blank']
                  .any((h) => host == h || host.endsWith('.$h'));
          return own || !r.isMainFrame ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
      ));
    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      // ▶ was tapped already; the platform's own button is not needed.
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    if (_youtube && widget.target.id != null) {
      _web.loadHtmlString(_youtubePage(widget.target.id!), baseUrl: 'https://www.youtube-nocookie.com');
    } else {
      _web.loadRequest(Uri.parse(widget.embedUrl));
    }
    _limit = Timer(VideoPlayback.startLimit, () {
      if (!_started) _fail();
    });
  }

  /// The IFrame API reports "playing" and errors (embedding turned off,
  /// private video), so the app can open the video outside instead.
  static String _youtubePage(String id) => '''
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;height:100%;background:#000}#p{width:100%;height:100%}</style></head>
<body><div id="p"></div><script src="https://www.youtube.com/iframe_api"></script><script>
function onYouTubeIframeAPIReady(){new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:${jsonEncode(id)},
playerVars:{autoplay:1,playsinline:1,rel:0,modestbranding:1},
events:{onStateChange:function(e){if(e.data===1)Pulse.postMessage('playing');},
onError:function(e){Pulse.postMessage('error:'+e.data);}}});}
</script></body></html>''';

  void _start() {
    _started = true;
    _limit?.cancel();
  }

  void _fail() {
    _limit?.cancel();
    if (mounted && !_started) Navigator.pop(context, false);
  }

  @override
  void dispose() {
    _limit?.cancel();
    // Leaving the screen stops the sound (CR-10.5.2).
    _web.loadRequest(Uri.parse('about:blank'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => frame(
        context,
        Stack(children: [
          WebViewWidget(controller: _web),
          if (_loading) const Center(child: CircularProgressIndicator(color: Colors.white)),
        ]),
      );
}

/// Links to video files (.mp4, .webm, .mov).
class _FilePlayerScreen extends StatefulWidget {
  const _FilePlayerScreen({required this.url});

  final String url;

  @override
  State<_FilePlayerScreen> createState() => _FilePlayerScreenState();
}

class _FilePlayerScreenState extends State<_FilePlayerScreen> with _FullScreen {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _c.initialize().timeout(VideoPlayback.startLimit).then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
    }).catchError((Object _) {
      if (mounted) Navigator.pop(context, false);
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => frame(
        context,
        !_ready
            ? const Center(child: CircularProgressIndicator(color: Colors.white))
            : GestureDetector(
                onTap: () => _c.value.isPlaying ? _c.pause() : _c.play(),
                child: Stack(alignment: Alignment.bottomCenter, children: [
                  Center(child: AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c))),
                  VideoProgressIndicator(_c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
                  if (!_c.value.isPlaying)
                    const Center(child: Icon(LucideIcons.play, color: Colors.white70, size: 72)),
                ]),
              ),
      );
}
