import 'dart:ui';

import 'package:material_ui/material_ui.dart';

class InkSample {
  const InkSample({
    required this.offset,
    required this.pressure,
  });

  final Offset offset;
  final double pressure;
}

class LiveInkStroke {
  LiveInkStroke({
    required this.color,
    required this.baseWidth,
    required this.isHighlighter,
    required this.points,
  });

  final Color color;
  final double baseWidth;
  final bool isHighlighter;
  final List<InkSample> points;
}

/// Interactive vector ink overlay with pressure sensitivity and stylus-only palm rejection.
class StylusInkOverlay extends StatefulWidget {
  const StylusInkOverlay({
    super.key,
    required this.enabled,
    required this.stylusOnlyPalmRejection,
    required this.strokeColor,
    required this.baseWidth,
    required this.isHighlighter,
    required this.strokes,
    required this.onStrokeCommitted,
  });

  final bool enabled;
  final bool stylusOnlyPalmRejection;
  final Color strokeColor;
  final double baseWidth;
  final bool isHighlighter;
  final List<LiveInkStroke> strokes;
  final ValueChanged<LiveInkStroke> onStrokeCommitted;

  @override
  State<StylusInkOverlay> createState() => _StylusInkOverlayState();
}

class _StylusInkOverlayState extends State<StylusInkOverlay> {
  LiveInkStroke? _activeStroke;
  int? _activePointerId;

  bool _acceptsPointer(PointerEvent event) {
    if (!widget.enabled) return false;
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

  void _onPointerDown(PointerDownEvent event) {
    if (!_acceptsPointer(event) || _activePointerId != null) return;
    _activePointerId = event.pointer;
    setState(() {
      _activeStroke = LiveInkStroke(
        color: widget.strokeColor,
        baseWidth: widget.baseWidth,
        isHighlighter: widget.isHighlighter,
        points: [
          InkSample(
            offset: event.localPosition,
            pressure: _normalizedPressure(event),
          ),
        ],
      );
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _activeStroke == null) return;
    setState(() {
      _activeStroke!.points.add(
        InkSample(
          offset: event.localPosition,
          pressure: _normalizedPressure(event),
        ),
      );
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
    final painter = CustomPaint(
      painter: _VectorInkPainter(
        strokes: widget.strokes,
        activeStroke: _activeStroke,
      ),
      size: Size.infinite,
    );

    if (!widget.enabled) {
      return IgnorePointer(child: painter);
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: painter,
    );
  }
}

class _VectorInkPainter extends CustomPainter {
  const _VectorInkPainter({
    required this.strokes,
    required this.activeStroke,
  });

  final List<LiveInkStroke> strokes;
  final LiveInkStroke? activeStroke;

  void _drawStroke(Canvas canvas, LiveInkStroke stroke) {
    if (stroke.points.isEmpty) return;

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
      canvas.drawCircle(pt.offset, stroke.baseWidth * pt.pressure * 0.5, paint);
      return;
    }

    if (stroke.isHighlighter) {
      final path = Path()
        ..moveTo(stroke.points.first.offset.dx, stroke.points.first.offset.dy);
      for (var i = 1; i < stroke.points.length; i++) {
        final prev = stroke.points[i - 1].offset;
        final curr = stroke.points[i].offset;
        final mid = Offset((prev.dx + curr.dx) / 2, (prev.dy + curr.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
      }
      paint.strokeWidth = stroke.baseWidth * 4.2;
      canvas.drawPath(path, paint);
      return;
    }

    // Variable-width pressure-responsive smooth fountain pen segments.
    for (var i = 1; i < stroke.points.length; i++) {
      final p0 = stroke.points[i - 1];
      final p1 = stroke.points[i];
      final avgPressure = (p0.pressure + p1.pressure) * 0.5;
      paint.strokeWidth = (stroke.baseWidth * (0.45 + avgPressure * 0.95));
      canvas.drawLine(p0.offset, p1.offset, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _drawStroke(canvas, s);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, activeStroke!);
    }
  }

  @override
  bool shouldRepaint(covariant _VectorInkPainter oldDelegate) => true;
}
