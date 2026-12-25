import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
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
import '../ink/stylus_ink_overlay.dart';
import '../library/library_home_page.dart';
import 'annotation_model.dart';
import 'area_clip_overlay.dart';
import 'command_palette.dart';
import 'margin_scratchpad.dart';
import 'notes_sidebar.dart';
import 'paper_tint_filter.dart';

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
  bool _clipMode = false;

  // Ink tool state
  bool _inkMode = false;
  RoseInkTool _inkTool = RoseInkTool.pen;
  int _penWidthIdx = 1; // 0: fine, 1: regular, 2: bold
  static const List<double> _penWidths = [0.0020, 0.0034, 0.0056];
  late bool _palmRejection;
  RoseSemanticColor _inkSemantic = RoseSemanticColor.ceruleanBlue;

  /// Strokes stored per PDF page number (or `kMarginScratchpadPageOffset + page`).
  final Map<int, List<NormalizedInkStroke>> _strokesByPage = {};
  final List<int> _undoPageStack = [];

  /// Text highlights & area clips persisted in Rust SQLite.
  final List<RoseAnnotation> _annotations = [];
  PdfTextSelection? _activeSelection;
  bool _hasSelectedText = false;
  static int _annotCounter = 0;

  String? _clipsBaseDir;

  /// In-place floating preview for internal PDF links (`[12]`, `Fig. 3`, etc.).
  PdfDocument? _loadedDocument;
  PdfDest? _previewDest;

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
    _resolveClipsDir();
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
      _undoPageStack.add(stroke.pageNumber);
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
    WindowChrome.setImmersiveMode(false);
    _textSearcher.removeListener(_onSearchUpdated);
    _textSearcher.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setZenMode(bool enabled) {
    setState(() => _zenMode = enabled);
    WindowChrome.setImmersiveMode(enabled);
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
    setState(() => _showOutline = !_showOutline);
    _scheduleRefit();
  }

  void _toggleNotes() {
    setState(() {
      _showNotes = !_showNotes;
      if (_showNotes) _showMarginPad = false;
    });
    _scheduleRefit();
  }

  void _toggleMarginPad() {
    setState(() {
      _showMarginPad = !_showMarginPad;
      if (_showMarginPad) {
        _showNotes = false;
        _inkMode = true;
        _clipMode = false;
      }
    });
    _scheduleRefit();
  }

  void _toggleClipMode() {
    setState(() {
      _clipMode = !_clipMode;
      if (_clipMode) _inkMode = false;
    });
  }

  void _openSearch() {
    setState(() {
      _showSearch = true;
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

  void _addStroke(NormalizedInkStroke stroke) {
    setState(() {
      _strokesByPage.putIfAbsent(stroke.pageNumber, () => []).add(stroke);
      _undoPageStack.add(stroke.pageNumber);
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.saveInkStroke(
        widget.dbPath!,
        stroke.toRustJson(widget.entry.docId),
      );
    }
  }

  void _eraseStroke(NormalizedInkStroke stroke) {
    final list = _strokesByPage[stroke.pageNumber];
    if (list == null) return;
    final removed = list.remove(stroke);
    if (!removed) return;
    setState(() {});
    MacMotion.hapticTick();
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.deleteInkStroke(
        widget.dbPath!,
        stroke.id,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  void _undoLastStroke() {
    while (_undoPageStack.isNotEmpty) {
      final page = _undoPageStack.removeLast();
      final list = _strokesByPage[page];
      if (list != null && list.isNotEmpty) {
        final removed = list.removeLast();
        setState(() {});
        if (widget.rust != null && widget.dbPath != null) {
          widget.rust!.deleteInkStroke(
            widget.dbPath!,
            removed.id,
            DateTime.now().millisecondsSinceEpoch,
          );
        }
        return;
      }
    }
  }

  void _clearPageStrokes(int pageKey) {
    setState(() {
      _strokesByPage.remove(pageKey);
      _undoPageStack.removeWhere((p) => p == pageKey);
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

  Widget _buildPdfPane(
    PdfViewerController controller, {
    required bool isPrimary,
  }) {
    final p = context.rose;
    final brightness = Theme.of(context).brightness;
    final activeInkColor = _inkTool == RoseInkTool.highlighter
        ? _inkSemantic.highlightFor(brightness)
        : _inkSemantic.inkFor(brightness);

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

    return ClipRect(
      child: PdfViewer.file(
        widget.entry.filePath,
        controller: controller,
        initialPageNumber: isPrimary ? _currentPage : 1,
        params: PdfViewerParams(
          backgroundColor: p.background,
          layoutStrategy: layoutStrategy,
          panEnabled: allowPanZoom,
          scaleEnabled: allowPanZoom,
          getPageRenderingScale: (context, page, ctrl, estimatedScale) {
            final dpr = MediaQuery.devicePixelRatioOf(context);
            final boosted = (estimatedScale * dpr * 1.35).clamp(2.2, 5.0);
            final maxSide = page.width > page.height ? page.width : page.height;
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
              if (hasText != _hasSelectedText || _activeSelection != selection) {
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
          pageImageColorFilter: PaperTintFilter.colorFilterFor(_paperPreset),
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
            if (isPrimary && pageNumber != null && pageNumber != _currentPage) {
              setState(() => _currentPage = pageNumber);
              _notifyDocState();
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
                strokeColor: activeInkColor,
                normalizedBaseWidth: _penWidths[_penWidthIdx],
                strokes: _strokesByPage[page.pageNumber] ?? const [],
                onStrokeCommitted: _addStroke,
                onStrokeErased: _eraseStroke,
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
    );
  }

  Widget _buildOutlineNode(PdfOutlineNode node, int depth) {
    final p = context.rose;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            MacMotion.hapticTick();
            final dest = node.dest;
            if (dest != null) {
              _primaryController.goToDest(dest);
            }
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(14.0 + depth * 12.0, 6, 12, 6),
            child: Text(
              node.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: p.foreground,
                    fontWeight: depth == 0 ? FontWeight.w500 : FontWeight.w400,
                  ),
            ),
          ),
        ),
        for (final child in node.children) _buildOutlineNode(child, depth + 1),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final brightness = Theme.of(context).brightness;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topInset = mediaPadding.top;
    final bottomInset = mediaPadding.bottom;
    final isCompactBar =
        _profile.isTouchTablet && MediaQuery.sizeOf(context).width < 880;
    final hasCurrentPageInk =
        (_strokesByPage[_currentPage]?.isNotEmpty ?? false);
    final marginPageKey = kMarginScratchpadPageOffset + _currentPage;
    final activeInkColor = _inkTool == RoseInkTool.highlighter
        ? _inkSemantic.highlightFor(brightness)
        : _inkSemantic.inkFor(brightness);

    final matchCount = _textSearcher.matches.length;
    final matchDisplay = _searchController.text.isEmpty
        ? ''
        : (matchCount == 0
            ? '0 / 0'
            : '${(_textSearcher.currentIndex ?? 0) + 1} / $matchCount');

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
          if (_clipMode) {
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
          body: Column(
            children: [
              // Edge-to-edge aware header
              AnimatedContainer(
                duration: MacMotion.panel,
                curve: MacMotion.spring,
                height: _zenMode ? 0 : (_profile.headerHeight + topInset),
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  color: p.sidebar,
                  border: Border(
                    bottom: BorderSide(
                      color: _zenMode ? Colors.transparent : p.border,
                    ),
                  ),
                ),
                child: AnimatedOpacity(
                  duration: MacMotion.micro,
                  opacity: _zenMode ? 0.0 : 1.0,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(10, topInset, 10, 0),
                    child: Row(
                      children: [
                        MacIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: '返回书库',
                          size: _profile.iconButtonSize,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        MacIconButton(
                          icon: Icons.toc_rounded,
                          tooltip: _profile.tooltip('目录', 'Ctrl+B'),
                          active: _showOutline,
                          size: _profile.iconButtonSize,
                          onPressed: _toggleOutline,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  widget.entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w500,
                                        fontSize: 13.5,
                                      ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                _totalPages > 0
                                    ? '$_currentPage / $_totalPages'
                                    : '$_currentPage',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: p.mutedForeground,
                                      fontSize: 12,
                                    ),
                              ),
                            ],
                          ),
                        ),

                        if (!isCompactBar) ...[
                          MacSlidingToggle(
                            leftLabel: '书籍',
                            rightLabel: '论文',
                            isRightSelected: _isPaperMode,
                            onChanged: (isPaper) {
                              setState(() => _isPaperMode = isPaper);
                              _notifyDocState();
                            },
                          ),
                          const SizedBox(width: 6),
                        ],

                        PopupMenuButton<PaperTintPreset>(
                          tooltip: '纸面色调',
                          color: p.cardStrong,
                          elevation: 3,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: p.border),
                          ),
                          initialValue: _paperPreset,
                          onSelected: (preset) {
                            MacMotion.hapticTick();
                            setState(() => _paperPreset = preset);
                            widget.onPaperPresetChanged(preset);
                          },
                          itemBuilder: (_) => PaperTintPreset.values
                              .map(
                                (preset) => PopupMenuItem<PaperTintPreset>(
                                  value: preset,
                                  height: 36,
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 13,
                                        height: 13,
                                        decoration: BoxDecoration(
                                          color: preset.paperColor,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: p.cardBorder,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        preset.label,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: p.foreground),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 5,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: isCompactBar ? 16 : 13,
                                  height: isCompactBar ? 16 : 13,
                                  decoration: BoxDecoration(
                                    color: _paperPreset.paperColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: p.cardBorder),
                                  ),
                                ),
                                if (!isCompactBar) ...[
                                  const SizedBox(width: 5),
                                  Text(
                                    _paperPreset.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: p.foreground,
                                          fontSize: 12,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        if (!isCompactBar) ...[
                          Container(
                            width: 1,
                            height: 15,
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            color: p.border,
                          ),
                          MacIconButton(
                            icon: Icons.fit_screen_outlined,
                            tooltip: _profile.tooltip('适应宽度', 'Ctrl+0'),
                            size: _profile.iconButtonSize,
                            onPressed: () {
                              _fitWidth(_primaryController);
                              if (_splitView) _fitWidth(_secondaryController);
                            },
                          ),
                          MacIconButton(
                            icon: Icons.auto_stories_outlined,
                            tooltip: _twoPageSpread ? '切回单栏滚动' : '双页并排',
                            active: _twoPageSpread,
                            size: _profile.iconButtonSize,
                            onPressed: _toggleTwoPageSpread,
                          ),
                          MacIconButton(
                            icon: Icons.vertical_split_outlined,
                            tooltip: _profile.tooltip('同文档分屏', 'Ctrl+\\'),
                            active: _splitView,
                            size: _profile.iconButtonSize,
                            onPressed: _toggleSplitView,
                          ),
                        ],
                        MacIconButton(
                          icon: Icons.crop_free_rounded,
                          tooltip: _profile.tooltip('框选公式/图表', 'Ctrl+Shift+S'),
                          active: _clipMode,
                          size: _profile.iconButtonSize,
                          onPressed: _toggleClipMode,
                        ),
                        MacIconButton(
                          icon: Icons.search_rounded,
                          tooltip: _profile.tooltip('全文搜索', 'Ctrl+F'),
                          active: _showSearch,
                          size: _profile.iconButtonSize,
                          onPressed: _showSearch ? _closeSearch : _openSearch,
                        ),
                        MacIconButton(
                          icon: Icons.format_quote_rounded,
                          tooltip: _profile.tooltip('摘录与批注', 'Ctrl+E'),
                          active: _showNotes,
                          size: _profile.iconButtonSize,
                          onPressed: _toggleNotes,
                        ),
                        MacIconButton(
                          icon: isCompactBar
                              ? Icons.more_horiz_rounded
                              : Icons.keyboard_command_key_rounded,
                          tooltip: isCompactBar
                              ? '更多（分屏 / 双页 / 页边演算 / 跳页）'
                              : _profile.tooltip('命令面板 / 跳页', 'Ctrl+K'),
                          size: _profile.iconButtonSize,
                          onPressed: _openCommandPalette,
                        ),
                        if (!isCompactBar) ...[
                          MacIconButton(
                            icon: Icons.fullscreen_rounded,
                            tooltip: '专注模式',
                            size: _profile.iconButtonSize,
                            onPressed: () => _setZenMode(true),
                          ),
                          MacIconButton(
                            icon: widget.isDark
                                ? Icons.wb_sunny_outlined
                                : Icons.nights_stay_outlined,
                            tooltip: widget.isDark ? '浅色 · 宣纸' : '深色 · 蓝晒',
                            size: _profile.iconButtonSize,
                            onPressed: widget.onToggleDark,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Main reading body: Outline + PDF + Margin Scratchpad / Notes Sidebar
              Expanded(
                child: Row(
                  children: [
                    // Left Outline Drawer
                    AnimatedContainer(
                      duration: MacMotion.panel,
                      curve: MacMotion.spring,
                      width: (_showOutline && !_zenMode) ? 248 : 0,
                      decoration: BoxDecoration(
                        color: p.sidebar,
                        border: Border(
                          right: BorderSide(
                            color: (_showOutline && !_zenMode)
                                ? p.border
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: 248,
                          maxWidth: 248,
                          child: AnimatedOpacity(
                            duration: MacMotion.standard,
                            opacity: (_showOutline && !_zenMode) ? 1.0 : 0.0,
                            child: _outline.isEmpty
                                ? Center(
                                    child: Text(
                                      '无目录',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  )
                                : ListView(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    children: _outline
                                        .map((n) => _buildOutlineNode(n, 0))
                                        .toList(),
                                  ),
                          ),
                        ),
                      ),
                    ),

                    // Center Reading Sanctuary
                    Expanded(
                      child: Stack(
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              if (!_splitView) {
                                return _buildPdfPane(
                                  _primaryController,
                                  isPrimary: true,
                                );
                              }
                              final dividerW = _profile.splitDividerHitWidth;
                              final usableW =
                                  (constraints.maxWidth - dividerW).clamp(
                                200.0,
                                double.infinity,
                              );
                              final leftW = usableW * _splitRatio;
                              final rightW = usableW - leftW;
                              return Row(
                                children: [
                                  SizedBox(
                                    width: leftW,
                                    height: constraints.maxHeight,
                                    child: _buildPdfPane(
                                      _primaryController,
                                      isPrimary: true,
                                    ),
                                  ),
                                  _ResizableSplitDivider(
                                    hitWidth: dividerW,
                                    alwaysShowHandle: !_profile.relyOnHover,
                                    onDragStart: () => setState(
                                      () => _isDraggingSplit = true,
                                    ),
                                    onDragDelta: (dx) {
                                      setState(() {
                                        _splitRatio =
                                            ((leftW + dx) / usableW).clamp(
                                          0.25,
                                          0.75,
                                        );
                                      });
                                    },
                                    onDragEnd: () {
                                      setState(() => _isDraggingSplit = false);
                                      _fitWidth(_primaryController);
                                      _fitWidth(_secondaryController);
                                    },
                                    onDoubleTapReset: () {
                                      MacMotion.hapticTick();
                                      setState(() => _splitRatio = 0.5);
                                      _scheduleRefit();
                                    },
                                  ),
                                  SizedBox(
                                    width: rightW,
                                    height: constraints.maxHeight,
                                    child: _buildPdfPane(
                                      _secondaryController,
                                      isPrimary: false,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),

                          // Area Clip mode frosted banner hint
                          Positioned(
                            top: 12 + (_zenMode ? topInset : 0),
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              ignoring: !_clipMode,
                              child: Center(
                                child: AnimatedSlide(
                                  duration: MacMotion.standard,
                                  curve: MacMotion.spring,
                                  offset: _clipMode
                                      ? Offset.zero
                                      : const Offset(0, -0.5),
                                  child: AnimatedOpacity(
                                    duration: MacMotion.micro,
                                    opacity: _clipMode ? 1.0 : 0.0,
                                    child: MacFrostedSurface(
                                      borderRadius: BorderRadius.circular(20),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 7,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.crop_free_rounded,
                                            size: 15,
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
                                            size: 22,
                                            iconSize: 14,
                                            onPressed: () => setState(
                                              () => _clipMode = false,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Frosted macOS In-PDF Search Bar (Ctrl+F)
                          Positioned(
                            top: 12 + (_zenMode ? topInset : 0),
                            right: 16,
                            child: IgnorePointer(
                              ignoring: !_showSearch,
                              child: AnimatedSlide(
                                duration: MacMotion.standard,
                                curve: MacMotion.spring,
                                offset: _showSearch
                                    ? Offset.zero
                                    : const Offset(0, -0.35),
                                child: AnimatedOpacity(
                                  duration: MacMotion.micro,
                                  opacity: _showSearch ? 1.0 : 0.0,
                                  child: SizedBox(
                                    width: 316,
                                    child: MacFrostedSurface(
                                      borderRadius: BorderRadius.circular(11),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.search_rounded,
                                            size: 16,
                                            color: p.mutedForeground,
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: TextField(
                                              controller: _searchController,
                                              focusNode: _searchFocus,
                                              onChanged: (q) {
                                                if (q.trim().isEmpty) {
                                                  _textSearcher
                                                      .resetTextSearch();
                                                } else {
                                                  _textSearcher.startTextSearch(
                                                    q,
                                                    caseInsensitive: true,
                                                  );
                                                }
                                              },
                                              onSubmitted: (_) =>
                                                  _stepSearchMatch(1),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: p.foreground,
                                                  ),
                                              decoration: InputDecoration(
                                                isDense: true,
                                                border: InputBorder.none,
                                                hintText: '搜索正文...',
                                                hintStyle: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall,
                                              ),
                                            ),
                                          ),
                                          if (matchDisplay.isNotEmpty)
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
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
                                            icon: Icons
                                                .keyboard_arrow_up_rounded,
                                            tooltip: '上一个匹配',
                                            size: 26,
                                            iconSize: 16,
                                            onPressed: matchCount > 0
                                                ? () => _stepSearchMatch(-1)
                                                : null,
                                          ),
                                          MacIconButton(
                                            icon: Icons
                                                .keyboard_arrow_down_rounded,
                                            tooltip: '下一个匹配',
                                            size: 26,
                                            iconSize: 16,
                                            onPressed: matchCount > 0
                                                ? () => _stepSearchMatch(1)
                                                : null,
                                          ),
                                          MacIconButton(
                                            icon: Icons.close_rounded,
                                            tooltip: '关闭搜索 (Esc)',
                                            size: 26,
                                            iconSize: 15,
                                            onPressed: _closeSearch,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // In-place Reference / Figure Floating Preview Card
                          if (_previewDest != null && _loadedDocument != null)
                            Positioned(
                              left: 18,
                              bottom: 18 + bottomInset,
                              child: SizedBox(
                                width: 320,
                                height: 390,
                                child: MacFrostedSurface(
                                  borderRadius: BorderRadius.circular(13),
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          8,
                                          8,
                                          8,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.preview_outlined,
                                              size: 15,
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
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                            ),
                                            const Spacer(),
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                foregroundColor: p.primary,
                                              ),
                                              onPressed: () {
                                                final dest = _previewDest!;
                                                setState(
                                                  () => _previewDest = null,
                                                );
                                                _primaryController
                                                    .goToDest(dest);
                                              },
                                              child: const Text('跳转'),
                                            ),
                                            MacIconButton(
                                              icon: Icons.close_rounded,
                                              tooltip: '关闭预览 (Esc)',
                                              size: 24,
                                              iconSize: 14,
                                              onPressed: () => setState(
                                                () => _previewDest = null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Divider(height: 1, color: p.border),
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            child: PdfPageView(
                                              document: _loadedDocument,
                                              pageNumber:
                                                  _previewDest!.pageNumber,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                          // Text Selection Frosted Semantic Highlight Bar
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 20 + bottomInset,
                            child: IgnorePointer(
                              ignoring:
                                  !_hasSelectedText || _inkMode || _clipMode,
                              child: Center(
                                child: AnimatedSlide(
                                  duration: MacMotion.standard,
                                  curve: MacMotion.spring,
                                  offset: (_hasSelectedText &&
                                          !_inkMode &&
                                          !_clipMode)
                                      ? Offset.zero
                                      : const Offset(0, 0.5),
                                  child: AnimatedOpacity(
                                    duration: MacMotion.micro,
                                    opacity: (_hasSelectedText &&
                                            !_inkMode &&
                                            !_clipMode)
                                        ? 1.0
                                        : 0.0,
                                    child: MacFrostedSurface(
                                      borderRadius: BorderRadius.circular(24),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final sem
                                              in RoseSemanticColor.values)
                                            GestureDetector(
                                              onTap: () {
                                                MacMotion.hapticTick();
                                                _highlightCurrentSelection(sem);
                                              },
                                              child: Tooltip(
                                                message: '高亮 · ${sem.label}',
                                                child: Container(
                                                  margin:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                  ),
                                                  width: 19,
                                                  height: 19,
                                                  decoration: BoxDecoration(
                                                    color:
                                                        sem.inkFor(brightness),
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: p.cardStrong,
                                                      width: 1.5,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          Container(
                                            width: 1,
                                            height: 16,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            color: p.border,
                                          ),
                                          MacIconButton(
                                            icon: Icons.edit_note_rounded,
                                            tooltip: '高亮并添加批注',
                                            size: 28,
                                            iconSize: 17,
                                            onPressed: () =>
                                                _highlightCurrentSelection(
                                              RoseSemanticColor.amberGold,
                                              askComment: true,
                                            ),
                                          ),
                                          MacIconButton(
                                            icon: Icons.copy_rounded,
                                            tooltip: '复制选中文字',
                                            size: 28,
                                            iconSize: 15,
                                            onPressed: () async {
                                              final s = _activeSelection;
                                              if (s
                                                  is PdfTextSelectionDelegate) {
                                                await s.copyTextSelection();
                                                await s.clearTextSelection();
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Zen mode frosted restore pill
                          Positioned(
                            top: 14 + topInset,
                            right: 16,
                            child: IgnorePointer(
                              ignoring: !_zenMode || _showSearch,
                              child: AnimatedOpacity(
                                duration: MacMotion.standard,
                                opacity: (_zenMode && !_showSearch) ? 1.0 : 0.0,
                                child: GestureDetector(
                                  onTap: () {
                                    MacMotion.hapticTick();
                                    _setZenMode(false);
                                  },
                                  child: MacFrostedSurface(
                                    borderRadius: BorderRadius.circular(20),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.fullscreen_exit_rounded,
                                          size: 15,
                                          color: p.foreground,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '$_currentPage / $_totalPages',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Morphing frosted floating pen capsule (Pen / Highlighter / Eraser / Width / Margin)
                          Positioned(
                            right: 18,
                            bottom: 18 + bottomInset,
                            child: MacFrostedSurface(
                              borderRadius: BorderRadius.circular(24),
                              padding: EdgeInsets.symmetric(
                                horizontal: _inkMode ? 9 : 4,
                                vertical: 4,
                              ),
                              child: AnimatedSize(
                                duration: MacMotion.standard,
                                curve: MacMotion.spring,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MacIconButton(
                                      icon: _inkMode
                                          ? Icons.close_rounded
                                          : Icons.edit_outlined,
                                      tooltip: _inkMode ? '退出手写 (Esc)' : '手写批注',
                                      active: _inkMode,
                                      size: 32,
                                      onPressed: () => setState(() {
                                        _inkMode = !_inkMode;
                                        if (_inkMode) _clipMode = false;
                                      }),
                                    ),
                                    if (_inkMode) ...[
                                      const SizedBox(width: 2),
                                      MacIconButton(
                                        icon: Icons.create_rounded,
                                        tooltip: '钢笔',
                                        active: _inkTool == RoseInkTool.pen,
                                        size: 30,
                                        onPressed: () => setState(
                                          () => _inkTool = RoseInkTool.pen,
                                        ),
                                      ),
                                      MacIconButton(
                                        icon: Icons.border_color_rounded,
                                        tooltip: '荧光笔',
                                        active:
                                            _inkTool == RoseInkTool.highlighter,
                                        size: 30,
                                        onPressed: () => setState(
                                          () => _inkTool =
                                              RoseInkTool.highlighter,
                                        ),
                                      ),
                                      MacIconButton(
                                        icon: Icons.auto_fix_normal_outlined,
                                        tooltip: '矢量整笔橡皮擦（笔尾/侧键亦自动擦除）',
                                        active: _inkTool == RoseInkTool.eraser,
                                        size: 30,
                                        onPressed: () => setState(
                                          () => _inkTool = RoseInkTool.eraser,
                                        ),
                                      ),
                                      MacIconButton(
                                        icon: Icons.grid_on_rounded,
                                        tooltip: '页边点阵演算区',
                                        active: _showMarginPad,
                                        size: 30,
                                        onPressed: _toggleMarginPad,
                                      ),
                                      MacIconButton(
                                        icon: Icons.pan_tool_alt_outlined,
                                        tooltip: _palmRejection
                                            ? '防误触开（仅手写笔书写，手指滚动）'
                                            : '防误触关（鼠标/触控可直接书写）',
                                        active: _palmRejection,
                                        size: 30,
                                        onPressed: () => setState(
                                          () =>
                                              _palmRejection = !_palmRejection,
                                        ),
                                      ),
                                      Container(
                                        width: 1,
                                        height: 15,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                        ),
                                        color: p.border,
                                      ),
                                      // 3-step stroke width dots (fine / regular / bold)
                                      for (var i = 0; i < 3; i++)
                                        GestureDetector(
                                          onTap: () {
                                            MacMotion.hapticTick();
                                            setState(() => _penWidthIdx = i);
                                          },
                                          child: Tooltip(
                                            message: const [
                                              '细笔',
                                              '常规',
                                              '粗笔',
                                            ][i],
                                            child: Container(
                                              width: 20,
                                              height: 24,
                                              alignment: Alignment.center,
                                              child: AnimatedContainer(
                                                duration: MacMotion.micro,
                                                width: 4.5 + i * 2.5,
                                                height: 4.5 + i * 2.5,
                                                decoration: BoxDecoration(
                                                  color: _penWidthIdx == i
                                                      ? p.primary
                                                      : p.mutedForeground
                                                          .withValues(
                                                          alpha: 0.45,
                                                        ),
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 4),
                                      for (final sem
                                          in RoseSemanticColor.values)
                                        GestureDetector(
                                          onTap: () {
                                            MacMotion.hapticTick();
                                            setState(() {
                                              _inkSemantic = sem;
                                              if (_inkTool ==
                                                  RoseInkTool.eraser) {
                                                _inkTool = RoseInkTool.pen;
                                              }
                                            });
                                          },
                                          child: Tooltip(
                                            message: sem.label,
                                            child: AnimatedContainer(
                                              duration: MacMotion.micro,
                                              curve: MacMotion.spring,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 3,
                                              ),
                                              width:
                                                  _inkSemantic == sem ? 18 : 15,
                                              height:
                                                  _inkSemantic == sem ? 18 : 15,
                                              decoration: BoxDecoration(
                                                color: sem.inkFor(brightness),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: _inkSemantic == sem
                                                      ? p.foreground
                                                      : Colors.transparent,
                                                  width: 1.8,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 4),
                                      MacIconButton(
                                        icon: Icons.undo_rounded,
                                        tooltip: '撤销一笔',
                                        size: 28,
                                        onPressed: _undoPageStack.isEmpty
                                            ? null
                                            : _undoLastStroke,
                                      ),
                                      MacIconButton(
                                        icon: Icons.delete_sweep_outlined,
                                        tooltip: '清空当前页笔迹',
                                        size: 28,
                                        onPressed: hasCurrentPageInk
                                            ? () =>
                                                _clearPageStrokes(_currentPage)
                                            : null,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Per-Page Dot-Grid Margin Scratchpad (smooth spring slide-out)
                    AnimatedContainer(
                      duration: MacMotion.panel,
                      curve: MacMotion.spring,
                      width: _showMarginPad ? 290 : 0,
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: _showMarginPad
                                ? p.border
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topRight,
                          minWidth: 290,
                          maxWidth: 290,
                          child: AnimatedOpacity(
                            duration: MacMotion.standard,
                            opacity: _showMarginPad ? 1.0 : 0.0,
                            child: PageMarginScratchpad(
                              currentPage: _currentPage,
                              paperPreset: _paperPreset,
                              stylusOnlyPalmRejection: _palmRejection,
                              tool: _inkTool,
                              strokeColor: activeInkColor,
                              normalizedBaseWidth: _penWidths[_penWidthIdx],
                              strokes: _strokesByPage[marginPageKey] ?? const [],
                              onStrokeCommitted: _addStroke,
                              onStrokeErased: _eraseStroke,
                              onClearScratchpad: () =>
                                  _clearPageStrokes(marginPageKey),
                              onClose: _toggleMarginPad,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Right Collapsible Notes / Highlights / Formula Clips Sidebar
                    AnimatedContainer(
                      duration: MacMotion.panel,
                      curve: MacMotion.spring,
                      width: (_showNotes && !_zenMode) ? 284 : 0,
                      decoration: BoxDecoration(
                        color: p.sidebar,
                        border: Border(
                          left: BorderSide(
                            color: (_showNotes && !_zenMode)
                                ? p.border
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topRight,
                          minWidth: 284,
                          maxWidth: 284,
                          child: AnimatedOpacity(
                            duration: MacMotion.standard,
                            opacity: (_showNotes && !_zenMode) ? 1.0 : 0.0,
                            child: ReaderNotesSidebar(
                              annotations: _annotations,
                              clipsBaseDir: _clipsBaseDir,
                              onJumpToPage: (page) {
                                if (_primaryController.isReady) {
                                  _primaryController.goToPage(pageNumber: page);
                                }
                              },
                              onEditComment: _editAnnotationComment,
                              onDeleteAnnotation: _deleteAnnotation,
                              onCopyObsidianMarkdown: _copyObsidianMarkdown,
                              onExportObsidianFile: _exportObsidianFile,
                            ),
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
    );
  }
}

/// Draggable macOS-style split sash with live width feedback and double-tap 50/50 reset.
class _ResizableSplitDivider extends StatefulWidget {
  const _ResizableSplitDivider({
    required this.hitWidth,
    required this.alwaysShowHandle,
    required this.onDragStart,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onDoubleTapReset,
  });

  final double hitWidth;
  final bool alwaysShowHandle;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;
  final VoidCallback onDoubleTapReset;

  @override
  State<_ResizableSplitDivider> createState() => _ResizableSplitDividerState();
}

class _ResizableSplitDividerState extends State<_ResizableSplitDivider> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final active = _hovered || _dragging;
    final showGrip = active || widget.alwaysShowHandle;

    return Tooltip(
      message: '左右拖动调节分屏比例 · 双击还原 50/50',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onDoubleTapReset,
          onHorizontalDragStart: (_) {
            setState(() => _dragging = true);
            widget.onDragStart();
          },
          onHorizontalDragUpdate: (details) =>
              widget.onDragDelta(details.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          onHorizontalDragCancel: () {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          child: SizedBox(
            width: widget.hitWidth,
            height: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedContainer(
                  duration: MacMotion.micro,
                  width: active ? 2.0 : 1.0,
                  height: double.infinity,
                  color: active ? p.primary.withValues(alpha: 0.72) : p.border,
                ),
                AnimatedOpacity(
                  duration: MacMotion.micro,
                  opacity: showGrip ? 1.0 : 0.0,
                  child: AnimatedContainer(
                    duration: MacMotion.micro,
                    curve: MacMotion.spring,
                    width: active ? 4.5 : 3.5,
                    height: _dragging ? 44 : 32,
                    decoration: BoxDecoration(
                      color: active
                          ? p.primary
                          : p.mutedForeground.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
