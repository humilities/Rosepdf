import 'dart:io';

import '../../theme/prussian_blossom_theme.dart';

/// Normalized rectangle in `[0.0, 1.0]` top-down PDF page space.
class RoseNormalizedRect {
  const RoseNormalizedRect({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toRustJson() => {'x': x, 'y': y, 'w': w, 'h': h};

  static RoseNormalizedRect fromRustJson(Map<String, dynamic> j) =>
      RoseNormalizedRect(
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        w: (j['w'] as num).toDouble(),
        h: (j['h'] as num).toDouble(),
      );
}

enum RoseAnnotationKind {
  highlight('highlight'),
  areaClip('area_clip');

  const RoseAnnotationKind(this.wireName);
  final String wireName;

  static RoseAnnotationKind fromWire(String? wire) =>
      wire == 'area_clip' ? RoseAnnotationKind.areaClip : RoseAnnotationKind.highlight;
}

/// Persistent PDF highlight or formula/figure area-clip annotation synced with
/// `rust/rose_core` SQLite and exportable as Obsidian Markdown Callouts.
class RoseAnnotation {
  const RoseAnnotation({
    required this.id,
    required this.docId,
    required this.page,
    this.kind = RoseAnnotationKind.highlight,
    required this.color,
    required this.rects,
    this.quotedText,
    this.comment,
    this.imageRelPath,
    required this.updatedAtMs,
  });

  final String id;
  final String docId;
  final int page;
  final RoseAnnotationKind kind;
  final RoseSemanticColor color;
  final List<RoseNormalizedRect> rects;
  final String? quotedText;
  final String? comment;

  /// Relative path under app support dir (e.g. `clips/<doc_id>/<id>.png`).
  final String? imageRelPath;
  final int updatedAtMs;

  RoseAnnotation copyWith({
    RoseSemanticColor? color,
    String? comment,
    int? updatedAtMs,
  }) =>
      RoseAnnotation(
        id: id,
        docId: docId,
        page: page,
        kind: kind,
        color: color ?? this.color,
        rects: rects,
        quotedText: quotedText,
        comment: comment ?? this.comment,
        imageRelPath: imageRelPath,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );

  Map<String, dynamic> toRustJson() => {
        'id': id,
        'doc_id': docId,
        'page': page,
        'kind': kind.wireName,
        'color': color.id,
        'rects': rects.map((r) => r.toRustJson()).toList(),
        'quoted_text': quotedText,
        'comment': comment,
        'image_rel_path': imageRelPath,
        'updated_at_ms': updatedAtMs,
        'device_id': Platform.operatingSystem,
        'deleted': false,
      };

  static RoseAnnotation fromRustJson(Map<String, dynamic> j) {
    final colorId = j['color'] as String? ?? 'amber_gold';
    final sem = RoseSemanticColor.values.firstWhere(
      (c) => c.id == colorId,
      orElse: () => RoseSemanticColor.amberGold,
    );
    final rects = (j['rects'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RoseNormalizedRect.fromRustJson)
        .toList();
    return RoseAnnotation(
      id: j['id'] as String,
      docId: j['doc_id'] as String,
      page: (j['page'] as num).toInt(),
      kind: RoseAnnotationKind.fromWire(j['kind'] as String?),
      color: sem,
      rects: rects,
      quotedText: j['quoted_text'] as String?,
      comment: j['comment'] as String?,
      imageRelPath: j['image_rel_path'] as String?,
      updatedAtMs: (j['updated_at_ms'] as num).toInt(),
    );
  }
}
