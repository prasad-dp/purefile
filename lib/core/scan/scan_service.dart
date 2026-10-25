import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'scan_processing.dart';
export 'scan_processing.dart'
    show ScanFilter, QuadPoint, QuadCorners, detectDocumentQuad, warpQuad;

/// One processed scan page: encoded JPEG bytes + pixel dimensions.
final class ScanPage {
  const ScanPage({required this.bytes, required this.width, required this.height});
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Processes one captured/imported photo into a scanner-style page:
/// 1. decode + EXIF orientation bake (phone photos render sideways otherwise)
/// 2. downscale so the longest side is [maxSide] (memory + speed bound)
/// 3. best-effort auto-crop: detect the document quad and perspective-warp it
///    to a rectangle; when detection is not confident the full frame is kept
/// 4. filter theme (enhanced clean, original, grayscale, monochrome)
/// 5. JPEG encode at [quality]
///
/// Pure CPU — safe to run inside `Isolate.run` from the capture UI.
ScanPage processScanPage(
  Uint8List bytes, {
  bool autoCrop = true,
  int maxSide = 2200,
  int quality = 90,
  ScanFilter filter = ScanFilter.enhanced,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    // image-4.9 throws RangeError/FormatException on some malformed inputs
    // (e.g. 0-byte files) instead of returning null — normalize to our error.
    throw const ScanPageException('not a readable image');
  }
  if (decoded == null) {
    throw const ScanPageException('not a readable image');
  }
  img.Image image = img.bakeOrientation(decoded);

  final longest = image.width > image.height ? image.width : image.height;
  if (longest > maxSide) {
    final scale = maxSide / longest;
    image = img.copyResize(
      image,
      width: (image.width * scale).round(),
      height: (image.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }

  if (autoCrop) {
    try {
      final quad = detectDocumentQuad(image);
      if (quad != null) {
        final topW = _edgeLength(quad.tl, quad.tr);
        final bottomW = _edgeLength(quad.bl, quad.br);
        final w = math.max(topW, bottomW);

        final leftH = _edgeLength(quad.tl, quad.bl);
        final rightH = _edgeLength(quad.tr, quad.br);
        final h = math.max(leftH, rightH);
        // Guard against degenerate detections (thin slivers, single points).
        if (w >= 24 && h >= 24) {
          image = warpQuad(image, quad, w.round(), h.round());
        }
      }
    } on FormatException {
      // Degenerate homography — keep the uncropped frame.
    }
  }

  image = applyFilterToImage(image, filter);

  final jpeg = img.encodeJpg(image, quality: quality);
  return ScanPage(
    bytes: Uint8List.fromList(jpeg),
    width: image.width,
    height: image.height,
  );
}

/// Applies a filter preset to an in-memory image.
img.Image applyFilterToImage(img.Image image, ScanFilter filter) {
  return switch (filter) {
    ScanFilter.enhanced => enhanceDocument(image, preserveColor: true),
    ScanFilter.original => image,
    ScanFilter.grayscale => enhanceDocument(image, preserveColor: false),
    ScanFilter.monochrome => applyMonochrome(image),
    ScanFilter.whiteboard => enhanceWhiteboard(image),
  };
}

/// Manually perspective-crops and warps an uncropped raw image to the specified quadrilateral.
ScanPage cropAndWarpScanPage(
  Uint8List rawBytes,
  QuadCorners quad, {
  ScanFilter filter = ScanFilter.enhanced,
  int quality = 90,
  int maxSide = 2200,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(rawBytes);
  } catch (_) {
    throw const ScanPageException('not a readable image');
  }
  if (decoded == null) throw const ScanPageException('not a readable image');
  img.Image image = img.bakeOrientation(decoded);

  final longest = image.width > image.height ? image.width : image.height;
  var scale = 1.0;
  if (longest > maxSide) {
    scale = maxSide / longest;
    image = img.copyResize(
      image,
      width: (image.width * scale).round(),
      height: (image.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }

  // Scale the quad coordinates if image was downscaled
  final scaledQuad = QuadCorners(
    QuadPoint(quad.tl.x * scale, quad.tl.y * scale),
    QuadPoint(quad.tr.x * scale, quad.tr.y * scale),
    QuadPoint(quad.br.x * scale, quad.br.y * scale),
    QuadPoint(quad.bl.x * scale, quad.bl.y * scale),
  );

  final topW = _edgeLength(scaledQuad.tl, scaledQuad.tr);
  final bottomW = _edgeLength(scaledQuad.bl, scaledQuad.br);
  final w = math.max(topW, bottomW).clamp(24.0, 8192.0);

  final leftH = _edgeLength(scaledQuad.tl, scaledQuad.bl);
  final rightH = _edgeLength(scaledQuad.tr, scaledQuad.br);
  final h = math.max(leftH, rightH).clamp(24.0, 8192.0);

  try {
    image = warpQuad(image, scaledQuad, w.round(), h.round());
  } catch (_) {
    // If homography is degenerate, proceed with unwarped image
  }

  image = applyFilterToImage(image, filter);

  final jpeg = img.encodeJpg(image, quality: quality);
  return ScanPage(
    bytes: Uint8List.fromList(jpeg),
    width: image.width,
    height: image.height,
  );
}

/// Rotates a scan page by 90, 180, or 270 degrees.
ScanPage rotateScanPage(Uint8List bytes, int degrees, {int quality = 90}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const ScanPageException('not a readable image');
  }
  if (decoded == null) throw const ScanPageException('not a readable image');
  final rotated = img.copyRotate(decoded, angle: degrees);
  final jpeg = img.encodeJpg(rotated, quality: quality);
  return ScanPage(
    bytes: Uint8List.fromList(jpeg),
    width: rotated.width,
    height: rotated.height,
  );
}

/// Erases unwanted artifacts (creases, stains, redact sensitive info) by painting
/// white/paper-colored circles onto the page (Adobe Scan Clean-Up style).
ScanPage cleanupScanPage(
  Uint8List bytes,
  List<({double x, double y, double radius})> points, {
  int quality = 90,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const ScanPageException('not a readable image');
  }
  if (decoded == null) throw const ScanPageException('not a readable image');
  final out = img.Image.from(decoded);
  final white = img.ColorRgb8(255, 255, 255);

  for (final pt in points) {
    final cx = pt.x.round();
    final cy = pt.y.round();
    final r = pt.radius.round();
    final r2 = r * r;
    for (var dy = -r; dy <= r; dy++) {
      final y = cy + dy;
      if (y < 0 || y >= out.height) continue;
      for (var dx = -r; dx <= r; dx++) {
        if (dx * dx + dy * dy <= r2) {
          final x = cx + dx;
          if (x >= 0 && x < out.width) {
            out.setPixelRgba(x, y, white.r, white.g, white.b, 255);
          }
        }
      }
    }
  }

  final jpeg = img.encodeJpg(out, quality: quality);
  return ScanPage(
    bytes: Uint8List.fromList(jpeg),
    width: out.width,
    height: out.height,
  );
}

double _edgeLength(QuadPoint a, QuadPoint b) {
  final dx = a.x - b.x;
  final dy = a.y - b.y;
  return math.sqrt(dx * dx + dy * dy);
}

/// Helper to decode image and detect document quadrilateral from raw bytes.
QuadCorners? detectDocumentQuadFromBytes(Uint8List rawBytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(rawBytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  return detectDocumentQuad(img.bakeOrientation(decoded));
}

/// Stitches two processed ID card sides (front + back) into a single page.
ScanPage stitchIdCardPages({
  required Uint8List frontBytes,
  required Uint8List backBytes,
  int quality = 90,
}) {
  final frontImg = img.decodeImage(frontBytes);
  final backImg = img.decodeImage(backBytes);
  if (frontImg == null || backImg == null) {
    throw const ScanPageException('Failed to decode ID card images for stitching');
  }
  final stitched = stitchIdCardSides(front: frontImg, back: backImg);
  final jpeg = img.encodeJpg(stitched, quality: quality);
  return ScanPage(
    bytes: Uint8List.fromList(jpeg),
    width: stitched.width,
    height: stitched.height,
  );
}

/// Thrown for unreadable page images (typed at the UI layer).
class ScanPageException implements Exception {
  const ScanPageException(this.message);
  final String message;
  @override
  String toString() => 'ScanPageException: $message';
}

/// A capture session: processed pages accumulate as JPEG files in a temp dir
/// until the user presses Done (paths flow into the Images→PDF pipeline).
class ScanSession {
  ScanSession(this.dir) {
    Directory(dir).createSync(recursive: true);
  }

  final String dir;
  final List<String> pagePaths = [];

  /// Saves page bytes as `page_NN.jpg` (1-based, stable ordering) and returns
  /// the path. Existing pages are never overwritten.
  String addPage(Uint8List jpegBytes) {
    final n = pagePaths.length + 1;
    final path =
        '$dir${Platform.pathSeparator}page_${n.toString().padLeft(2, '0')}.jpg';
    File(path).writeAsBytesSync(jpegBytes, flush: true);
    pagePaths.add(path);
    return path;
  }

  /// Removes a page from disk and the ordered list.
  void removePage(String path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    pagePaths.remove(path);
  }

  void discard() {
    final d = Directory(dir);
    if (d.existsSync()) d.deleteSync(recursive: true);
    pagePaths.clear();
  }
}
