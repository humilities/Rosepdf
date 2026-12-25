import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Normalized `[0.0, 1.0]` ink bounding box of a PDF page after trimming blank margins.
class AutoCropBounds {
  const AutoCropBounds({
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
  });

  final double left;
  final double right;
  final double top;
  final double bottom;

  double get contentWidth => (right - left).clamp(0.45, 1.0);
  double get centerX => ((left + right) * 0.5).clamp(0.25, 0.75);

  /// Safe zoom boost factor to make non-blank text fill ~95% of viewport width.
  double get zoomBoost => (0.95 / contentWidth).clamp(1.0, 1.65);

  static const fullPage = AutoCropBounds(
    left: 0.0,
    right: 1.0,
    top: 0.0,
    bottom: 1.0,
  );
}

/// Fast pure-Dart RGBA ink-bounds scanner (runs in < 2ms on a ~160px thumbnail).
AutoCropBounds analyzeRgbaInkBounds(
  Uint8List rgbaBytes,
  int width,
  int height, {
  int luminanceThreshold = 240,
  double breathingPadding = 0.025,
}) {
  if (width <= 0 || height <= 0 || rgbaBytes.length < width * height * 4) {
    return AutoCropBounds.fullPage;
  }

  var minX = width;
  var maxX = -1;
  var minY = height;
  var maxY = -1;

  for (var y = 0; y < height; y++) {
    final rowOff = y * width * 4;
    for (var x = 0; x < width; x++) {
      final idx = rowOff + x * 4;
      final a = rgbaBytes[idx + 3];
      if (a < 16) continue;
      final r = rgbaBytes[idx];
      final g = rgbaBytes[idx + 1];
      final b = rgbaBytes[idx + 2];
      // Fast Rec.601 integer luma
      final lum = (r * 77 + g * 150 + b * 29) >> 8;
      if (lum < luminanceThreshold) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }

  if (maxX <= minX || maxY <= minY) {
    return AutoCropBounds.fullPage;
  }

  final left = ((minX / width) - breathingPadding).clamp(0.0, 0.35);
  final right = (((maxX + 1) / width) + breathingPadding).clamp(0.65, 1.0);
  final top = ((minY / height) - breathingPadding).clamp(0.0, 0.35);
  final bottom = (((maxY + 1) / height) + breathingPadding).clamp(0.65, 1.0);

  if (right - left < 0.35) {
    return AutoCropBounds.fullPage;
  }

  return AutoCropBounds(left: left, right: right, top: top, bottom: bottom);
}

/// Asynchronous per-page PDFium auto-crop analyzer with in-memory memoization.
class PdfAutoCropCache {
  final Map<int, AutoCropBounds> _cache = {};

  void clear() => _cache.clear();

  Future<AutoCropBounds> analyzePage(PdfDocument doc, int pageNumber) async {
    final cached = _cache[pageNumber];
    if (cached != null) return cached;

    final idx = (pageNumber - 1).clamp(0, doc.pages.length - 1);
    final page = doc.pages[idx];
    const targetW = 160;
    final targetH = ((page.height / page.width) * targetW).round().clamp(
      64,
      360,
    );

    try {
      final rendered = await page.render(
        x: 0,
        y: 0,
        width: targetW,
        height: targetH,
        fullWidth: targetW.toDouble(),
        fullHeight: targetH.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (rendered == null) return AutoCropBounds.fullPage;
      final bounds = analyzeRgbaInkBounds(
        rendered.pixels,
        rendered.width,
        rendered.height,
      );
      rendered.dispose();
      _cache[pageNumber] = bounds;
      return bounds;
    } catch (_) {
      return AutoCropBounds.fullPage;
    }
  }
}
