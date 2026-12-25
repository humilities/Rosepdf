import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/rust_bridge.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../ink/stylus_ink_overlay.dart';
import '../library/library_home_page.dart';
import 'paper_tint_filter.dart';

/// Reading Sanctuary: PDFium-backed dual-mode (Book / Paper) reader with
/// Prussian Blossom floating chrome, same-doc split view, paper tint, and stylus ink.
class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({
    super.key,
    required this.entry,
    required this.isDark,
    required this.onToggleDark,
    required this.initialPreset,
    required this.onPaperPresetChanged,
    required this.rust,
  });

  final LibraryDocEntry entry;
  final bool isDark;
  final VoidCallback onToggleDark;
  final PaperTintPreset initialPreset;
  final ValueChanged<PaperTintPreset> onPaperPresetChanged;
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
  bool _inkMode = false;
  bool _isHighlighter = false;
  bool _palmRejection = false;
  RoseSemanticColor _inkSemantic = RoseSemanticColor.ceruleanBlue;
  List<PdfOutlineNode> _outline = const [];
  final List<LiveInkStroke> _strokes = [];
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

  void _copyObsidianDeepLink() {
    final uri = widget.rust?.buildDeepLink(widget.entry.docId, _currentPage) ??
        'rosepdf://open?doc=${widget.entry.docId}&page=$_currentPage';
    final md = '[${widget.entry.title} · p.$_currentPage]($uri)';
    Clipboard.setData(ClipboardData(text: md));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制 Obsidian 双向回链：$md'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildPdfPane(PdfViewerController controller, {required bool isPrimary}) {
    final p = context.rose;
    return PdfViewer.file(
      widget.entry.filePath,
      controller: controller,
      params: PdfViewerParams(
        backgroundColor: p.background,
        pageImageColorFilter: PaperTintFilter.colorFilterFor(_paperPreset),
        pageDropShadow: BoxShadow(
          color: p.homeGlow,
          blurRadius: 16,
          spreadRadius: 1,
          offset: const Offset(0, 4),
        ),
        onViewerReady: (document, ctrl) {
          if (isPrimary) {
            _loadOutline(document);
          }
        },
        onPageChanged: (pageNumber) {
          if (isPrimary && pageNumber != null) {
            setState(() => _currentPage = pageNumber);
          }
        },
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
            padding: EdgeInsets.fromLTRB(12.0 + depth * 12.0, 7, 10, 7),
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
    final activeInkColor = _isHighlighter
        ? _inkSemantic.highlightFor(brightness)
        : _inkSemantic.inkFor(brightness);

    return Scaffold(
      backgroundColor: p.background,
      body: Column(
        children: [
          // 91-92% Translucent Floating Reading Header
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: p.card,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回书架',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded, color: p.foreground),
                ),
                IconButton(
                  tooltip: '目录大纲',
                  onPressed: () => setState(() => _showOutline = !_showOutline),
                  icon: Icon(
                    Icons.toc_rounded,
                    color: _showOutline ? p.primary : p.mutedForeground,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.entry.title,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.sidebar,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          _totalPages > 0
                              ? 'p.$_currentPage / $_totalPages'
                              : 'p.$_currentPage',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                // Book / Paper mode pill
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    side: WidgetStatePropertyAll(BorderSide(color: p.cardBorder)),
                  ),
                  segments: const [
                    ButtonSegment<bool>(value: false, label: Text('书籍')),
                    ButtonSegment<bool>(value: true, label: Text('论文')),
                  ],
                  selected: {_isPaperMode},
                  onSelectionChanged: (v) =>
                      setState(() => _isPaperMode = v.first),
                ),
                const SizedBox(width: 8),
                // Paper Tint Preset selector
                PopupMenuButton<PaperTintPreset>(
                  tooltip: '护眼纸面预设',
                  color: p.cardStrong,
                  initialValue: _paperPreset,
                  onSelected: (preset) {
                    setState(() => _paperPreset = preset);
                    widget.onPaperPresetChanged(preset);
                  },
                  itemBuilder: (_) => PaperTintPreset.values
                      .map(
                        (preset) => PopupMenuItem<PaperTintPreset>(
                          value: preset,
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
                              Text(preset.label),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: p.sidebar,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: _paperPreset.paperColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.cardBorder),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _paperPreset.label,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: p.foreground,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '同文档分屏对照',
                  onPressed: () => setState(() => _splitView = !_splitView),
                  icon: Icon(
                    Icons.vertical_split_outlined,
                    color: _splitView ? p.primary : p.mutedForeground,
                  ),
                ),
                IconButton(
                  tooltip: '复制 Obsidian rosepdf:// 回链',
                  onPressed: _copyObsidianDeepLink,
                  icon: Icon(Icons.link_rounded, color: p.link),
                ),
                IconButton(
                  tooltip: widget.isDark ? '切换昼·宣纸青花' : '切换夜·普鲁士蓝晒',
                  onPressed: widget.onToggleDark,
                  icon: Icon(
                    widget.isDark
                        ? Icons.wb_sunny_outlined
                        : Icons.nights_stay_outlined,
                    color: p.primary,
                  ),
                ),
              ],
            ),
          ),

          // Main reading body
          Expanded(
            child: Row(
              children: [
                if (_showOutline)
                  Container(
                    width: 260,
                    decoration: BoxDecoration(
                      color: p.sidebar,
                      border: Border(right: BorderSide(color: p.border)),
                    ),
                    child: _outline.isEmpty
                        ? Center(
                            child: Text(
                              '本文档无内置目录大纲',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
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
                            VerticalDivider(width: 1, color: p.cardBorder),
                            Expanded(
                              child: _buildPdfPane(
                                _secondaryController,
                                isPrimary: false,
                              ),
                            ),
                          ],
                        ],
                      ),

                      // Vector Stylus Ink Layer
                      Positioned.fill(
                        child: StylusInkOverlay(
                          enabled: _inkMode,
                          stylusOnlyPalmRejection: _palmRejection,
                          strokeColor: activeInkColor,
                          baseWidth: 2.6,
                          isHighlighter: _isHighlighter,
                          strokes: _strokes,
                          onStrokeCommitted: (stroke) {
                            setState(() => _strokes.add(stroke));
                          },
                        ),
                      ),

                      // Floating Pen Pill (Prussian Blossom 91-92% glass capsule)
                      Positioned(
                        right: 20,
                        bottom: 24,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: p.cardBorder),
                            boxShadow: [
                              BoxShadow(
                                color: p.homeGlow,
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: _inkMode ? '退出手写墨迹模式' : '开启手写墨迹',
                                onPressed: () =>
                                    setState(() => _inkMode = !_inkMode),
                                icon: Icon(
                                  Icons.draw_outlined,
                                  color: _inkMode
                                      ? p.primary
                                      : p.mutedForeground,
                                ),
                              ),
                              if (_inkMode) ...[
                                IconButton(
                                  tooltip: _isHighlighter ? '切换为钢笔' : '切换为荧光笔',
                                  onPressed: () => setState(
                                    () => _isHighlighter = !_isHighlighter,
                                  ),
                                  icon: Icon(
                                    _isHighlighter
                                        ? Icons.border_color_rounded
                                        : Icons.edit_rounded,
                                    color: p.primary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: _palmRejection
                                      ? '仅手写笔防误触：开'
                                      : '仅手写笔防误触：关（允许鼠标/触控测试）',
                                  onPressed: () => setState(
                                    () => _palmRejection = !_palmRejection,
                                  ),
                                  icon: Icon(
                                    Icons.pan_tool_alt_outlined,
                                    color: _palmRejection
                                        ? p.success
                                        : p.mutedForeground,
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
                                          horizontal: 4,
                                        ),
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: sem.inkFor(brightness),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: _inkSemantic == sem
                                                ? p.foreground
                                                : p.cardBorder,
                                            width: _inkSemantic == sem ? 2 : 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: '撤销上一笔',
                                  onPressed: _strokes.isEmpty
                                      ? null
                                      : () => setState(
                                            () => _strokes.removeLast(),
                                          ),
                                  icon: Icon(
                                    Icons.undo_rounded,
                                    color: _strokes.isEmpty
                                        ? p.border
                                        : p.foreground,
                                  ),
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
