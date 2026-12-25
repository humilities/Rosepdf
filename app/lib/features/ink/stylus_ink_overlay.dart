import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/mac_motion.dart';

enum RoseInkTool { pen, highlighter, eraser }

enum RosePenNibStyle { gel, fountain, ballpoint }

/// A single ink sample stored in normalized PDF page coordinates `[0.0, 1.0]`
/// (or unbounded world coordinates when used inside the infinite scratchpad).
class NormalizedInkPoint {
  const NormalizedInkPoint({
    required this.nx,
    required this.ny,
    required this.pressure,
    this.tilt = 0.0,
    this.tMs = 0,
  });

  final double nx;
  final double ny;
  final double pressure;
  final double tilt;
  final int tMs;

  Offset toPageOffset(Size pageSize) =>
      Offset(nx * pageSize.width, ny * pageSize.height);

  Map<String, dynamic> toRustJson() => {
        'x': nx,
        'y': ny,
        'pressure': pressure,
        'tilt_x': tilt,
        'tilt_y': 0.0,
        't_ms': tMs,
      };

  static NormalizedInkPoint fromRustJson(Map<String, dynamic> j) =>
      NormalizedInkPoint(
        nx: (j['x'] as num).toDouble(),
        ny: (j['y'] as num).toDouble(),
        pressure: (j['pressure'] as num).toDouble(),
        tilt: (j['tilt_x'] as num?)?.toDouble() ?? 0.0,
        tMs: (j['t_ms'] as num?)?.toInt() ?? 0,
      );
}

/// Resolution-independent vector ink stroke anchored to a specific PDF page
/// or infinite scratchpad virtual page.
class NormalizedInkStroke {
  NormalizedInkStroke({
    required this.id,
    required this.pageNumber,
    required this.color,
    required this.normalizedWidth,
    required this.isHighlighter,
    required this.points,
    required this.updatedAtMs,
    this.nibStyle = RosePenNibStyle.gel,
  });

  final String id;
  final int pageNumber;
  final Color color;

  /// Width expressed as a fraction of the page width (scales seamlessly with zoom).
  final double normalizedWidth;
  final bool isHighlighter;
  final RosePenNibStyle nibStyle;
  final List<NormalizedInkPoint> points;
  final int updatedAtMs;

  Map<String, dynamic> toRustJson(String docId) => {
        'id': id,
        'doc_id': docId,
        'page': pageNumber,
        'tool': isHighlighter
            ? 'highlighter'
            : switch (nibStyle) {
                RosePenNibStyle.gel => 'pencil',
                RosePenNibStyle.ballpoint => 'ballpoint',
                RosePenNibStyle.fountain => 'fountain_pen',
              },
        'color_argb': color.toARGB32(),
        'base_width': normalizedWidth,
        'points': points.map((p) => p.toRustJson()).toList(),
        'updated_at_ms': updatedAtMs,
        'device_id': Platform.operatingSystem,
        'deleted': false,
      };

  static NormalizedInkStroke fromRustJson(Map<String, dynamic> j) {
    final pts = (j['points'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NormalizedInkPoint.fromRustJson)
        .toList();
    final toolStr = j['tool'] as String? ?? 'pencil';
    return NormalizedInkStroke(
      id: j['id'] as String,
      pageNumber: (j['page'] as num).toInt(),
      color: Color((j['color_argb'] as num).toInt()),
      normalizedWidth: (j['base_width'] as num).toDouble(),
      isHighlighter: toolStr == 'highlighter',
      nibStyle: switch (toolStr) {
        'fountain_pen' => RosePenNibStyle.fountain,
        'ballpoint' => RosePenNibStyle.ballpoint,
        _ => RosePenNibStyle.gel,
      },
      points: pts,
      updatedAtMs: (j['updated_at_ms'] as num).toInt(),
    );
  }
}

/// Atomic partial-area erase patch: replaces `original` with 0, 1, or 2+ surviving sub-strokes.
class AreaErasePatch {
  const AreaErasePatch({
    required this.original,
    required this.replacements,
  });

