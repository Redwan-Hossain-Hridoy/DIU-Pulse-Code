import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';

import '../widgets/common.dart';
import 'photo_processor.dart';

/// CR-08.5.4 – saves an event photo to Pictures/DIU Pulse as JPEG (converted
/// from WebP so every gallery app opens it). The stored 1920 px version is
/// saved, never the original upload (CR-08.5.7).
class PhotoSaver {
  PhotoSaver._();

  static const album = 'DIU Pulse';
  static const _system = MethodChannel('diu_pulse/system');

  /// "Event title_3" without characters file systems refuse.
  static String fileName(String title, int number) {
    final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final short = clean.length > 60 ? clean.substring(0, 60).trim() : clean;
    return '${short.isEmpty ? 'DIU Pulse' : short}_$number';
  }

  /// [load] returns the stored photo's bytes (any format the phone reads).
  static Future<void> save(
    BuildContext context, {
    required Future<Uint8List> Function() load,
    required String eventTitle,
    required int number,
    required bool online,
  }) async {
    if (!online) {
      showSnack(context, 'Connect to the internet to download', error: true);
      return;
    }
    try {
      // CR-08.5.5: Android 10+ needs no permission; Android 7–9 is asked
      // once, at the first download, with an explanation.
      if (!await Gal.hasAccess(toAlbum: true)) {
        if (!context.mounted) return;
        final go = await confirmDialog(
          context,
          title: 'Allow saving photos?',
          message: 'To save photos to Pictures/$album, this phone asks for storage access once.',
          confirmLabel: 'Continue',
        );
        if (!go) return;
        if (!await Gal.requestAccess(toAlbum: true)) {
          if (context.mounted) {
            showSnack(context, 'Allow storage access to save photos',
                error: true, actionLabel: 'Settings', onAction: openAppSettings);
          }
          return;
        }
      }
      final bytes = await load();
      final (w, h) = await PhotoProcessor.dimensions(bytes);
      final jpeg = await FlutterImageCompress.compressWithList(
        bytes,
        format: CompressFormat.jpeg,
        quality: 92,
        // The stored size: never scaled.
        minWidth: w,
        minHeight: h,
        keepExif: false,
      );
      await Gal.putImageBytes(jpeg, album: album, name: fileName(eventTitle, number));
      if (context.mounted) {
        showSnack(context, 'Saved to Pictures/$album', success: true, actionLabel: 'Open', onAction: Gal.open);
      }
    } on GalException catch (e) {
      if (!context.mounted) return;
      if (e.type == GalExceptionType.accessDenied) {
        showSnack(context, 'Allow storage access to save photos',
            error: true, actionLabel: 'Settings', onAction: openAppSettings);
      } else {
        showSnack(context, "Couldn't save the photo. Check the free space on your phone.", error: true);
      }
    } on SocketException {
      if (context.mounted) showSnack(context, 'Connect to the internet to download', error: true);
    } catch (_) {
      if (context.mounted) showSnack(context, "Couldn't save the photo. Try again.", error: true);
    }
  }

  /// Opens this app's page in the phone's settings.
  static Future<void> openAppSettings() async {
    try {
      await _system.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }

  /// Downloads a public address (photos come from the app's own storage).
  static Future<Uint8List> download(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw const SocketException('download failed');
      final b = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        b.add(chunk);
        if (b.length > 25 * 1024 * 1024) throw const SocketException('too large');
      }
      return b.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
