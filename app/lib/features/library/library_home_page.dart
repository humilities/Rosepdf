import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/rust_bridge.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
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
}

/// Prussian Blossom Hero Library Sanctuary.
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
  String _selectedFilter = 'all';
  RoseCoreBridge? _rust;

  @override
  void initState() {
    super.initState();
    _rust = RoseCoreBridge.tryLoad();
  }

  Future<void> _pickAndOpenPdf({required bool openAsPaper}) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: '选择要阅读的 PDF 书籍或论文',
    );
    final path = files.isNotEmpty ? files.first.path : null;
    if (path == null || !mounted) return;

    final file = File(path);
    final fileSize = await file.length();
    final fp = _rust?.computeFingerprint(path);
    final docId = fp?.docId ?? path.hashCode.toRadixString(16).padLeft(16, '0');
    final fileName = path.split(Platform.pathSeparator).last;
    final title = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

    final entry = LibraryDocEntry(
      title: title,
      filePath: path,
      docId: docId,
      fileSizeBytes: fileSize,
      isPaper: openAsPaper,
    );

    setState(() {
      _recentDocs.removeWhere((d) => d.filePath == path);
      _recentDocs.insert(0, entry);
    });

    if (!mounted) return;
    _openReader(entry);
  }

  void _openReader(LibraryDocEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PdfReaderPage(
          entry: entry,
          isDark: widget.isDark,
          onToggleDark: widget.onToggleDark,
          initialPreset: widget.paperPreset,
          onPaperPresetChanged: widget.onPaperPresetChanged,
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
    final textTheme = Theme.of(context).textTheme;
    final heroAsset = widget.isDark
        ? 'assets/art/home-dark.webp'
        : 'assets/art/home-light.webp';

    final filteredDocs = _recentDocs.where((d) {
      if (_selectedFilter == 'paper') return d.isPaper;
      if (_selectedFilter == 'book') return !d.isPaper;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: p.background,
      body: Row(
        children: [
          // L0 Sidebar (Precipitation layer)
          Container(
            width: 244,
            decoration: BoxDecoration(
              color: p.sidebar,
              border: Border(right: BorderSide(color: p.border, width: 1)),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: p.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: p.homeGlow,
                                blurRadius: 12,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.auto_stories_rounded,
                            size: 16,
                            color: p.primaryForeground,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'RosePDF',
                          style: textTheme.headlineSmall?.copyWith(fontSize: 19),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Prussian Blossom Sanctuary',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 24),
                    _SidebarNavItem(
                      icon: Icons.collections_bookmark_outlined,
                      label: '全部文献与书籍',
                      selected: _selectedFilter == 'all',
                      onTap: () => setState(() => _selectedFilter = 'all'),
                    ),
                    _SidebarNavItem(
                      icon: Icons.science_outlined,
                      label: '论文工作台',
                      selected: _selectedFilter == 'paper',
                      onTap: () => setState(() => _selectedFilter = 'paper'),
                    ),
                    _SidebarNavItem(
                      icon: Icons.menu_book_outlined,
                      label: '书籍书架',
                      selected: _selectedFilter == 'book',
                      onTap: () => setState(() => _selectedFilter = 'book'),
                    ),
                    const SizedBox(height: 20),
                    Divider(color: p.border, height: 1),
                    const SizedBox(height: 16),
                    Text(
                      'ECOSYSTEM',
                      style: textTheme.labelMedium?.copyWith(
                        letterSpacing: 1.1,
                        color: p.mutedForeground,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _StatusBadge(
                      icon: Icons.memory_rounded,
                      label: _rust != null ? 'rose_core Rust FFI 已就绪' : 'rose_core 降级模式',
                      accent: _rust != null ? p.success : p.warning,
                    ),
                    const SizedBox(height: 6),
                    _StatusBadge(
                      icon: Icons.hub_outlined,
                      label: 'Obsidian rosepdf:// 就绪',
                      accent: p.link,
                    ),
                    const SizedBox(height: 6),
                    _StatusBadge(
                      icon: Icons.library_books_outlined,
                      label: 'Zotero 桥接 (M3)',
                      accent: p.mutedForeground,
                    ),
                    const Spacer(),
                    // Day / Night Twin-Canvas switch
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: widget.onToggleDark,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              widget.isDark
                                  ? Icons.nights_stay_outlined
                                  : Icons.wb_sunny_outlined,
                              size: 18,
                              color: p.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.isDark ? '夜 · 普鲁士蓝晒' : '昼 · 宣纸青花',
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 16,
                              color: p.mutedForeground,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // L1 Main Sanctuary Canvas with Hero artwork canopy
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 290,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Full-bleed Prussian Blossom 16:9 artwork
                        Opacity(
                          opacity: widget.isDark ? 0.94 : 0.88,
                          child: Image.asset(
                            heroAsset,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            errorBuilder: (_, _, _) => Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [p.sidebar, p.background],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Seamless bottom fade into background canvas (DESIGN_LANGUAGE §5)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.55, 0.88, 1.0],
                              colors: [
                                p.background.withValues(alpha: 0.12),
                                p.background.withValues(alpha: 0.35),
                                p.background.withValues(alpha: 0.88),
                                p.background,
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(36, 44, 36, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 18,
                                ),
                                decoration: BoxDecoration(
                                  color: p.card,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: p.cardBorder),
                                  boxShadow: [
                                    BoxShadow(
                                      color: p.homeGlow,
                                      blurRadius: 24,
                                    ),
                                  ],
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 24,
                                  runSpacing: 16,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '画中有界，静中见活',
                                          style: textTheme.displaySmall,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '书籍沉浸精读 · 论文双栏对照 · 平板手写墨迹 · Zotero & Obsidian 闭环',
                                          style: textTheme.bodyMedium?.copyWith(
                                            color: p.mutedForeground,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: p.primary,
                                            foregroundColor: p.primaryForeground,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 14,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _pickAndOpenPdf(openAsPaper: true),
                                          icon: const Icon(Icons.science_outlined, size: 18),
                                          label: const Text('打开论文 PDF'),
                                        ),
                                        const SizedBox(width: 10),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: p.foreground,
                                            side: BorderSide(color: p.cardBorder),
                                            backgroundColor: p.cardStrong,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 14,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                          ),
                                          onPressed: () =>
                                              _pickAndOpenPdf(openAsPaper: false),
                                          icon: const Icon(Icons.menu_book_outlined, size: 18),
                                          label: const Text('打开书籍 PDF'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Paper Tint quick preset strip + Recent Shelf
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          Text('默认护眼纸面预设', style: textTheme.titleMedium),
                          const SizedBox(width: 12),
                          Text(
                            '实时作用于 PDF 阅读画布',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: PaperTintPreset.values.map((preset) {
                          final active = widget.paperPreset == preset;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => widget.onPaperPresetChanged(preset),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: active ? p.cardStrong : p.card,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: active ? p.primary : p.cardBorder,
                                  width: active ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: preset.paperColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: p.cardBorder),
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: preset.inkColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    preset.label,
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 28),
                      Text('最近阅读', style: textTheme.titleMedium),
                      const SizedBox(height: 12),
                      if (filteredDocs.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.cardBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.import_contacts_outlined,
                                size: 32,
                                color: p.primary,
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '书架尚空 — 选择任意本地 PDF 立即开启阅读',
                                      style: textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '打开后将自动通过 Rust BLAKE3 计算文档指纹，支持护眼宣纸/夜蓝晒切换、同文档分屏与手写批注。',
                                      style: textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Wrap(
                          spacing: 16,
                          runSpacing: 16,
                          children: filteredDocs.map((doc) {
                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _openReader(doc),
                              child: Container(
                                width: 290,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: p.card,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.cardBorder),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          doc.isPaper
                                              ? Icons.science_outlined
                                              : Icons.menu_book_outlined,
                                          size: 18,
                                          color: p.primary,
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.sidebar,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            doc.isPaper ? '论文' : '书籍',
                                            style: textTheme.labelMedium,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          _formatSize(doc.fileSizeBytes),
                                          style: textTheme.labelMedium,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      doc.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'id:${doc.docId}',
                                      style: textTheme.labelMedium?.copyWith(
                                        color: p.mutedForeground,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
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

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? p.card : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? p.cardBorder : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? p.primary : p.mutedForeground,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? p.foreground : p.mutedForeground,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