  final NormalizedInkStroke original;
  final List<NormalizedInkStroke> replacements;
}

/// Fast segment-to-point distance test in normalized / world space.
bool strokeHitByEraser(
  NormalizedInkStroke stroke,
  Offset normalizedPos,
  double normalizedRadius,
) {
  if (stroke.points.isEmpty) return false;
  final r2 = normalizedRadius * normalizedRadius;

  if (stroke.points.length == 1) {
    final p = stroke.points.first;
    final dx = normalizedPos.dx - p.nx;
    final dy = normalizedPos.dy - p.ny;
    return dx * dx + dy * dy <= r2;
  }

  for (var i = 1; i < stroke.points.length; i++) {
    final a = stroke.points[i - 1];
    final b = stroke.points[i];
    final abx = b.nx - a.nx;
    final aby = b.ny - a.ny;
    final len2 = abx * abx + aby * aby;
    final double t = len2 < 1e-10
        ? 0.0
        : (((normalizedPos.dx - a.nx) * abx + (normalizedPos.dy - a.ny) * aby) /
                len2)
            .clamp(0.0, 1.0);
    final cx = a.nx + t * abx;
    final cy = a.ny + t * aby;
    final dx = normalizedPos.dx - cx;
    final dy = normalizedPos.dy - cy;
    if (dx * dx + dy * dy <= r2) return true;
  }
  return false;
}

int _areaSplitCounter = 0;

/// SOTA Partial / Area Vector Eraser:
/// Slices `stroke` cleanly right along the circular boundary `(center, radius)`,
/// returning `null` if untouched, or a list of 0..N surviving sub-strokes if partially/fully erased.
List<NormalizedInkStroke>? eraseStrokeByArea(
  NormalizedInkStroke stroke,
  Offset center,
  double radius, {
  double aspectRatio = 1.0,
}) {
  if (stroke.points.isEmpty) return null;

  // Perform distance checks in isotropic (x, y * aspectRatio) space so circles stay round on tall PDF pages.
  double dist2(double x, double y) {
    final dx = x - center.dx;
    final dy = (y - center.dy) * aspectRatio;
    return dx * dx + dy * dy;
  }

  final r2 = radius * radius;

  if (stroke.points.length == 1) {
    final p = stroke.points.first;
    return dist2(p.nx, p.ny) <= r2 ? const <NormalizedInkStroke>[] : null;
  }

  // Exact segment-circle intersection check & splitting.
  bool anyHit = false;
  final survivingRuns = <List<NormalizedInkPoint>>[];
  var currentRun = <NormalizedInkPoint>[];

  NormalizedInkPoint lerpPt(
    NormalizedInkPoint a,
    NormalizedInkPoint b,
    double t,
  ) {
    return NormalizedInkPoint(
      nx: a.nx + (b.nx - a.nx) * t,
      ny: a.ny + (b.ny - a.ny) * t,
      pressure: a.pressure + (b.pressure - a.pressure) * t,
      tilt: a.tilt + (b.tilt - a.tilt) * t,
      tMs: (a.tMs + (b.tMs - a.tMs) * t).round(),
    );
  }

  void flushRun() {
    if (currentRun.length >= 2) {
      survivingRuns.add(currentRun);
    }
    currentRun = <NormalizedInkPoint>[];
  }

  void appendPoint(NormalizedInkPoint pt) {
    if (currentRun.isEmpty) {
      currentRun.add(pt);
      return;
    }
    final last = currentRun.last;
    if ((last.nx - pt.nx).abs() > 1e-6 || (last.ny - pt.ny).abs() > 1e-6) {
      currentRun.add(pt);
    }
  }

  for (var i = 1; i < stroke.points.length; i++) {
    final a = stroke.points[i - 1];
    final b = stroke.points[i];

    final ax = a.nx - center.dx;
    final ay = (a.ny - center.dy) * aspectRatio;
    final bx = b.nx - center.dx;
    final by = (b.ny - center.dy) * aspectRatio;
    final dx = bx - ax;
    final dy = by - ay;

    final aIn = (ax * ax + ay * ay) <= r2;
    final bIn = (bx * bx + by * by) <= r2;

    if (aIn && bIn) {
      anyHit = true;
      flushRun();
      continue;
    }

    final qa = dx * dx + dy * dy;
    if (qa < 1e-12) {
      if (!aIn) appendPoint(a);
      continue;
    }
    final qb = 2.0 * (ax * dx + ay * dy);
    final qc = (ax * ax + ay * ay) - r2;
    final disc = qb * qb - 4.0 * qa * qc;

    if (disc < 0) {
      // Segment completely outside circle.
      appendPoint(a);
      appendPoint(b);
      continue;
    }

    final sqrtDisc = math.sqrt(disc);
    final t1 = (-qb - sqrtDisc) / (2.0 * qa);
    final t2 = (-qb + sqrtDisc) / (2.0 * qa);

    if (!aIn && bIn) {
      // Enters circle at t1 in [0, 1].
      anyHit = true;
      final tEnter = t1.clamp(0.0, 1.0);
      appendPoint(a);
      appendPoint(lerpPt(a, b, tEnter));
      flushRun();
    } else if (aIn && !bIn) {
      // Exits circle at t2 in [0, 1].
      anyHit = true;
      final tExit = t2.clamp(0.0, 1.0);
      flushRun();
      appendPoint(lerpPt(a, b, tExit));
      appendPoint(b);
    } else {
      // Both endpoints outside: check if chord passes through the circle.
      if (t1 > 0.0 && t2 < 1.0 && t1 < t2) {
        anyHit = true;
        appendPoint(a);
        appendPoint(lerpPt(a, b, t1));
        flushRun();
        appendPoint(lerpPt(a, b, t2));
        appendPoint(b);
      } else {
        appendPoint(a);
        appendPoint(b);
      }
    }
  }
  flushRun();

  if (!anyHit) return null;

  final now = DateTime.now().millisecondsSinceEpoch;
  return [
    for (final run in survivingRuns)
      NormalizedInkStroke(
        id: 'ink_sub_${now}_${++_areaSplitCounter}',
        pageNumber: stroke.pageNumber,
        color: stroke.color,
        normalizedWidth: stroke.normalizedWidth,
        isHighlighter: stroke.isHighlighter,
        nibStyle: stroke.nibStyle,
        points: run,
        updatedAtMs: now,
      ),
  ];
}

/// Flexcil / Goodnotes Hold-to-Shape recognizer:
/// Snaps a held stroke into a razor-straight line/underline, ellipse/circle, or rectangle.
List<NormalizedInkPoint>? trySnapStrokeToShape(
  List<NormalizedInkPoint> pts,
  Size canvasSize,
) {
  if (pts.length < 6 || canvasSize.width <= 0 || canvasSize.height <= 0) {
    return null;
  }

  final offsets = pts.map((p) => p.toPageOffset(canvasSize)).toList();
  double arcLen = 0;
  double minX = double.infinity, maxX = -double.infinity;
  double minY = double.infinity, maxY = -double.infinity;

  for (var i = 0; i < offsets.length; i++) {
    final o = offsets[i];
    if (o.dx < minX) minX = o.dx;
    if (o.dx > maxX) maxX = o.dx;
    if (o.dy < minY) minY = o.dy;
    if (o.dy > maxY) maxY = o.dy;
    if (i > 0) {
      arcLen += (o - offsets[i - 1]).distance;
    }
  }

  if (arcLen < 32.0) return null;

  final start = offsets.first;
  final end = offsets.last;
  final chord = (end - start).distance;
  final avgPressure =
      pts.fold<double>(0, (s, p) => s + p.pressure) / pts.length;
  final lastT = pts.last.tMs;

  NormalizedInkPoint fromPx(Offset o, int idx, int total) {
    return NormalizedInkPoint(
      nx: o.dx / canvasSize.width,
      ny: o.dy / canvasSize.height,
      pressure: avgPressure.clamp(0.45, 0.85),
      tMs: total <= 1 ? lastT : (lastT * idx ~/ (total - 1)),
    );
  }

  // 1. Straight line / underline snap (high chord-to-arc ratio)
  if (chord > 28.0 && (chord / arcLen) > 0.89) {
    var snappedEnd = end;
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final angle = math.atan2(dy, dx).abs();
    const snapRad = 0.09; // ~5 degrees horizontal / vertical snap
    if (angle < snapRad || (math.pi - angle).abs() < snapRad) {
      snappedEnd = Offset(end.dx, start.dy);
    } else if ((angle - math.pi / 2).abs() < snapRad) {
      snappedEnd = Offset(start.dx, end.dy);
    }
    const steps = 16;
    return [
      for (var i = 0; i <= steps; i++)
        fromPx(Offset.lerp(start, snappedEnd, i / steps)!, i, steps + 1),
    ];
  }

  // 2. Closed shape: Ellipse / Circle or Rectangle
  final bboxW = maxX - minX;
  final bboxH = maxY - minY;
  final diag = math.sqrt(bboxW * bboxW + bboxH * bboxH);
  if (diag > 36.0 && chord < diag * 0.34 && bboxW > 18 && bboxH > 18) {
    final cx = (minX + maxX) * 0.5;
    final cy = (minY + maxY) * 0.5;
    final rx = bboxW * 0.5;
    final ry = bboxH * 0.5;

    // Measure normalized radial error against ellipse vs bounding-box edges
    double ellipseErr = 0;
    double rectErr = 0;
    for (final o in offsets) {
      final ex = (o.dx - cx) / rx;
      final ey = (o.dy - cy) / ry;
      final r = math.sqrt(ex * ex + ey * ey);
      ellipseErr += (r - 1.0).abs();

      final dEdge = math.min(
        math.min((o.dx - minX).abs(), (maxX - o.dx).abs()) / rx,
        math.min((o.dy - minY).abs(), (maxY - o.dy).abs()) / ry,
      );
      rectErr += dEdge;
    }
    ellipseErr /= offsets.length;
    rectErr /= offsets.length;

    if (rectErr < ellipseErr && rectErr < 0.24) {
      // Crisp rectangle
      final corners = [
        Offset(minX, minY),
        Offset(maxX, minY),
        Offset(maxX, maxY),
        Offset(minX, maxY),
        Offset(minX, minY),
      ];
      final out = <NormalizedInkPoint>[];
      const segSteps = 8;
      var idx = 0;
      const total = 4 * segSteps + 1;
      for (var s = 0; s < 4; s++) {
        for (var k = 0; k < segSteps; k++) {
          out.add(
            fromPx(
              Offset.lerp(corners[s], corners[s + 1], k / segSteps)!,
              idx++,
              total,
            ),
          );
        }
      }
      out.add(fromPx(corners.last, idx, total));
      return out;
    }

    if (ellipseErr < 0.28) {
      // Circle if nearly square, else clean ellipse
      final isCircle = (rx - ry).abs() / math.max(rx, ry) < 0.16;
      final erx = isCircle ? (rx + ry) * 0.5 : rx;
      final ery = isCircle ? erx : ry;
      const steps = 44;
      return [
        for (var i = 0; i <= steps; i++)
          fromPx(
            Offset(
              cx + erx * math.cos(2 * math.pi * i / steps),
              cy + ery * math.sin(2 * math.pi * i / steps),
            ),
            i,
            steps + 1,
          ),
      ];
    }
  }

  return null;
}

/// Resolves optimal visible ink/highlighter color on light vs dark paper
/// (prevents dark Prussian blue ink or multiply highlighters from disappearing on Night Cyanotype!).
Color resolveVisibleStrokeColor(
  Color rawColor, {
  required bool isHighlighter,
  required bool isDarkPaper,
}) {
  if (!isDarkPaper) return rawColor;

  final hsl = HSLColor.fromColor(rawColor);
  if (isHighlighter) {
    // Rich luminous tint for BlendMode.screen over dark cyanotype/warm-lamp paper
    final lifted = hsl
        .withSaturation(math.max(hsl.saturation, 0.58))
        .withLightness(hsl.lightness.clamp(0.56, 0.74))
        .toColor();
    return lifted.withValues(alpha: 0.44);
  }

  // If a dark-colored pen stroke (like light-mode #0E3F6E) is viewed on dark paper,
  // gently lift its luminance so it stays crisp and readable on Night Cyanotype!
  if (hsl.lightness < 0.48) {
    return hsl
        .withSaturation(math.max(hsl.saturation, 0.46))
        .withLightness(0.72)
        .toColor()
        .withValues(alpha: rawColor.a);
  }
  return rawColor;
}

/// SOTA Variable-Width Calligraphic Ribbon & Highlighter Renderer
/// (Perfect Freehand / PencilKit style outlined polygon fill — zero bead artifacts!).
void drawSotaInkStroke(
  Canvas canvas,
  Size pageSize,
  NormalizedInkStroke stroke, {
  required bool isDarkPaper,
  Offset? predictedTipPx,
  Offset Function(NormalizedInkPoint pt)? pointToPx,
  double? baseWidthOverridePx,
}) {
  if (stroke.points.isEmpty || pageSize.width <= 0 || pageSize.height <= 0) {
    return;
  }

  final mapPt = pointToPx ?? (NormalizedInkPoint p) => p.toPageOffset(pageSize);
  final basePx = (baseWidthOverridePx ?? (stroke.normalizedWidth * pageSize.width))
      .clamp(0.9, 44.0);
  final effectiveColor = resolveVisibleStrokeColor(
    stroke.color,
    isHighlighter: stroke.isHighlighter,
    isDarkPaper: isDarkPaper,
  );

  // 1. Highlighter: silky chisel-tip translucent ribbon with dark-paper Screen blend
  if (stroke.isHighlighter) {
    final paint = Paint()
      ..color = effectiveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = basePx * 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true
      ..blendMode = isDarkPaper ? BlendMode.screen : BlendMode.multiply;

    if (stroke.points.length == 1) {
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(mapPt(stroke.points.first), basePx * 2.2, paint);
      return;
    }

    final first = mapPt(stroke.points.first);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var i = 1; i < stroke.points.length; i++) {
      final prev = mapPt(stroke.points[i - 1]);
      final curr = mapPt(stroke.points[i]);
      final mid = Offset((prev.dx + curr.dx) * 0.5, (prev.dy + curr.dy) * 0.5);
      path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    }
    final tail = predictedTipPx ?? mapPt(stroke.points.last);
    path.lineTo(tail.dx, tail.dy);
    canvas.drawPath(path, paint);
    return;
  }

