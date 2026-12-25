import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _OneStrNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);
typedef _OneStrDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);

typedef _TwoStrNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);
typedef _TwoStrDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);

typedef _StrU32Native = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Uint32,
);
typedef _StrU32Dart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, int);

typedef _TwoStrI64Native = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Int64,
);
typedef _TwoStrI64Dart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  int,
);

typedef _ThreeStrNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);
typedef _ThreeStrDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
);

typedef _ClearPageInkNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  ffi.Uint32,
  ffi.Int64,
);
typedef _ClearPageInkDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<Utf8>,
  int,
  int,
);

class DocFingerprintResult {
  const DocFingerprintResult({
    required this.docId,
    required this.fullHash,
    required this.fileSize,
  });

  final String docId;
  final String fullHash;
  final int fileSize;
}

/// Thin FFI client to `rust/rose_core` (`rose_core.dll` on Windows, `librose_core.so` on Android).
class RoseCoreBridge {
  RoseCoreBridge._(ffi.DynamicLibrary lib)
      : _freeString = lib
            .lookup<ffi.NativeFunction<_FreeStringNative>>('rose_free_string')
            .asFunction(),
        _computeFingerprint = lib
            .lookup<ffi.NativeFunction<_OneStrNative>>(
              'rose_compute_fingerprint',
            )
            .asFunction(),
        _buildDeepLink = lib
            .lookup<ffi.NativeFunction<_StrU32Native>>('rose_build_deep_link')
            .asFunction(),
        _dbUpsertDocument = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_upsert_document',
            )
            .asFunction(),
        _dbListDocuments = lib
            .lookup<ffi.NativeFunction<_StrU32Native>>('rose_db_list_documents')
            .asFunction(),
        _dbDeleteDocument = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_delete_document',
            )
            .asFunction(),
        _dbSaveInkStroke = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_save_ink_stroke',
            )
            .asFunction(),
        _dbListInkStrokes = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_list_ink_strokes',
            )
            .asFunction(),
        _dbDeleteInkStroke = lib
            .lookup<ffi.NativeFunction<_TwoStrI64Native>>(
              'rose_db_delete_ink_stroke',
            )
            .asFunction(),
        _dbClearPageInk = lib
            .lookup<ffi.NativeFunction<_ClearPageInkNative>>(
              'rose_db_clear_page_ink',
            )
            .asFunction(),
        _dbSaveAnnotation = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_save_annotation',
            )
            .asFunction(),
        _dbListAnnotations = lib
            .lookup<ffi.NativeFunction<_TwoStrNative>>(
              'rose_db_list_annotations',
            )
            .asFunction(),
        _dbDeleteAnnotation = lib
            .lookup<ffi.NativeFunction<_TwoStrI64Native>>(
              'rose_db_delete_annotation',
            )
            .asFunction(),
        _mergeObsidianNote = lib
            .lookup<ffi.NativeFunction<_ThreeStrNative>>(
              'rose_merge_obsidian_note',
            )
            .asFunction();

  final _FreeStringDart _freeString;
  final _OneStrDart _computeFingerprint;
  final _StrU32Dart _buildDeepLink;
  final _TwoStrDart _dbUpsertDocument;
  final _StrU32Dart _dbListDocuments;
  final _TwoStrDart _dbDeleteDocument;
  final _TwoStrDart _dbSaveInkStroke;
  final _TwoStrDart _dbListInkStrokes;
  final _TwoStrI64Dart _dbDeleteInkStroke;
  final _ClearPageInkDart _dbClearPageInk;
  final _TwoStrDart _dbSaveAnnotation;
  final _TwoStrDart _dbListAnnotations;
  final _TwoStrI64Dart _dbDeleteAnnotation;
  final _ThreeStrDart _mergeObsidianNote;

  static RoseCoreBridge? _instance;
  static String? _cachedDbPath;

  static RoseCoreBridge? tryLoad() {
    if (_instance != null) return _instance;
    final candidates = <String>[
      if (Platform.isWindows) ...[
        'rose_core.dll',
        '../rust/rose_core/target/release/rose_core.dll',
        'rust/rose_core/target/release/rose_core.dll',
      ],
      if (Platform.isAndroid || Platform.isLinux) 'librose_core.so',
      if (Platform.isMacOS) 'librose_core.dylib',
    ];
    for (final path in candidates) {
      try {
        _instance = RoseCoreBridge._(ffi.DynamicLibrary.open(path));
        return _instance;
      } catch (_) {
        // Try next search path
      }
    }
    return null;
  }

  static Future<String?> resolveDbPath() async {
    if (_cachedDbPath != null) return _cachedDbPath;
    try {
      final dir = await getApplicationSupportDirectory();
      _cachedDbPath = '${dir.path}${Platform.pathSeparator}rosepdf.db';
      return _cachedDbPath;
    } catch (_) {
      return null;
    }
  }

  DocFingerprintResult? computeFingerprint(String filePath) {
    final cPath = filePath.toNativeUtf8();
    try {
      final envelope = _consumeJson(_computeFingerprint(cPath));
      if (envelope['ok'] == true && envelope['data'] is Map<String, dynamic>) {
        final d = envelope['data'] as Map<String, dynamic>;
        return DocFingerprintResult(
          docId: d['doc_id'] as String,
          fullHash: d['full_hash'] as String,
          fileSize: (d['file_size'] as num).toInt(),
        );
      }
      return null;
    } finally {
      calloc.free(cPath);
    }
  }

  String buildDeepLink(String docId, int page) {
    final cDoc = docId.toNativeUtf8();
    try {
      final envelope = _consumeJson(_buildDeepLink(cDoc, page));
      if (envelope['ok'] == true && envelope['data'] is String) {
        return envelope['data'] as String;
      }
      return 'rosepdf://open?doc=$docId&page=$page';
    } finally {
      calloc.free(cDoc);
    }
  }

  bool upsertDocument(String dbPath, Map<String, dynamic> docJson) {
    final cDb = dbPath.toNativeUtf8();
    final cDoc = jsonEncode(docJson).toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbUpsertDocument(cDb, cDoc));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cDoc);
    }
  }

  List<Map<String, dynamic>> listDocuments(String dbPath, {int limit = 100}) {
    final cDb = dbPath.toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbListDocuments(cDb, limit));
      if (envelope['ok'] == true && envelope['data'] is List) {
        return (envelope['data'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      }
      return const [];
    } finally {
      calloc.free(cDb);
    }
  }

  bool deleteDocument(String dbPath, String docId) {
    final cDb = dbPath.toNativeUtf8();
    final cId = docId.toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbDeleteDocument(cDb, cId));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cId);
    }
  }

  bool saveInkStroke(String dbPath, Map<String, dynamic> strokeJson) {
    final cDb = dbPath.toNativeUtf8();
    final cStroke = jsonEncode(strokeJson).toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbSaveInkStroke(cDb, cStroke));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cStroke);
    }
  }

  List<Map<String, dynamic>> listInkStrokes(String dbPath, String docId) {
    final cDb = dbPath.toNativeUtf8();
    final cDoc = docId.toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbListInkStrokes(cDb, cDoc));
      if (envelope['ok'] == true && envelope['data'] is List) {
        return (envelope['data'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      }
      return const [];
    } finally {
      calloc.free(cDb);
      calloc.free(cDoc);
    }
  }

  bool deleteInkStroke(String dbPath, String strokeId, int updatedAtMs) {
    final cDb = dbPath.toNativeUtf8();
    final cId = strokeId.toNativeUtf8();
    try {
      final envelope =
          _consumeJson(_dbDeleteInkStroke(cDb, cId, updatedAtMs));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cId);
    }
  }

  bool clearPageInk(String dbPath, String docId, int page, int updatedAtMs) {
    final cDb = dbPath.toNativeUtf8();
    final cDoc = docId.toNativeUtf8();
    try {
      final envelope =
          _consumeJson(_dbClearPageInk(cDb, cDoc, page, updatedAtMs));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cDoc);
    }
  }

  bool saveAnnotation(String dbPath, Map<String, dynamic> annotJson) {
    final cDb = dbPath.toNativeUtf8();
    final cAnnot = jsonEncode(annotJson).toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbSaveAnnotation(cDb, cAnnot));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cAnnot);
    }
  }

  List<Map<String, dynamic>> listAnnotations(String dbPath, String docId) {
    final cDb = dbPath.toNativeUtf8();
    final cDoc = docId.toNativeUtf8();
    try {
      final envelope = _consumeJson(_dbListAnnotations(cDb, cDoc));
      if (envelope['ok'] == true && envelope['data'] is List) {
        return (envelope['data'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      }
      return const [];
    } finally {
      calloc.free(cDb);
      calloc.free(cDoc);
    }
  }

  bool deleteAnnotation(String dbPath, String annotId, int updatedAtMs) {
    final cDb = dbPath.toNativeUtf8();
    final cId = annotId.toNativeUtf8();
    try {
      final envelope =
          _consumeJson(_dbDeleteAnnotation(cDb, cId, updatedAtMs));
      return envelope['ok'] == true;
    } finally {
      calloc.free(cDb);
      calloc.free(cId);
    }
  }

  String? mergeObsidianNote({
    String? existingMarkdown,
    required Map<String, dynamic> docJson,
    required List<Map<String, dynamic>> annotationsJson,
  }) {
    final cExisting = existingMarkdown?.toNativeUtf8() ?? ffi.nullptr;
    final cDoc = jsonEncode(docJson).toNativeUtf8();
    final cAnnots = jsonEncode(annotationsJson).toNativeUtf8();
    try {
      final envelope =
          _consumeJson(_mergeObsidianNote(cExisting, cDoc, cAnnots));
      if (envelope['ok'] == true && envelope['data'] is String) {
        return envelope['data'] as String;
      }
      return null;
    } finally {
      if (cExisting != ffi.nullptr) calloc.free(cExisting);
      calloc.free(cDoc);
      calloc.free(cAnnots);
    }
  }

  Map<String, dynamic> _consumeJson(ffi.Pointer<Utf8> ptr) {
    try {
      final text = ptr.toDartString();
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      _freeString(ptr);
    }
  }
}
