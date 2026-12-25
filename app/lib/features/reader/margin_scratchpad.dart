import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../ink/stylus_ink_overlay.dart';

/// Virtual SQLite page offset so every PDF page `p` gets its own persistent
/// unbounded dot-grid scratchpad (`page = kMarginScratchpadPageOffset + p`).
const int kMarginScratchpadPageOffset = 100000;

/// Virtual SQLite page base for document-specific named infinite notebooks
/// (`page = kDocNotebookSlotBase + slotId`).
const int kDocNotebookSlotBase = 200000;

/// Virtual world scale unit (1.0 normalized unit = 1000 logical drafting px; unbounded -inf..+inf).
const double kInfiniteScratchpadWorldUnit = 1000.0;

enum ScratchpadGridStyle { dots, grid, blank }

/// Metadata for a named, persistent, per-document Infinite Notebook.
class DocInfiniteNotebookMeta {
  const DocInfiniteNotebookMeta({
    required this.slotId,
    required this.title,
    required this.updatedAtMs,
  });

  final int slotId;
  final String title;
  final int updatedAtMs;

  int get storagePageKey => kDocNotebookSlotBase + slotId;

  DocInfiniteNotebookMeta copyWith({String? title, int? updatedAtMs}) =>
      DocInfiniteNotebookMeta(
        slotId: slotId,
        title: title ?? this.title,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'slot_id': slotId,
        'title': title,
        'updated_at_ms': updatedAtMs,
      };

  static DocInfiniteNotebookMeta fromJson(Map<String, dynamic> j) =>
      DocInfiniteNotebookMeta(
        slotId: (j['slot_id'] as num).toInt(),
        title: (j['title'] as String?) ?? '无界笔记',
        updatedAtMs: (j['updated_at_ms'] as num?)?.toInt() ?? 0,
      );
}

/// Lightweight local persistence for a document's named infinite notebook list.
class DocNotebookStore {
  static Future<File?> _fileFor(String docId) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final nbDir = Directory('${dir.path}${Platform.pathSeparator}notebooks');
      if (!nbDir.existsSync()) await nbDir.create(recursive: true);
      return File('${nbDir.path}${Platform.pathSeparator}$docId.json');
    } catch (_) {
      return null;
    }
  }

  static Future<List<DocInfiniteNotebookMeta>> load(String docId) async {
    final file = await _fileFor(docId);
    if (file == null || !file.existsSync()) return const [];
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is List) {
        return raw
            .whereType<Map<String, dynamic>>()
            .map(DocInfiniteNotebookMeta.fromJson)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  static Future<void> save(
    String docId,
    List<DocInfiniteNotebookMeta> notebooks,
  ) async {
    final file = await _fileFor(docId);
    if (file == null) return;
    await file.writeAsString(
      jsonEncode(notebooks.map((n) => n.toJson()).toList()),
    );
  }
}

/// Floating, draggable, resizable & truly infinite Prussian Cyanotype Liquid Glass
/// notebook board supporting both per-page quick scratchpads and named saved
/// per-document infinite notebooks.
class FloatingInfiniteScratchpad extends StatefulWidget {
  const FloatingInfiniteScratchpad({
    super.key,
    required this.currentPage,
    required this.activeStoragePageKey,
    required this.activeTitle,
    required this.notebooks,
    required this.selectedNotebookSlotId,
    required this.paperPreset,
    required this.stylusOnlyPalmRejection,
    required this.tool,
    required this.nibStyle,
    required this.holdToSnapShape,
    required this.eraserRadiusPx,
    required this.strokeColor,
    required this.normalizedBaseWidth,
    required this.strokes,
    required this.viewportSize,
    required this.safeTop,
    required this.safeBottom,
    required this.onSelectPageQuickScratchpad,
    required this.onSelectNotebook,
    required this.onCreateNotebook,
    required this.onDeleteNotebook,
    required this.onStrokeCommitted,
    required this.onAreaErased,
    required this.onClearScratchpad,
    required this.onClose,
    this.onStylusActivity,
  });

