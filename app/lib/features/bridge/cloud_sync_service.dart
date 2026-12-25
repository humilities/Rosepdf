import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/rust_bridge.dart';

/// Zero-backend cross-device WebDAV + Zotero Web API v3 configuration.
class RoseSyncConfig {
  const RoseSyncConfig({
    this.webdavUrl = '',
    this.webdavUser = '',
    this.webdavPass = '',
    this.webdavFolder = 'RosePDF',
    this.zoteroUserId = '',
    this.zoteroApiKey = '',
  });

  final String webdavUrl;
  final String webdavUser;
  final String webdavPass;
  final String webdavFolder;
  final String zoteroUserId;
  final String zoteroApiKey;

  bool get hasWebDav => webdavUrl.trim().isNotEmpty;
  bool get hasZotero =>
      zoteroUserId.trim().isNotEmpty && zoteroApiKey.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'webdav_url': webdavUrl,
        'webdav_user': webdavUser,
        'webdav_pass': webdavPass,
        'webdav_folder': webdavFolder,
        'zotero_user_id': zoteroUserId,
        'zotero_api_key': zoteroApiKey,
      };

  static RoseSyncConfig fromJson(Map<String, dynamic> j) => RoseSyncConfig(
        webdavUrl: (j['webdav_url'] as String?) ?? '',
        webdavUser: (j['webdav_user'] as String?) ?? '',
        webdavPass: (j['webdav_pass'] as String?) ?? '',
        webdavFolder: (j['webdav_folder'] as String?) ?? 'RosePDF',
        zoteroUserId: (j['zotero_user_id'] as String?) ?? '',
        zoteroApiKey: (j['zotero_api_key'] as String?) ?? '',
      );

  static Future<File?> _configFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File(
        '${dir.path}${Platform.pathSeparator}rosepdf_sync_config.json',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<RoseSyncConfig> load() async {
    final file = await _configFile();
    if (file == null || !file.existsSync()) return const RoseSyncConfig();
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map<String, dynamic>) return fromJson(raw);
    } catch (_) {}
    return const RoseSyncConfig();
  }

  Future<void> save() async {
    final file = await _configFile();
    if (file == null) return;
    await file.writeAsString(jsonEncode(toJson()));
  }
}

/// Conflict-free LWW + UUID merge for sidecar annotations or ink strokes.
/// Pure function shared by WebDAV & Syncthing sidecar sync (unit-tested).
List<Map<String, dynamic>> mergeLwwById(
  List<Map<String, dynamic>> local,
  List<Map<String, dynamic>> remote,
) {
  final merged = <String, Map<String, dynamic>>{};

  void ingest(Map<String, dynamic> item) {
    final id = item['id'] as String?;
    if (id == null || id.isEmpty) return;
    final incomingTs = (item['updated_at_ms'] as num?)?.toInt() ?? 0;
    final existing = merged[id];
    if (existing == null) {
      merged[id] = Map<String, dynamic>.from(item);
    } else {
      final curTs = (existing['updated_at_ms'] as num?)?.toInt() ?? 0;
      if (incomingTs >= curTs) {
        merged[id] = Map<String, dynamic>.from(item);
      }
    }
  }

  for (final r in local) {
    ingest(r);
  }
  for (final r in remote) {
    ingest(r);
  }

  return merged.values.toList();
}

class SyncReport {
  const SyncReport({
    required this.syncedDocs,
    required this.mergedAnnotations,
    required this.mergedStrokes,
  });

  final int syncedDocs;
  final int mergedAnnotations;
  final int mergedStrokes;
}

/// Pure dart:io WebDAV zero-backend sidecar sync client (Jianguoyun / Nextcloud / NAS).
class RoseWebDavSyncClient {
  static String _basicAuth(RoseSyncConfig cfg) {
    final creds = '${cfg.webdavUser}:${cfg.webdavPass}';
    return 'Basic ${base64Encode(utf8.encode(creds))}';
  }

  static Uri _join(RoseSyncConfig cfg, String relativePath) {
    final base = cfg.webdavUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final folder = cfg.webdavFolder.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final rel = relativePath.replaceAll(RegExp(r'^/+'), '');
    if (folder.isEmpty) return Uri.parse('$base/$rel');
    return Uri.parse('$base/$folder/$rel');
  }

