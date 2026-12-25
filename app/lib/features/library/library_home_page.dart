import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform_profile.dart';
import '../../core/rust_bridge.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../reader/pdf_reader_page.dart';

class LibraryDocEntry {
  const LibraryDocEntry({
    required this.title,
    required this.filePath,
    required this.docId,
    required this.fileSizeBytes,
    required this.isPaper,
  });

  final String title;
  final String filePath;
  final String docId;
  final int fileSizeBytes;
  final bool isPaper;

  LibraryDocEntry copyWith({bool? isPaper}) => LibraryDocEntry(
        title: title,
        filePath: filePath,
        docId: docId,
        fileSizeBytes: fileSizeBytes,
        isPaper: isPaper ?? this.isPaper,
      );
}

/// Calm, macOS-inspired library workspace with smooth responsive sidebar
/// (Windows Desktop + OPPO Pad 5 7:5 ReadFit adaptive layout).
class LibraryHomePage extends StatefulWidget {
  const LibraryHomePage({
    super.key,
    required this.isDark,
    required this.onToggleDark,
    required this.paperPreset,
    required this.onPaperPresetChanged,
  });

  final bool isDark;
  final VoidCallback onToggleDark;
  final PaperTintPreset paperPreset;
  final ValueChanged<PaperTintPreset> onPaperPresetChanged;

  @override
  State<LibraryHomePage> createState() => _LibraryHomePageState();
}

class _LibraryHomePageState extends State<LibraryHomePage> {
  final List<LibraryDocEntry> _recentDocs = [];
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'all';
  String _query = '';
  bool _sidebarOpen = true;
  RoseCoreBridge? _rust;

  @override
  void initState() {
    super.initState();
    _rust = RoseCoreBridge.tryLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _pickAndOpenPdf() async {
    MacMotion.hapticTick();
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: '打开 PDF',
    );
    final path = files.isNotEmpty ? files.first.path : null;
    if (path == null || !mounted) return;

    final file = File(path);
    final fileSize = await file.length();
    final fp = _rust?.computeFingerprint(path);
    final docId = fp?.docId ?? path.hashCode.toRadixString(16).padLeft(16, '0');
    final fileName = path.split(Platform.pathSeparator).last;
    final title =
        fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final defaultPaper = _selectedFilter != 'book';

    final entry = LibraryDocEntry(
      title: title,
      filePath: path,
      docId: docId,
      fileSizeBytes: fileSize,
      isPaper: defaultPaper,
    );

    setState(() {
      _recentDocs.removeWhere((d) => d.filePath == path);
      _recentDocs.insert(0, entry);
    });

    if (!mounted) return;
    _openReader(entry);
  }

