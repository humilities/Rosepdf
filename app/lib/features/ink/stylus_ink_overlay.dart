import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// A single ink sample stored in normalized PDF page coordinates `[0.0, 1.0]`.
class NormalizedInkPoint {
  const NormalizedInkPoint({
    required this.nx,
    required this.ny,
    required this.pressure,
  });

  final double nx;
  final double ny;
  final double pressure;

  Offset toPageOffset(Size pageSize) =>
      Offset(nx * pageSize.width, ny * pageSize.height);
}

/// Resolution-independent vector ink stroke anchored to a specific PDF page.
class NormalizedInkStroke {
  NormalizedInkStroke({
    required this.pageNumber,
    required this.color,
    required this.normalizedWidth,
    required this.isHighlighter,
    required this.points,
  });

  final int pageNumber;
  final Color color;

  /// Width expressed as a fraction of the page width (scales seamlessly with zoom).
  final double normalizedWidth;
  final bool isHighlighter;
  final List<NormalizedInkPoint> points;
}

/// Per-page vector ink layer mounted inside `pdfrx`'s `pageOverlaysBuilder`.
///
/// Strokes are captured and rendered in normalized `[0, 1]` page space so they
/// stay glued to PDF text/equations across scroll, zoom, resize, and split view.
class PageInkOverlay extends StatefulWidget {
  const PageInkOverlay({
    super.key,
    required this.pageNumber,
    required this.pageSize,
    required this.inkEnabled,
    required this.stylusOnlyPalmRejection,
    required this.strokeColor,
    required this.normalizedBaseWidth,
    required this.isHighlighter,
    required this.strokes,
    required this.onStrokeCommitted,
  });

  final int pageNumber;
  final Size pageSize;
  final bool inkEnabled;
  final bool stylusOnlyPalmRejection;
  final Color strokeColor;
  final double normalizedBaseWidth;
  final bool isHighlighter;
  final List<NormalizedInkStroke> strokes;
  final ValueChanged<NormalizedInkStroke> onStrokeCommitted;

  @override
  State<PageInkOverlay> createState() => _PageInkOverlayState();
}

class _PageInkOverlayState extends State<PageInkOverlay> {
  NormalizedInkStroke? _activeStroke;
  int? _activePointerId;

  bool _acceptsPointer(PointerEvent event) {
    if (!widget.inkEnabled) return false;
    if (widget.stylusOnlyPalmRejection) {
      return event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
    }
    return event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.touch;
  }

  double _normalizedPressure(PointerEvent event) {
    if (event.pressureMax <= event.pressureMin) return 0.65;
    final p = (event.pressure - event.pressureMin) /
        (event.pressureMax - event.pressureMin);
    return p.clamp(0.25, 1.0);
  }

  NormalizedInkPoint _toNormalized(PointerEvent event) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    return NormalizedInkPoint(
      nx: (event.localPosition.dx / w).clamp(0.0, 1.0),
      ny: (event.localPosition.dy / h).clamp(0.0, 1.0),
      pressure: _normalizedPressure(event),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_acceptsPointer(event) || _activePointerId != null) return;
    _activePointerId = event.pointer;
    setState(() {
      _activeStroke = NormalizedInkStroke(
        pageNumber: widget.pageNumber,
        color: widget.strokeColor,
        normalizedWidth: widget.normalizedBaseWidth,
        isHighlighter: widget.isHighlighter,
        points: [_toNormalized(event)],
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _activeStroke == null) return;
    setState(() {
      _activeStroke!.points.add(_toNormalized(event));
    });
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _activePointerId || _activeStroke == null) return;
    final committed = _activeStroke!;
    _activePointerId = null;
    setState(() {
      _activeStroke = null;
    });
    if (committed.points.isNotEmpty) {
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
  });

  final List<NormalizedInkStroke> strokes;
  final NormalizedInkStroke? activeStroke;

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

    for (var i = 1; i < stroke.points.length; i++) {
      final p0 = stroke.points[i - 1];
      final p1 = stroke.points[i];
      final avgPressure = (p0.pressure + p1.pressure) * 0.5;
      paint.strokeWidth = basePx * (0.45 + avgPressure * 0.95);
      canvas.drawLine(p0.toPageOffset(size), p1.toPageOffset(size), paint);
    }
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
  }

  @override
  bool shouldRepaint(covariant _PageVectorInkPainter oldDelegate) => true;
}
