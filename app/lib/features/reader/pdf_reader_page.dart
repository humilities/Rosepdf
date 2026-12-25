import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/rust_bridge.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../ink/stylus_ink_overlay.dart';
import '../library/library_home_page.dart';
import 'paper_tint_filter.dart';

/// Calm, minimalist PDFium reading sanctuary with:
/// - Auto fit-width across window resize, sidebar toggle, and split view
/// - Page-anchored normalized vector ink (stays glued on scroll/zoom/split)
/// - Zen focus mode and quiet floating pen capsule
class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({
    super.key,
    required this.entry,
    required this.isDark,
    required this.onToggleDark,
    required this.initialPreset,
    required this.onPaperPresetChanged,
    this.onKindChanged,
    required this.rust,
  });

  final LibraryDocEntry entry;
  final bool isDark;
  final VoidCallback onToggleDark;
  final PaperTintPreset initialPreset;
  final ValueChanged<PaperTintPreset> onPaperPresetChanged;
  final ValueChanged<bool>? onKindChanged;
  final RoseCoreBridge? rust;

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  final PdfViewerController _primaryController = PdfViewerController();
  final PdfViewerController _secondaryController = PdfViewerController();

  late PaperTintPreset _paperPreset;
  late bool _isPaperMode;
  bool _showOutline = false;
  bool _splitView = false;
  bool _zenMode = false;

  // Ink tool state
  bool _inkMode = false;
  bool _isHighlighter = false;
  bool _palmRejection = false;
  RoseSemanticColor _inkSemantic = RoseSemanticColor.ceruleanBlue;

  /// Strokes stored per PDF page number in normalized `[0, 1]` coordinates.
  final Map<int, List<NormalizedInkStroke>> _strokesByPage = {};
  final List<int> _undoPageStack = [];

  List<PdfOutlineNode> _outline = const [];
  int _currentPage = 1;
  int _totalPages = 0;

  @override
  void initState() {
    super.initState();
    _paperPreset = widget.initialPreset;
    _isPaperMode = widget.entry.isPaper;
  }

  Future<void> _loadOutline(PdfDocument doc) async {
    final outline = await doc.loadOutline();
    if (!mounted) return;
    setState(() {
      _outline = outline;
      _totalPages = doc.pages.length;
    });
  }

  void _fitWidth(PdfViewerController controller) {
    if (!controller.isReady) return;
    controller.setZoom(controller.centerPosition, controller.coverScale);
  }

  void _zoomBy(PdfViewerController controller, double factor) {
    if (!controller.isReady) return;
    final target = (controller.currentZoom * factor).clamp(
      controller.minScale,
      controller.maxScale,
    );
    controller.setZoom(controller.centerPosition, target);
  }

  void _toggleSplitView() {
    setState(() => _splitView = !_splitView);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 60), () {
        if (!mounted) return;
        _fitWidth(_primaryController);
        if (_splitView) _fitWidth(_secondaryController);
      });
    });
  }

  void _toggleOutline() {
    setState(() => _showOutline = !_showOutline);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 60), () {
        if (!mounted) return;
        _fitWidth(_primaryController);
        if (_splitView) _fitWidth(_secondaryController);
      });
    });
  }

  void _copyObsidianDeepLink() {
    final uri = widget.rust?.buildDeepLink(widget.entry.docId, _currentPage) ??
        'rosepdf://open?doc=${widget.entry.docId}&page=$_currentPage';
    final md = '[${widget.entry.title} · p.$_currentPage]($uri)';
    Clipboard.setData(ClipboardData(text: md));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 380,
        content: Text('已复制 Obsidian 回链 · p.$_currentPage'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addStroke(NormalizedInkStroke stroke) {
    setState(() {
      _strokesByPage.putIfAbsent(stroke.pageNumber, () => []).add(stroke);
      _undoPageStack.add(stroke.pageNumber);
    });
  }

  void _undoLastStroke() {
    if (_undoPageStack.isEmpty) return;
    setState(() {
      final page = _undoPageStack.removeLast();
      final list = _strokesByPage[page];
      if (list != null && list.isNotEmpty) {
        list.removeLast();
      }
    });
  }

  void _clearCurrentPageStrokes() {
    setState(() {
      _strokesByPage.remove(_currentPage);
      _undoPageStack.removeWhere((p) => p == _currentPage);
    });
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

    // When drawing with mouse/touch (palm rejection OFF), disable pan/scale so
    // drawing strokes never fights the scroll container.
    // On Android tablets with palm rejection ON, fingers still pan/zoom freely
    // while the stylus draws exclusively.
    final allowPanZoom = !_inkMode || _palmRejection;

    return ClipRect(
      child: PdfViewer.file(
        widget.entry.filePath,
        controller: controller,
        params: PdfViewerParams(
          backgroundColor: p.background,
          layoutStrategy: const SequentialPagesLayout(
            spacing: 14,
            margin: 18,
            fitMode: PdfFitMode.fill,
          ),
          panEnabled: allowPanZoom,
          scaleEnabled: allowPanZoom,
          pageImageColorFilter: PaperTintFilter.colorFilterFor(_paperPreset),
          pageDropShadow: BoxShadow(
            color: p.isDark
                ? const Color(0x45000000)
                : const Color(0x18102A43),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
          onViewerReady: (document, ctrl) {
            if (isPrimary) {
              _loadOutline(document);
            }
          },
          onViewSizeChanged: (viewSize, oldViewSize, ctrl) {
            if (oldViewSize != null &&
                (viewSize.width - oldViewSize.width).abs() > 2.0) {
              Future.microtask(() {
                if (mounted && ctrl.isReady) {
                  ctrl.setZoom(ctrl.centerPosition, ctrl.coverScale);
                }
              });
            }
          },
          onPageChanged: (pageNumber) {
            if (isPrimary && pageNumber != null) {
              setState(() => _currentPage = pageNumber);
            }
          },
          // Page-anchored vector ink overlay (glued to pageRect coordinates!)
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
    final hasCurrentPageInk =
        (_strokesByPage[_currentPage]?.isNotEmpty ?? false);

    return Scaffold(
      backgroundColor: p.background,
      body: Column(
        children: [
          // Quiet 44px Reading Header (hidden completely in Zen Focus Mode)
          if (!_zenMode)
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: p.sidebar,
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  _BarIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: '返回书库',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  _BarIconButton(
                    icon: Icons.toc_rounded,
                    tooltip: '目录',
                    active: _showOutline,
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

                  // Compact Zoom & Fit-Width
                  _BarIconButton(
                    icon: Icons.remove_rounded,
                    tooltip: '缩小',
                    onPressed: () => _zoomBy(_primaryController, 0.85),
                  ),
                  _BarIconButton(
                    icon: Icons.fit_screen_outlined,
                    tooltip: '适应宽度',
                    onPressed: () {
                      _fitWidth(_primaryController);
                      if (_splitView) _fitWidth(_secondaryController);
                    },
                  ),
                  _BarIconButton(
                    icon: Icons.add_rounded,
                    tooltip: '放大',
                    onPressed: () => _zoomBy(_primaryController, 1.18),
                  ),
                  Container(
                    width: 1,
                    height: 16,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    color: p.border,
                  ),

                  // Quiet Book / Paper mode toggle
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      final next = !_isPaperMode;
                      setState(() => _isPaperMode = next);
                      widget.onKindChanged?.call(next);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        _isPaperMode ? '论文' : '书籍',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: p.foreground,
                              fontWeight: FontWeight.w500,
                            ),
                      ),
                    ),
                  ),

                  // Paper Tint swatch popover
                  PopupMenuButton<PaperTintPreset>(
                    tooltip: '纸面色调',
                    color: p.cardStrong,
                    elevation: 2,
                    initialValue: _paperPreset,
                    onSelected: (preset) {
                      setState(() => _paperPreset = preset);
                      widget.onPaperPresetChanged(preset);
                    },
                    itemBuilder: (_) => PaperTintPreset.values
                        .map(
                          (preset) => PopupMenuItem<PaperTintPreset>(
                            value: preset,
                            height: 38,
                            child: Row(
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: preset.paperColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: p.cardBorder),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  preset.label,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: p.foreground),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: _paperPreset.paperColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: p.cardBorder),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _paperPreset.label,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: p.foreground),
                          ),
                        ],
                      ),
                    ),
                  ),

                  _BarIconButton(
                    icon: Icons.vertical_split_outlined,
                    tooltip: '同文档分屏',
                    active: _splitView,
                    onPressed: _toggleSplitView,
                  ),
                  _BarIconButton(
                    icon: Icons.link_rounded,
                    tooltip: '复制 Obsidian 回链',
                    onPressed: _copyObsidianDeepLink,
                  ),
                  _BarIconButton(
                    icon: Icons.fullscreen_rounded,
                    tooltip: '专注隐藏顶栏',
                    onPressed: () => setState(() => _zenMode = true),
                  ),
                  _BarIconButton(
                    icon: widget.isDark
                        ? Icons.wb_sunny_outlined
                        : Icons.nights_stay_outlined,
                    tooltip: widget.isDark ? '浅色 · 宣纸' : '深色 · 蓝晒',
                    onPressed: widget.onToggleDark,
                  ),
                ],
              ),
            ),

          // Main reading body
          Expanded(
            child: Row(
              children: [
                if (_showOutline && !_zenMode)
                  Container(
                    width: 248,
                    decoration: BoxDecoration(
                      color: p.sidebar,
                      border: Border(right: BorderSide(color: p.border)),
                    ),
                    child: _outline.isEmpty
                        ? Center(
                            child: Text(
                              '无目录',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            children: _outline
                                .map((n) => _buildOutlineNode(n, 0))
                                .toList(),
                          ),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _buildPdfPane(
                              _primaryController,
                              isPrimary: true,
                            ),
                          ),
                          if (_splitView) ...[
                            Container(width: 1, color: p.border),
                            Expanded(
                              child: _buildPdfPane(
                                _secondaryController,
                                isPrimary: false,
                              ),
                            ),
                          ],
                        ],
                      ),

                      // Minimal Zen restore pill
                      if (_zenMode)
                        Positioned(
                          top: 14,
                          right: 16,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => setState(() => _zenMode = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: p.card,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.fullscreen_exit_rounded,
                                    size: 15,
                                    color: p.foreground,
                                  ),
                                  const SizedBox(width: 5),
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

                      // Quiet Floating Pen Capsule (compact circular dot when idle)
                      Positioned(
                        right: 18,
                        bottom: 18,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: _inkMode ? 10 : 4,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _BarIconButton(
                                icon: _inkMode
                                    ? Icons.close_rounded
                                    : Icons.edit_outlined,
                                tooltip: _inkMode ? '退出手写' : '手写批注',
                                active: _inkMode,
                                onPressed: () =>
                                    setState(() => _inkMode = !_inkMode),
                              ),
                              if (_inkMode) ...[
                                _BarIconButton(
                                  icon: _isHighlighter
                                      ? Icons.border_color_rounded
                                      : Icons.create_rounded,
                                  tooltip: _isHighlighter ? '荧光笔' : '钢笔',
                                  active: true,
                                  onPressed: () => setState(
                                    () => _isHighlighter = !_isHighlighter,
                                  ),
                                ),
                                _BarIconButton(
                                  icon: Icons.pan_tool_alt_outlined,
                                  tooltip: _palmRejection
                                      ? '防误触开（仅手写笔可写，手指可滚动）'
                                      : '防误触关（允许鼠标/触控直接书写）',
                                  active: _palmRejection,
                                  onPressed: () => setState(
                                    () => _palmRejection = !_palmRejection,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                for (final sem in RoseSemanticColor.values)
                                  GestureDetector(
                                    onTap: () =>
                                        setState(() => _inkSemantic = sem),
                                    child: Tooltip(
                                      message: sem.label,
                                      child: Container(
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 3.5,
                                        ),
                                        width: 16,
                                        height: 16,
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
                                _BarIconButton(
                                  icon: Icons.undo_rounded,
                                  tooltip: '撤销一笔',
                                  onPressed: _undoPageStack.isEmpty
                                      ? null
                                      : _undoLastStroke,
                                ),
                                _BarIconButton(
                                  icon: Icons.delete_sweep_outlined,
                                  tooltip: '清空当前页笔迹',
                                  onPressed: hasCurrentPageInk
                                      ? _clearCurrentPageStrokes
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BarIconButton extends StatelessWidget {
  const _BarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onPressed,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: active
                ? p.primary.withValues(alpha: p.isDark ? 0.18 : 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            icon,
            size: 17,
            color: !enabled
                ? p.mutedForeground.withValues(alpha: 0.35)
                : (active ? p.primary : p.mutedForeground),
          ),
        ),
      ),
    );
  }
}
