import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/prussian_blossom_theme.dart';
import 'annotation_model.dart';

/// Interactive rectangular marquee overlay mounted per-page for clipping
/// equations, algorithms, figures, and tables into Obsidian-ready PNG cards.
class AreaClipOverlay extends StatefulWidget {
  const AreaClipOverlay({
    super.key,
    required this.pageNumber,
    required this.pageSize,
    required this.enabled,
    required this.onClipSelected,
  });

  final int pageNumber;
  final Size pageSize;
  final bool enabled;
  final void Function(int pageNumber, RoseNormalizedRect rect) onClipSelected;

  @override
  State<AreaClipOverlay> createState() => _AreaClipOverlayState();
}

class _AreaClipOverlayState extends State<AreaClipOverlay> {
  Offset? _start;
  Offset? _current;
  int? _pointerId;

  Rect? get _selectionRect {
    if (_start == null || _current == null) return null;
    final l = math.min(_start!.dx, _current!.dx).clamp(0.0, widget.pageSize.width);
    final t = math.min(_start!.dy, _current!.dy).clamp(0.0, widget.pageSize.height);
    final r = math.max(_start!.dx, _current!.dx).clamp(0.0, widget.pageSize.width);
    final b = math.max(_start!.dy, _current!.dy).clamp(0.0, widget.pageSize.height);
    return Rect.fromLTRB(l, t, r, b);
  }

  void _finishSelection() {
    final rect = _selectionRect;
    _pointerId = null;
    setState(() {
      _start = null;
      _current = null;
    });
    if (rect == null || widget.pageSize.width <= 0 || widget.pageSize.height <= 0) {
      return;
    }
    final nw = rect.width / widget.pageSize.width;
    final nh = rect.height / widget.pageSize.height;
    // Ignore accidental tiny taps.
    if (nw < 0.02 || nh < 0.015) return;

    widget.onClipSelected(
      widget.pageNumber,
      RoseNormalizedRect(
        x: (rect.left / widget.pageSize.width).clamp(0.0, 1.0),
        y: (rect.top / widget.pageSize.height).clamp(0.0, 1.0),
        w: nw.clamp(0.0, 1.0),
        h: nh.clamp(0.0, 1.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return const IgnorePointer(child: SizedBox.expand());
    }

    final p = context.rose;
    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointerId != null) return;
          _pointerId = e.pointer;
          setState(() {
            _start = e.localPosition;
            _current = e.localPosition;
          });
        },
        onPointerMove: (e) {
          if (e.pointer != _pointerId) return;
          setState(() => _current = e.localPosition);
        },
        onPointerUp: (e) {
          if (e.pointer != _pointerId) return;
          _finishSelection();
        },
        onPointerCancel: (e) {
          if (e.pointer != _pointerId) return;
          _pointerId = null;
          setState(() {
            _start = null;
            _current = null;
          });
        },
        child: CustomPaint(
          size: widget.pageSize,
          painter: _AreaMarqueePainter(
            rect: _selectionRect,
            accent: p.primary,
          ),
        ),
      ),
    );
  }
}

class _AreaMarqueePainter extends CustomPainter {
  const _AreaMarqueePainter({required this.rect, required this.accent});

  final Rect? rect;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect;
    if (r == null || r.isEmpty) return;

    final fill = Paint()
      ..color = accent.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    final rr = RRect.fromRectAndRadius(r, const Radius.circular(4));
    canvas.drawRRect(rr, fill);
    canvas.drawRRect(rr, stroke);

    // Subtle corner anchor dots
    final dot = Paint()..color = accent;
    for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      canvas.drawCircle(c, 3.2, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _AreaMarqueePainter oldDelegate) =>
      oldDelegate.rect != rect || oldDelegate.accent != accent;
}
