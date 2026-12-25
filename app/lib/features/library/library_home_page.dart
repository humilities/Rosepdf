import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/platform_profile.dart';
import '../../core/rust_bridge.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../bridge/sync_zotero_sheet.dart';
import '../reader/pdf_reader_page.dart';

class LibraryDocEntry {
  const LibraryDocEntry({
    required this.title,
    required this.filePath,
    required this.docId,
    required this.fileSizeBytes,
    required this.isPaper,
    this.pageCount = 0,
    this.currentPage = 1,
    this.lastOpenedMs = 0,
  });

  final String title;
  final String filePath;
  final String docId;
  final int fileSizeBytes;
  final bool isPaper;
  final int pageCount;
  final int currentPage;
  final int lastOpenedMs;

  double get progress =>
      pageCount > 0 ? (currentPage / pageCount).clamp(0.0, 1.0) : 0.0;

  LibraryDocEntry copyWith({
    bool? isPaper,
    int? pageCount,
    int? currentPage,
    int? lastOpenedMs,
  }) =>
      LibraryDocEntry(
        title: title,
        filePath: filePath,
        docId: docId,
        fileSizeBytes: fileSizeBytes,
        isPaper: isPaper ?? this.isPaper,
        pageCount: pageCount ?? this.pageCount,
        currentPage: currentPage ?? this.currentPage,
        lastOpenedMs: lastOpenedMs ?? this.lastOpenedMs,
      );

  Map<String, dynamic> toRustJson(PaperTintPreset preset) => {
        'doc_id': docId,
        'title': title,
        'authors': null,
        'file_path': filePath,
        'file_size': fileSizeBytes,
        'kind': isPaper ? 'paper' : 'book',
        'page_count': pageCount,
        'current_page': currentPage,
        'paper_preset': preset.id,
        'zotero_key': null,
        'citekey': null,
        'doi': null,
        'last_opened_ms': lastOpenedMs,
      };

  static LibraryDocEntry fromRustJson(Map<String, dynamic> j) =>
      LibraryDocEntry(
        docId: j['doc_id'] as String,
        title: j['title'] as String,
        filePath: j['file_path'] as String,
        fileSizeBytes: (j['file_size'] as num).toInt(),
        isPaper: j['kind'] != 'book',
        pageCount: (j['page_count'] as num?)?.toInt() ?? 0,
        currentPage: (j['current_page'] as num?)?.toInt() ?? 1,
        lastOpenedMs: (j['last_opened_ms'] as num?)?.toInt() ?? 0,
      );
}

