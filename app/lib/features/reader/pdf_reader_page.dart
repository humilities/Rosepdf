import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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
import 'command_palette.dart';
import 'notes_sidebar.dart';
import 'paper_tint_filter.dart';

/// macOS-tactile & OPPO Pad 5 120Hz PDFium Reading Sanctuary.
///
/// Features HiDPI Retina rendering, symmetric 2-up spread, draggable split view,
/// semantic text highlights + Notes drawer, Obsidian lossless Markdown export,
/// in-place reference/link preview, `Ctrl+F` search, `Ctrl+K` palette, and ink.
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
  bool _splitView = false;
  double _splitRatio = 0.5;
  bool _isDraggingSplit = false;
  bool _zenMode = false;
  bool _showSearch = false;

  // Ink tool state
  bool _inkMode = false;
  bool _isHighlighter = false;
  late bool _palmRejection;
  RoseSemanticColor _inkSemantic = RoseSemanticColor.ceruleanBlue;

  /// Strokes stored per PDF page number in normalized `[0, 1]` coordinates.
  final Map<int, List<NormalizedInkStroke>> _strokesByPage = {};
  final List<int> _undoPageStack = [];

  /// Text highlight annotations persisted in Rust SQLite.
  final List<RoseAnnotation> _annotations = [];
  PdfTextSelection? _activeSelection;
  bool _hasSelectedText = false;
  static int _annotCounter = 0;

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
      Future.delayed(const Duration(milliseconds: 120), () {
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
    setState(() => _showNotes = !_showNotes);
    _scheduleRefit();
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
        title: Text(
          '批注笔记',
          style: Theme.of(ctx).textTheme.titleMedium,
        ),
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
      buf.writeln('> [!${a.color.obsidianCallout}] ${a.color.label} · p.${a.page}');
      if (a.quotedText != null) buf.writeln('> ${a.quotedText}');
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

  void _paintHighlights(Canvas canvas, Rect pageRect, PdfPage page) {
    final brightness = Theme.of(context).brightness;
    final isDarkPaper = _paperPreset.isDark;
    for (final annot in _annotations) {
      if (annot.page != page.pageNumber) continue;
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
          title: '增量导出至 Obsidian .md 笔记',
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
          icon: Icons.zoom_in_rounded,
          title: '放大页面',
          shortcut: 'Ctrl+=',
          keywords: 'zoom in 放大',
          onExecute: () => _zoomBy(_primaryController, 1.18),
        ),
        PaletteAction(
          icon: Icons.zoom_out_rounded,
          title: '缩小页面',
          shortcut: 'Ctrl+-',
          keywords: 'zoom out 缩小',
          onExecute: () => _zoomBy(_primaryController, 0.85),
        ),
        PaletteAction(
          icon: Icons.edit_outlined,
          title: _inkMode ? '退出手写批注' : '开启手写批注',
          keywords: 'ink pen stylus 手写 批注',
          onExecute: () => setState(() => _inkMode = !_inkMode),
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

  void _undoLastStroke() {
    if (_undoPageStack.isEmpty) return;
    NormalizedInkStroke? removed;
    setState(() {
      final page = _undoPageStack.removeLast();
      final list = _strokesByPage[page];
      if (list != null && list.isNotEmpty) {
        removed = list.removeLast();
      }
    });
    if (removed != null && widget.rust != null && widget.dbPath != null) {
      widget.rust!.deleteInkStroke(
        widget.dbPath!,
        removed!.id,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  void _clearCurrentPageStrokes() {
    setState(() {
      _strokesByPage.remove(_currentPage);
      _undoPageStack.removeWhere((p) => p == _currentPage);
    });
    if (widget.rust != null && widget.dbPath != null) {
      widget.rust!.clearPageInk(
        widget.dbPath!,
        widget.entry.docId,
        _currentPage,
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
    final activeInkColor = _isHighlighter
        ? _inkSemantic.highlightFor(brightness)
        : _inkSemantic.inkFor(brightness);

    final allowPanZoom = !_inkMode || _palmRejection;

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
          // Retina HiDPI crispness floor (eliminates blurry 9pt IEEE text in 2-up spread!)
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
            enabled: !_inkMode,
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
            _paintHighlights,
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
                inkEnabled: _inkMode,
                stylusOnlyPalmRejection: _palmRejection,
                strokeColor: activeInkColor,
                normalizedBaseWidth: 0.0034,
                isHighlighter: _isHighlighter,
                strokes: _strokesByPage[page.pageNumber] ?? const [],
                onStrokeCommitted: _addStroke,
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
          if (_previewDest != null) {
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
              // Edge-to-edge aware header: extends sidebar fill seamlessly under
              // Android status bar while placing all interactive controls cleanly below it.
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

                        // Book / Paper sliding toggle (shown directly on wide screens)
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

                        // Paper tint swatch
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
                              ? '更多（分屏 / 双页 / 跳页 / 导出）'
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

              // Main reading body: Outline + Split/Single PDF + Notes Sidebar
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
                              ignoring: !_hasSelectedText || _inkMode,
                              child: Center(
                                child: AnimatedSlide(
                                  duration: MacMotion.standard,
                                  curve: MacMotion.spring,
                                  offset: (_hasSelectedText && !_inkMode)
                                      ? Offset.zero
                                      : const Offset(0, 0.5),
                                  child: AnimatedOpacity(
                                    duration: MacMotion.micro,
                                    opacity: (_hasSelectedText && !_inkMode)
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

                          // Morphing frosted floating pen capsule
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
                                      onPressed: () =>
                                          setState(() => _inkMode = !_inkMode),
                                    ),
                                    if (_inkMode) ...[
                                      const SizedBox(width: 2),
                                      MacIconButton(
                                        icon: _isHighlighter
                                            ? Icons.border_color_rounded
                                            : Icons.create_rounded,
                                        tooltip: _isHighlighter ? '荧光笔' : '钢笔',
                                        active: true,
                                        size: 30,
                                        onPressed: () => setState(
                                          () =>
                                              _isHighlighter = !_isHighlighter,
                                        ),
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
                                      const SizedBox(width: 5),
                                      for (final sem
                                          in RoseSemanticColor.values)
                                        GestureDetector(
                                          onTap: () {
                                            MacMotion.hapticTick();
                                            setState(() => _inkSemantic = sem);
                                          },
                                          child: Tooltip(
                                            message: sem.label,
                                            child: AnimatedContainer(
                                              duration: MacMotion.micro,
                                              curve: MacMotion.spring,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 3.5,
                                              ),
                                              width:
                                                  _inkSemantic == sem ? 19 : 16,
                                              height:
                                                  _inkSemantic == sem ? 19 : 16,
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
                                      const SizedBox(width: 5),
                                      MacIconButton(
                                        icon: Icons.undo_rounded,
                                        tooltip: '撤销一笔',
                                        size: 30,
                                        onPressed: _undoPageStack.isEmpty
                                            ? null
                                            : _undoLastStroke,
                                      ),
                                      MacIconButton(
                                        icon: Icons.delete_sweep_outlined,
                                        tooltip: '清空当前页笔迹',
                                        size: 30,
                                        onPressed: hasCurrentPageInk
                                            ? _clearCurrentPageStrokes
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

                    // Right Collapsible Notes / Highlights Sidebar
                    AnimatedContainer(
                      duration: MacMotion.panel,
                      curve: MacMotion.spring,
                      width: (_showNotes && !_zenMode) ? 276 : 0,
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
                          minWidth: 276,
                          maxWidth: 276,
                          child: AnimatedOpacity(
                            duration: MacMotion.standard,
                            opacity: (_showNotes && !_zenMode) ? 1.0 : 0.0,
                            child: ReaderNotesSidebar(
                              annotations: _annotations,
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