  final int currentPage;
  final int activeStoragePageKey;
  final String activeTitle;
  final List<DocInfiniteNotebookMeta> notebooks;

  /// `null` means the per-page quick scratchpad is active.
  final int? selectedNotebookSlotId;
  final PaperTintPreset paperPreset;
  final bool stylusOnlyPalmRejection;
  final RoseInkTool tool;
  final RosePenNibStyle nibStyle;
  final bool holdToSnapShape;
  final double eraserRadiusPx;
  final Color strokeColor;
  final double normalizedBaseWidth;
  final List<NormalizedInkStroke> strokes;
  final Size viewportSize;
  final double safeTop;
  final double safeBottom;
  final VoidCallback onSelectPageQuickScratchpad;
  final ValueChanged<int> onSelectNotebook;
  final ValueChanged<String> onCreateNotebook;
  final ValueChanged<int> onDeleteNotebook;
  final ValueChanged<NormalizedInkStroke> onStrokeCommitted;
  final ValueChanged<List<AreaErasePatch>> onAreaErased;
  final VoidCallback onClearScratchpad;
  final VoidCallback onClose;
  final VoidCallback? onStylusActivity;

  @override
  State<FloatingInfiniteScratchpad> createState() =>
      _FloatingInfiniteScratchpadState();
}

