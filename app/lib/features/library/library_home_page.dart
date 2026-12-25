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

  LibraryDocEntry copyWith({bool? isPaper}) => LibraryDocEntry(
        title: title,
        filePath: filePath,
        docId: docId,
        fileSizeBytes: fileSizeBytes,
        isPaper: isPaper ?? this.isPaper,
      );
}

/// Minimalist, distraction-free Prussian Blossom library workspace.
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
    final title = fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PdfReaderPage(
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
    final textTheme = Theme.of(context).textTheme;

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
          // Quiet L0 Sidebar — zero debug clutter, subtle active pill
          Container(
            width: 204,
            decoration: BoxDecoration(
              color: p.sidebar,
              border: Border(right: BorderSide(color: p.border, width: 1)),
            ),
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
                    _QuietNavItem(
                      icon: Icons.layers_outlined,
                      label: '全部',
                      count: _recentDocs.length,
                      selected: _selectedFilter == 'all',
                      onTap: () => setState(() => _selectedFilter = 'all'),
                    ),
                    _QuietNavItem(
                      icon: Icons.article_outlined,
                      label: '论文',
                      count: _recentDocs.where((d) => d.isPaper).length,
                      selected: _selectedFilter == 'paper',
                      onTap: () => setState(() => _selectedFilter = 'paper'),
                    ),
                    _QuietNavItem(
                      icon: Icons.menu_book_outlined,
                      label: '书籍',
                      count: _recentDocs.where((d) => !d.isPaper).length,
                      selected: _selectedFilter == 'book',
                      onTap: () => setState(() => _selectedFilter = 'book'),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: widget.onToggleDark,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              widget.isDark
                                  ? Icons.wb_sunny_outlined
                                  : Icons.nights_stay_outlined,
                              size: 16,
                              color: p.mutedForeground,
                            ),
                            const SizedBox(width: 9),
                            Text(
                              widget.isDark ? '浅色 · 宣纸' : '深色 · 蓝晒',
                              style: textTheme.bodySmall?.copyWith(
                                color: p.foreground,
                              ),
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

          // Calm L1 Main Reading Library Surface
          Expanded(
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Minimal Top Action Row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(36, 26, 36, 18),
                    child: Row(
                      children: [
                        Text(
                          sectionTitle,
                          style: textTheme.headlineSmall?.copyWith(fontSize: 22),
                        ),
                        const Spacer(),
                        if (_recentDocs.isNotEmpty) ...[
                          SizedBox(
                            width: 220,
                            height: 36,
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
                                  size: 16,
                                  color: p.mutedForeground,
                                ),
                                filled: true,
                                fillColor: p.sidebar.withValues(alpha: 0.7),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.border),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: p.cardBorder),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.primary,
                            foregroundColor: p.primaryForeground,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: _pickAndOpenPdf,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('打开 PDF'),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: p.border),

                  // Document Area
                  Expanded(
                    child: filteredDocs.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_stories_outlined,
                                  size: 36,
                                  color: p.mutedForeground.withValues(
                                    alpha: 0.65,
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
                                const SizedBox(height: 6),
                                Text(
                                  '支持书籍精读、论文分屏与压感手写批注',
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
                                        borderRadius: BorderRadius.circular(8),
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 36,
                              vertical: 20,
                            ),
                            itemCount: filteredDocs.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, index) {
                              final doc = filteredDocs[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _openReader(doc),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        doc.isPaper
                                            ? Icons.article_outlined
                                            : Icons.menu_book_outlined,
                                        size: 18,
                                        color: p.primary,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          doc.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodyMedium?.copyWith(
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Text(
                                        doc.isPaper ? '论文' : '书籍',
                                        style: textTheme.bodySmall,
                                      ),
                                      const SizedBox(width: 16),
                                      SizedBox(
                                        width: 68,
                                        child: Text(
                                          _formatSize(doc.fileSizeBytes),
                                          textAlign: TextAlign.right,
                                          style: textTheme.labelMedium?.copyWith(
                                            color: p.mutedForeground,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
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

class _QuietNavItem extends StatelessWidget {
  const _QuietNavItem({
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
  Widget build(BuildContext context) {
    final p = context.rose;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.06)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? p.primary : p.mutedForeground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? p.foreground : p.mutedForeground,
                      ),
                ),
              ),
              if (count > 0)
                Text(
                  '$count',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontSize: 11.5,
                        color: p.mutedForeground,
                      ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