/// macOS Sequoia / Prism Glass–inspired inset-sheet library workspace with
/// live PDFium page-1 cover thumbnails and Rust SQLite persistence.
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
  bool _gridMode = true;
  RoseCoreBridge? _rust;
  String? _dbPath;

  static const MethodChannel _deepLinkChannel = MethodChannel(
    'rosepdf/deep_link',
  );

  @override
  void initState() {
    super.initState();
    _rust = RoseCoreBridge.tryLoad();
    _loadPersistedLibrary().then((_) => _initDeepLinks());
  }

  Future<void> _initDeepLinks() async {
    if (!Platform.isAndroid) return;
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onUri' && call.arguments is String) {
        _handleIncomingUri(call.arguments as String);
      }
    });
    try {
      final initial = await _deepLinkChannel.invokeMethod<String>(
        'getInitialUri',
      );
      if (initial != null && initial.isNotEmpty) {
        _handleIncomingUri(initial);
      }
    } catch (_) {}
  }

  void _handleIncomingUri(String rawUri) {
    if (!mounted) return;
    final uri = Uri.tryParse(rawUri);
    if (uri == null) return;
    if (uri.scheme == 'rosepdf' && uri.host == 'open') {
      final docId = uri.queryParameters['doc'];
      final page = int.tryParse(uri.queryParameters['page'] ?? '') ?? 1;
      if (docId == null || docId.isEmpty) return;
      final idx = _recentDocs.indexWhere((d) => d.docId == docId);
      if (idx >= 0) {
        _openReader(_recentDocs[idx].copyWith(currentPage: page));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            width: 340,
            content: Text('未在本地书库找到文档（$docId），请先导入或通过 WebDAV/Zotero 同步'),
          ),
        );
      }
    }
  }

  Future<void> _openLocalPdfFile(File file, {String? customTitle}) async {
    if (!file.existsSync() || !mounted) return;
    final path = file.path;
    final fileSize = await file.length();
    final fp = _rust?.computeFingerprint(path);
    final docId = fp?.docId ?? path.hashCode.toRadixString(16).padLeft(16, '0');
    final fileName = path.split(Platform.pathSeparator).last;
    final title = (customTitle != null && customTitle.trim().isNotEmpty)
        ? customTitle.trim()
        : fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final now = DateTime.now().millisecondsSinceEpoch;

    final existingIdx = _recentDocs.indexWhere((d) => d.docId == docId);
    final entry = existingIdx >= 0
        ? _recentDocs[existingIdx].copyWith(lastOpenedMs: now)
        : LibraryDocEntry(
            title: title,
            filePath: path,
            docId: docId,
            fileSizeBytes: fileSize,
            isPaper: true,
            lastOpenedMs: now,
          );

    setState(() {
      _recentDocs.removeWhere((d) => d.docId == docId);
      _recentDocs.insert(0, entry);
    });
    _persistDoc(entry);
    if (mounted) _openReader(entry);
  }

  void _openSyncAndZotero() {
    showSyncAndZoteroSheet(
      context,
      rust: _rust,
      dbPath: _dbPath,
      onLibraryReloaded: _loadPersistedLibrary,
      onOpenDownloadedPdf: (file, title) =>
          _openLocalPdfFile(file, customTitle: title),
    );
  }

  Future<void> _loadPersistedLibrary() async {
    final dbPath = await RoseCoreBridge.resolveDbPath();
    if (!mounted) return;
    _dbPath = dbPath;
    if (_rust == null || dbPath == null) return;
    final rows = _rust!.listDocuments(dbPath, limit: 120);
    if (!mounted || rows.isEmpty) return;
    setState(() {
      _recentDocs
        ..clear()
        ..addAll(rows.map(LibraryDocEntry.fromRustJson));
    });
  }

  void _persistDoc(LibraryDocEntry entry) {
    if (_rust != null && _dbPath != null) {
      _rust!.upsertDocument(_dbPath!, entry.toRustJson(widget.paperPreset));
    }
  }

  void _deleteDoc(LibraryDocEntry entry) {
    setState(() {
      _recentDocs.removeWhere((d) => d.docId == entry.docId);
    });
    if (_rust != null && _dbPath != null) {
      _rust!.deleteDocument(_dbPath!, entry.docId);
    }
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
    final now = DateTime.now().millisecondsSinceEpoch;

    final existingIdx = _recentDocs.indexWhere((d) => d.docId == docId);
    final entry = existingIdx >= 0
        ? _recentDocs[existingIdx].copyWith(lastOpenedMs: now)
        : LibraryDocEntry(
            title: title,
            filePath: path,
            docId: docId,
            fileSizeBytes: fileSize,
            isPaper: _selectedFilter != 'book',
            lastOpenedMs: now,
          );

    setState(() {
      _recentDocs.removeWhere((d) => d.docId == docId);
      _recentDocs.insert(0, entry);
    });
    _persistDoc(entry);

    if (!mounted) return;
    _openReader(entry);
  }

  void _openReader(LibraryDocEntry entry) {
    if (!File(entry.filePath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 340,
          content: Text('文件已移动或删除：${entry.title}'),
        ),
      );
      return;
    }

    final touched = entry.copyWith(
      lastOpenedMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _recentDocs.removeWhere((d) => d.docId == touched.docId);
      _recentDocs.insert(0, touched);
    });
    _persistDoc(touched);

    MacMotion.hapticTick();
    Navigator.of(context).push(
      buildMacPageRoute<void>(
        PdfReaderPage(
          entry: touched,
          isDark: widget.isDark,
          onToggleDark: widget.onToggleDark,
          initialPreset: widget.paperPreset,
          onPaperPresetChanged: widget.onPaperPresetChanged,
          onDocumentUpdated: (updated) {
            setState(() {
              final idx =
                  _recentDocs.indexWhere((d) => d.docId == updated.docId);
              if (idx >= 0) {
                _recentDocs[idx] = updated;
              }
            });
            _persistDoc(updated);
          },
          rust: _rust,
          dbPath: _dbPath,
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
    final isCompactWidth = MediaQuery.sizeOf(context).width < 760;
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

    // macOS Sequoia / Prism Glass framing: outer shell on calm L0 sidebar surface,
    // main library inside an inset floating rounded L1 sheet!
    final mediaPadding = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: p.sidebar,
      body: Padding(
        padding: EdgeInsets.only(
          top: mediaPadding.top,
          bottom: mediaPadding.bottom,
        ),
        child: Row(
        children: [
          // Smooth animated macOS sidebar (no hard border line — sheet creates separation)
          AnimatedContainer(
            duration: MacMotion.panel,
            curve: MacMotion.spring,
            width: effectiveSidebarOpen ? 208 : 0,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: 208,
                maxWidth: 208,
                child: AnimatedOpacity(
                  duration: MacMotion.standard,
                  opacity: effectiveSidebarOpen ? 1.0 : 0.0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 18, 12, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Text(
                              'RosePDF',
                              style: textTheme.headlineSmall?.copyWith(
                                fontSize: 17,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              '文库',
                              style: textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                letterSpacing: 0.8,
                                color: p.mutedForeground.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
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
                            icon: Icons.cloud_sync_rounded,
                            label: '云同步 · Zotero',
                            count: 0,
                            selected: false,
                            onTap: _openSyncAndZotero,
                          ),
                          const SizedBox(height: 2),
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

          // Inset Floating macOS Main Sheet (L1 surface with 12px continuous radius + whisper rim)
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                effectiveSidebarOpen ? 0 : 8,
                8,
                8,
                8,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: p.isDark
                        ? const Color(0x1EB8E3F7)
                        : const Color(0x1E143D66),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: p.isDark
                          ? const Color(0x38020A14)
                          : const Color(0x0E102A43),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Minimal Unified Sheet Header (zero straight divider line)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                      child: Row(
                        children: [
                          if (!isCompactWidth) ...[
                            MacIconButton(
                              icon: Icons.view_sidebar_outlined,
                              tooltip: _sidebarOpen ? '收起侧栏' : '展开侧栏',
                              circular: true,
                              size: profile.iconButtonSize,
                              onPressed: () => setState(
                                () => _sidebarOpen = !_sidebarOpen,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          AnimatedSwitcher(
                            duration: MacMotion.standard,
                            switchInCurve: MacMotion.spring,
                            child: Text(
                              isCompactWidth ? 'RosePDF' : sectionTitle,
                              key: ValueKey(
                                isCompactWidth ? 'brand' : sectionTitle,
                              ),
                              style: isCompactWidth
                                  ? textTheme.headlineSmall?.copyWith(
                                      fontSize: 17,
                                      letterSpacing: -0.2,
                                    )
                                  : textTheme.titleMedium?.copyWith(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                            ),
                          ),
                          if (!isCompactWidth && filteredDocs.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              '${filteredDocs.length}',
                              style: textTheme.labelMedium?.copyWith(
                                color: p.mutedForeground,
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (_recentDocs.isNotEmpty && !isCompactWidth) ...[
                            SizedBox(
                              width: 196,
                              height: 30,
                              child: TextField(
                                controller: _searchController,
                                onChanged: (v) => setState(() => _query = v),
                                style: textTheme.bodySmall?.copyWith(
                                  color: p.foreground,
                                ),
                                decoration: InputDecoration(
                                  hintText: '搜索...',
                                  hintStyle: textTheme.bodySmall,
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    size: 15,
                                    color: p.mutedForeground,
                                  ),
                                  prefixIconConstraints: const BoxConstraints(
                                    minWidth: 32,
                                  ),
                                  filled: true,
                                  fillColor: p.foreground.withValues(
                                    alpha: p.isDark ? 0.055 : 0.045,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 0,
                                    horizontal: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(999),
                                    borderSide: BorderSide.none,
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(999),
                                    borderSide: BorderSide(
                                      color: p.cardBorder,
                                      width: 0.8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (_recentDocs.isNotEmpty) ...[
                            MacSlidingToggle(
                              leftLabel: '封面',
                              rightLabel: '列表',
                              isRightSelected: !_gridMode,
                              onChanged: (isList) =>
                                  setState(() => _gridMode = !isList),
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (isCompactWidth) ...[
                            MacIconButton(
                              icon: Icons.cloud_sync_rounded,
                              tooltip: 'WebDAV 云同步与 Zotero',
                              circular: true,
                              size: 30,
                              onPressed: _openSyncAndZotero,
                            ),
                            const SizedBox(width: 4),
                            MacIconButton(
                              icon: widget.isDark
                                  ? Icons.wb_sunny_outlined
                                  : Icons.nights_stay_outlined,
                              tooltip:
                                  widget.isDark ? '浅色 · 宣纸' : '深色 · 蓝晒',
                              circular: true,
                              size: 30,
                              onPressed: widget.onToggleDark,
                            ),
                            const SizedBox(width: 8),
                          ],
                          _MacTintedActionButton(
                            icon: Icons.add_rounded,
                            label: '打开 PDF',
                            onPressed: _pickAndOpenPdf,
                          ),
                        ],
                      ),
                    ),
                    if (isCompactWidth)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 184,
                              child: MacPillSegmentedControl<String>(
                                height: 28,
                                options: const [
                                  ('all', '全部'),
                                  ('paper', '论文'),
                                  ('book', '书籍'),
                                ],
                                selected: _selectedFilter,
                                onChanged: (v) =>
                                    setState(() => _selectedFilter = v),
                              ),
                            ),
                            if (_recentDocs.isNotEmpty) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: SizedBox(
                                  height: 28,
                                  child: TextField(
                                    controller: _searchController,
                                    onChanged: (v) =>
                                        setState(() => _query = v),
                                    style: textTheme.bodySmall?.copyWith(
                                      color: p.foreground,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: '搜索文档...',
                                      hintStyle: textTheme.bodySmall,
                                      prefixIcon: Icon(
                                        Icons.search_rounded,
                                        size: 14,
                                        color: p.mutedForeground,
                                      ),
                                      prefixIconConstraints:
                                          const BoxConstraints(minWidth: 30),
                                      filled: true,
                                      fillColor: p.foreground.withValues(
                                        alpha: p.isDark ? 0.055 : 0.045,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 0,
                                        horizontal: 10,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                    // Content area: Cover Grid or Clean List
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: MacMotion.standard,
                        switchInCurve: MacMotion.spring,
                        child: filteredDocs.isEmpty
                            ? _buildEmptyState(context)
                            : (_gridMode
                                ? _buildCoverGrid(filteredDocs, profile)
                                : _buildListView(filteredDocs, profile)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      key: const ValueKey('empty'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: p.foreground.withValues(alpha: p.isDark ? 0.05 : 0.04),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.auto_stories_outlined,
              size: 24,
              color: p.mutedForeground,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _recentDocs.isEmpty ? '选择一份 PDF 开始阅读' : '没有匹配的文档',
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 5),
          Text(
            '自动记忆页码与笔迹 · 书籍双页对开 · 论文可调分屏',
            style: textTheme.bodySmall,
          ),
          if (_recentDocs.isEmpty) ...[
            const SizedBox(height: 18),
            _MacTintedActionButton(
              icon: Icons.folder_open_outlined,
              label: '从本地选择文件',
              onPressed: _pickAndOpenPdf,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCoverGrid(
    List<LibraryDocEntry> docs,
    RoseDeviceProfile profile,
  ) {
    return GridView.builder(
      key: ValueKey('grid_${_selectedFilter}_${docs.length}'),
      padding: const EdgeInsets.all(24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 204,
        mainAxisExtent: 292,
        crossAxisSpacing: 22,
        mainAxisSpacing: 24,
      ),
      itemCount: docs.length,
      itemBuilder: (_, index) {
        final doc = docs[index];
        return _MacCoverCard(
          doc: doc,
          sizeLabel: _formatSize(doc.fileSizeBytes),
          relyOnHover: profile.relyOnHover,
          onTap: () => _openReader(doc),
          onToggleKind: () {
            final updated = doc.copyWith(isPaper: !doc.isPaper);
            setState(() {
              final i = _recentDocs.indexWhere((d) => d.docId == doc.docId);
              if (i >= 0) _recentDocs[i] = updated;
            });
            _persistDoc(updated);
          },
          onRemove: () => _deleteDoc(doc),
        );
      },
    );
  }

  Widget _buildListView(
    List<LibraryDocEntry> docs,
    RoseDeviceProfile profile,
  ) {
    final p = context.rose;
    return ListView.separated(
      key: ValueKey('list_${_selectedFilter}_${docs.length}'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      itemCount: docs.length,
      separatorBuilder: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Divider(height: 1, color: p.border.withValues(alpha: 0.55)),
      ),
      itemBuilder: (_, index) {
        final doc = docs[index];
        return _MacDocListRow(
          doc: doc,
          sizeLabel: _formatSize(doc.fileSizeBytes),
          relyOnHover: profile.relyOnHover,
          onTap: () => _openReader(doc),
          onToggleKind: () {
            final updated = doc.copyWith(isPaper: !doc.isPaper);
            setState(() {
              final i = _recentDocs.indexWhere((d) => d.docId == doc.docId);
              if (i >= 0) _recentDocs[i] = updated;
            });
            _persistDoc(updated);
          },
          onRemove: () => _deleteDoc(doc),
        );
      },
    );
  }
}

/// Apple Books / Craft–style PDF cover card with live page-1 PDFium thumbnail.
class _MacCoverCard extends StatefulWidget {
  const _MacCoverCard({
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
  State<_MacCoverCard> createState() => _MacCoverCardState();
}

class _MacCoverCardState extends State<_MacCoverCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;
    final fileExists = File(widget.doc.filePath).existsSync();
    final progressText = widget.doc.pageCount > 0
        ? 'p.${widget.doc.currentPage}/${widget.doc.pageCount}'
        : widget.sizeLabel;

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
          scale: _pressed ? 0.975 : 1.0,
          duration: MacMotion.micro,
          curve: MacMotion.spring,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cover Sheet with subtle hover lift
              Expanded(
                child: AnimatedContainer(
                  duration: MacMotion.standard,
                  curve: MacMotion.spring,
                  transform: Matrix4.translationValues(
                    0,
                    _hovered ? -3.0 : 0.0,
                    0,
                  ),
                  decoration: BoxDecoration(
                    color: p.isDark
                        ? const Color(0xFF0E2A47)
                        : const Color(0xFFFFFDF8),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _hovered
                          ? p.primary.withValues(alpha: 0.55)
                          : p.border,
                      width: _hovered ? 1.1 : 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: p.isDark
                            ? Colors.black.withValues(
                                alpha: _hovered ? 0.45 : 0.28,
                              )
                            : const Color(0xFF102A43).withValues(
                                alpha: _hovered ? 0.14 : 0.07,
                              ),
                        blurRadius: _hovered ? 18 : 10,
                        offset: Offset(0, _hovered ? 8 : 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (fileExists)
                        PdfDocumentViewBuilder.file(
                          widget.doc.filePath,
                          builder: (context, document) {
                            if (document == null || document.pages.isEmpty) {
                              return _CoverPlaceholder(
                                isPaper: widget.doc.isPaper,
                              );
                            }
                            return ColoredBox(
                              color: const Color(0xFFFAF8F3),
                              child: PdfPageView(
                                document: document,
                                pageNumber: 1,
                                alignment: Alignment.center,
                              ),
                            );
                          },
                        )
                      else
                        _CoverPlaceholder(isPaper: widget.doc.isPaper),

                      // Hover / Tablet quick actions in top-right frosted pill
                      Positioned(
                        top: 6,
                        right: 6,
                        child: AnimatedOpacity(
                          duration: MacMotion.micro,
                          opacity:
                              (!widget.relyOnHover || _hovered) ? 1.0 : 0.0,
                          child: MacFrostedSurface(
                            borderRadius: BorderRadius.circular(8),
                            blurSigma: 12,
                            elevated: false,
                            padding: const EdgeInsets.all(2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MacIconButton(
                                  icon: widget.doc.isPaper
                                      ? Icons.menu_book_outlined
                                      : Icons.article_outlined,
                                  tooltip: widget.doc.isPaper
                                      ? '归类为书籍'
                                      : '归类为论文',
                                  size: 24,
                                  iconSize: 14,
                                  onPressed: widget.onToggleKind,
                                ),
                                MacIconButton(
                                  icon: Icons.close_rounded,
                                  tooltip: '移除',
                                  size: 24,
                                  iconSize: 14,
                                  onPressed: widget.onRemove,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Subtle bottom reading progress hairline
                      if (widget.doc.pageCount > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 3,
                            color: p.sidebar.withValues(alpha: 0.7),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: widget.doc.progress,
                              child: Container(color: p.primary),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.doc.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Text(
                    widget.doc.isPaper ? '论文' : '书籍',
                    style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                  Text(
                    ' · ',
                    style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                  Text(
                    progressText,
                    style: textTheme.labelMedium?.copyWith(
                      fontSize: 11,
                      color: p.mutedForeground,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.isPaper});
  final bool isPaper;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return Center(
      child: Icon(
        isPaper ? Icons.article_outlined : Icons.menu_book_outlined,
        size: 28,
        color: p.mutedForeground.withValues(alpha: 0.5),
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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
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

/// Understated macOS glass-tinted primary button (replaces heavy solid bright blocks).
class _MacTintedActionButton extends StatefulWidget {
  const _MacTintedActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_MacTintedActionButton> createState() => _MacTintedActionButtonState();
}

class _MacTintedActionButtonState extends State<_MacTintedActionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final fill = p.isDark
        ? p.primary.withValues(alpha: _hovered ? 0.24 : 0.16)
        : p.primary.withValues(alpha: _hovered ? 0.92 : 1.0);
    final fg = p.isDark ? p.primary : p.primaryForeground;
    final rim = p.isDark
        ? p.primary.withValues(alpha: _hovered ? 0.55 : 0.34)
        : Colors.transparent;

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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(7.5),
              border: Border.all(color: rim, width: 0.9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  widget.label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: _hovered
                  ? p.foreground.withValues(alpha: p.isDark ? 0.05 : 0.04)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  widget.doc.isPaper
                      ? Icons.article_outlined
                      : Icons.menu_book_outlined,
                  size: 17,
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
                        tooltip: '从书库移除',
                        size: 26,
                        iconSize: 15,
                        onPressed: widget.onRemove,
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
                if (widget.doc.pageCount > 0) ...[
                  Text(
                    'p.${widget.doc.currentPage}/${widget.doc.pageCount}',
                    style: textTheme.labelMedium?.copyWith(
                      fontSize: 11.5,
                      color: p.mutedForeground,
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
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
                  width: 62,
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