class _FloatingInfiniteScratchpadState
    extends State<FloatingInfiniteScratchpad> {
  // Floating window geometry
  late double _left;
  late double _top;
  late double _width;
  late double _height;
  bool _initializedLayout = false;
  bool _expanded = false;
  Rect? _savedCompactRect;

  // Visual style controls (Prussian Liquid Glass mode ON by default!)
  bool _translucentGlassMode = true;
  ScratchpadGridStyle _gridStyle = ScratchpadGridStyle.dots;
  bool _showNotebookDrawer = false;
  final TextEditingController _newNoteCtrl = TextEditingController();

  // Infinite canvas camera (world -> screen: screen = world * _zoom + _pan)
  Offset _pan = Offset.zero;
  double _zoom = 1.0;
  double _scaleStartZoom = 1.0;
  Offset _scaleStartPan = Offset.zero;
  Offset _scaleStartFocal = Offset.zero;

  // Active live stroke state (split RepaintBoundary -> <0.3ms per 120Hz frame)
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
    _newNoteCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialGeometry() {
    if (_initializedLayout) return;
    _initializedLayout = true;
    final vw = widget.viewportSize.width;
    final vh = widget.viewportSize.height;
    _width = math.min(410.0, math.max(300.0, vw * 0.38));
    _height = math.min(
      540.0,
      math.max(320.0, vh - widget.safeTop - widget.safeBottom - 36),
    );
    _left = (vw - _width - 14).clamp(12.0, math.max(12.0, vw - _width - 12));
    _top = (widget.safeTop + 10).clamp(12.0, math.max(12.0, vh - _height - 16));
  }

  void _clampGeometry() {
    final vw = widget.viewportSize.width;
    final vh = widget.viewportSize.height;
    final maxW = math.max(280.0, vw - 24);
    final maxH = math.max(250.0, vh - widget.safeTop - widget.safeBottom - 14);
    _width = _width.clamp(280.0, maxW);
    _height = _height.clamp(250.0, maxH);
    _left = _left.clamp(10.0, math.max(10.0, vw - _width - 10));
    _top = _top.clamp(
      widget.safeTop + 4,
      math.max(widget.safeTop + 4, vh - _height - widget.safeBottom - 6),
    );
  }

  void _toggleExpand() {
    MacMotion.hapticImpact();
    final vw = widget.viewportSize.width;
    final vh = widget.viewportSize.height;
    setState(() {
      if (!_expanded) {
        _savedCompactRect = Rect.fromLTWH(_left, _top, _width, _height);
        _width = (vw * 0.82).clamp(320.0, vw - 28);
        _height = (vh - widget.safeTop - widget.safeBottom - 20).clamp(
          320.0,
          vh * 0.82,
        );
        _left = (vw - _width) * 0.5;
        _top = widget.safeTop + 8;
        _expanded = true;
      } else {
        final r = _savedCompactRect;
        if (r != null) {
          _left = r.left;
          _top = r.top;
          _width = r.width;
          _height = r.height;
        }
        _expanded = false;
        _clampGeometry();
      }
    });
  }

  void _resetCamera() {
    MacMotion.hapticTick();
    setState(() {
      _pan = Offset.zero;
      _zoom = 1.0;
    });
  }

  void _cycleGrid() {
    MacMotion.hapticTick();
    setState(() {
      final idx = (_gridStyle.index + 1) % ScratchpadGridStyle.values.length;
      _gridStyle = ScratchpadGridStyle.values[idx];
    });
  }

  void _submitNewNotebook() {
    final name = _newNoteCtrl.text.trim();
    final finalTitle =
        name.isEmpty ? '无界笔记 ${widget.notebooks.length + 1}' : name;
    _newNoteCtrl.clear();
    MacMotion.hapticImpact();
    widget.onCreateNotebook(finalTitle);
    setState(() {
      _showNotebookDrawer = false;
      _pan = Offset.zero;
      _zoom = 1.0;
    });
  }

  Offset _screenToWorld(Offset localPx) => (localPx - _pan) / _zoom;
  Offset _worldToScreen(Offset worldPx) => worldPx * _zoom + _pan;

  Offset _normalizedToScreen(NormalizedInkPoint pt) {
    final world = Offset(
      pt.nx * kInfiniteScratchpadWorldUnit,
      pt.ny * kInfiniteScratchpadWorldUnit,
    );
    return _worldToScreen(world);
  }

  NormalizedInkPoint _screenToNormalized(
    Offset localPx,
    PointerEvent event,
    int tMs,
  ) {
    final world = _screenToWorld(localPx);
    final pressure = event.pressureMax <= event.pressureMin
        ? 0.65
        : ((event.pressure - event.pressureMin) /
                (event.pressureMax - event.pressureMin))
            .clamp(0.14, 1.0);
    return NormalizedInkPoint(
      nx: world.dx / kInfiniteScratchpadWorldUnit,
      ny: world.dy / kInfiniteScratchpadWorldUnit,
      pressure: pressure,
      tilt: event.tilt.clamp(0.0, 1.4),
      tMs: tMs,
    );
  }

  bool _isEraserPointer(PointerEvent event) {
    if (widget.tool == RoseInkTool.eraser) return true;
    if (event.kind == PointerDeviceKind.invertedStylus) return true;
    if ((event.buttons & kSecondaryStylusButton) != 0) return true;
    return false;
  }

  void _eraseAreaAt(Offset localPos) {
    final worldPos = _screenToWorld(localPos);
    final normCenter = Offset(
      worldPos.dx / kInfiniteScratchpadWorldUnit,
      worldPos.dy / kInfiniteScratchpadWorldUnit,
    );
    final normRadius =
        (widget.eraserRadiusPx / _zoom) / kInfiniteScratchpadWorldUnit;

    final patches = <AreaErasePatch>[];
    for (final s in List<NormalizedInkStroke>.of(widget.strokes)) {
      final replacements = eraseStrokeByArea(
        s,
        normCenter,
        normRadius,
        aspectRatio: 1.0,
      );
      if (replacements != null) {
        patches.add(AreaErasePatch(original: s, replacements: replacements));
      }
    }
    if (patches.isNotEmpty) {
      widget.onAreaErased(patches);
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
        const Size(kInfiniteScratchpadWorldUnit, kInfiniteScratchpadWorldUnit),
      );
      if (snapped != null) {
        _shapeSnapped = true;
        _predictedTipPx = null;
        _activeStroke!.points
          ..clear()
          ..addAll(snapped);
        MacMotion.hapticImpact();
        _paintTick.value += 1;
      }
    });
  }

  void _onInkDown(PointerDownEvent event) {
    widget.onStylusActivity?.call();
    if (_showNotebookDrawer) {
      setState(() => _showNotebookDrawer = false);
    }
    _shapeSnapped = false;
    _predictedTipPx = null;

    if (_isEraserPointer(event)) {
      _erasingActive = true;
      _eraserVisualPos = event.localPosition;
      _paintTick.value += 1;
      _eraseAreaAt(event.localPosition);
      return;
    }

    _erasingActive = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    _strokeStartMs = now;
    _idCounter += 1;
    _lastRawPos = event.localPosition;
    _smoothedPos = event.localPosition;

    final worldNormWidth =
        (widget.normalizedBaseWidth * 1.15 / _zoom).clamp(0.0006, 0.032);

    _activeStroke = NormalizedInkStroke(
      id: 'inf_${now}_$_idCounter',
      pageNumber: widget.activeStoragePageKey,
      color: widget.strokeColor,
      normalizedWidth: worldNormWidth,
      isHighlighter: widget.tool == RoseInkTool.highlighter,
      nibStyle: widget.nibStyle,
      updatedAtMs: now,
      points: [_screenToNormalized(event.localPosition, event, 0)],
    );
    _paintTick.value += 1;
  }

  void _onInkMove(PointerMoveEvent event) {
    widget.onStylusActivity?.call();
    if (_erasingActive) {
      _eraserVisualPos = event.localPosition;
      _paintTick.value += 1;
      _eraseAreaAt(event.localPosition);
      return;
    }
    if (_activeStroke == null) return;

    final raw = event.localPosition;
    final prevRaw = _lastRawPos ?? raw;
    final delta = raw - prevRaw;
    final dist = delta.distance;
    _lastRawPos = raw;

    if (_shapeSnapped) {
      if (dist > 14.0) {
        _shapeSnapped = false;
      } else {
        return;
      }
    }

    // Crisp zero-stickiness OPPO Pencil tracking
    if (dist < 0.65) return;
    final alpha = dist < 2.2 ? 0.86 : 0.96;
    final prevSmooth = _smoothedPos ?? raw;
    final smooth = Offset(
      prevSmooth.dx + (raw.dx - prevSmooth.dx) * alpha,
      prevSmooth.dy + (raw.dy - prevSmooth.dy) * alpha,
    );
    _smoothedPos = smooth;
    _predictedTipPx = smooth +
        Offset(
          (delta.dx * 0.30).clamp(-5.0, 5.0),
          (delta.dy * 0.30).clamp(-5.0, 5.0),
        );

    final dt = DateTime.now().millisecondsSinceEpoch - _strokeStartMs;
    _activeStroke!.points.add(
      _screenToNormalized(smooth, event, dt < 0 ? 0 : dt),
    );

    if (dist > 3.5) {
      _armHoldToSnap();
    }
    _paintTick.value += 1;
  }

  void _onInkEnd(PointerEvent event) {
    widget.onStylusActivity?.call();
    _holdSnapTimer?.cancel();
    _predictedTipPx = null;
    _lastRawPos = null;
    _smoothedPos = null;

    if (_erasingActive) {
      _erasingActive = false;
      _eraserVisualPos = null;
      _paintTick.value += 1;
      return;
    }

    final committed = _activeStroke;
    _activeStroke = null;
    _shapeSnapped = false;
    _paintTick.value += 1;

    if (committed != null && committed.points.isNotEmpty) {
      widget.onStrokeCommitted(committed);
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureInitialGeometry();
    _clampGeometry();

    final p = context.rose;
    final isDarkPaper = widget.paperPreset.isDark || p.isDark;
    final glassAlpha = _translucentGlassMode
        ? (isDarkPaper ? 0.56 : 0.68)
        : (isDarkPaper ? 0.93 : 0.96);
    final basePaperColor = widget.paperPreset.applyShader
        ? widget.paperPreset.paperColor
        : (p.isDark ? const Color(0xFF0A2746) : const Color(0xFFFAF8F2));
    final sheetFill = basePaperColor.withValues(alpha: glassAlpha);
    final dotColor = (widget.paperPreset.applyShader
            ? widget.paperPreset.inkColor
            : p.foreground)
        .withValues(alpha: isDarkPaper ? 0.20 : 0.16);
    final specularRim = isDarkPaper
        ? const Color(0x66A8E4FF)
        : const Color(0x36143D66);

    return Positioned(
      left: _left,
      top: _top,
      width: _width,
      height: _height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: isDarkPaper
                  ? const Color(0x78010712)
                  : const Color(0x20102A43),
              blurRadius: 34,
              spreadRadius: -4,
              offset: const Offset(0, 14),
            ),
            BoxShadow(
              color: isDarkPaper
                  ? const Color(0x227EC4E2)
                  : const Color(0x0E102A43),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: _translucentGlassMode ? 28 : 16,
              sigmaY: _translucentGlassMode ? 28 : 16,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDarkPaper
                      ? [
                          Color.alphaBlend(const Color(0x2A9EDEFB), sheetFill),
                          sheetFill,
                          Color.alphaBlend(const Color(0x24041428), sheetFill),
                        ]
                      : [
                          Color.alphaBlend(const Color(0x55FFFFFF), sheetFill),
                          sheetFill,
                        ],
                ),
                border: Border.all(color: specularRim, width: 1.0),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Infinite Pan/Zoom (fingers) + Split-Layer Zero-Lag Stylus Canvas
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (details) {
                      _scaleStartZoom = _zoom;
                      _scaleStartPan = _pan;
                      _scaleStartFocal = details.localFocalPoint;
                    },
                    onScaleUpdate: (details) {
                      final nextZoom =
                          (_scaleStartZoom * details.scale).clamp(0.4, 3.0);
                      final focalWorld =
                          (_scaleStartFocal - _scaleStartPan) / _scaleStartZoom;
                      setState(() {
                        _zoom = nextZoom;
                        _pan = details.localFocalPoint - focalWorld * nextZoom;
                      });
                    },
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.translucent,
                      gestures: <Type, GestureRecognizerFactory>{
                        _InfiniteStylusRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                                _InfiniteStylusRecognizer>(
                          () => _InfiniteStylusRecognizer(
                            stylusOnly: widget.stylusOnlyPalmRejection,
                            onDown: _onInkDown,
                            onMove: _onInkMove,
                            onEnd: _onInkEnd,
                          ),
                          (instance) {
                            instance
                              ..stylusOnly = widget.stylusOnlyPalmRejection
                              ..onDown = _onInkDown
                              ..onMove = _onInkMove
                              ..onEnd = _onInkEnd;
                          },
                        ),
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Static committed strokes + infinite grid (zero repaints while pen moves!)
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _StaticInfinitePainter(
                                pan: _pan,
                                zoom: _zoom,
                                gridStyle: _gridStyle,
                                dotColor: dotColor,
                                isDarkPaper: isDarkPaper,
                                strokes: widget.strokes,
                                pointToPx: _normalizedToScreen,
                              ),
                            ),
                          ),
                          // Live active stroke ONLY
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: _LiveInfinitePainter(
                                repaint: _paintTick,
                                zoom: _zoom,
                                isDarkPaper: isDarkPaper,
                                getActiveStroke: () => _activeStroke,
                                getPredictedTip: () => _predictedTipPx,
                                getEraserPos: () => _eraserVisualPos,
                                eraserRadiusPx: widget.eraserRadiusPx,
                                pointToPx: _normalizedToScreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Draggable Prussian Glass Header Pill with Per-Document Notebook Switcher
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) {
                        setState(() {
                          _left += d.delta.dx;
                          _top += d.delta.dy;
                          _clampGeometry();
                        });
                      },
                      child: MacGlassCapsule(
                        padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                        blurSigma: 22,
                        elevated: false,
                        child: Row(
                          children: [
                            Icon(
                              Icons.drag_indicator_rounded,
                              size: 14,
                              color: p.mutedForeground.withValues(alpha: 0.72),
                            ),
                            const SizedBox(width: 4),
                            // Notebook Switcher Pill (per-page vs saved document notebooks)
                            Flexible(
                              child: GestureDetector(
                                onTap: () {
                                  MacMotion.hapticTick();
                                  setState(
                                    () => _showNotebookDrawer =
                                        !_showNotebookDrawer,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _showNotebookDrawer
                                        ? p.primary.withValues(alpha: 0.22)
                                        : p.foreground.withValues(
                                            alpha: p.isDark ? 0.09 : 0.055,
                                          ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        widget.selectedNotebookSlotId == null
                                            ? Icons.all_inclusive_rounded
                                            : Icons.auto_stories_rounded,
                                        size: 13.5,
                                        color: p.primary,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          widget.activeTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: p.foreground,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 11.5,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(
                                        _showNotebookDrawer
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        size: 15,
                                        color: p.mutedForeground,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            GestureDetector(
                              onTap: _resetCamera,
                              child: Tooltip(
                                message: '回到原点与 100%',
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.foreground.withValues(
                                      alpha: p.isDark ? 0.09 : 0.055,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${(_zoom * 100).round()}%',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          fontSize: 10,
                                          color: p.mutedForeground,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            MacIconButton(
                              icon: _translucentGlassMode
                                  ? Icons.blur_on_rounded
                                  : Icons.blur_off_rounded,
                              tooltip: _translucentGlassMode
                                  ? '当前：蓝晒通透玻璃（点切实色纸面）'
                                  : '当前：实色纸面（点切通透玻璃）',
                              active: _translucentGlassMode,
                              size: 25,
                              iconSize: 14,
                              circular: true,
                              onPressed: () {
                                MacMotion.hapticTick();
                                setState(
                                  () => _translucentGlassMode =
                                      !_translucentGlassMode,
                                );
                              },
                            ),
                            MacIconButton(
                              icon: Icons.grid_4x4_rounded,
                              tooltip: '切换背景（点阵 / 方格 / 空白）',
                              size: 25,
                              iconSize: 13.5,
                              circular: true,
                              onPressed: _cycleGrid,
                            ),
                            MacIconButton(
                              icon: _expanded
                                  ? Icons.close_fullscreen_rounded
                                  : Icons.open_in_full_rounded,
                              tooltip: _expanded ? '还原浮窗尺寸' : '放大无界画板',
                              size: 25,
                              iconSize: 13,
                              circular: true,
                              onPressed: _toggleExpand,
                            ),
                            MacIconButton(
                              icon: Icons.delete_sweep_outlined,
                              tooltip: '清空当前笔记画布',
                              size: 25,
                              iconSize: 14,
                              circular: true,
                              onPressed: widget.strokes.isEmpty
                                  ? null
                                  : widget.onClearScratchpad,
                            ),
                            MacIconButton(
                              icon: Icons.close_rounded,
                              tooltip: '收起无界笔记',
                              size: 25,
                              iconSize: 14,
                              circular: true,
                              onPressed: widget.onClose,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Per-Document Saved Infinite Notebooks Drawer Overlay
                  Positioned(
                    top: 56,
                    left: 12,
                    right: 12,
                    child: MacSpringReveal(
                      visible: _showNotebookDrawer,
                      alignment: Alignment.topLeft,
                      hiddenOffset: const Offset(0, -0.08),
                      child: MacFrostedSurface(
                        borderRadius: BorderRadius.circular(20),
                        padding: const EdgeInsets.all(12),
                        glassOpacity: isDarkPaper ? 0.78 : 0.86,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '本文献无界笔记本（自动持久化保存）',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.mutedForeground,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            // Quick per-page scratchpad row
                            _NotebookDrawerItem(
                              icon: Icons.all_inclusive_rounded,
                              title: 'p.${widget.currentPage} · 当页随手草稿',
                              selected: widget.selectedNotebookSlotId == null,
                              onTap: () {
                                MacMotion.hapticTick();
                                widget.onSelectPageQuickScratchpad();
                                setState(() {
                                  _showNotebookDrawer = false;
                                  _pan = Offset.zero;
                                  _zoom = 1.0;
                                });
                              },
                            ),
                            for (final nb in widget.notebooks)
                              _NotebookDrawerItem(
                                icon: Icons.auto_stories_rounded,
                                title: nb.title,
                                selected:
                                    widget.selectedNotebookSlotId == nb.slotId,
                                onTap: () {
                                  MacMotion.hapticTick();
                                  widget.onSelectNotebook(nb.slotId);
                                  setState(() {
                                    _showNotebookDrawer = false;
                                    _pan = Offset.zero;
                                    _zoom = 1.0;
                                  });
                                },
                                onDelete: () =>
                                    widget.onDeleteNotebook(nb.slotId),
                              ),
                            const SizedBox(height: 8),
                            // Inline create named notebook pill
                            Container(
                              padding: const EdgeInsets.fromLTRB(11, 4, 4, 4),
                              decoration: BoxDecoration(
                                color: p.foreground.withValues(
                                  alpha: p.isDark ? 0.10 : 0.06,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _newNoteCtrl,
                                      onSubmitted: (_) => _submitNewNotebook(),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: p.foreground,
                                            fontSize: 12,
                                          ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        hintText: '新建专属无界笔记（如：定理推导）...',
                                        hintStyle: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 11.5),
                                      ),
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: _submitNewNotebook,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.primary,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '+ 新建',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: p.primaryForeground,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Bottom-left whisper hint
                  if (widget.strokes.isEmpty)
                    Positioned(
                      left: 14,
                      bottom: 12,
                      child: IgnorePointer(
                        child: Text(
                          'OPPO Pencil 书写 · 手指无限平移缩放 · 点左上角管理本文献专属笔记',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 10.5,
                                    color: p.mutedForeground
                                        .withValues(alpha: 0.68),
                                  ),
                        ),
                      ),
                    ),

                  // Bottom-right curved resize arc
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) {
                        setState(() {
                          _expanded = false;
                          _width += d.delta.dx;
                          _height += d.delta.dy;
                          _clampGeometry();
                        });
                      },
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: CustomPaint(
                          painter: _CurvedResizeArcPainter(
                            color: p.mutedForeground.withValues(alpha: 0.52),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotebookDrawerItem extends StatelessWidget {
  const _NotebookDrawerItem({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.onDelete,
  });

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? p.primary.withValues(alpha: p.isDark ? 0.24 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? p.primary : p.mutedForeground,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: selected ? p.primary : p.foreground,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      fontSize: 12.5,
                    ),
              ),
            ),
            if (onDelete != null)
              MacIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: '删除该无界笔记',
                size: 24,
                iconSize: 14,
                circular: true,
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }
}

class _InfiniteStylusRecognizer extends OneSequenceGestureRecognizer {
  _InfiniteStylusRecognizer({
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
  String get debugDescription => 'rose_infinite_stylus';

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (stylusOnly) {
      return event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
    }
    return event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus ||
        event.kind == PointerDeviceKind.mouse;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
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

class _StaticInfinitePainter extends CustomPainter {
  const _StaticInfinitePainter({
    required this.pan,
    required this.zoom,
    required this.gridStyle,
    required this.dotColor,
    required this.isDarkPaper,
    required this.strokes,
    required this.pointToPx,
  });

  final Offset pan;
  final double zoom;
  final ScratchpadGridStyle gridStyle;
  final Color dotColor;
  final bool isDarkPaper;
  final List<NormalizedInkStroke> strokes;
  final Offset Function(NormalizedInkPoint pt) pointToPx;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);

    if (gridStyle != ScratchpadGridStyle.blank) {
      double step = 24.0 * zoom;
      while (step < 14.0) {
        step *= 2.0;
      }
      while (step > 48.0) {
        step *= 0.5;
      }
      final startX = pan.dx % step;
      final startY = pan.dy % step;

      if (gridStyle == ScratchpadGridStyle.dots) {
        final dotPaint = Paint()..color = dotColor;
        final dotRadius = (1.05 * math.sqrt(zoom)).clamp(0.75, 1.55);
        for (double y = startY; y < size.height; y += step) {
          if (y < 0) continue;
          for (double x = startX; x < size.width; x += step) {
            if (x < 0) continue;
            canvas.drawCircle(Offset(x, y), dotRadius, dotPaint);
          }
        }
      } else {
        final gridPaint = Paint()
          ..color = dotColor.withValues(alpha: dotColor.a * 0.55)
          ..strokeWidth = 0.7;
        for (double y = startY; y < size.height; y += step) {
          if (y >= 0) canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
        }
        for (double x = startX; x < size.width; x += step) {
          if (x >= 0) canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
        }
      }
    }

    const virtualSize = Size(
      kInfiniteScratchpadWorldUnit,
      kInfiniteScratchpadWorldUnit,
    );
    for (final s in strokes) {
      drawSotaInkStroke(
        canvas,
        virtualSize,
        s,
        isDarkPaper: isDarkPaper,
        pointToPx: pointToPx,
        baseWidthOverridePx:
            s.normalizedWidth * kInfiniteScratchpadWorldUnit * zoom,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StaticInfinitePainter oldDelegate) =>
      oldDelegate.pan != pan ||
      oldDelegate.zoom != zoom ||
      oldDelegate.gridStyle != gridStyle ||
      oldDelegate.dotColor != dotColor ||
      oldDelegate.isDarkPaper != isDarkPaper ||
      oldDelegate.strokes != strokes ||
      oldDelegate.strokes.length != strokes.length;
}

class _LiveInfinitePainter extends CustomPainter {
  const _LiveInfinitePainter({
    required super.repaint,
    required this.zoom,
    required this.isDarkPaper,
    required this.getActiveStroke,
    required this.getPredictedTip,
    required this.getEraserPos,
    required this.eraserRadiusPx,
    required this.pointToPx,
  });

  final double zoom;
  final bool isDarkPaper;
  final NormalizedInkStroke? Function() getActiveStroke;
  final Offset? Function() getPredictedTip;
  final Offset? Function() getEraserPos;
  final double eraserRadiusPx;
  final Offset Function(NormalizedInkPoint pt) pointToPx;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    const virtualSize = Size(
      kInfiniteScratchpadWorldUnit,
      kInfiniteScratchpadWorldUnit,
    );
    final active = getActiveStroke();
    if (active != null) {
      drawSotaInkStroke(
        canvas,
        virtualSize,
        active,
        isDarkPaper: isDarkPaper,
        predictedTipPx: getPredictedTip(),
        pointToPx: pointToPx,
        baseWidthOverridePx:
            active.normalizedWidth * kInfiniteScratchpadWorldUnit * zoom,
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
  bool shouldRepaint(covariant _LiveInfinitePainter oldDelegate) =>
      oldDelegate.zoom != zoom ||
      oldDelegate.isDarkPaper != isDarkPaper ||
      oldDelegate.eraserRadiusPx != eraserRadiusPx;
}

class _CurvedResizeArcPainter extends CustomPainter {
  const _CurvedResizeArcPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final rect = Rect.fromLTWH(4, 4, size.width - 10, size.height - 10);
    canvas.drawArc(rect, 0.15, math.pi * 0.42, false, paint);
  }

  @override
  bool shouldRepaint(covariant _CurvedResizeArcPainter oldDelegate) =>
      oldDelegate.color != color;
}