  static Future<void> _mkcol(HttpClient client, RoseSyncConfig cfg, Uri uri) async {
    try {
      final req = await client.openUrl('MKCOL', uri);
      if (cfg.webdavUser.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, _basicAuth(cfg));
      }
      final res = await req.close();
      await res.drain<void>();
    } catch (_) {}
  }

  static Future<bool> testConnection(RoseSyncConfig cfg) async {
    if (!cfg.hasWebDav) return false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(cfg.webdavUrl.trim());
      final req = await client.openUrl('OPTIONS', uri);
      if (cfg.webdavUser.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, _basicAuth(cfg));
      }
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 400;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Syncs every local document's annotations, ink strokes & reading progress with WebDAV sidecars.
  static Future<SyncReport> syncAllDocuments({
    required RoseSyncConfig config,
    required RoseCoreBridge rust,
    required String dbPath,
  }) async {
    if (!config.hasWebDav) {
      throw StateError('请先填写 WebDAV 地址');
    }

    final docs = rust.listDocuments(dbPath, limit: 200);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    var syncedDocs = 0;
    var mergedAnnots = 0;
    var mergedStrokes = 0;

    try {
      // Ensure /.rosepdf/docs hierarchy exists
      await _mkcol(client, config, _join(config, ''));
      await _mkcol(client, config, _join(config, 'docs'));

      for (final doc in docs) {
        final docId = doc['doc_id'] as String?;
        if (docId == null || docId.isEmpty) continue;

        final sidecarUri = _join(config, 'docs/$docId.rose.json');
        final localAnnots = rust.listAnnotations(dbPath, docId);
        final localStrokes = rust.listInkStrokes(dbPath, docId);

        List<Map<String, dynamic>> remoteAnnots = const [];
        List<Map<String, dynamic>> remoteStrokes = const [];
        Map<String, dynamic>? remoteDoc;

        // 1. Pull remote sidecar if available
        final getReq = await client.getUrl(sidecarUri);
        if (config.webdavUser.isNotEmpty) {
          getReq.headers
              .set(HttpHeaders.authorizationHeader, _basicAuth(config));
        }
        final getRes = await getReq.close();
        if (getRes.statusCode == 200) {
          final body = await getRes.transform(utf8.decoder).join();
          final parsed = jsonDecode(body);
          if (parsed is Map<String, dynamic>) {
            remoteDoc = parsed['doc'] as Map<String, dynamic>?;
            remoteAnnots = (parsed['annotations'] as List? ?? const [])
                .whereType<Map<String, dynamic>>()
                .toList();
            remoteStrokes = (parsed['ink_strokes'] as List? ?? const [])
                .whereType<Map<String, dynamic>>()
                .toList();
          }
        } else {
          await getRes.drain<void>();
        }

        // 2. Conflict-free LWW merge
        final finalAnnots = mergeLwwById(localAnnots, remoteAnnots);
        final finalStrokes = mergeLwwById(localStrokes, remoteStrokes);

        final localTs = (doc['last_opened_ms'] as num?)?.toInt() ?? 0;
        final remoteTs = (remoteDoc?['last_opened_ms'] as num?)?.toInt() ?? 0;
        final mergedDoc = Map<String, dynamic>.from(doc);
        if (remoteDoc != null && remoteTs > localTs) {
          mergedDoc['current_page'] =
              remoteDoc['current_page'] ?? doc['current_page'];
          mergedDoc['paper_preset'] =
              remoteDoc['paper_preset'] ?? doc['paper_preset'];
          mergedDoc['last_opened_ms'] = remoteTs;
          rust.upsertDocument(dbPath, mergedDoc);
        }

        // Persist winning remote annotations & strokes into local SQLite
        final localAnnotIds = localAnnots.map((e) => e['id']).toSet();
        for (final a in finalAnnots) {
          if (a['deleted'] == true) {
            rust.deleteAnnotation(
              dbPath,
              a['id'] as String,
              (a['updated_at_ms'] as num?)?.toInt() ?? 0,
            );
          } else {
            rust.saveAnnotation(dbPath, a);
            if (!localAnnotIds.contains(a['id'])) mergedAnnots += 1;
          }
        }

        final localStrokeIds = localStrokes.map((e) => e['id']).toSet();
        for (final s in finalStrokes) {
          if (s['deleted'] == true) {
            rust.deleteInkStroke(
              dbPath,
              s['id'] as String,
              (s['updated_at_ms'] as num?)?.toInt() ?? 0,
            );
          } else {
            rust.saveInkStroke(dbPath, s);
            if (!localStrokeIds.contains(s['id'])) mergedStrokes += 1;
          }
        }

        // 3. Push merged sidecar back to WebDAV
        final payload = jsonEncode({
          'schema': 'rosepdf-sidecar-v1',
          'doc_id': docId,
          'doc': mergedDoc,
          'annotations': finalAnnots,
          'ink_strokes': finalStrokes,
        });
        final putReq = await client.putUrl(sidecarUri);
        if (config.webdavUser.isNotEmpty) {
          putReq.headers
              .set(HttpHeaders.authorizationHeader, _basicAuth(config));
        }
        putReq.headers.contentType = ContentType.json;
        putReq.add(utf8.encode(payload));
        final putRes = await putReq.close();
        await putRes.drain<void>();
        if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
          syncedDocs += 1;
        }
      }
    } finally {
      client.close(force: true);
    }

    return SyncReport(
      syncedDocs: syncedDocs,
      mergedAnnotations: mergedAnnots,
      mergedStrokes: mergedStrokes,
    );
  }
}

