import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

enum RoseInkTool { pen, highlighter, eraser }

/// A single ink sample stored in normalized PDF page coordinates `[0.0, 1.0]`.
class NormalizedInkPoint {
  const NormalizedInkPoint({
    required this.nx,
    required this.ny,
    required this.pressure,
    this.tMs = 0,
  });

  final double nx;
  final double ny;
  final double pressure;
  final int tMs;

  Offset toPageOffset(Size pageSize) =>
      Offset(nx * pageSize.width, ny * pageSize.height);

  Map<String, dynamic> toRustJson() => {
        'x': nx,
        'y': ny,
        'pressure': pressure,
        'tilt_x': 0.0,
        'tilt_y': 0.0,
        't_ms': tMs,
      };

  static NormalizedInkPoint fromRustJson(Map<String, dynamic> j) =>
      NormalizedInkPoint(
        nx: (j['x'] as num).toDouble(),
        ny: (j['y'] as num).toDouble(),
        pressure: (j['pressure'] as num).toDouble(),
        tMs: (j['t_ms'] as num?)?.toInt() ?? 0,
      );
}

/// Resolution-independent vector ink stroke anchored to a specific PDF page.
class NormalizedInkStroke {
  NormalizedInkStroke({
    required this.id,
    required this.pageNumber,
    required this.color,
    required this.normalizedWidth,
    required this.isHighlighter,
    required this.points,
    required this.updatedAtMs,
  });

  final String id;
  final int pageNumber;
  final Color color;

  /// Width expressed as a fraction of the page width (scales seamlessly with zoom).
  final double normalizedWidth;
  final bool isHighlighter;
  final List<NormalizedInkPoint> points;
  final int updatedAtMs;

  Map<String, dynamic> toRustJson(String docId) => {
        'id': id,
        'doc_id': docId,
        'page': pageNumber,
        'tool': isHighlighter ? 'highlighter' : 'fountain_pen',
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
    return NormalizedInkStroke(
      id: j['id'] as String,
      pageNumber: (j['page'] as num).toInt(),
      color: Color((j['color_argb'] as num).toInt()),
      normalizedWidth: (j['base_width'] as num).toDouble(),
      isHighlighter: j['tool'] == 'highlighter',
      points: pts,
      updatedAtMs: (j['updated_at_ms'] as num).toInt(),
    );
  }
}

/// Fast segment-to-point distance test in normalized `[0, 1]` page space.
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

/// Per-page vector ink & stroke-eraser layer mounted inside `pdfrx`'s `pageOverlaysBuilder`
/// or inside the per-page margin scratchpad.
class PageInkOverlay extends StatefulWidget {
  const PageInkOverlay({
    super.key,
    required this.pageNumber,
    required this.pageSize,
    required this.inkEnabled,
    required this.stylusOnlyPalmRejection,
    required this.tool,
    required this.strokeColor,
    required this.normalizedBaseWidth,
    required this.strokes,
    required this.onStrokeCommitted,
    required this.onStrokeErased,
  });

  final int pageNumber;
  final Size pageSize;
  final bool inkEnabled;
  final bool stylusOnlyPalmRejection;
  final RoseInkTool tool;
  final Color strokeColor;
  final double normalizedBaseWidth;
  final List<NormalizedInkStroke> strokes;
  final ValueChanged<NormalizedInkStroke> onStrokeCommitted;
  final ValueChanged<NormalizedInkStroke> onStrokeErased;

  @override
  State<PageInkOverlay> createState() => _PageInkOverlayState();
}

class _PageInkOverlayState extends State<PageInkOverlay> {
  NormalizedInkStroke? _activeStroke;
  int? _activePointerId;
  bool _erasingActive = false;
  Offset? _eraserVisualPos;
  int _strokeStartMs = 0;
  static int _idCounter = 0;

  bool _acceptsPointer(PointerEvent event) {
    if (!widget.inkEnabled) return false;
    if (widget.stylusOnlyPalmRejection) {
      return event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
    }
    return event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus ||
        event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.touch;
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
    return p.clamp(0.25, 1.0);
  }