  void _openReader(LibraryDocEntry entry) {
    MacMotion.hapticTick();
    Navigator.of(context).push(
      buildMacPageRoute<void>(
        PdfReaderPage(
          entry: entry,
          isDark: widget.isDark,
          onToggleDark: widget.onToggleDark,
          initialPreset: widget.paperPreset,
          onPaperPresetChanged: widget.onPaperPresetChanged,
          onKindChanged: (isPaper) {
            setState(() {
              final idx = _recentDocs.indexWhere(
                (d) => d.filePath == entry.filePath,
              );
              if (idx >= 0) {
                _recentDocs[idx] = _recentDocs[idx].copyWith(isPaper: isPaper);
              }
            });
          },
          rust: _rust,
        ),
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final profile = RoseDeviceProfile.current();
    final textTheme = Theme.of(context).textTheme;
    final isCompactWidth = MediaQuery.sizeOf(context).width < 720;
    final effectiveSidebarOpen = _sidebarOpen && !isCompactWidth;

    final filteredDocs = _recentDocs.where((d) {
      if (_selectedFilter == 'paper' && !d.isPaper) return false;
      if (_selectedFilter == 'book' && d.isPaper) return false;
      if (_query.isNotEmpty &&
          !d.title.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    final sectionTitle = switch (_selectedFilter) {
      'paper' => '论文',
      'book' => '书籍',
      _ => '书库',
    };

    return Scaffold(
      backgroundColor: p.background,
      body: Row(
        children: [
          // Smooth animated macOS-style collapsible sidebar
          AnimatedContainer(
            duration: MacMotion.panel,
            curve: MacMotion.spring,
            width: effectiveSidebarOpen ? 204 : 0,
            decoration: BoxDecoration(
              color: p.sidebar,
              border: Border(
                right: BorderSide(
                  color: effectiveSidebarOpen ? p.border : Colors.transparent,
                  width: 1,
                ),
              ),
            ),
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: 204,
                maxWidth: 204,
                child: AnimatedOpacity(
                  duration: MacMotion.standard,
                  opacity: effectiveSidebarOpen ? 1.0 : 0.0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: p.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Text(
                                  'RosePDF',
                                  style: textTheme.headlineSmall?.copyWith(
                                    fontSize: 17,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          _MacSidebarRow(
                            icon: Icons.layers_outlined,
                            label: '全部',
                            count: _recentDocs.length,
                            selected: _selectedFilter == 'all',
                            onTap: () =>
                                setState(() => _selectedFilter = 'all'),
                          ),
                          _MacSidebarRow(
                            icon: Icons.article_outlined,
                            label: '论文',
                            count:
                                _recentDocs.where((d) => d.isPaper).length,
                            selected: _selectedFilter == 'paper',
                            onTap: () =>
                                setState(() => _selectedFilter = 'paper'),
                          ),
                          _MacSidebarRow(
                            icon: Icons.menu_book_outlined,
                            label: '书籍',
                            count:
                                _recentDocs.where((d) => !d.isPaper).length,
                            selected: _selectedFilter == 'book',
                            onTap: () =>
                                setState(() => _selectedFilter = 'book'),
                          ),
                          const Spacer(),
                          _MacSidebarRow(
                            icon: widget.isDark
                                ? Icons.wb_sunny_outlined
                                : Icons.nights_stay_outlined,
                            label: widget.isDark ? '浅色 · 宣纸' : '深色 · 蓝晒',
                            count: 0,
                            selected: false,
                            onTap: widget.onToggleDark,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Main Sanctuary Surface
          Expanded(
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 22, 32, 16),
                    child: Row(
                      children: [
                        if (!isCompactWidth) ...[
                          MacIconButton(
                            icon: Icons.view_sidebar_outlined,
                            tooltip: _sidebarOpen ? '收起侧栏' : '展开侧栏',
                            active: false,
                            onPressed: () =>
                                setState(() => _sidebarOpen = !_sidebarOpen),
                          ),
                          const SizedBox(width: 8),
                        ],
                        AnimatedSwitcher(
                          duration: MacMotion.standard,
                          switchInCurve: MacMotion.spring,
                          child: Text(
                            sectionTitle,
                            key: ValueKey(sectionTitle),
                            style: textTheme.headlineSmall?.copyWith(
                              fontSize: 21,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (_recentDocs.isNotEmpty) ...[
                          SizedBox(
                            width: 210,
                            height: 34,
                            child: TextField(
                              controller: _searchController,
                              onChanged: (v) => setState(() => _query = v),
                              style: textTheme.bodySmall?.copyWith(
                                color: p.foreground,
                              ),
                              decoration: InputDecoration(
                                hintText: '搜索文档...',
                                hintStyle: textTheme.bodySmall,
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  size: 15,
                                  color: p.mutedForeground,
                                ),
                                filled: true,
                                fillColor: p.foreground.withValues(
                                  alpha: p.isDark ? 0.06 : 0.045,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.cardBorder),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        _MacPrimaryButton(
                          icon: Icons.add_rounded,
                          label: '打开 PDF',
                          onPressed: _pickAndOpenPdf,
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: p.border),

                  Expanded(
                    child: AnimatedSwitcher(
                      duration: MacMotion.standard,
                      switchInCurve: MacMotion.spring,
                      child: filteredDocs.isEmpty
                          ? Center(
                              key: const ValueKey('empty'),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_stories_outlined,
                                    size: 34,
                                    color: p.mutedForeground.withValues(
                                      alpha: 0.6,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    _recentDocs.isEmpty
                                        ? '选择一份 PDF 开始阅读'
                                        : '没有匹配的文档',
                                    style: textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '书籍精读 · 论文分屏 · 压感手写 · Ctrl+K 快捷命令',
                                    style: textTheme.bodySmall,
                                  ),
                                  if (_recentDocs.isEmpty) ...[
                                    const SizedBox(height: 20),
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: p.foreground,
                                        side: BorderSide(color: p.border),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 18,
                                          vertical: 11,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                      ),
                                      onPressed: _pickAndOpenPdf,
                                      child: const Text('从本地选择文件'),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          : ListView.separated(
                              key: ValueKey('${_selectedFilter}_${filteredDocs.length}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                                vertical: 16,
                              ),
                              itemCount: filteredDocs.length,
                              separatorBuilder: (_, _) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Divider(height: 1, color: p.border),
                              ),
                              itemBuilder: (_, index) {
                                final doc = filteredDocs[index];
                                return _MacDocListRow(
                                  doc: doc,
                                  sizeLabel: _formatSize(doc.fileSizeBytes),
                                  relyOnHover: profile.relyOnHover,
                                  onTap: () => _openReader(doc),
                                  onToggleKind: () {
                                    setState(() {
                                      final i = _recentDocs.indexWhere(
                                        (d) => d.filePath == doc.filePath,
                                      );
                                      if (i >= 0) {
                                        _recentDocs[i] = _recentDocs[i]
                                            .copyWith(isPaper: !doc.isPaper);
                                      }
                                    });
                                  },
                                  onRemove: () {
                                    setState(() {
                                      _recentDocs.removeWhere(
                                        (d) => d.filePath == doc.filePath,
                                      );
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MacSidebarRow extends StatefulWidget {
  const _MacSidebarRow({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_MacSidebarRow> createState() => _MacSidebarRowState();
}

class _MacSidebarRowState extends State<_MacSidebarRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final bg = widget.selected
        ? p.foreground.withValues(alpha: p.isDark ? 0.10 : 0.075)
        : (_hovered
            ? p.foreground.withValues(alpha: p.isDark ? 0.05 : 0.04)
            : Colors.transparent);

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {
            MacMotion.hapticTick();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: _pressed ? 0.97 : 1.0,
            duration: MacMotion.micro,
            curve: MacMotion.spring,
            child: AnimatedContainer(
              duration: MacMotion.micro,
              curve: MacMotion.spring,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: 16,
                    color: widget.selected ? p.primary : p.mutedForeground,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 13.5,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: widget.selected
                                ? p.foreground
                                : p.mutedForeground,
                          ),
                    ),
                  ),
                  if (widget.count > 0)
                    Text(
                      '${widget.count}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontSize: 11.5,
                            color: p.mutedForeground,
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

class _MacPrimaryButton extends StatefulWidget {
  const _MacPrimaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_MacPrimaryButton> createState() => _MacPrimaryButtonState();
}

class _MacPrimaryButtonState extends State<_MacPrimaryButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1.0,
          duration: MacMotion.micro,
          curve: MacMotion.spring,
          child: AnimatedContainer(
            duration: MacMotion.micro,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: _hovered
                  ? p.primary.withValues(alpha: 0.90)
                  : p.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 16, color: p.primaryForeground),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.primaryForeground,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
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

class _MacDocListRow extends StatefulWidget {
  const _MacDocListRow({
    required this.doc,
    required this.sizeLabel,
    required this.relyOnHover,
    required this.onTap,
    required this.onToggleKind,
    required this.onRemove,
  });

  final LibraryDocEntry doc;
  final String sizeLabel;
  final bool relyOnHover;
  final VoidCallback onTap;
  final VoidCallback onToggleKind;
  final VoidCallback onRemove;

  @override
  State<_MacDocListRow> createState() => _MacDocListRowState();
}

class _MacDocListRowState extends State<_MacDocListRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.992 : 1.0,
          duration: MacMotion.micro,
          curve: MacMotion.spring,
          child: AnimatedContainer(
            duration: MacMotion.micro,
            curve: MacMotion.spring,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              color: _hovered
                  ? p.foreground.withValues(alpha: p.isDark ? 0.05 : 0.04)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                Icon(
                  widget.doc.isPaper
                      ? Icons.article_outlined
                      : Icons.menu_book_outlined,
                  size: 18,
                  color: p.primary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    widget.doc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                AnimatedOpacity(
                  duration: MacMotion.micro,
                  opacity: (!widget.relyOnHover || _hovered) ? 1.0 : 0.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MacIconButton(
                        icon: widget.doc.isPaper
                            ? Icons.menu_book_outlined
                            : Icons.article_outlined,
                        tooltip: widget.doc.isPaper ? '归类为书籍' : '归类为论文',
                        size: 26,
                        iconSize: 15,
                        onPressed: widget.onToggleKind,
                      ),
                      MacIconButton(
                        icon: Icons.close_rounded,
                        tooltip: '从最近列表移除',
                        size: 26,
                        iconSize: 15,
                        onPressed: widget.onRemove,
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.foreground.withValues(
                      alpha: p.isDark ? 0.06 : 0.045,
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    widget.doc.isPaper ? '论文' : '书籍',
                    style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 64,
                  child: Text(
                    widget.sizeLabel,
                    textAlign: TextAlign.right,
                    style: textTheme.labelMedium?.copyWith(
                      color: p.mutedForeground,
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