/// Lightweight Zotero Web API v3 paper item summary for OPPO Pad 5 on-demand library.
class ZoteroPaperItem {
  const ZoteroPaperItem({
    required this.itemKey,
    required this.title,
    required this.authors,
    this.year,
    this.doi,
    this.pdfAttachmentKey,
  });

  final String itemKey;
  final String title;
  final String authors;
  final String? year;
  final String? doi;
  final String? pdfAttachmentKey;
}

/// Zotero Web API v3 client for browsing collections & downloading PDFs on-demand.
class ZoteroWebClient {
  static Future<List<ZoteroPaperItem>> fetchRecentPapers(
    RoseSyncConfig cfg,
  ) async {
    if (!cfg.hasZotero) {
      throw StateError('请先填写 Zotero User ID 与 API Key');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse(
        'https://api.zotero.org/users/${cfg.zoteroUserId.trim()}/items?format=json&limit=80&sort=dateModified',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Zotero-API-Version', '3');
      req.headers.set('Zotero-API-Key', cfg.zoteroApiKey.trim());

      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('Zotero API HTTP ${res.statusCode}');
      }

      final rawList = (jsonDecode(body) as List).whereType<Map<String, dynamic>>();

      // Index PDF child attachments by parentItem key
      final pdfByParent = <String, String>{};
      final standalonePdfs = <ZoteroPaperItem>[];
      final parents = <Map<String, dynamic>>[];

      for (final item in rawList) {
        final key = item['key'] as String? ?? '';
        final data = item['data'] as Map<String, dynamic>? ?? const {};
        final itemType = data['itemType'] as String? ?? '';
        if (itemType == 'attachment') {
          final contentType = data['contentType'] as String? ?? '';
          if (contentType == 'application/pdf') {
            final parentKey = data['parentItem'] as String?;
            if (parentKey != null && parentKey.isNotEmpty) {
              pdfByParent[parentKey] = key;
            } else {
              standalonePdfs.add(
                ZoteroPaperItem(
                  itemKey: key,
                  title: (data['title'] as String?) ?? '未命名 PDF',
                  authors: 'PDF 附件',
                  pdfAttachmentKey: key,
                ),
              );
            }
          }
        } else if (itemType != 'note') {
          parents.add(item);
        }
      }

      final results = <ZoteroPaperItem>[];
      for (final item in parents) {
        final key = item['key'] as String? ?? '';
        final data = item['data'] as Map<String, dynamic>? ?? const {};
        final title = (data['title'] as String?)?.trim();
        if (title == null || title.isEmpty) continue;

        final creators = (data['creators'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((c) => (c['lastName'] ?? c['name'] ?? '') as String)
            .where((s) => s.isNotEmpty)
            .take(3)
            .join(', ');
        final date = (data['date'] as String?) ?? '';
        final yearMatch = RegExp(r'(19|20)\d{2}').firstMatch(date);

        results.add(
          ZoteroPaperItem(
            itemKey: key,
            title: title,
            authors: creators.isEmpty ? 'Zotero 文献' : creators,
            year: yearMatch?.group(0),
            doi: data['DOI'] as String?,
            pdfAttachmentKey: pdfByParent[key],
          ),
        );
      }

      results.addAll(standalonePdfs);
      return results;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the PDF attachment from Zotero cloud storage into local cache.
  static Future<File> downloadPdfAttachment(
    RoseSyncConfig cfg,
    ZoteroPaperItem item,
  ) async {
    final attachKey = item.pdfAttachmentKey;
    if (attachKey == null || attachKey.isEmpty) {
      throw StateError('该条目未关联云端 PDF 附件');
    }

    final dir = await getApplicationSupportDirectory();
    final cacheDir = Directory(
      '${dir.path}${Platform.pathSeparator}zotero_cache',
    );
    await cacheDir.create(recursive: true);
    final safeName = item.title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .substring(0, item.title.length.clamp(0, 64));
    final outFile = File(
      '${cacheDir.path}${Platform.pathSeparator}${attachKey}_$safeName.pdf',
    );
    if (outFile.existsSync() && outFile.lengthSync() > 1024) {
      return outFile;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final uri = Uri.parse(
        'https://api.zotero.org/users/${cfg.zoteroUserId.trim()}/items/$attachKey/file',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Zotero-API-Version', '3');
      req.headers.set('Zotero-API-Key', cfg.zoteroApiKey.trim());
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('下载 PDF 失败（HTTP ${res.statusCode}）');
      }
      final bytes = await res.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      await outFile.writeAsBytes(bytes);
      return outFile;
    } finally {
      client.close(force: true);
    }
  }
}
