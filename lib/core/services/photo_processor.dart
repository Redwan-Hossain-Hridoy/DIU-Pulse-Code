import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

import '../config/app_constants.dart';
import '../errors/app_exception.dart';

/// The two files uploaded for each picked photo (spec 7.2).
class ProcessedPhoto {
  const ProcessedPhoto({
    required this.full,
    required this.thumb,
    required this.width,
    required this.height,
  });

  final Uint8List full; // longest side 1920 px, WebP ~80
  final Uint8List thumb; // longest side 480 px, WebP ~70
  final int width;
  final int height;
}

/// Resizes and compresses photos on the phone before upload, so a 5 MB
/// camera photo becomes roughly 300–800 KB plus a 30–60 KB thumbnail.
class PhotoProcessor {
  PhotoProcessor._();

  /// CR-08.1.4 – "This photo is 17.2 MB. Choose one up to 15 MB."
  static String tooBigMessage(int bytes, int maxMb) =>
      'This photo is ${(bytes / 1024 / 1024).toStringAsFixed(1)} MB. Choose one up to $maxMb MB.';

  static Future<ProcessedPhoto> process(String path, {int maxMb = AppRules.maxPhotoMb}) async {
    final file = File(path);
    final size = await file.length();
    if (size > maxMb * 1024 * 1024) throw AppException(tooBigMessage(size, maxMb));
    var bytes = await file.readAsBytes();
    final (w, h, readable) = await _readable(bytes);
    bytes = readable;
    final full = await _resize(bytes, w, h, AppRules.fullImageMaxSide, AppRules.fullImageQuality);
    final thumb = await _resize(bytes, w, h, AppRules.thumbImageMaxSide, AppRules.thumbImageQuality);
    final scale = AppRules.fullImageMaxSide / (w > h ? w : h);
    final outW = scale < 1 ? (w * scale).round() : w;
    final outH = scale < 1 ? (h * scale).round() : h;
    return ProcessedPhoto(full: full, thumb: thumb, width: outW, height: outH);
  }

  /// CR-10.3.2 / CR-10.3.3 – a video cover: 960 px WebP of at most 100 KB.
  static Future<Uint8List> processCover(Uint8List source) async {
    final (w, h, bytes) = await _readable(source);
    for (final q in const [80, 70, 60, 50, 40, 30]) {
      final out = await _resize(bytes, w, h, 960, q);
      if (out.length <= 100 * 1024) return out;
    }
    final smaller = await _resize(bytes, w, h, 720, 30);
    if (smaller.length > 100 * 1024) throw const AppException('This picture could not be made small enough. Try another one.');
    return smaller;
  }

  /// CR-03.5.4.3 – an organizer logo: the centre square of the picture,
  /// 512 × 512 WebP of at most 200 KB.
  /// [crop] is the square the person chose on the crop screen, in the
  /// picture's own pixels (null: the centre square).
  static Future<Uint8List> processLogo(Uint8List source, {ui.Rect? crop}) async {
    final (w, h, bytes) = await _readable(source);
    final side = w < h ? w : h;
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final sx = image.width / w, sy = image.height / h;
    final src = crop == null
        ? ui.Rect.fromLTWH((image.width - side * sx) / 2, (image.height - side * sy) / 2, side * sx, side * sy)
        : ui.Rect.fromLTRB(crop.left * sx, crop.top * sy, crop.right * sx, crop.bottom * sy)
            .intersect(ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()));
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      image,
      src,
      const ui.Rect.fromLTWH(0, 0, 512, 512),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final square = await recorder.endRecording().toImage(512, 512);
    final png = (await square.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    image.dispose();
    square.dispose();
    codec.dispose();
    for (final q in const [85, 75, 65, 55, 45, 35]) {
      final out = await FlutterImageCompress.compressWithList(png,
          minWidth: 512, minHeight: 512, quality: q, format: CompressFormat.webp);
      if (out.isNotEmpty && out.length <= 200 * 1024) return out;
    }
    throw const AppException('This picture could not be made small enough. Try another one.');
  }

  /// Width, height and bytes the phone can decode. HEIC/HEIF photos are
  /// first converted where the phone can read them (CR-08.1.5).
  static Future<(int, int, Uint8List)> _readable(Uint8List bytes) async {
    try {
      final (w, h) = await dimensions(bytes);
      return (w, h, bytes);
    } on AppException {
      Uint8List? jpeg;
      try {
        jpeg = await FlutterImageCompress.compressWithList(bytes, format: CompressFormat.jpeg, quality: 95);
      } catch (_) {
        jpeg = null;
      }
      if (jpeg == null || jpeg.isEmpty) rethrow;
      final (w, h) = await dimensions(jpeg);
      return (w, h, jpeg);
    }
  }

  /// Reads the size from the file header without decoding the whole image.
  static Future<(int, int)> dimensions(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final result = (descriptor.width, descriptor.height);
      descriptor.dispose();
      buffer.dispose();
      return result;
    } catch (_) {
      throw const AppException('This file is not a supported photo. Use JPG, PNG, WebP or HEIC.');
    }
  }

  static Future<Uint8List> _resize(Uint8List bytes, int w, int h, int maxSide, int quality) async {
    // flutter_image_compress scales so that the result is at least
    // minWidth × minHeight; asking for the scaled size of both sides keeps
    // the longest side at [maxSide].
    final longest = w > h ? w : h;
    final scale = longest > maxSide ? maxSide / longest : 1.0;
    final targetW = (w * scale).round().clamp(1, 100000);
    final targetH = (h * scale).round().clamp(1, 100000);
    final out = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: targetW,
      minHeight: targetH,
      quality: quality,
      format: CompressFormat.webp,
      keepExif: false,
    );
    if (out.isEmpty) throw const AppException('This photo could not be processed. Try another one.');
    return out;
  }
}