  NormalizedInkPoint _toNormalized(PointerEvent event, int tMs) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    return NormalizedInkPoint(
      nx: (event.localPosition.dx / w).clamp(0.0, 1.0),
      ny: (event.localPosition.dy / h).clamp(0.0, 1.0),
      pressure: _normalizedPressure(event),
      tMs: tMs,
    );
  }

  void _eraseAt(Offset localPosition) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    final normPos = Offset(
      (localPosition.dx / w).clamp(0.0, 1.0),
      (localPosition.dy / h).clamp(0.0, 1.0),
    );
    const radius = 0.022;
    final hits = <NormalizedInkStroke>[];
    for (final s in widget.strokes) {
      if (strokeHitByEraser(s, normPos, radius)) {
        hits.add(s);
      }
    }
    for (final hit in hits) {
      widget.onStrokeErased(hit);
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_acceptsPointer(event) || _activePointerId != null) return;
    _activePointerId = event.pointer;

    if (_isEraserPointer(event)) {
      _erasingActive = true;
      setState(() => _eraserVisualPos = event.localPosition);
      _eraseAt(event.localPosition);
      return;
    }

    _erasingActive = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    _strokeStartMs = now;
    _idCounter += 1;
    setState(() {
      _activeStroke = NormalizedInkStroke(
        id: 'ink_${now}_$_idCounter',
        pageNumber: widget.pageNumber,
        color: widget.strokeColor,
        normalizedWidth: widget.normalizedBaseWidth,
        isHighlighter: widget.tool == RoseInkTool.highlighter,
        updatedAtMs: now,
        points: [_toNormalized(event, 0)],
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId) return;
    if (_erasingActive) {
      setState(() => _eraserVisualPos = event.localPosition);
      _eraseAt(event.localPosition);
      return;
    }
    if (_activeStroke == null) return;
    final dt = DateTime.now().millisecondsSinceEpoch - _strokeStartMs;
    setState(() {
      _activeStroke!.points.add(_toNormalized(event, dt < 0 ? 0 : dt));
    });
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _activePointerId) return;
    _activePointerId = null;

    if (_erasingActive) {
      _erasingActive = false;
      setState(() => _eraserVisualPos = null);
      return;
    }

    final committed = _activeStroke;
    setState(() => _activeStroke = null);
    if (committed != null && committed.points.isNotEmpty) {
      widget.onStrokeCommitted(committed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final painter = RepaintBoundary(
      child: CustomPaint(
        size: widget.pageSize,
        painter: _PageVectorInkPainter(
          strokes: widget.strokes,
          activeStroke: _activeStroke,
          eraserPos: _eraserVisualPos,
          eraserRadiusPx: math.max(12.0, widget.pageSize.width * 0.022),
        ),
      ),
    );

    if (!widget.inkEnabled) {
      return IgnorePointer(child: painter);
    }

    return Listener(
      behavior: widget.stylusOnlyPalmRejection
          ? HitTestBehavior.translucent
          : HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: painter,
    );
  }
}

class _PageVectorInkPainter extends CustomPainter {
  const _PageVectorInkPainter({
    required this.strokes,
    required this.activeStroke,
    required this.eraserPos,
    required this.eraserRadiusPx,
  });

  final List<NormalizedInkStroke> strokes;
  final NormalizedInkStroke? activeStroke;
  final Offset? eraserPos;
  final double eraserRadiusPx;

  void _drawStroke(Canvas canvas, Size size, NormalizedInkStroke stroke) {
    if (stroke.points.isEmpty || size.width <= 0 || size.height <= 0) return;

    final basePx = (stroke.normalizedWidth * size.width).clamp(0.8, 36.0);
    final paint = Paint()
      ..color = stroke.color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true
      ..blendMode =
          stroke.isHighlighter ? BlendMode.multiply : BlendMode.srcOver;

    if (stroke.points.length == 1) {
      final pt = stroke.points.first;
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(
        pt.toPageOffset(size),
        basePx * pt.pressure * 0.55,
        paint,
      );
      return;
    }

    if (stroke.isHighlighter) {
      final first = stroke.points.first.toPageOffset(size);
      final path = Path()..moveTo(first.dx, first.dy);
      for (var i = 1; i < stroke.points.length; i++) {
        final prev = stroke.points[i - 1].toPageOffset(size);
        final curr = stroke.points[i].toPageOffset(size);
        final mid = Offset((prev.dx + curr.dx) / 2, (prev.dy + curr.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
      }
      final last = stroke.points.last.toPageOffset(size);
      path.lineTo(last.dx, last.dy);
      paint.strokeWidth = basePx * 4.2;
      canvas.drawPath(path, paint);
      return;
    }

    // Smooth quadratic midpoint Bezier fountain pen with pressure-modulated stroke widths.
    Offset prevMid = stroke.points.first.toPageOffset(size);
    for (var i = 1; i < stroke.points.length; i++) {
      final p0 = stroke.points[i - 1];
      final p1 = stroke.points[i];
      final o0 = p0.toPageOffset(size);
      final o1 = p1.toPageOffset(size);
      final mid = Offset((o0.dx + o1.dx) * 0.5, (o0.dy + o1.dy) * 0.5);
      final avgPressure = (p0.pressure + p1.pressure) * 0.5;
      paint.strokeWidth = basePx * (0.42 + avgPressure * 0.98);
      final seg = Path()
        ..moveTo(prevMid.dx, prevMid.dy)
        ..quadraticBezierTo(o0.dx, o0.dy, mid.dx, mid.dy);
      canvas.drawPath(seg, paint);
      prevMid = mid;
    }
    final tail = stroke.points.last;
    final tailOffset = tail.toPageOffset(size);
    paint.strokeWidth = basePx * (0.42 + tail.pressure * 0.98);
    canvas.drawLine(prevMid, tailOffset, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final s in strokes) {
      _drawStroke(canvas, size, s);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, size, activeStroke!);
    }
    if (eraserPos != null) {
      final halo = Paint()
        ..color = const Color(0x287EC4E2)
        ..style = PaintingStyle.fill;
      final rim = Paint()
        ..color = const Color(0xBB7EC4E2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(eraserPos!, eraserRadiusPx, halo);
      canvas.drawCircle(eraserPos!, eraserRadiusPx, rim);
    }
  }

  @override
  bool shouldRepaint(covariant _PageVectorInkPainter oldDelegate) => true;
}
