import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/platform_profile.dart';
import '../../core/rust_bridge.dart';
import '../../core/window_chrome.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../bridge/ai_companion.dart';
import '../ink/stylus_ink_overlay.dart';
import '../library/library_home_page.dart';
import 'annotation_model.dart';
import 'area_clip_overlay.dart';
import 'command_palette.dart';
import 'margin_scratchpad.dart';
import 'notes_sidebar.dart';
import 'paper_tint_filter.dart';
import 'reader_chrome.dart';
import 'smart_layout_helper.dart';

/// macOS-tactile & OPPO Pad 5 120Hz PDFium Reading Sanctuary.
///
/// Features HiDPI Retina rendering, symmetric 2-up spread, draggable split view,
/// semantic highlights + 3x formula area clipping + Notes drawer, Obsidian export,
/// in-place link preview, vector stroke eraser, and per-page dot-grid margin scratchpad.
class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({
    super.key,
    required this.entry,
    required this.isDark,
    required this.onToggleDark,
    required this.initialPreset,
    required this.onPaperPresetChanged,
    this.onDocumentUpdated,
    required this.rust,
    this.dbPath,
  });

  final LibraryDocEntry entry;
  final bool isDark;
  final VoidCallback onToggleDark;
  final PaperTintPreset initialPreset;
  final ValueChanged<PaperTintPreset> onPaperPresetChanged;
  final ValueChanged<LibraryDocEntry>? onDocumentUpdated;
  final RoseCoreBridge? rust;
  final String? dbPath;

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  final PdfViewerController _primaryController = PdfViewerController();
  final PdfViewerController _secondaryController = PdfViewerController();
  late final PdfTextSearcher _textSearcher;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  late final RoseDeviceProfile _profile;
  late PaperTintPreset _paperPreset;
  late bool _isPaperMode;
  bool _twoPageSpread = false;
  bool _spreadCoverPage = false;
  bool _showOutline = false;
  bool _showNotes = false;
  bool _showMarginPad = false;
  bool _splitView = false;
  double _splitRatio = 0.5;
  bool _isDraggingSplit = false;
  bool _zenMode = false;
  bool _showSearch = false;
  bool _showAppearance = false;
  bool _showQuickJump = false;
  bool _clipMode = false;
  bool _colorSafeShader = true;
  bool _autoCropEnabled = false;
  bool _columnZoomed = false;
  Offset? _lastDoubleTapLocal;
  final PdfAutoCropCache _autoCropCache = PdfAutoCropCache();

  // BYOK AI Companion state
  bool _showAiSheet = false;
  String? _aiQuotedText;
  Uint8List? _aiImageBytes;

  // Windows desktop calm auto-recede chrome (macOS Apple Books / Preview ergonomics)
  bool _chromeVisible = true;
  bool _hoveringChrome = false;
  Timer? _chromeHideTimer;

  // Ink tool state
  bool _inkMode = false;
  RoseInkTool _inkTool = RoseInkTool.pen;
  RoseInkTool _previousInkTool = RoseInkTool.eraser;
  RosePenNibStyle _penNibStyle = RosePenNibStyle.gel;
  int _penWidthIdx = 2; // 0..5 across 6 precision presets (default 0.6mm)
  double _penNormalizedWidth = 0.0030;
  double _highlighterNormalizedWidth = 0.0044;
  int _eraserSizeIdx = 2; // 0..4 across 5 area eraser diameters
  bool _holdToSnapShape = true;
  bool _gesturesEnabled = true;
  static const List<double> _eraserNormRadii = [
    0.009,
    0.015,
    0.024,
    0.038,
    0.056,
  ];
  static const List<double> _eraserPxRadii = [8.0, 14.0, 22.0, 34.0, 50.0];
  late bool _palmRejection;
  RoseSemanticColor _inkSemantic = RoseSemanticColor.ceruleanBlue;

  // Per-document saved infinite notebooks (`null` = per-page quick scratchpad)
  List<DocInfiniteNotebookMeta> _docNotebooks = const [];
  int? _selectedNotebookSlotId;

  /// Strokes stored per PDF page number (or `kMarginScratchpadPageOffset + page`
  /// or `kDocNotebookSlotBase + slotId`).
  final Map<int, List<NormalizedInkStroke>> _strokesByPage = {};
  final List<_InkUndoCommand> _undoStack = [];

  // Palm-proof StarNote / Procreate multi-finger tap tracker
  final Map<int, Offset> _activeTouchStarts = {};
  final List<Offset> _batchTouchPositions = [];
  int _touchBatchMaxFingers = 0;
  int _touchBatchStartMs = 0;
  bool _touchBatchMoved = false;
  bool _touchBatchInvalidated = false;
  bool _isStylusDown = false;
  int _lastStylusActivityMs = 0;
  String? _gestureHudText;
  Timer? _gestureHudTimer;

  /// Text highlights & area clips persisted in Rust SQLite.
  final List<RoseAnnotation> _annotations = [];
  PdfTextSelection? _activeSelection;
  bool _hasSelectedText = false;
  static int _annotCounter = 0;

  String? _clipsBaseDir;

  /// In-place draggable & pinnable floating preview for internal PDF links (`[12]`, `Fig. 3`, etc.).
  PdfDocument? _loadedDocument;
  PdfDest? _previewDest;
  Offset? _previewOffset;
  bool _previewPinned = false;

  List<PdfOutlineNode> _outline = const [];
  late int _currentPage;
  late int _totalPages;

  @override
  void initState() {
    super.initState();
    _profile = RoseDeviceProfile.current();
    _palmRejection = _profile.defaultPalmRejection;
    _paperPreset = widget.initialPreset;
    _isPaperMode = widget.entry.isPaper;
    _currentPage = widget.entry.currentPage.clamp(1, 999999);
    _totalPages = widget.entry.pageCount;
    _textSearcher = PdfTextSearcher(_primaryController)
      ..addListener(_onSearchUpdated);
    _loadPersistedData();
    _loadDocNotebooks();
    _resolveClipsDir();
    PaperTintFilter.ensureLoaded().then((prog) {
      if (prog != null && mounted) setState(() {});
    });
    if (_profile.isTouchTablet) {
      // Full-screen immersive reading on OPPO Pad 5 — hides Android system status/nav bars.
      WindowChrome.setImmersiveMode(true);
    } else {
      WindowChrome.setWindowTitle('${widget.entry.title} — RosePDF');
      WindowChrome.syncTheme(
        widget.isDark
            ? PrussianBlossomPalette.dark
            : PrussianBlossomPalette.light,
        matchReaderCanvas: true,
      );
      _scheduleChromeHide();
    }
  }

  @override
  void didUpdateWidget(covariant PdfReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_profile.isTouchTablet && oldWidget.isDark != widget.isDark) {
      WindowChrome.syncTheme(
        widget.isDark
            ? PrussianBlossomPalette.dark
            : PrussianBlossomPalette.light,
        matchReaderCanvas: true,
      );
    }
  }

  bool get _chromeLockedVisible =>
      _profile.isTouchTablet ||
      _hoveringChrome ||
      _showAppearance ||
      _showQuickJump ||
      _showSearch ||
      _showOutline ||
      _showNotes ||
      _showAiSheet ||
      _showMarginPad ||
      _inkMode ||
      _clipMode ||
      _hasSelectedText;

  void _wakeChrome() {
    if (_profile.isTouchTablet || _zenMode) return;
    if (!_chromeVisible && mounted) {
      setState(() => _chromeVisible = true);
    }
    _scheduleChromeHide();
  }

  void _scheduleChromeHide() {
    _chromeHideTimer?.cancel();
    if (_profile.isTouchTablet || _zenMode || _chromeLockedVisible) return;
    _chromeHideTimer = Timer(const Duration(milliseconds: 3800), () {
      if (!mounted || _zenMode || _chromeLockedVisible) return;
      setState(() => _chromeVisible = false);
    });
  }

  void _setHoveringChrome(bool hovering) {
    if (_profile.isTouchTablet) return;
    _hoveringChrome = hovering;
    if (hovering) {
      _chromeHideTimer?.cancel();
      if (!_chromeVisible && !_zenMode && mounted) {
        setState(() => _chromeVisible = true);
      }
    } else {
      _scheduleChromeHide();
    }
  }

  Future<void> _resolveClipsDir() async {
    try {
      final dir = await getApplicationSupportDirectory();
      if (mounted) {
        setState(() => _clipsBaseDir = dir.path);
      }
    } catch (_) {}
  }

  void _loadPersistedData() {
    final rust = widget.rust;
    final dbPath = widget.dbPath;
    if (rust == null || dbPath == null) return;

    final inkRows = rust.listInkStrokes(dbPath, widget.entry.docId);
    for (final row in inkRows) {
      final stroke = NormalizedInkStroke.fromRustJson(row);
      _strokesByPage.putIfAbsent(stroke.pageNumber, () => []).add(stroke);
      _undoStack.add(_UndoAddStroke(stroke));
    }

    final annotRows = rust.listAnnotations(dbPath, widget.entry.docId);
    _annotations
      ..clear()
      ..addAll(annotRows.map(RoseAnnotation.fromRustJson));
  }

  LibraryDocEntry _currentDocSnapshot() => widget.entry.copyWith(
        isPaper: _isPaperMode,
        pageCount: _totalPages,
        currentPage: _currentPage,
        lastOpenedMs: DateTime.now().millisecondsSinceEpoch,
      );

  void _notifyDocState() {
    widget.onDocumentUpdated?.call(_currentDocSnapshot());
  }

  @override
  void dispose() {
    _chromeHideTimer?.cancel();
    _gestureHudTimer?.cancel();
    if (!_profile.isTouchTablet) {
      WindowChrome.syncTheme(
        widget.isDark
            ? PrussianBlossomPalette.dark
            : PrussianBlossomPalette.light,
        matchReaderCanvas: false,
      );
      WindowChrome.setWindowTitle('RosePDF');
    }
    WindowChrome.setImmersiveMode(false);
    _textSearcher.removeListener(_onSearchUpdated);
    _textSearcher.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _dismissPopovers() {
    if (_showAppearance || _showQuickJump) {
      setState(() {
        _showAppearance = false;
        _showQuickJump = false;
      });
    }
  }

  void _setZenMode(bool enabled) {
    setState(() {
      _zenMode = enabled;
      if (enabled) {
        _showAppearance = false;
        _showQuickJump = false;
      }
    });
    // Keep OPPO Pad 5 full-screen immersive even when exiting Zen mode (clock pill replaces system bar).
    if (_profile.isTouchTablet) {
      WindowChrome.setImmersiveMode(true);
    } else {
      WindowChrome.setImmersiveMode(enabled);
    }
  }

  void _onSearchUpdated() {
    if (mounted) setState(() {});
  }

  Future<void> _loadOutline(PdfDocument doc) async {
    final outline = await doc.loadOutline();
    if (!mounted) return;
    setState(() {
      _loadedDocument = doc;
      _outline = outline;
      _totalPages = doc.pages.length;
    });
    _notifyDocState();
  }

  void _fitWidth(
    PdfViewerController controller, {
    Duration duration = const Duration(milliseconds: 180),
  }) {
    if (!controller.isReady) return;
    controller.setZoom(
      controller.centerPosition,
      controller.coverScale,
      duration: duration,
    );
  }

  void _zoomBy(PdfViewerController controller, double factor) {
    if (!controller.isReady) return;
    final target = (controller.currentZoom * factor).clamp(
      controller.minScale,
      controller.maxScale,
    );
    controller.setZoom(controller.centerPosition, target);
  }

  void _scheduleRefit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        _fitWidth(_primaryController);
        if (_splitView) _fitWidth(_secondaryController);
      });
    });
  }

  void _toggleSplitView() {
    setState(() {
      _splitView = !_splitView;
      if (_splitView) _twoPageSpread = false;
    });
    _scheduleRefit();
  }

  void _toggleTwoPageSpread() {
    setState(() {
      _twoPageSpread = !_twoPageSpread;
      if (_twoPageSpread) _splitView = false;
    });
    _scheduleRefit();
  }

  void _toggleOutline() {
    setState(() {
      _showOutline = !_showOutline;
      _showAppearance = false;
      _showQuickJump = false;
    });
  }

  void _toggleNotes() {
    setState(() {
      _showNotes = !_showNotes;
      _showAppearance = false;
      _showQuickJump = false;
      if (_showNotes) {
        _showMarginPad = false;
        _showAiSheet = false;
      }
    });
  }

  void _openAiCompanion({String? quotedText, Uint8List? imageBytes}) {
    MacMotion.hapticImpact();
    setState(() {
      _aiQuotedText = quotedText;
      _aiImageBytes = imageBytes;
      _showAiSheet = true;
      _showNotes = false;
      _showAppearance = false;
      _showQuickJump = false;
    });
  }

  Future<void> _askAiOnCurrentSelection() async {
    final sel = _activeSelection;
    if (sel == null || !sel.hasSelectedText) {
      _openAiCompanion();
      return;
    }
    final text = (await sel.getSelectedText()).trim();
    if (sel is PdfTextSelectionDelegate) {
      await sel.clearTextSelection();
    }
    if (!mounted) return;
    setState(() => _hasSelectedText = false);
    _openAiCompanion(quotedText: text);
  }

  Future<void> _askAiOnAnnotation(RoseAnnotation annot) async {
    Uint8List? pngBytes;
    if (annot.imageRelPath != null && _clipsBaseDir != null) {
      final normalized =
          annot.imageRelPath!.replaceAll('/', Platform.pathSeparator);
      final file = File('$_clipsBaseDir${Platform.pathSeparator}$normalized');
      if (file.existsSync()) {
        pngBytes = await file.readAsBytes();
      }
    }
    if (!mounted) return;
    _openAiCompanion(quotedText: annot.quotedText, imageBytes: pngBytes);
  }

  void _saveAiAnswerAsNote(String answer) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _annotCounter += 1;
    final annot = RoseAnnotation(
      id: 'ai_${now}_$_annotCounter',
      docId: widget.entry.docId,
      page: _currentPage,
      kind: RoseAnnotationKind.highlight,
      color: RoseSemanticColor.moonViolet,
      rects: const [],
      quotedText: _aiQuotedText ?? 'AI 伴读解读 · p.$_currentPage',
      comment: answer.trim(),
      updatedAtMs: now,
    );
    setState(() {
      _annotations.add(annot);
      _annotations.sort((a, b) {
        final pCmp = a.page.compareTo(b.page);
        return pCmp != 0 ? pCmp : a.updatedAtMs.compareTo(b.updatedAtMs);
      });
      _showAiSheet = false;
      _showNotes = true;
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveAnnotation(widget.dbPath!, annot.toRustJson());
    }
    _showGestureHud('已将 AI 解读存入批注栏');
  }

  Future<void> _applyAutoCropForPage(int pageNumber) async {
    if (!_autoCropEnabled) return;
    final doc = _loadedDocument;
    if (doc == null || !_primaryController.isReady) return;
    final bounds = await _autoCropCache.analyzePage(doc, pageNumber);
    if (!mounted || !_autoCropEnabled || !_primaryController.isReady) return;
    final targetZoom = (_primaryController.coverScale * bounds.zoomBoost).clamp(
      _primaryController.minScale,
      _primaryController.maxScale,
    );
    _primaryController.setZoom(
      _primaryController.centerPosition,
      targetZoom,
      duration: const Duration(milliseconds: 220),
    );
  }

  void _toggleAutoCrop() {
    setState(() {
      _autoCropEnabled = !_autoCropEnabled;
      _columnZoomed = false;
    });
    if (_autoCropEnabled) {
      _applyAutoCropForPage(_currentPage);
      _showGestureHud('已开启自动切白边');
    } else {
      _fitWidth(_primaryController);
      _showGestureHud('已还原原始页边距');
    }
  }

  void _handlePaperColumnDoubleTap(
    PdfViewerController controller,
    Size paneSize,
  ) {
    if (!_isPaperMode || _inkMode || _clipMode || !controller.isReady) return;
    MacMotion.hapticTick();
    if (_columnZoomed) {
      setState(() => _columnZoomed = false);
      if (_autoCropEnabled) {
        _applyAutoCropForPage(_currentPage);
      } else {
        _fitWidth(controller, duration: const Duration(milliseconds: 220));
      }
      return;
    }

    final tapX = _lastDoubleTapLocal?.dx ?? (paneSize.width * 0.5);
    final isLeftCol = tapX < paneSize.width * 0.5;
    final targetZoom = (controller.coverScale * 1.88).clamp(
      controller.minScale,
      controller.maxScale,
    );
    final curCenter = controller.centerPosition;
    // Shift horizontal focus cleanly toward the tapped left or right paper column.
    final shift = (paneSize.width * 0.24) / controller.currentZoom;
    final targetPos = Offset(
      curCenter.dx + (isLeftCol ? -shift : shift),
      curCenter.dy,
    );
    setState(() => _columnZoomed = true);
    controller.setZoom(
      targetPos,
      targetZoom,
      duration: const Duration(milliseconds: 240),
    );
  }

  void _toggleMarginPad() {
    setState(() {
      _showMarginPad = !_showMarginPad;
      _showAppearance = false;
      _showQuickJump = false;
      if (_showMarginPad) {
        _showNotes = false;
        _inkMode = true;
        _clipMode = false;
      }
    });
  }

  void _toggleClipMode() {
    setState(() {
      _clipMode = !_clipMode;
      _showAppearance = false;
      _showQuickJump = false;
      if (_clipMode) _inkMode = false;
    });
  }

  void _openSearch() {
    setState(() {
      _showSearch = true;
      _showAppearance = false;
      _showQuickJump = false;
      _zenMode = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    setState(() => _showSearch = false);
    _searchController.clear();
    _textSearcher.resetTextSearch();
  }

  void _stepSearchMatch(int delta) {
    final total = _textSearcher.matches.length;
    if (total == 0) return;
    final current = _textSearcher.currentIndex ?? -1;
    final next = (current + delta + total) % total;
    _textSearcher.goToMatchOfIndex(next);
  }

  /// Captures a crisp 3x PDFium PNG sub-rectangle for formulas/figures and persists it.
  Future<void> _captureAreaClip(
    int pageNumber,
    RoseNormalizedRect rect,
  ) async {
    final doc = _loadedDocument;
    if (doc == null) return;
    final pageIdx = (pageNumber - 1).clamp(0, doc.pages.length - 1);
    final page = doc.pages[pageIdx];

    MacMotion.hapticTick();
    setState(() => _clipMode = false);

    String? relPath;
    final now = DateTime.now().millisecondsSinceEpoch;
    _annotCounter += 1;
    final clipId = 'clip_${now}_$_annotCounter';

    try {
      final baseDir =
          _clipsBaseDir ?? (await getApplicationSupportDirectory()).path;
      _clipsBaseDir = baseDir;

      const renderScale = 3.0;
      final fullW = page.width * renderScale;
      final fullH = page.height * renderScale;
      final cropX = (rect.x * fullW).round().clamp(0, fullW.round() - 1);
      final cropY = (rect.y * fullH).round().clamp(0, fullH.round() - 1);
      final cropW = (rect.w * fullW).round().clamp(16, 4096);
      final cropH = (rect.h * fullH).round().clamp(16, 4096);

      final rendered = await page.render(
        x: cropX,
        y: cropY,
        width: cropW,
        height: cropH,
        fullWidth: fullW,
        fullHeight: fullH,
        backgroundColor: 0xFFFFFFFF,
      );

      if (rendered != null) {
        final uiImg = await rendered.createImage();
        final byteData = await uiImg.toByteData(format: ui.ImageByteFormat.png);
        rendered.dispose();
        uiImg.dispose();

        if (byteData != null) {
          final docClipsDir = Directory(
            '$baseDir${Platform.pathSeparator}clips${Platform.pathSeparator}${widget.entry.docId}',
          );
          await docClipsDir.create(recursive: true);
          final outFile = File(
            '${docClipsDir.path}${Platform.pathSeparator}$clipId.png',
          );
          await outFile.writeAsBytes(byteData.buffer.asUint8List());
          relPath = 'clips/${widget.entry.docId}/$clipId.png';
        }
      }
    } catch (_) {
      // Fallback: still record the coordinate clip even if disk write fails.
    }

    final annot = RoseAnnotation(
      id: clipId,
      docId: widget.entry.docId,
      page: pageNumber,
      kind: RoseAnnotationKind.areaClip,
      color: RoseSemanticColor.ceruleanBlue,
      rects: [rect],
      imageRelPath: relPath,
      updatedAtMs: now,
    );

    if (!mounted) return;
    setState(() {
      _annotations.add(annot);
      _annotations.sort((a, b) {
        final pCmp = a.page.compareTo(b.page);
        return pCmp != 0 ? pCmp : a.updatedAtMs.compareTo(b.updatedAtMs);
      });
      _showNotes = true;
      _showMarginPad = false;
    });

    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveAnnotation(widget.dbPath!, annot.toRustJson());
    }
    _primaryController.invalidate();
    if (_splitView) _secondaryController.invalidate();
    _scheduleRefit();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 300,
        content: Text('已框选摘录至批注栏 · p.$pageNumber'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _highlightCurrentSelection(
    RoseSemanticColor semantic, {
    bool askComment = false,
  }) async {
    final sel = _activeSelection;
    final doc = _loadedDocument;
    if (sel == null || !sel.hasSelectedText || doc == null) return;

    final ranges = await sel.getSelectedTextRanges();
    final quoted = (await sel.getSelectedText()).trim();
    if (ranges.isEmpty || quoted.isEmpty) return;

    String? comment;
    if (askComment && mounted) {
      comment = await _promptNoteDialog(initial: '');
      if (comment == null) return;
    }

    final firstRange = ranges.first;
    final pageNumber = firstRange.pageNumber;
    final pageIndex = (pageNumber - 1).clamp(0, doc.pages.length - 1);
    final page = doc.pages[pageIndex];

    final pdfRects = firstRange.pageText.fragments.isEmpty
        ? [firstRange.bounds]
        : firstRange
            .enumerateFragmentBoundingRects()
            .map((f) => f.bounds)
            .toList();

    final normalizedRects = pdfRects.map((pr) {
      final r = pr.toRect(page: page, scaledPageSize: const Size(1.0, 1.0));
      return RoseNormalizedRect(
        x: r.left.clamp(0.0, 1.0),
        y: r.top.clamp(0.0, 1.0),
        w: r.width.clamp(0.0, 1.0),
        h: r.height.clamp(0.0, 1.0),
      );
    }).toList();

    final now = DateTime.now().millisecondsSinceEpoch;
    _annotCounter += 1;
    final annot = RoseAnnotation(
      id: 'hl_${now}_$_annotCounter',
      docId: widget.entry.docId,
      page: pageNumber,
      kind: RoseAnnotationKind.highlight,
      color: semantic,
      rects: normalizedRects,
      quotedText: quoted.replaceAll(RegExp(r'\s+'), ' '),
      comment: (comment != null && comment.trim().isNotEmpty)
          ? comment.trim()
          : null,
      updatedAtMs: now,
    );

    setState(() {
      _annotations.add(annot);
      _annotations.sort((a, b) {
        final pCmp = a.page.compareTo(b.page);
        return pCmp != 0 ? pCmp : a.updatedAtMs.compareTo(b.updatedAtMs);
      });
      _hasSelectedText = false;
    });

    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveAnnotation(widget.dbPath!, annot.toRustJson());
    }
    if (sel is PdfTextSelectionDelegate) {
      await sel.clearTextSelection();
    }
    _primaryController.invalidate();
    if (_splitView) _secondaryController.invalidate();
  }

  Future<String?> _promptNoteDialog({required String initial}) {
    final controller = TextEditingController(text: initial);
    final p = context.rose;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.cardStrong,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: p.border),
        ),
        title: Text('批注笔记', style: Theme.of(ctx).textTheme.titleMedium),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 4,
            style: Theme.of(ctx).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: '写下你的思考、推导或 Obsidian [[双链]]...',
              hintStyle: Theme.of(ctx).textTheme.bodySmall,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: p.border),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: p.primary,
              foregroundColor: p.primaryForeground,
            ),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _editAnnotationComment(RoseAnnotation annot) async {
    final text = await _promptNoteDialog(initial: annot.comment ?? '');
    if (text == null || !mounted) return;
    final updated = annot.copyWith(
      comment: text.trim().isEmpty ? null : text.trim(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      final idx = _annotations.indexWhere((a) => a.id == annot.id);
      if (idx >= 0) _annotations[idx] = updated;
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveAnnotation(widget.dbPath!, updated.toRustJson());
    }
  }

  void _deleteAnnotation(RoseAnnotation annot) {
    setState(() {
      _annotations.removeWhere((a) => a.id == annot.id);
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.deleteAnnotation(
        widget.dbPath!,
        annot.id,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    _primaryController.invalidate();
    if (_splitView) _secondaryController.invalidate();
  }

  String _generateObsidianMarkdown({String? existing}) {
    final docJson = _currentDocSnapshot().toRustJson(_paperPreset);
    final annotsJson = _annotations.map((a) => a.toRustJson()).toList();
    final merged = widget.rust?.mergeObsidianNote(
      existingMarkdown: existing,
      docJson: docJson,
      annotationsJson: annotsJson,
    );
    if (merged != null) return merged;

    final buf = StringBuffer('# ${widget.entry.title}\n\n');
    for (final a in _annotations) {
      buf.writeln(
        '> [!${a.color.obsidianCallout}] ${a.color.label} · p.${a.page}',
      );
      if (a.quotedText != null) buf.writeln('> ${a.quotedText}');
      if (a.imageRelPath != null) buf.writeln('> ![[${a.imageRelPath}]]');
      if (a.comment != null) buf.writeln('>\n> *${a.comment}*');
      buf.writeln();
    }
    return buf.toString();
  }

  void _copyObsidianMarkdown() {
    final md = _generateObsidianMarkdown();
    Clipboard.setData(ClipboardData(text: md));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 340,
        content: Text('已复制 Obsidian 笔记（共 ${_annotations.length} 条摘录）'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _exportObsidianFile() async {
    final safeName =
        widget.entry.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final md = _generateObsidianMarkdown();
    final savedUri = await FilePicker.saveFile(
      dialogTitle: '导出 Obsidian Markdown 笔记',
      fileName: '$safeName.md',
      bytes: Uint8List.fromList(utf8.encode(md)),
      mimeType: 'text/markdown',
      windowsOptions: const WindowsOptions(saveExtensions: ['md']),
    );
    if (savedUri == null || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 360,
        content: Text('已导出 Obsidian 笔记：${savedUri.pathSegments.last}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _copyObsidianDeepLink() {
    final uri = widget.rust?.buildDeepLink(widget.entry.docId, _currentPage) ??
        'rosepdf://open?doc=${widget.entry.docId}&page=$_currentPage';
    final md = '[${widget.entry.title} · p.$_currentPage]($uri)';
    Clipboard.setData(ClipboardData(text: md));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 320,
        content: Text('已复制 Obsidian 回链 · p.$_currentPage'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _paintAnnotations(Canvas canvas, Rect pageRect, PdfPage page) {
    final brightness = Theme.of(context).brightness;
    final isDarkPaper = _paperPreset.isDark;
    for (final annot in _annotations) {
      if (annot.page != page.pageNumber) continue;

      if (annot.kind == RoseAnnotationKind.areaClip) {
        final accent = annot.color.inkFor(brightness);
        final borderPaint = Paint()
          ..color = accent.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        final fillPaint = Paint()
          ..color = accent.withValues(alpha: 0.06)
          ..style = PaintingStyle.fill;
        for (final nr in annot.rects) {
          final drawRect = Rect.fromLTWH(
            pageRect.left + nr.x * pageRect.width,
            pageRect.top + nr.y * pageRect.height,
            nr.w * pageRect.width,
            nr.h * pageRect.height,
          );
          final rr = RRect.fromRectAndRadius(drawRect, const Radius.circular(3));
          canvas.drawRRect(rr, fillPaint);
          canvas.drawRRect(rr, borderPaint);
        }
        continue;
      }

      final paint = Paint()
        ..color = annot.color.highlightFor(brightness)
        ..style = PaintingStyle.fill
        ..blendMode = isDarkPaper ? BlendMode.srcOver : BlendMode.multiply;
      for (final nr in annot.rects) {
        final drawRect = Rect.fromLTWH(
          pageRect.left + nr.x * pageRect.width,
          pageRect.top + nr.y * pageRect.height,
          nr.w * pageRect.width,
          nr.h * pageRect.height,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(drawRect, const Radius.circular(2)),
          paint,
        );
      }
    }
  }

  void _openCommandPalette() {
    RoseCommandPalette.show(
      context,
      totalPages: _totalPages,
      onJumpToPage: (page) {
        if (_primaryController.isReady) {
          _primaryController.goToPage(pageNumber: page);
        }
      },
      actions: [
        PaletteAction(
          icon: Icons.auto_awesome_rounded,
          title: '打开 AI 伴读与公式解读（BYOK）',
          keywords: 'ai translate formula explain 翻译 解读 公式 伴读',
          onExecute: () => _openAiCompanion(),
        ),
        PaletteAction(
          icon: Icons.crop_rounded,
          title: _autoCropEnabled ? '关闭自动切白边' : '开启自动切白边（放大正文）',
          keywords: 'crop margin trim 切白边 页边距',
          onExecute: _toggleAutoCrop,
        ),
        PaletteAction(
          icon: Icons.crop_free_rounded,
          title: _clipMode ? '退出框选公式/图表' : '框选公式或图表摘录（3x 清晰截图）',
          shortcut: 'Ctrl+Shift+S',
          keywords: 'clip formula figure screenshot 框选 公式 图表 截图',
          onExecute: _toggleClipMode,
        ),
        PaletteAction(
          icon: Icons.grid_on_rounded,
          title: _showMarginPad ? '收起页边点阵演算区' : '展开页边点阵演算区（手写草稿）',
          keywords: 'margin scratchpad draft 留白 演算 草稿',
          onExecute: _toggleMarginPad,
        ),
        PaletteAction(
          icon: Icons.search_rounded,
          title: '页内全文搜索',
          shortcut: 'Ctrl+F',
          keywords: 'search find 搜索 查找',
          onExecute: _openSearch,
        ),
        PaletteAction(
          icon: Icons.format_quote_rounded,
          title: _showNotes ? '收起摘录与批注栏' : '展开摘录与批注栏',
          shortcut: 'Ctrl+E',
          keywords: 'notes highlights annotations 批注 摘录 高亮',
          onExecute: _toggleNotes,
        ),
        PaletteAction(
          icon: Icons.save_alt_rounded,
          title: '导出 Obsidian .md 笔记',
          keywords: 'obsidian export markdown 导出 笔记',
          onExecute: _exportObsidianFile,
        ),
        PaletteAction(
          icon: _isPaperMode
              ? Icons.menu_book_outlined
              : Icons.article_outlined,
          title: _isPaperMode ? '归类为书籍模式' : '归类为论文模式',
          keywords: 'book paper mode 书籍 论文 模式',
          onExecute: () {
            setState(() => _isPaperMode = !_isPaperMode);
            _notifyDocState();
          },
        ),
        PaletteAction(
          icon: Icons.vertical_split_outlined,
          title: _splitView ? '关闭同文档分屏' : '开启同文档分屏对照',
          shortcut: 'Ctrl+\\',
          keywords: 'split 分屏 对照',
          onExecute: _toggleSplitView,
        ),
        PaletteAction(
          icon: Icons.auto_stories_outlined,
          title: _twoPageSpread ? '切换为单栏连续滚动' : '开启双页并排阅读',
          keywords: 'spread book facing 双页 对开 书籍',
          onExecute: _toggleTwoPageSpread,
        ),
        if (_twoPageSpread)
          PaletteAction(
            icon: Icons.book_outlined,
            title: _spreadCoverPage ? '双页：第 1-2 页并排（无左留白）' : '双页：第 1 页单独作为封面',
            keywords: 'cover spread 封面 单页',
            onExecute: () {
              setState(() => _spreadCoverPage = !_spreadCoverPage);
              _scheduleRefit();
            },
          ),
        PaletteAction(
          icon: Icons.toc_rounded,
          title: _showOutline ? '收起目录大纲' : '展开目录大纲',
          shortcut: 'Ctrl+B',
          keywords: 'toc outline 目录 大纲',
          onExecute: _toggleOutline,
        ),
        PaletteAction(
          icon: Icons.fit_screen_outlined,
          title: '页面适应宽度',
          shortcut: 'Ctrl+0',
          keywords: 'fit width zoom 适应 缩放',
          onExecute: () {
            _fitWidth(_primaryController);
            if (_splitView) _fitWidth(_secondaryController);
          },
        ),
        PaletteAction(
          icon: Icons.edit_outlined,
          title: _inkMode ? '退出手写批注' : '开启手写批注',
          keywords: 'ink pen stylus 手写 批注',
          onExecute: () => setState(() {
            _inkMode = !_inkMode;
            if (_inkMode) _clipMode = false;
          }),
        ),
        PaletteAction(
          icon: Icons.fullscreen_rounded,
          title: _zenMode ? '退出专注模式' : '进入专注模式（隐藏顶栏）',
          keywords: 'zen focus fullscreen 专注 全屏',
          onExecute: () => _setZenMode(!_zenMode),
        ),
        PaletteAction(
          icon: Icons.link_rounded,
          title: '复制 Obsidian 双向回链',
          keywords: 'obsidian link uri 回链 链接',
          onExecute: _copyObsidianDeepLink,
        ),
        PaletteAction(
          icon: widget.isDark
              ? Icons.wb_sunny_outlined
              : Icons.nights_stay_outlined,
          title: widget.isDark ? '切换为浅色 · 宣纸青花' : '切换为深色 · 普鲁士蓝晒',
          keywords: 'theme dark light 主题 深色 浅色',
          onExecute: widget.onToggleDark,
        ),
        for (final preset in PaperTintPreset.values)
          PaletteAction(
            icon: Icons.palette_outlined,
            title: '纸面色调：${preset.label}',
            keywords: 'paper tint ${preset.id} 纸面 护眼',
            onExecute: () {
              setState(() => _paperPreset = preset);
              widget.onPaperPresetChanged(preset);
            },
          ),
      ],
    );
  }

  void _showGestureHud(String message) {
    _gestureHudTimer?.cancel();
    setState(() => _gestureHudText = message);
    _gestureHudTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _gestureHudText = null);
    });
  }

  Future<void> _loadDocNotebooks() async {
    final loaded = await DocNotebookStore.load(widget.entry.docId);
    if (!mounted) return;
    setState(() => _docNotebooks = loaded);
  }

  Future<void> _createDocNotebook(String title) async {
    final nextSlot = _docNotebooks.isEmpty
        ? 1
        : (_docNotebooks.map((n) => n.slotId).reduce(math.max) + 1);
    final nb = DocInfiniteNotebookMeta(
      slotId: nextSlot,
      title: title,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final updated = [..._docNotebooks, nb];
    setState(() {
      _docNotebooks = updated;
      _selectedNotebookSlotId = nextSlot;
    });
    await DocNotebookStore.save(widget.entry.docId, updated);
    _showGestureHud('已创建专属无界笔记 · $title');
  }

  Future<void> _deleteDocNotebook(int slotId) async {
    final storageKey = kDocNotebookSlotBase + slotId;
    _clearPageStrokes(storageKey);
    final updated = _docNotebooks.where((n) => n.slotId != slotId).toList();
    setState(() {
      _docNotebooks = updated;
      if (_selectedNotebookSlotId == slotId) {
        _selectedNotebookSlotId = null;
      }
    });
    await DocNotebookStore.save(widget.entry.docId, updated);
  }

  double get _activeNormalizedWidth =>
      _inkTool == RoseInkTool.highlighter
          ? _highlighterNormalizedWidth
          : _penNormalizedWidth;

  void _setActiveNormalizedWidth(double w) {
    final clamped = w.clamp(0.0010, 0.0120);
    setState(() {
      if (_inkTool == RoseInkTool.highlighter) {
        _highlighterNormalizedWidth = clamped;
      } else {
        _penNormalizedWidth = clamped;
      }
    });
  }

  void _markStylusActivity() {
    _lastStylusActivityMs = DateTime.now().millisecondsSinceEpoch;
    _touchBatchInvalidated = true;
  }

  String _toolDisplayName(RoseInkTool tool) => switch (tool) {
        RoseInkTool.pen => switch (_penNibStyle) {
            RosePenNibStyle.gel => '中性笔',
            RosePenNibStyle.ballpoint => '圆珠笔',
            RosePenNibStyle.fountain => '普鲁士钢笔',
          },
        RoseInkTool.highlighter => '斜头荧光笔',
        RoseInkTool.eraser => '精准区域橡皮',
      };

  void _selectInkTool(RoseInkTool next) {
    setState(() {
      if (next != _inkTool) {
        _previousInkTool = _inkTool;
        _inkTool = next;
      }
      _clipMode = false;
    });
  }

  void _swapPreviousInkTool() {
    MacMotion.hapticImpact();
    setState(() {
      if (!_inkMode) {
        _inkMode = true;
        _clipMode = false;
      } else {
        final next = _previousInkTool == _inkTool
            ? (_inkTool == RoseInkTool.eraser
                ? RoseInkTool.pen
                : RoseInkTool.eraser)
            : _previousInkTool;
        _previousInkTool = _inkTool;
        _inkTool = next;
        _clipMode = false;
      }
    });
    _showGestureHud('双指切换 · ${_toolDisplayName(_inkTool)}');
  }

  void _handleMultiFingerHover(PointerHoverEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _markStylusActivity();
    }
  }

  void _handleMultiFingerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _isStylusDown = true;
      _markStylusActivity();
      return;
    }
    if (!_gesturesEnabled || event.kind != PointerDeviceKind.touch) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    // Shield against resting palm when stylus is down, hovering, or just lifted (<700ms).
    if (_isStylusDown || (now - _lastStylusActivityMs) < 700) {
      _touchBatchInvalidated = true;
      return;
    }

    // Reject large palm-like contact patches (OPPO Pad 5 reports palm radius > 26px).
    if (event.radiusMajor > 26.0) {
      _touchBatchInvalidated = true;
      return;
    }

    if (_activeTouchStarts.isEmpty) {
      _touchBatchStartMs = now;
      _touchBatchMaxFingers = 0;
      _touchBatchMoved = false;
      _touchBatchInvalidated = false;
      _batchTouchPositions.clear();
    } else if (now - _touchBatchStartMs > 110) {
      // Subsequent finger arrived too late (e.g. resting hand, not a crisp simultaneous tap).
      _touchBatchInvalidated = true;
    }

    _activeTouchStarts[event.pointer] = event.position;
    _batchTouchPositions.add(event.position);
    if (_activeTouchStarts.length > _touchBatchMaxFingers) {
      _touchBatchMaxFingers = _activeTouchStarts.length;
    }
  }

  void _handleMultiFingerMove(PointerMoveEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _markStylusActivity();
      return;
    }
    if (!_gesturesEnabled || event.kind != PointerDeviceKind.touch) return;
    if (event.radiusMajor > 26.0) {
      _touchBatchInvalidated = true;
      return;
    }
    final start = _activeTouchStarts[event.pointer];
    if (start != null && (event.position - start).distance > 14.0) {
      _touchBatchMoved = true;
    }
  }

  void _handleMultiFingerCancel(PointerCancelEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _isStylusDown = false;
      _markStylusActivity();
      return;
    }
    // CRITICAL: Android/ColorOS palm rejection fires PointerCancelEvent — NEVER treat as tap!
    _touchBatchInvalidated = true;
    _activeTouchStarts.remove(event.pointer);
    if (_activeTouchStarts.isEmpty) {
      _touchBatchMaxFingers = 0;
      _touchBatchMoved = false;
      _batchTouchPositions.clear();
    }
  }

  void _handleMultiFingerUp(PointerUpEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _isStylusDown = false;
      _markStylusActivity();
      return;
    }
    if (!_gesturesEnabled || event.kind != PointerDeviceKind.touch) return;
    _activeTouchStarts.remove(event.pointer);
    if (_activeTouchStarts.isNotEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsedMs = now - _touchBatchStartMs;
    final fingers = _touchBatchMaxFingers;
    final moved = _touchBatchMoved;
    final invalid = _touchBatchInvalidated;
    final positions = List<Offset>.of(_batchTouchPositions);
    _touchBatchMaxFingers = 0;
    _touchBatchMoved = false;
    _touchBatchInvalidated = false;
    _batchTouchPositions.clear();

    if (invalid ||
        moved ||
        elapsedMs > 220 ||
        _isStylusDown ||
        (now - _lastStylusActivityMs) < 700) {
      return;
    }

    // Verify natural fingertip spacing (22..280px) for 2-finger tap to reject palm heel splits
    if (fingers == 2 && positions.length >= 2) {
      final sep = (positions[0] - positions[1]).distance;
      if (sep < 22.0 || sep > 280.0) return;
      _swapPreviousInkTool();
    } else if (fingers == 3) {
      if (_undoStack.isNotEmpty) {
        MacMotion.hapticImpact();
        _undoLastStroke();
        _showGestureHud('三指轻敲 · 已撤销');
      }
    }
  }

  void _addStroke(NormalizedInkStroke stroke) {
    setState(() {
      final prev = _strokesByPage[stroke.pageNumber] ?? const [];
      // Fresh immutable list reference guarantees split static RepaintBoundary updates cleanly.
      _strokesByPage[stroke.pageNumber] = [...prev, stroke];
      _undoStack.add(_UndoAddStroke(stroke));
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveInkStroke(
        widget.dbPath!,
        stroke.toRustJson(widget.entry.docId),
      );
    }
  }

  void _applyAreaErasePatches(int pageNumber, List<AreaErasePatch> patches) {
    if (patches.isEmpty) return;
    final list = List<NormalizedInkStroke>.of(
      _strokesByPage[pageNumber] ?? const [],
    );
    final now = DateTime.now().millisecondsSinceEpoch;

    setState(() {
      for (final patch in patches) {
        final idx = list.indexOf(patch.original);
        if (idx >= 0) {
          list.removeAt(idx);
          list.insertAll(idx, patch.replacements);
        }
      }
      _strokesByPage[pageNumber] = list;
      _undoStack.add(_UndoAreaErase(pageNumber, patches));
    });

    if (widget.rust != null && widget.dbPath != null) {
      for (final patch in patches) {
        widget.rust!.deleteInkStroke(widget.dbPath!, patch.original.id, now);
        for (final sub in patch.replacements) {
          widget.rust!.saveInkStroke(
            widget.dbPath!,
            sub.toRustJson(widget.entry.docId),
          );
        }
      }
    }
  }

  void _undoLastStroke() {
    if (_undoStack.isEmpty) return;
    final cmd = _undoStack.removeLast();
    final now = DateTime.now().millisecondsSinceEpoch;

    switch (cmd) {
      case _UndoAddStroke(:final stroke):
        final prev = _strokesByPage[stroke.pageNumber];
        if (prev != null) {
          _strokesByPage[stroke.pageNumber] =
              prev.where((s) => s.id != stroke.id).toList();
        }
        setState(() {});
        if (widget.rust != null && widget.dbPath != null) {
          widget.rust!.deleteInkStroke(widget.dbPath!, stroke.id, now);
        }
      case _UndoAreaErase(:final pageNumber, :final patches):
        final list = List<NormalizedInkStroke>.of(
          _strokesByPage[pageNumber] ?? const [],
        );
        setState(() {
          for (final patch in patches.reversed) {
            final repIds = patch.replacements.map((s) => s.id).toSet();
            list.removeWhere((s) => repIds.contains(s.id));
            list.add(patch.original);
          }
          _strokesByPage[pageNumber] = list;
        });
        if (widget.rust != null && widget.dbPath != null) {
          for (final patch in patches) {
            for (final sub in patch.replacements) {
              widget.rust!.deleteInkStroke(widget.dbPath!, sub.id, now);
            }
            widget.rust!.saveInkStroke(
              widget.dbPath!,
              patch.original.toRustJson(widget.entry.docId),
            );
          }
        }
    }
  }

  void _clearPageStrokes(int pageKey) {
    setState(() {
      _strokesByPage.remove(pageKey);
      _undoStack.removeWhere((cmd) => cmd.pageNumber == pageKey);
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.clearPageInk(
        widget.dbPath!,
        widget.entry.docId,
        pageKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  Color _resolveActiveInkColor(PrussianBlossomPalette p) {
    final inkBrightness =
        (_paperPreset.isDark || p.isDark) ? Brightness.dark : Brightness.light;
    return _inkTool == RoseInkTool.highlighter
        ? _inkSemantic.highlightFor(inkBrightness)
        : _inkSemantic.inkFor(inkBrightness);
  }

  Widget _buildPdfPane(
    PdfViewerController controller, {
    required bool isPrimary,
  }) {
    final p = context.rose;
    // Bypass full-screen GPU ImageFiltered saveLayer during active stylus writing so
    // OPPO Pad 5 achieves locked 120Hz zero-stickiness latency (<0.3ms per move)!
    final shaderActive = !_inkMode &&
        PaperTintFilter.canUseGpuShader(
          _paperPreset,
          enabled: _colorSafeShader,
        );
    final activeInkColor = _resolveActiveInkColor(p);

    final allowPanZoom = !_clipMode && (!_inkMode || _palmRejection);

    final PdfPageLayoutStrategy layoutStrategy = (_twoPageSpread && !_splitView)
        ? FacingPagesLayout(
            margin: 18,
            coverPage: _spreadCoverPage,
            fitMode: PdfFitMode.fill,
          )
        : const SequentialPagesLayout(
            spacing: 14,
            margin: 18,
            fitMode: PdfFitMode.fill,
          );

    Widget viewer = LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
        onDoubleTap: () =>
            _handlePaperColumnDoubleTap(controller, constraints.biggest),
        child: PdfViewer.file(
          widget.entry.filePath,
          controller: controller,
          initialPageNumber: isPrimary ? _currentPage : 1,
          params: PdfViewerParams(
            // When GLSL shader wraps the viewer, white background maps cleanly to uPaperColor!
            backgroundColor: shaderActive ? Colors.white : p.background,
            layoutStrategy: layoutStrategy,
            panEnabled: allowPanZoom,
            scaleEnabled: allowPanZoom,
            getPageRenderingScale: (context, page, ctrl, estimatedScale) {
              final dpr = MediaQuery.devicePixelRatioOf(context);
              final boosted = (estimatedScale * dpr * 1.35).clamp(2.2, 5.0);
              final maxSide =
                  page.width > page.height ? page.width : page.height;
              if (maxSide * boosted > 4200) {
                return 4200 / maxSide;
              }
              return boosted;
            },
            textSelectionParams: PdfTextSelectionParams(
              enabled: !_inkMode && !_clipMode,
              onTextSelectionChange: (selection) {
                if (!isPrimary) return;
                final hasText = selection.hasSelectedText;
                if (hasText != _hasSelectedText ||
                    _activeSelection != selection) {
                  setState(() {
                    _activeSelection = selection;
                    _hasSelectedText = hasText;
                  });
                }
              },
            ),
            linkHandlerParams: PdfLinkHandlerParams(
              linkColor: p.link.withValues(alpha: 0.14),
              onLinkTap: (link) {
                if (_inkMode || _clipMode) return;
                if (link.dest != null) {
                  MacMotion.hapticTick();
                  setState(() => _previewDest = link.dest);
                }
              },
            ),
            matchTextColor: const Color(0x66EBD08A),
            activeMatchTextColor: const Color(0x997EC4E2),
            pageImageColorFilter: shaderActive
                ? null
                : PaperTintFilter.colorFilterFor(_paperPreset),
            pageDropShadow: BoxShadow(
              color: p.isDark
                  ? const Color(0x45000000)
                  : const Color(0x16102A43),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
            pagePaintCallbacks: [
              _paintAnnotations,
              if (isPrimary) _textSearcher.pageTextMatchPaintCallback,
            ],
            onViewerReady: (document, ctrl) {
              if (isPrimary) {
                _loadOutline(document);
                if (_autoCropEnabled) _applyAutoCropForPage(_currentPage);
              }
            },
            onViewSizeChanged: (viewSize, oldViewSize, ctrl) {
              if (oldViewSize != null &&
                  (viewSize.width - oldViewSize.width).abs() > 1.0) {
                Future.microtask(() {
                  if (mounted && ctrl.isReady) {
                    ctrl.setZoom(
                      ctrl.centerPosition,
                      ctrl.coverScale,
                      duration: _isDraggingSplit
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                    );
                  }
                });
              }
            },
            onPageChanged: (pageNumber) {
              if (isPrimary &&
                  pageNumber != null &&
                  pageNumber != _currentPage) {
                setState(() {
                  _currentPage = pageNumber;
                  _columnZoomed = false;
                });
                _notifyDocState();
                if (_autoCropEnabled) _applyAutoCropForPage(pageNumber);
              }
            },
            pageOverlaysBuilder: (context, pageRect, page) => [
              Positioned.fill(
                child: PageInkOverlay(
                  pageNumber: page.pageNumber,
                  pageSize: pageRect.size,
                  inkEnabled: _inkMode && !_clipMode,
                  stylusOnlyPalmRejection: _palmRejection,
                  tool: _inkTool,
                  nibStyle: _penNibStyle,
                  // When GLSL shader wraps the viewer, pre-shader paper is white so multiply highlights preserve crisp text + vivid protected chroma!
                  isDarkPaper: _paperPreset.isDark && !shaderActive,
                  holdToSnapShape: _holdToSnapShape,
                  eraserNormalizedRadius: _eraserNormRadii[_eraserSizeIdx],
                  strokeColor: activeInkColor,
                  normalizedBaseWidth: _activeNormalizedWidth,
                  strokes: _strokesByPage[page.pageNumber] ?? const [],
                  onStrokeCommitted: _addStroke,
                  onAreaErased: (patches) =>
                      _applyAreaErasePatches(page.pageNumber, patches),
                  onStylusWritingChanged: (writing) {
                    _isStylusDown = writing;
                    _markStylusActivity();
                  },
                ),
              ),
              if (_clipMode)
                Positioned.fill(
                  child: AreaClipOverlay(
                    pageNumber: page.pageNumber,
                    pageSize: pageRect.size,
                    enabled: _clipMode,
                    onClipSelected: _captureAreaClip,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (shaderActive) {
      final imgFilter = PaperTintFilter.shaderImageFilterFor(_paperPreset);
      if (imgFilter != null) {
        viewer = ImageFiltered(imageFilter: imgFilter, child: viewer);
      }
    }

    return ClipRect(child: viewer);
  }

  Widget _buildOutlineNode(
    PdfOutlineNode node,
    int depth, {
    required bool autoCloseOnTap,
  }) {
    final p = context.rose;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(8.0 + depth * 12.0, 1, 8, 1),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () {
              MacMotion.hapticTick();
              final dest = node.dest;
              if (dest != null) {
                _primaryController.goToDest(dest);
              }
              if (autoCloseOnTap && mounted) {
                setState(() => _showOutline = false);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Text(
                node.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.foreground,
                      fontWeight: depth == 0 ? FontWeight.w600 : FontWeight.w400,
                      height: 1.35,
                    ),
              ),
            ),
          ),
        ),
        for (final child in node.children)
          _buildOutlineNode(
            child,
            depth + 1,
            autoCloseOnTap: autoCloseOnTap,
          ),
      ],
    );
  }

  Widget _buildOutlineSheetContent({required bool autoCloseOnTap}) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Row(
            children: [
              Text(
                '目录大纲',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_outline.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.foreground.withValues(
                      alpha: p.isDark ? 0.09 : 0.06,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_outline.length}',
                    style: textTheme.labelMedium?.copyWith(
                      color: p.mutedForeground,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              MacIconButton(
                icon: Icons.close_rounded,
                tooltip: '收起目录',
                size: 28,
                iconSize: 15,
                circular: true,
                onPressed: _toggleOutline,
              ),
            ],
          ),
        ),
        Expanded(
          child: _outline.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: p.foreground.withValues(
                              alpha: p.isDark ? 0.08 : 0.055,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.view_sidebar_outlined,
                            size: 20,
                            color: p.mutedForeground.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '本文档暂无内嵌目录',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 16),
                  children: _outline
                      .map(
                        (n) => _buildOutlineNode(
                          n,
                          0,
                          autoCloseOnTap: autoCloseOnTap,
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildReadingCanvas() {
    if (!_splitView) {
      return _buildPdfPane(_primaryController, isPrimary: true);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final dividerW = _profile.splitDividerHitWidth;
        final usableW =
            (constraints.maxWidth - dividerW).clamp(200.0, double.infinity);
        final leftW = usableW * _splitRatio;
        final rightW = usableW - leftW;
        return Row(
          children: [
            SizedBox(
              width: leftW,
              height: constraints.maxHeight,
              child: _buildPdfPane(_primaryController, isPrimary: true),
            ),
            ReaderSplitHandle(
              hitWidth: dividerW,
              alwaysShowHandle: !_profile.relyOnHover,
              onDragStart: () => setState(() => _isDraggingSplit = true),
              onDragDelta: (dx) {
                setState(() {
                  _splitRatio = ((leftW + dx) / usableW).clamp(0.25, 0.75);
                });
              },
              onDragEnd: () {
                setState(() => _isDraggingSplit = false);
                _fitWidth(_primaryController);
                _fitWidth(_secondaryController);
              },
              onDoubleTapReset: () {
                MacMotion.hapticImpact();
                setState(() => _splitRatio = 0.5);
                _scheduleRefit();
              },
            ),
            SizedBox(
              width: rightW,
              height: constraints.maxHeight,
              child: _buildPdfPane(_secondaryController, isPrimary: false),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final brightness = Theme.of(context).brightness;
    final mediaPadding = MediaQuery.paddingOf(context);
    final screenSize = MediaQuery.sizeOf(context);
    // In immersive full-screen on Android tablets, ignore zero/phantom top inset safely.
    final topInset = _profile.isTouchTablet ? 4.0 : mediaPadding.top;
    final bottomInset = _profile.isTouchTablet ? 6.0 : mediaPadding.bottom;

    final topChromeBottom = topInset + (_profile.isTouchTablet ? 56.0 : 50.0);
    final sheetBottom = bottomInset + (_inkMode ? 84.0 : 18.0);
    final isWideScreen = screenSize.width >= 900;

    final hasCurrentPageInk =
        (_strokesByPage[_currentPage]?.isNotEmpty ?? false);
    final activeNotebookMeta = _selectedNotebookSlotId == null
        ? null
        : _docNotebooks
            .where((n) => n.slotId == _selectedNotebookSlotId)
            .firstOrNull;
    final activeScratchpadKey = activeNotebookMeta != null
        ? activeNotebookMeta.storagePageKey
        : (kMarginScratchpadPageOffset + _currentPage);
    final activeScratchpadTitle = activeNotebookMeta != null
        ? activeNotebookMeta.title
        : 'p.$_currentPage · 无界草稿';
    final activeInkColor = _resolveActiveInkColor(p);

    final matchCount = _textSearcher.matches.length;
    final matchDisplay = _searchController.text.isEmpty
        ? ''
        : (matchCount == 0
            ? '0 / 0'
            : '${(_textSearcher.currentIndex ?? 0) + 1} / $matchCount');

    final hasActivePopover = _showAppearance || _showQuickJump;
    final hasCompactModalSheet = !isWideScreen &&
        !_zenMode &&
        (_showOutline || _showNotes);
    final showTextSelectionBar =
        _hasSelectedText && !_inkMode && !_clipMode && !_zenMode;
    final topAndDockVisible =
        !_zenMode && (_chromeVisible || _chromeLockedVisible);
    final showQuietPagePill =
        (_zenMode || !topAndDockVisible) && !_showSearch;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true):
            _toggleOutline,
        const SingleActivator(LogicalKeyboardKey.keyE, control: true):
            _toggleNotes,
        const SingleActivator(
          LogicalKeyboardKey.keyS,
          control: true,
          shift: true,
        ): _toggleClipMode,
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            _toggleSplitView,
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): () {
          _fitWidth(_primaryController);
          if (_splitView) _fitWidth(_secondaryController);
        },
        const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
            _zoomBy(_primaryController, 1.18),
        const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
            _zoomBy(_primaryController, 0.85),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_showAppearance || _showQuickJump) {
            _dismissPopovers();
          } else if (_clipMode) {
            setState(() => _clipMode = false);
          } else if (_previewDest != null) {
            setState(() => _previewDest = null);
          } else if (_showSearch) {
            _closeSearch();
          } else if (_zenMode) {
            _setZenMode(false);
          } else if (_inkMode) {
            setState(() => _inkMode = false);
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: p.background,
          body: MouseRegion(
            onHover: _profile.isTouchTablet ? null : (_) => _wakeChrome(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerHover: _handleMultiFingerHover,
              onPointerDown: _handleMultiFingerDown,
              onPointerMove: _handleMultiFingerMove,
              onPointerUp: _handleMultiFingerUp,
              onPointerCancel: _handleMultiFingerCancel,
              child: Stack(
                children: [
                  // Layer 0: 100% Full-bleed edge-to-edge PDF canvas (never squeezed by scratchpad!)
                  Positioned.fill(
                    child: _buildReadingCanvas(),
                  ),

              // Layer 1: Gentle tap-outside dismiss scrim for popovers & compact sheets
              if (hasActivePopover || hasCompactModalSheet)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {
                      setState(() {
                        _showAppearance = false;
                        _showQuickJump = false;
                        if (hasCompactModalSheet) {
                          _showOutline = false;
                          _showNotes = false;
                        }
                      });
                    },
                    child: AnimatedContainer(
                      duration: MacMotion.resolve(context, MacMotion.micro),
                      color: hasCompactModalSheet
                          ? Colors.black.withValues(alpha: p.isDark ? 0.24 : 0.10)
                          : Colors.transparent,
                    ),
                  ),
                ),

              // Layer 2: macOS Tahoe Floating Inset Sheets (Outline, Notes, Portrait Scratchpad)
              ReaderFloatingSheet(
                visible: _showOutline && !_zenMode,
                fromLeft: true,
                width: math.min(286.0, screenSize.width - 28),
                topOffset: topChromeBottom + 8,
                bottomOffset: sheetBottom,
                child: _buildOutlineSheetContent(
                  autoCloseOnTap: !isWideScreen,
                ),
              ),

              ReaderFloatingSheet(
                visible: _showNotes && !_zenMode,
                fromLeft: false,
                width: math.min(316.0, screenSize.width - 28),
                topOffset: topChromeBottom + 8,
                bottomOffset: sheetBottom,
                child: ReaderNotesSidebar(
                  annotations: _annotations,
                  clipsBaseDir: _clipsBaseDir,
                  onJumpToPage: (page) {
                    if (_primaryController.isReady) {
                      _primaryController.goToPage(pageNumber: page);
                    }
                    if (!isWideScreen && mounted) {
                      setState(() => _showNotes = false);
                    }
                  },
                  onEditComment: _editAnnotationComment,
                  onDeleteAnnotation: _deleteAnnotation,
                  onCopyObsidianMarkdown: _copyObsidianMarkdown,
                  onExportObsidianFile: _exportObsidianFile,
                  onAskAiAboutAnnotation: _askAiOnAnnotation,
                  onClose: _toggleNotes,
                ),
              ),

              // Right Floating BYOK AI Companion Sheet
              ReaderFloatingSheet(
                visible: _showAiSheet && !_zenMode,
                fromLeft: false,
                width: math.min(346.0, screenSize.width - 28),
                topOffset: topChromeBottom + 8,
                bottomOffset: sheetBottom,
                child: AiCompanionSheet(
                  quotedText: _aiQuotedText,
                  clipImageBytes: _aiImageBytes,
                  pageNumber: _currentPage,
                  onSaveAsNote: _saveAiAnswerAsNote,
                  onClose: () => setState(() => _showAiSheet = false),
                ),
              ),

              if (_showMarginPad)
                FloatingInfiniteScratchpad(
                  currentPage: _currentPage,
                  activeStoragePageKey: activeScratchpadKey,
                  activeTitle: activeScratchpadTitle,
                  notebooks: _docNotebooks,
                  selectedNotebookSlotId: _selectedNotebookSlotId,
                  paperPreset: _paperPreset,
                  stylusOnlyPalmRejection: _palmRejection,
                  tool: _inkTool,
                  nibStyle: _penNibStyle,
                  holdToSnapShape: _holdToSnapShape,
                  eraserRadiusPx: _eraserPxRadii[_eraserSizeIdx],
                  strokeColor: activeInkColor,
                  normalizedBaseWidth: _activeNormalizedWidth,
                  strokes: _strokesByPage[activeScratchpadKey] ?? const [],
                  viewportSize: screenSize,
                  safeTop: _zenMode ? topInset + 8 : topChromeBottom + 6,
                  safeBottom: bottomInset + (_inkMode ? 82 : 16),
                  onSelectPageQuickScratchpad: () =>
                      setState(() => _selectedNotebookSlotId = null),
                  onSelectNotebook: (slotId) =>
                      setState(() => _selectedNotebookSlotId = slotId),
                  onCreateNotebook: _createDocNotebook,
                  onDeleteNotebook: _deleteDocNotebook,
                  onStrokeCommitted: _addStroke,
                  onAreaErased: (patches) =>
                      _applyAreaErasePatches(activeScratchpadKey, patches),
                  onClearScratchpad: () =>
                      _clearPageStrokes(activeScratchpadKey),
                  onStylusActivity: _markStylusActivity,
                  onClose: _toggleMarginPad,
                ),

              // Layer 3: Contextual Floating Overlays (Area Clip hint, In-PDF Search, Ref Preview, Selection Bar)
              Positioned(
                top: _zenMode ? topInset + 14 : topChromeBottom + 8,
                left: 0,
                right: 0,
                child: Center(
                  child: MacSpringReveal(
                    visible: _clipMode,
                    alignment: Alignment.topCenter,
                    hiddenOffset: const Offset(0, -0.3),
                    child: MacGlassCapsule(
                      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.crop_free_rounded,
                            size: 16,
                            color: p.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '拖动框选公式或图表区域',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: p.foreground,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          const SizedBox(width: 8),
                          MacIconButton(
                            icon: Icons.close_rounded,
                            tooltip: '取消框选',
                            size: 24,
                            iconSize: 14,
                            circular: true,
                            onPressed: () => setState(() => _clipMode = false),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Frosted Floating In-PDF Search Pill (Ctrl+F)
              Positioned(
                top: _zenMode ? topInset + 12 : topChromeBottom + 8,
                right: 14,
                child: MacSpringReveal(
                  visible: _showSearch,
                  alignment: Alignment.topRight,
                  hiddenOffset: const Offset(0, -0.18),
                  child: SizedBox(
                    width: math.min(336.0, screenSize.width - 28),
                    child: MacGlassCapsule(
                      padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            size: 16,
                            color: p.mutedForeground,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocus,
                              onChanged: (q) {
                                if (q.trim().isEmpty) {
                                  _textSearcher.resetTextSearch();
                                } else {
                                  _textSearcher.startTextSearch(
                                    q,
                                    caseInsensitive: true,
                                  );
                                }
                              },
                              onSubmitted: (_) => _stepSearchMatch(1),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: p.foreground),
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: '搜索正文...',
                                hintStyle:
                                    Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ),
                          if (matchDisplay.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.foreground.withValues(alpha: 0.07),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                matchDisplay,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      fontSize: 11,
                                      color: p.mutedForeground,
                                    ),
                              ),
                            ),
                          MacIconButton(
                            icon: Icons.keyboard_arrow_up_rounded,
                            tooltip: '上一个匹配',
                            size: 28,
                            iconSize: 17,
                            circular: true,
                            onPressed: matchCount > 0
                                ? () => _stepSearchMatch(-1)
                                : null,
                          ),
                          MacIconButton(
                            icon: Icons.keyboard_arrow_down_rounded,
                            tooltip: '下一个匹配',
                            size: 28,
                            iconSize: 17,
                            circular: true,
                            onPressed: matchCount > 0
                                ? () => _stepSearchMatch(1)
                                : null,
                          ),
                          MacIconButton(
                            icon: Icons.close_rounded,
                            tooltip: '关闭搜索 (Esc)',
                            size: 28,
                            iconSize: 15,
                            circular: true,
                            onPressed: _closeSearch,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // In-place Draggable & Pinnable Reference / Figure Preview Card (ReadCube / LiquidText)
              if (_previewDest != null && _loadedDocument != null)
                Positioned(
                  left: (_previewOffset?.dx ?? 16.0)
                      .clamp(12.0, math.max(12.0, screenSize.width - 342.0)),
                  top: (_previewOffset?.dy ??
                          math.max(
                            topChromeBottom + 12,
                            screenSize.height - 418.0 - bottomInset,
                          ))
                      .clamp(
                    topInset + 12,
                    math.max(topInset + 12, screenSize.height - 260.0),
                  ),
                  child: SizedBox(
                    width: math.min(334.0, screenSize.width - 28),
                    height: 396,
                    child: MacFrostedSurface(
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) {
                              final base = _previewOffset ??
                                  Offset(
                                    16.0,
                                    math.max(
                                      topChromeBottom + 12,
                                      screenSize.height - 418.0 - bottomInset,
                                    ),
                                  );
                              setState(() {
                                _previewOffset = base + d.delta;
                                _previewPinned = true;
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 2, 2, 8),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.drag_indicator_rounded,
                                    size: 15,
                                    color: p.mutedForeground.withValues(
                                      alpha: 0.65,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.preview_outlined,
                                    size: 16,
                                    color: p.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '引用预览 · p.${_previewDest!.pageNumber}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: p.foreground,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                  const Spacer(),
                                  MacIconButton(
                                    icon: _previewPinned
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    tooltip: _previewPinned
                                        ? '已钉住便签（可自由拖动）'
                                        : '钉住为浮动便签',
                                    active: _previewPinned,
                                    size: 26,
                                    iconSize: 14,
                                    circular: true,
                                    onPressed: () => setState(
                                      () => _previewPinned = !_previewPinned,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  GestureDetector(
                                    onTap: () {
                                      MacMotion.hapticTick();
                                      final dest = _previewDest!;
                                      if (!_previewPinned) {
                                        setState(() => _previewDest = null);
                                      }
                                      _primaryController.goToDest(dest);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.primary.withValues(
                                          alpha: p.isDark ? 0.22 : 0.12,
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '跳转',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: p.primary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  MacIconButton(
                                    icon: Icons.close_rounded,
                                    tooltip: '关闭预览 (Esc)',
                                    size: 28,
                                    iconSize: 15,
                                    circular: true,
                                    onPressed: () => setState(() {
                                      _previewDest = null;
                                      _previewPinned = false;
                                      _previewOffset = null;
                                    }),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: PdfPageView(
                                document: _loadedDocument,
                                pageNumber: _previewDest!.pageNumber,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Text Selection Floating Semantic Highlight Capsule (zero straight dividers)
              Positioned(
                left: 16,
                right: 16,
                bottom: 20 + bottomInset,
                child: Center(
                  child: MacSpringReveal(
                    visible: showTextSelectionBar,
                    alignment: Alignment.bottomCenter,
                    hiddenOffset: const Offset(0, 0.35),
                    child: MacGlassCapsule(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final sem in RoseSemanticColor.values)
                            GestureDetector(
                              onTap: () {
                                MacMotion.hapticTick();
                                _highlightCurrentSelection(sem);
                              },
                              child: Tooltip(
                                message: '高亮 · ${sem.label}',
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 5),
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: sem.inkFor(brightness),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: p.cardStrong,
                                      width: 1.8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          MacTonalGroup(
                            padding: const EdgeInsets.all(2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MacIconButton(
                                  icon: Icons.auto_awesome_rounded,
                                  tooltip: 'AI 伴读翻译与解读',
                                  size: 32,
                                  iconSize: 17,
                                  circular: true,
                                  onPressed: _askAiOnCurrentSelection,
                                ),
                                MacIconButton(
                                  icon: Icons.edit_note_rounded,
                                  tooltip: '高亮并添加批注',
                                  size: 32,
                                  iconSize: 18,
                                  circular: true,
                                  onPressed: () => _highlightCurrentSelection(
                                    RoseSemanticColor.amberGold,
                                    askComment: true,
                                  ),
                                ),
                                MacIconButton(
                                  icon: Icons.copy_rounded,
                                  tooltip: '复制选中文字',
                                  size: 32,
                                  iconSize: 16,
                                  circular: true,
                                  onPressed: () async {
                                    final s = _activeSelection;
                                    if (s is PdfTextSelectionDelegate) {
                                      await s.copyTextSelection();
                                      await s.clearTextSelection();
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // StarNote Gesture Feedback Micro-HUD (two-finger tool switch / three-finger undo)
              Positioned(
                top: _zenMode ? topInset + 16 : topChromeBottom + 10,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: MacSpringReveal(
                      visible: _gestureHudText != null,
                      alignment: Alignment.topCenter,
                      hiddenOffset: const Offset(0, -0.25),
                      child: MacGlassCapsule(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Text(
                          _gestureHudText ?? '',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: p.foreground,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Layer 4: Top Floating Islands + Quiet Page/Clock Pill + Bottom Floating Stylus Dock
              ReaderTopGlassBar(
                visible: topAndDockVisible,
                topInset: topInset,
                profile: _profile,
                title: widget.entry.title,
                currentPage: _currentPage,
                totalPages: _totalPages,
                paperPreset: _paperPreset,
                showOutline: _showOutline,
                showNotes: _showNotes,
                showSearch: _showSearch,
                showAppearance: _showAppearance,
                showQuickJump: _showQuickJump,
                annotationCount: _annotations.length,
                showClock: _profile.isTouchTablet,
                onHoverChanged: _setHoveringChrome,
                onBack: () => Navigator.of(context).pop(),
                onToggleOutline: _toggleOutline,
                onToggleQuickJump: () => setState(() {
                  _showQuickJump = !_showQuickJump;
                  if (_showQuickJump) _showAppearance = false;
                }),
                onToggleSearch: _showSearch ? _closeSearch : _openSearch,
                onToggleNotes: _toggleNotes,
                onToggleAppearance: () => setState(() {
                  _showAppearance = !_showAppearance;
                  if (_showAppearance) _showQuickJump = false;
                }),
                onEnterZen: () => _setZenMode(true),
              ),

              // Whisper-quiet Corner Page & Clock Pill (Zen mode or receding desktop chrome)
              Positioned(
                top: topInset + 12,
                right: 14,
                child: MacSpringReveal(
                  visible: showQuietPagePill,
                  alignment: Alignment.topRight,
                  hiddenOffset: const Offset(0, -0.25),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => _setHoveringChrome(true),
                    onExit: (_) => _setHoveringChrome(false),
                    child: GestureDetector(
                      onTap: () {
                        MacMotion.hapticImpact();
                        if (_zenMode) {
                          _setZenMode(false);
                        } else {
                          _wakeChrome();
                        }
                      },
                      child: MacGlassCapsule(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_zenMode) ...[
                              Icon(
                                Icons.fullscreen_exit_rounded,
                                size: 16,
                                color: p.foreground,
                              ),
                              const SizedBox(width: 7),
                            ],
                            Text(
                              _totalPages > 0
                                  ? '$_currentPage / $_totalPages'
                                  : '$_currentPage',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            if (_profile.isTouchTablet) ...[
                              const SizedBox(width: 8),
                              const ReaderLiveClockText(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom Floating Sculpted Prussian Glass Stylus Dock
              ReaderStylusDock(
                visible: topAndDockVisible && !showTextSelectionBar,
                bottomInset: bottomInset,
                profile: _profile,
                inkMode: _inkMode,
                clipMode: _clipMode,
                showMarginPad: _showMarginPad,
                inkTool: _inkTool,
                penWidthIdx: _penWidthIdx,
                penNormalizedWidth: _activeNormalizedWidth,
                onNormalizedWidthChanged: _setActiveNormalizedWidth,
                palmRejection: _palmRejection,
                inkSemantic: _inkSemantic,
                canUndo: _undoStack.isNotEmpty,
                hasCurrentPageInk: hasCurrentPageInk,
                isDarkPaper: _paperPreset.isDark,
                nibStyle: _penNibStyle,
                eraserSizeIdx: _eraserSizeIdx,
                holdToSnapShape: _holdToSnapShape,
                onHoverChanged: _setHoveringChrome,
                onToggleInkMode: () => setState(() {
                  _inkMode = !_inkMode;
                  _showAppearance = false;
                  _showQuickJump = false;
                  if (_inkMode) _clipMode = false;
                }),
                onSelectTool: _selectInkTool,
                onSelectNibStyle: (style) =>
                    setState(() => _penNibStyle = style),
                onSelectEraserSize: (idx) =>
                    setState(() => _eraserSizeIdx = idx),
                onToggleHoldToSnap: () =>
                    setState(() => _holdToSnapShape = !_holdToSnapShape),
                onToggleClipMode: _toggleClipMode,
                onToggleMarginPad: _toggleMarginPad,
                onSelectWidth: (idx) => setState(() {
                  _penWidthIdx = idx.clamp(
                    0,
                    ReaderStylusDock.presetNormalizedWidths.length - 1,
                  );
                  _setActiveNormalizedWidth(
                    ReaderStylusDock.presetNormalizedWidths[_penWidthIdx],
                  );
                }),
                onTogglePalmRejection: () =>
                    setState(() => _palmRejection = !_palmRejection),
                onSelectSemanticColor: (sem) => setState(() {
                  _inkSemantic = sem;
                  if (_inkTool == RoseInkTool.eraser) {
                    _previousInkTool = RoseInkTool.eraser;
                    _inkTool = RoseInkTool.pen;
                  }
                }),
                onUndo: _undoLastStroke,
                onClearPageInk: () => _clearPageStrokes(_currentPage),
              ),

              // Layer 5: Anchored macOS Frosted Popovers (Appearance & Quick Jump)
              ReaderAppearancePopover(
                visible: _showAppearance && !_zenMode,
                topOffset: topChromeBottom + 8,
                paperPreset: _paperPreset,
                isPaperMode: _isPaperMode,
                twoPageSpread: _twoPageSpread,
                spreadCoverPage: _spreadCoverPage,
                splitView: _splitView,
                isDark: widget.isDark,
                gesturesEnabled: _gesturesEnabled,
                autoCropEnabled: _autoCropEnabled,
                colorSafeShader: _colorSafeShader,
                onToggleGestures: () =>
                    setState(() => _gesturesEnabled = !_gesturesEnabled),
                onToggleAutoCrop: _toggleAutoCrop,
                onToggleColorSafeShader: () =>
                    setState(() => _colorSafeShader = !_colorSafeShader),
                onPaperPresetSelected: (preset) {
                  setState(() => _paperPreset = preset);
                  widget.onPaperPresetChanged(preset);
                },
                onModeChanged: (isPaper) {
                  setState(() => _isPaperMode = isPaper);
                  _notifyDocState();
                },
                onSelectSingleColumn: () {
                  if (_twoPageSpread || _splitView) {
                    setState(() {
                      _twoPageSpread = false;
                      _splitView = false;
                    });
                    _scheduleRefit();
                  }
                },
                onSelectTwoPageSpread: () {
                  if (!_twoPageSpread || _splitView) {
                    setState(() {
                      _twoPageSpread = true;
                      _splitView = false;
                    });
                    _scheduleRefit();
                  }
                },
                onSelectSplitView: () {
                  if (!_splitView) {
                    setState(() {
                      _splitView = true;
                      _twoPageSpread = false;
                    });
                    _scheduleRefit();
                  }
                },
                onToggleSpreadCover: () {
                  setState(() => _spreadCoverPage = !_spreadCoverPage);
                  _scheduleRefit();
                },
                onFitWidth: () {
                  _fitWidth(_primaryController);
                  if (_splitView) _fitWidth(_secondaryController);
                  _dismissPopovers();
                },
                onToggleDark: widget.onToggleDark,
                onEnterZen: () => _setZenMode(true),
              ),

              ReaderQuickJumpPopover(
                visible: _showQuickJump && !_zenMode,
                topOffset: topChromeBottom + 8,
                currentPage: _currentPage,
                totalPages: _totalPages,
                onJumpToPage: (page) {
                  if (_primaryController.isReady) {
                    _primaryController.goToPage(pageNumber: page);
                  }
                },
                onOpenCommandPalette: () {
                  _dismissPopovers();
                  _openCommandPalette();
                },
                onCopyDeepLink: () {
                  _dismissPopovers();
                  _copyObsidianDeepLink();
                },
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

sealed class _InkUndoCommand {
  const _InkUndoCommand();
  int get pageNumber;
}

class _UndoAddStroke extends _InkUndoCommand {
  const _UndoAddStroke(this.stroke);
  final NormalizedInkStroke stroke;

  @override
  int get pageNumber => stroke.pageNumber;
}

class _UndoAreaErase extends _InkUndoCommand {
  const _UndoAreaErase(this.pageNumber, this.patches);

  @override
  final int pageNumber;
  final List<AreaErasePatch> patches;
}