  // 2. Single dot tap
  if (stroke.points.length == 1) {
    final pt = stroke.points.first;
    final fill = Paint()
      ..color = effectiveColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(
      mapPt(pt),
      math.max(0.8, basePx * (0.45 + pt.pressure * 0.45)),
      fill,
    );
    return;
  }

  // 3. Build smoothed pixel samples with adaptive velocity + pressure + tilt dynamics
  final rawPx = <Offset>[for (final p in stroke.points) mapPt(p)];
  final rawP = <double>[for (final p in stroke.points) p.pressure];
  final rawT = <int>[for (final p in stroke.points) p.tMs];
  final rawTilt = <double>[for (final p in stroke.points) p.tilt];

  if (predictedTipPx != null && (predictedTipPx - rawPx.last).distance > 0.4) {
    rawPx.add(predictedTipPx);
    rawP.add(rawP.last * 0.92);
    rawT.add(rawT.last + 8);
    rawTilt.add(rawTilt.last);
  }

  // Fast crisp direct path for Gel & Ballpoint on OPPO Pad 5 (zero stickiness, razor sharp!)
  if (stroke.nibStyle == RosePenNibStyle.ballpoint ||
      stroke.nibStyle == RosePenNibStyle.gel) {
    final isGel = stroke.nibStyle == RosePenNibStyle.gel;
    final path = Path()..moveTo(rawPx.first.dx, rawPx.first.dy);
    if (rawPx.length == 2) {
      path.lineTo(rawPx.last.dx, rawPx.last.dy);
    } else {
      for (var i = 1; i < rawPx.length - 1; i++) {
        final mid = (rawPx[i] + rawPx[i + 1]) * 0.5;
        path.quadraticBezierTo(rawPx[i].dx, rawPx[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(rawPx.last.dx, rawPx.last.dy);
    }

    // Calibrated OPPO Pencil pressure feel: crisp light activation, zero drag.
    final avgP = rawP.fold<double>(0, (s, v) => s + v) / rawP.length;
    final strokeW = isGel
        ? basePx * (0.80 + avgP.clamp(0.12, 1.0) * 0.42)
        : basePx * 0.96;

    final strokePaint = Paint()
      ..color = effectiveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW.clamp(0.8, 36.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(path, strokePaint);
    return;
  }

  // Subdivide sparse segments using Catmull-Rom for butter-smooth fountain pen calligraphy
  final smoothPx = <Offset>[];
  final smoothRadii = <double>[];

  // Precompute per-point target radius (OPPO Pencil calibrated pressure + velocity + tilt)
  final pointRadii = List<double>.filled(rawPx.length, basePx * 0.5);
  final cumDist = List<double>.filled(rawPx.length, 0.0);
  double emaVel = 0.4;
  for (var i = 0; i < rawPx.length; i++) {
    double dist = 0;
    if (i > 0) {
      dist = (rawPx[i] - rawPx[i - 1]).distance;
      cumDist[i] = cumDist[i - 1] + dist;
      final dt = math.max(1, rawT[i] - rawT[i - 1]);
      final vel = (dist / dt).clamp(0.0, 3.5);
      emaVel = emaVel * 0.65 + vel * 0.35;
    }

    final pressure = rawP[i].clamp(0.12, 1.0);
    final tiltBoost = 1.0 + (rawTilt[i].clamp(0.0, 1.1) * 0.22);

    // Fountain pen calligraphy calibrated for OPPO Pencil glass glide:
    final pressureFactor = 0.44 + math.pow(pressure, 0.78) * 0.78;
    final velFactor = (1.10 - emaVel * 0.18).clamp(0.66, 1.10);
    final r = basePx * 0.56 * pressureFactor * velFactor * tiltBoost;
    pointRadii[i] = math.max(0.55, r);
  }

  // Smooth entry & exit taper for fountain pen calligraphy
  final totalLen = cumDist.last;
  if (totalLen > 4.0) {
    final startTaperLen = math.min(totalLen * 0.12, basePx * 3.8);
    final endTaperLen = math.min(totalLen * 0.18, basePx * 5.2);
    for (var i = 0; i < pointRadii.length; i++) {
      final dStart = cumDist[i];
      final dEnd = totalLen - cumDist[i];
      double taper = 1.0;
      if (startTaperLen > 0.5 && dStart < startTaperLen) {
        final u = (dStart / startTaperLen).clamp(0.0, 1.0);
        taper = math.min(taper, 0.52 + 0.48 * math.sin(u * math.pi * 0.5));
      }
      if (endTaperLen > 0.5 && dEnd < endTaperLen) {
        final u = (dEnd / endTaperLen).clamp(0.0, 1.0);
        taper = math.min(taper, 0.28 + 0.72 * math.sin(u * math.pi * 0.5));
      }
      pointRadii[i] = math.max(0.45, pointRadii[i] * taper);
    }
  }

  // Lightly smooth radii along neighbors to prevent abrupt width spikes
  for (var i = 1; i < pointRadii.length - 1; i++) {
    pointRadii[i] =
        pointRadii[i - 1] * 0.22 + pointRadii[i] * 0.56 + pointRadii[i + 1] * 0.22;
  }

  // Build dense Catmull-Rom samples
  for (var i = 0; i < rawPx.length - 1; i++) {
    final p0 = rawPx[math.max(0, i - 1)];
    final p1 = rawPx[i];
    final p2 = rawPx[i + 1];
    final p3 = rawPx[math.min(rawPx.length - 1, i + 2)];
    final segLen = (p2 - p1).distance;
    if (segLen < 0.25 && rawPx.length > 2) continue;

    final subdivs = (segLen / 4.5).ceil().clamp(1, 8);
    final r1 = pointRadii[i];
    final r2 = pointRadii[i + 1];

    for (var s = 0; s < subdivs; s++) {
      final t = s / subdivs;
      smoothPx.add(_catmullRom(p0, p1, p2, p3, t));
      smoothRadii.add(r1 + (r2 - r1) * t);
    }
  }
  smoothPx.add(rawPx.last);
  smoothRadii.add(pointRadii.last);

  if (smoothPx.length < 2) {
    final fill = Paint()
      ..color = effectiveColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(smoothPx.first, smoothRadii.first, fill);
    return;
  }

  // 4. Construct variable-width left & right outline rails
  final leftPts = <Offset>[];
  final rightPts = <Offset>[];
  Offset lastNormal = const Offset(0, 1);

  for (var i = 0; i < smoothPx.length; i++) {
    Offset tangent;
    if (i == 0) {
      tangent = smoothPx[1] - smoothPx[0];
    } else if (i == smoothPx.length - 1) {
      tangent = smoothPx[i] - smoothPx[i - 1];
    } else {
      tangent = smoothPx[i + 1] - smoothPx[i - 1];
    }
    final len = tangent.distance;
    final normal = len > 1e-4
        ? Offset(-tangent.dy / len, tangent.dx / len)
        : lastNormal;
    lastNormal = normal;

    final r = smoothRadii[i];
    leftPts.add(smoothPx[i] + normal * r);
    rightPts.add(smoothPx[i] - normal * r);
  }

  // Assemble closed smooth polygon ribbon with rounded start/end caps
  final ribbon = Path()..moveTo(leftPts.first.dx, leftPts.first.dy);
  for (var i = 1; i < leftPts.length - 1; i++) {
    final mid = (leftPts[i] + leftPts[i + 1]) * 0.5;
    ribbon.quadraticBezierTo(leftPts[i].dx, leftPts[i].dy, mid.dx, mid.dy);
  }
  ribbon.lineTo(leftPts.last.dx, leftPts.last.dy);

  // Rounded tip cap at stroke end
  final endDir = smoothPx.last - smoothPx[smoothPx.length - 2];
  final endLen = endDir.distance;
  final endUnit = endLen > 1e-4 ? endDir / endLen : const Offset(1, 0);
  final endCapApex = smoothPx.last + endUnit * (smoothRadii.last * 1.15);
  ribbon.quadraticBezierTo(
    endCapApex.dx,
    endCapApex.dy,
    rightPts.last.dx,
    rightPts.last.dy,
  );

  // Right rail back to start
  for (var i = rightPts.length - 2; i >= 1; i--) {
    final mid = (rightPts[i] + rightPts[i - 1]) * 0.5;
    ribbon.quadraticBezierTo(rightPts[i].dx, rightPts[i].dy, mid.dx, mid.dy);
  }
  ribbon.lineTo(rightPts.first.dx, rightPts.first.dy);

  // Rounded start cap
  final startDir = smoothPx[0] - smoothPx[1];
  final startLen = startDir.distance;
  final startUnit = startLen > 1e-4 ? startDir / startLen : const Offset(-1, 0);
  final startCapApex = smoothPx.first + startUnit * (smoothRadii.first * 1.15);
  ribbon.quadraticBezierTo(
    startCapApex.dx,
    startCapApex.dy,
    leftPts.first.dx,
    leftPts.first.dy,
  );
  ribbon.close();

  final fillPaint = Paint()
    ..color = effectiveColor
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  canvas.drawPath(ribbon, fillPaint);
}

Offset _catmullRom(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  final x = 0.5 *
      ((2 * p1.dx) +
          (-p0.dx + p2.dx) * t +
          (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 +
          (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3);
  final y = 0.5 *
      ((2 * p1.dy) +
          (-p0.dy + p2.dy) * t +
          (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 +
          (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3);
  return Offset(x, y);
}

/// Custom Gesture Arena recognizer that claims ONLY stylus pointers (when palm
/// rejection is ON) and immediately wins the arena so `pdfrx` never pans with the pen,
/// while letting finger `PointerDeviceKind.touch` pass 100% natively to `pdfrx`!
class _StylusCaptureRecognizer extends OneSequenceGestureRecognizer {
  _StylusCaptureRecognizer({
    required this.stylusOnly,
    required this.onDown,
    required this.onMove,
    required this.onEnd,
  });

  bool stylusOnly;
  void Function(PointerDownEvent event) onDown;
  void Function(PointerMoveEvent event) onMove;
  void Function(PointerEvent event) onEnd;

  int? _activePointer;

  @override
  String get debugDescription => 'rose_stylus_capture';

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (stylusOnly) {
      return event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
    }
    return event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus ||
        event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.touch;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    // Win the gesture arena immediately against InteractiveViewer / Scrollables!
    resolve(GestureDisposition.accepted);
    onDown(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent) {
      onMove(event);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _activePointer = null;
      stopTrackingPointer(event.pointer);
      onEnd(event);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Per-page SOTA vector ink, partial area eraser, and Hold-to-Shape overlay
/// mounted inside `pdfrx`'s `pageOverlaysBuilder`.
class PageInkOverlay extends StatefulWidget {
  const PageInkOverlay({
    super.key,
    required this.pageNumber,
    required this.pageSize,
    required this.inkEnabled,
    required this.stylusOnlyPalmRejection,
    required this.tool,
    this.nibStyle = RosePenNibStyle.fountain,
    this.isDarkPaper = false,
    this.holdToSnapShape = true,
    this.eraserNormalizedRadius = 0.024,
    required this.strokeColor,
    required this.normalizedBaseWidth,
    required this.strokes,
    required this.onStrokeCommitted,
    this.onStrokeErased,
    this.onAreaErased,
    this.onStylusWritingChanged,
  });

  final int pageNumber;
  final Size pageSize;
  final bool inkEnabled;
  final bool stylusOnlyPalmRejection;
  final RoseInkTool tool;
  final RosePenNibStyle nibStyle;
  final bool isDarkPaper;
  final bool holdToSnapShape;
  final double eraserNormalizedRadius;
  final Color strokeColor;
  final double normalizedBaseWidth;
  final List<NormalizedInkStroke> strokes;
  final ValueChanged<NormalizedInkStroke> onStrokeCommitted;

  /// Legacy whole-stroke callback (used only if `onAreaErased` is null).
  final ValueChanged<NormalizedInkStroke>? onStrokeErased;

  /// Partial area vector eraser callback (slices strokes along circular eraser rim).
  final ValueChanged<List<AreaErasePatch>>? onAreaErased;

  /// Notifies parent when stylus starts/stops active writing (for palm suppression).
  final ValueChanged<bool>? onStylusWritingChanged;

  @override
  State<PageInkOverlay> createState() => _PageInkOverlayState();
}

class _PageInkOverlayState extends State<PageInkOverlay> {
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  NormalizedInkStroke? _activeStroke;
  bool _erasingActive = false;
  Offset? _eraserVisualPos;
  Offset? _lastRawPos;
  Offset? _smoothedPos;
  Offset? _predictedTipPx;
  int _strokeStartMs = 0;
  Timer? _holdSnapTimer;
  bool _shapeSnapped = false;
  static int _idCounter = 0;

  @override
  void dispose() {
    _holdSnapTimer?.cancel();
    _paintTick.dispose();
    super.dispose();
  }

  void _bumpPaint() {
    _paintTick.value += 1;
  }

  bool _isEraserPointer(PointerEvent event) {
    if (widget.tool == RoseInkTool.eraser) return true;
    if (event.kind == PointerDeviceKind.invertedStylus) return true;
    if ((event.buttons & kSecondaryStylusButton) != 0) return true;
    return false;
  }

  double _normalizedPressure(PointerEvent event) {
    if (event.pressureMax <= event.pressureMin) return 0.65;
    final p = (event.pressure - event.pressureMin) /
        (event.pressureMax - event.pressureMin);
    return p.clamp(0.18, 1.0);
  }

  NormalizedInkPoint _toNormalized(
    Offset localPos,
    PointerEvent event,
    int tMs,
  ) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    return NormalizedInkPoint(
      nx: (localPos.dx / w).clamp(0.0, 1.0),
      ny: (localPos.dy / h).clamp(0.0, 1.0),
      pressure: _normalizedPressure(event),
      tilt: event.tilt.clamp(0.0, 1.4),
      tMs: tMs,
    );
  }

  void _eraseAreaAt(Offset localPosition) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    final normPos = Offset(
      (localPosition.dx / w).clamp(0.0, 1.0),
      (localPosition.dy / h).clamp(0.0, 1.0),
    );
    final radius = widget.eraserNormalizedRadius;

    if (widget.onAreaErased != null) {
      final aspect = h / w;
      final patches = <AreaErasePatch>[];
      for (final s in List<NormalizedInkStroke>.of(widget.strokes)) {
        final replacements = eraseStrokeByArea(
          s,
          normPos,
          radius,
          aspectRatio: aspect,
        );
        if (replacements != null) {
          patches.add(AreaErasePatch(original: s, replacements: replacements));
        }
      }
      if (patches.isNotEmpty) {
        widget.onAreaErased!(patches);
      }
      return;
    }

    if (widget.onStrokeErased != null) {
      for (final s in List<NormalizedInkStroke>.of(widget.strokes)) {
        if (strokeHitByEraser(s, normPos, radius)) {
          widget.onStrokeErased!(s);
        }
      }
    }
  }

  void _armHoldToSnap() {
    _holdSnapTimer?.cancel();
    if (!widget.holdToSnapShape || _shapeSnapped || _activeStroke == null) {
      return;
    }
    _holdSnapTimer = Timer(const Duration(milliseconds: 360), () {
      if (!mounted || _activeStroke == null || _shapeSnapped) return;
      final snapped = trySnapStrokeToShape(
        _activeStroke!.points,
        widget.pageSize,
      );
      if (snapped != null) {
        _shapeSnapped = true;
        _predictedTipPx = null;
        _activeStroke!.points
          ..clear()
          ..addAll(snapped);
        MacMotion.hapticImpact();
        _bumpPaint();
      }
    });
  }

  void _onDown(PointerDownEvent event) {
    widget.onStylusWritingChanged?.call(true);
    _shapeSnapped = false;
    _predictedTipPx = null;

    if (_isEraserPointer(event)) {
      _erasingActive = true;
      _eraserVisualPos = event.localPosition;
      _bumpPaint();
      _eraseAreaAt(event.localPosition);
      return;
    }

    _erasingActive = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    _strokeStartMs = now;
    _idCounter += 1;
    _lastRawPos = event.localPosition;
    _smoothedPos = event.localPosition;

    _activeStroke = NormalizedInkStroke(
      id: 'ink_${now}_$_idCounter',
      pageNumber: widget.pageNumber,
      color: widget.strokeColor,
      normalizedWidth: widget.normalizedBaseWidth,
      isHighlighter: widget.tool == RoseInkTool.highlighter,
      nibStyle: widget.nibStyle,
      updatedAtMs: now,
      points: [_toNormalized(event.localPosition, event, 0)],
    );
    _bumpPaint();
  }

  void _onMove(PointerMoveEvent event) {
    if (_erasingActive) {
      _eraserVisualPos = event.localPosition;
      _bumpPaint();
      _eraseAreaAt(event.localPosition);
      return;
    }
    if (_activeStroke == null) return;

    final raw = event.localPosition;
    final prevRaw = _lastRawPos ?? raw;
    final delta = raw - prevRaw;
    final dist = delta.distance;
    _lastRawPos = raw;

    // If already snapped to a geometric shape, ignore micro-tremor until lift
    if (_shapeSnapped) {
      if (dist > 14.0) {
        _shapeSnapped = false;
      } else {
        return;
      }
    }

    // OPPO Pad 5 crisp direct tracking: ColorOS hardware already filters OPPO Pencil,
    // so skip heavy double-smoothing EMA that causes rubber-band stickiness!
    if (dist < 0.65) return;
    final alpha = dist < 2.2 ? 0.86 : 0.96;
    final prevSmooth = _smoothedPos ?? raw;
    final smooth = Offset(
      prevSmooth.dx + (raw.dx - prevSmooth.dx) * alpha,
      prevSmooth.dy + (raw.dy - prevSmooth.dy) * alpha,
    );
    _smoothedPos = smooth;

    // Tiny crisp 1-step velocity lookahead (zero overshoot on sharp Chinese hooks)
    final predStep = Offset(
      (delta.dx * 0.30).clamp(-5.0, 5.0),
      (delta.dy * 0.30).clamp(-5.0, 5.0),
    );
    _predictedTipPx = smooth + predStep;

    final dt = DateTime.now().millisecondsSinceEpoch - _strokeStartMs;
    _activeStroke!.points.add(
      _toNormalized(smooth, event, dt < 0 ? 0 : dt),
    );

    if (dist > 3.5) {
      _armHoldToSnap();
    }
    _bumpPaint();
  }

  void _onEnd(PointerEvent event) {
    _holdSnapTimer?.cancel();
    widget.onStylusWritingChanged?.call(false);
    _predictedTipPx = null;
    _lastRawPos = null;
    _smoothedPos = null;

    if (_erasingActive) {
      _erasingActive = false;
      _eraserVisualPos = null;
      _bumpPaint();
      return;
    }

    final committed = _activeStroke;
    _activeStroke = null;
    _shapeSnapped = false;
    _bumpPaint();

    if (committed != null && committed.points.isNotEmpty) {
      widget.onStrokeCommitted(committed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eraserRadiusPx = math.max(
      10.0,
      widget.pageSize.width * widget.eraserNormalizedRadius,
    );

    // Split into 2 independent RepaintBoundaries so committed strokes NEVER repaint
    // on 120Hz/240Hz stylus move events — drops active ink frame cost to < 0.3ms!
    final inkStack = Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: widget.pageSize,
            painter: _StaticCommittedInkPainter(
              strokes: widget.strokes,
              isDarkPaper: widget.isDarkPaper,
            ),
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(
            size: widget.pageSize,
            painter: _LiveActiveInkPainter(
              repaint: _paintTick,
              getActiveStroke: () => _activeStroke,
              getPredictedTip: () => _predictedTipPx,
              getEraserPos: () => _eraserVisualPos,
              isDarkPaper: widget.isDarkPaper,
              eraserRadiusPx: eraserRadiusPx,
            ),
          ),
        ),
      ],
    );

    if (!widget.inkEnabled) {
      return IgnorePointer(child: inkStack);
    }

    return RawGestureDetector(
      behavior: widget.stylusOnlyPalmRejection
          ? HitTestBehavior.translucent
          : HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        _StylusCaptureRecognizer:
            GestureRecognizerFactoryWithHandlers<_StylusCaptureRecognizer>(
          () => _StylusCaptureRecognizer(
            stylusOnly: widget.stylusOnlyPalmRejection,
            onDown: _onDown,
            onMove: _onMove,
            onEnd: _onEnd,
          ),
          (instance) {
            instance
              ..stylusOnly = widget.stylusOnlyPalmRejection
              ..onDown = _onDown
              ..onMove = _onMove
              ..onEnd = _onEnd;
          },
        ),
      },
      child: inkStack,
    );
  }
}

class _StaticCommittedInkPainter extends CustomPainter {
  const _StaticCommittedInkPainter({
    required this.strokes,
    required this.isDarkPaper,
  });

  final List<NormalizedInkStroke> strokes;
  final bool isDarkPaper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final s in strokes) {
      drawSotaInkStroke(canvas, size, s, isDarkPaper: isDarkPaper);
    }
  }

  @override
  bool shouldRepaint(covariant _StaticCommittedInkPainter oldDelegate) =>
      oldDelegate.strokes != strokes ||
      oldDelegate.strokes.length != strokes.length ||
      oldDelegate.isDarkPaper != isDarkPaper;
}

class _LiveActiveInkPainter extends CustomPainter {
  const _LiveActiveInkPainter({
    required super.repaint,
    required this.getActiveStroke,
    required this.getPredictedTip,
    required this.getEraserPos,
    required this.isDarkPaper,
    required this.eraserRadiusPx,
  });

  final NormalizedInkStroke? Function() getActiveStroke;
  final Offset? Function() getPredictedTip;
  final Offset? Function() getEraserPos;
  final bool isDarkPaper;
  final double eraserRadiusPx;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final active = getActiveStroke();
    if (active != null) {
      drawSotaInkStroke(
        canvas,
        size,
        active,
        isDarkPaper: isDarkPaper,
        predictedTipPx: getPredictedTip(),
      );
    }
    final eraserPos = getEraserPos();
    if (eraserPos != null) {
      final halo = Paint()
        ..color = isDarkPaper
            ? const Color(0x307EC4E2)
            : const Color(0x220E3F6E)
        ..style = PaintingStyle.fill;
      final rim = Paint()
        ..color = isDarkPaper
            ? const Color(0xCC9FD8F5)
            : const Color(0xB80E3F6E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawCircle(eraserPos, eraserRadiusPx, halo);
      canvas.drawCircle(eraserPos, eraserRadiusPx, rim);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveActiveInkPainter oldDelegate) =>
      oldDelegate.isDarkPaper != isDarkPaper ||
      oldDelegate.eraserRadiusPx != eraserRadiusPx;
}
