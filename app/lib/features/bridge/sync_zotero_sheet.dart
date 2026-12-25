import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/rust_bridge.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import 'cloud_sync_service.dart';

/// Shows the Prussian Cyanotype Liquid Glass WebDAV Cloud Sync & Zotero Web API sheet.
Future<void> showSyncAndZoteroSheet(
  BuildContext context, {
  required RoseCoreBridge? rust,
  required String? dbPath,
  required VoidCallback onLibraryReloaded,
  required void Function(File pdfFile, String title) onOpenDownloadedPdf,
}) {
  MacMotion.hapticImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '云同步与 Zotero',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: MacMotion.panel,
    pageBuilder: (_, _, _) => Center(
      child: Material(
        color: Colors.transparent,
        child: _SyncAndZoteroModal(
          rust: rust,
          dbPath: dbPath,
          onLibraryReloaded: onLibraryReloaded,
          onOpenDownloadedPdf: onOpenDownloadedPdf,
        ),
      ),
    ),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: MacMotion.springSettle,
        reverseCurve: MacMotion.exit,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _SyncAndZoteroModal extends StatefulWidget {
  const _SyncAndZoteroModal({
    required this.rust,
    required this.dbPath,
    required this.onLibraryReloaded,
    required this.onOpenDownloadedPdf,
  });

  final RoseCoreBridge? rust;
  final String? dbPath;
  final VoidCallback onLibraryReloaded;
  final void Function(File pdfFile, String title) onOpenDownloadedPdf;

  @override
  State<_SyncAndZoteroModal> createState() => _SyncAndZoteroModalState();
}

class _SyncAndZoteroModalState extends State<_SyncAndZoteroModal> {
  bool _isZoteroTab = false;
  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;
  List<ZoteroPaperItem> _zoteroItems = const [];

  final _webdavUrlCtrl = TextEditingController();
  final _webdavUserCtrl = TextEditingController();
  final _webdavPassCtrl = TextEditingController();
  final _webdavFolderCtrl = TextEditingController(text: 'RosePDF');
  final _zoteroUserCtrl = TextEditingController();
  final _zoteroKeyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cfg = await RoseSyncConfig.load();
    if (!mounted) return;
    setState(() {
      _webdavUrlCtrl.text = cfg.webdavUrl;
      _webdavUserCtrl.text = cfg.webdavUser;
      _webdavPassCtrl.text = cfg.webdavPass;
      _webdavFolderCtrl.text =
          cfg.webdavFolder.isEmpty ? 'RosePDF' : cfg.webdavFolder;
      _zoteroUserCtrl.text = cfg.zoteroUserId;
      _zoteroKeyCtrl.text = cfg.zoteroApiKey;
    });
  }

  @override
  void dispose() {
    _webdavUrlCtrl.dispose();
    _webdavUserCtrl.dispose();
    _webdavPassCtrl.dispose();
    _webdavFolderCtrl.dispose();
    _zoteroUserCtrl.dispose();
    _zoteroKeyCtrl.dispose();
    super.dispose();
  }

  RoseSyncConfig _currentConfig() => RoseSyncConfig(
        webdavUrl: _webdavUrlCtrl.text.trim(),
        webdavUser: _webdavUserCtrl.text.trim(),
        webdavPass: _webdavPassCtrl.text,
        webdavFolder: _webdavFolderCtrl.text.trim().isEmpty
            ? 'RosePDF'
            : _webdavFolderCtrl.text.trim(),
        zoteroUserId: _zoteroUserCtrl.text.trim(),
        zoteroApiKey: _zoteroKeyCtrl.text.trim(),
      );

  Future<void> _saveConfig() async {
    await _currentConfig().save();
  }

  Future<void> _runWebDavSync() async {
    final rust = widget.rust;
    final dbPath = widget.dbPath;
    if (rust == null || dbPath == null) {
      setState(() {
        _isError = true;
        _statusMessage = '本地数据库尚未就绪';
      });
      return;
    }

    final cfg = _currentConfig();
    await cfg.save();
    setState(() {
      _busy = true;
      _isError = false;
      _statusMessage = '正在连接 WebDAV 并合并边车批注与笔迹…';
    });

    try {
      final report = await RoseWebDavSyncClient.syncAllDocuments(
        config: cfg,
        rust: rust,
        dbPath: dbPath,
      );
      if (!mounted) return;
      MacMotion.hapticImpact();
      widget.onLibraryReloaded();
      setState(() {
        _busy = false;
        _isError = false;
        _statusMessage =
            '同步完成：${report.syncedDocs} 份文档，合入 ${report.mergedAnnotations} 条批注与 ${report.mergedStrokes} 笔手写';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusMessage = '同步失败：$e';
      });
    }
  }

  Future<void> _fetchZotero() async {
    final cfg = _currentConfig();
    await cfg.save();
    setState(() {
      _busy = true;
      _isError = false;
      _statusMessage = '正在拉取 Zotero 文献列表…';
    });

    try {
      final items = await ZoteroWebClient.fetchRecentPapers(cfg);
      if (!mounted) return;
      MacMotion.hapticTick();
      setState(() {
        _busy = false;
        _zoteroItems = items;
        _statusMessage = '已拉取 ${items.length} 条 Zotero 文献（点击含 PDF 条目按需缓存打开）';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusMessage = 'Zotero 连接失败：$e';
      });
    }
  }

  Future<void> _openZoteroItem(ZoteroPaperItem item) async {
    final cfg = _currentConfig();
    setState(() {
      _busy = true;
      _isError = false;
      _statusMessage = '正在按需下载《${item.title}》…';
    });
    try {
      final file = await ZoteroWebClient.downloadPdfAttachment(cfg, item);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onOpenDownloadedPdf(file, item.title);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusMessage = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;
    final screen = MediaQuery.sizeOf(context);
    final w = (screen.width - 32).clamp(320.0, 560.0);
    final h = (screen.height - 64).clamp(360.0, 620.0);

    return SizedBox(
      width: w,
      height: h,
      child: MacFrostedSurface(
        borderRadius: BorderRadius.circular(26),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_sync_rounded, size: 19, color: p.primary),
                const SizedBox(width: 8),
                Text(
                  '零后端同步与 Zotero',
                  style: textTheme.titleMedium?.copyWith(fontSize: 15.5),
                ),
                const Spacer(),
                MacSlidingToggle(
                  leftLabel: 'WebDAV',
                  rightLabel: 'Zotero',
                  width: 132,
                  height: 30,
                  isRightSelected: _isZoteroTab,
                  onChanged: (v) => setState(() => _isZoteroTab = v),
                ),
                const SizedBox(width: 8),
                MacIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  size: 30,
                  iconSize: 16,
                  circular: true,
                  onPressed: () {
                    _saveConfig();
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_statusMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: (_isError ? p.error : p.primary).withValues(
                    alpha: p.isDark ? 0.18 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _statusMessage!,
                  style: textTheme.bodySmall?.copyWith(
                    color: _isError ? p.error : p.foreground,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: _isZoteroTab
                  ? _buildZoteroTab(context)
                  : _buildWebDavTab(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWebDavTab(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      children: [
        Text(
          '通过坚果云、Nextcloud 或自建 WebDAV 同步每份文档的边车批注、手写矢量笔迹与阅读进度（UUID + 时间戳无冲突合并，PDF 原文件只读）。',
          style: textTheme.bodySmall?.copyWith(height: 1.5),
        ),
        const SizedBox(height: 12),
        _input(
          context,
          label: 'WebDAV 服务器地址',
          controller: _webdavUrlCtrl,
          hint: 'https://dav.jianguoyun.com/dav/',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _input(
                context,
                label: '用户名 / 邮箱',
                controller: _webdavUserCtrl,
                hint: 'your@email.com',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _input(
                context,
                label: '应用专用密码',
                controller: _webdavPassCtrl,
                hint: '••••••••',
                obscure: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _input(
          context,
          label: '云端同步目录',
          controller: _webdavFolderCtrl,
          hint: 'RosePDF',
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: _busy
                    ? null
                    : () async {
                        final cfg = _currentConfig();
                        await cfg.save();
                        setState(() {
                          _busy = true;
                          _isError = false;
                          _statusMessage = '正在测试 WebDAV 连通性…';
                        });
                        final ok = await RoseWebDavSyncClient.testConnection(
                          cfg,
                        );
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _isError = !ok;
                          _statusMessage =
                              ok ? 'WebDAV 连接成功！' : '连接失败，请核对地址与应用密码';
                        });
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.foreground.withValues(
                      alpha: p.isDark ? 0.10 : 0.06,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '测试连接',
                    style: textTheme.bodySmall?.copyWith(
                      color: p.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: GestureDetector(
                onTap: _busy ? null : _runWebDavSync,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _busy ? '同步中…' : '立即双向同步全库',
                    style: textTheme.bodySmall?.copyWith(
                      color: p.primaryForeground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildZoteroTab(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _input(
                context,
                label: 'Zotero User ID',
                controller: _zoteroUserCtrl,
                hint: '如 12345678',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _input(
                context,
                label: 'Zotero API Key',
                controller: _zoteroKeyCtrl,
                hint: '在 zotero.org/settings/keys 创建',
                obscure: true,
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: GestureDetector(
                onTap: _busy ? null : _fetchZotero,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _busy ? '拉取中' : '拉取文献',
                    style: textTheme.bodySmall?.copyWith(
                      color: p.primaryForeground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _zoteroItems.isEmpty
              ? Center(
                  child: Text(
                    '填写 User ID 与 API Key 后点「拉取文献」，\n即可在 OPPO Pad 5 上按需缓存打开你的 Zotero 论文。',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(height: 1.6),
                  ),
                )
              : ListView.separated(
                  itemCount: _zoteroItems.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final item = _zoteroItems[idx];
                    final hasPdf = item.pdfAttachmentKey != null;
                    return GestureDetector(
                      onTap: (hasPdf && !_busy)
                          ? () => _openZoteroItem(item)
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.cardStrong.withValues(
                            alpha: p.isDark ? 0.56 : 0.78,
                          ),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: p.foreground,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      item.authors,
                                      if (item.year != null) item.year!,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: (hasPdf ? p.primary : p.mutedForeground)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                hasPdf ? '打开 PDF' : '无云端 PDF',
                                style: textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: hasPdf ? p.primary : p.mutedForeground,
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
    );
  }

  Widget _input(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
  }) {
    final p = context.rose;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.055),
            borderRadius: BorderRadius.circular(13),
          ),
          child: TextField(
            controller: controller,
            obscureText: obscure,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.foreground,
                  fontSize: 12.5,
                ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: hint,
              hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                  ),
            ),
          ),
        ),
      ],
    );
  }
}
