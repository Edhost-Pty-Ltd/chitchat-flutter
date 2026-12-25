import 'dart:io';
import 'dart:isolate';

import 'package:image/image.dart' as img;

/// Photo compression in pure Dart (package:image), for Windows and Linux
/// where flutter_image_compress has no native code: long edge at most
/// [maxEdge] px, JPEG [quality]. Runs in a background isolate. Null when the
/// file is not an image this can read (the caller then sends the original).
Future<File?> compressInDart(File source, String target, {int maxEdge = 1600, int quality = 80}) async {
  final src = source.path;
  final ok = await Isolate.run(() {
    final bytes = File(src).readAsBytesSync();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return false;
    // Camera photos carry their rotation in EXIF.
    var image = img.bakeOrientation(decoded);
    final longEdge = image.width > image.height ? image.width : image.height;
    if (longEdge > maxEdge) {
      image = image.width >= image.height
          ? img.copyResize(image, width: maxEdge, interpolation: img.Interpolation.average)
          : img.copyResize(image, height: maxEdge, interpolation: img.Interpolation.average);
    }
    File(target).writeAsBytesSync(img.encodeJpg(image, quality: quality));
    return true;
  });
  return ok ? File(target) : null;
}
