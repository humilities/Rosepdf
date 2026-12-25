import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _ComputeFingerprintNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
);
typedef _ComputeFingerprintDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
);

typedef _BuildDeepLinkNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
  ffi.Uint32,
);
typedef _BuildDeepLinkDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8>,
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
            .lookup<ffi.NativeFunction<_ComputeFingerprintNative>>(
              'rose_compute_fingerprint',
            )
            .asFunction(),
        _buildDeepLink = lib
            .lookup<ffi.NativeFunction<_BuildDeepLinkNative>>(
              'rose_build_deep_link',
            )
            .asFunction();

  final _FreeStringDart _freeString;
  final _ComputeFingerprintDart _computeFingerprint;
  final _BuildDeepLinkDart _buildDeepLink;

  static RoseCoreBridge? _instance;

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

  DocFingerprintResult? computeFingerprint(String filePath) {
    final cPath = filePath.toNativeUtf8();
    try {
      final rawPtr = _computeFingerprint(cPath);
      final envelope = _consumeJson(rawPtr);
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
      final rawPtr = _buildDeepLink(cDoc, page);
      final envelope = _consumeJson(rawPtr);
      if (envelope['ok'] == true && envelope['data'] is String) {
        return envelope['data'] as String;
      }
      return 'rosepdf://open?doc=$docId&page=$page';
    } finally {
      calloc.free(cDoc);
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
