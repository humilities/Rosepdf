import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rosepdf/features/bridge/ai_companion.dart';
import 'package:rosepdf/features/bridge/cloud_sync_service.dart';
import 'package:rosepdf/features/reader/smart_layout_helper.dart';
import 'package:rosepdf/theme/prussian_blossom_theme.dart';

void main() {
  test('Auto-Crop RGBA scanner detects wide white margins and computes zoom boost', () {
    const w = 100;
    const h = 100;
    final pixels = Uint8List(w * h * 4);
    // Fill entire page with pure white
    pixels.fillRange(0, pixels.length, 255);

    // Paint dark text block in the center [20..80, 15..85]
    for (var y = 15; y < 85; y++) {
      for (var x = 20; x < 80; x++) {
        final idx = (y * w + x) * 4;
        pixels[idx] = 20;
        pixels[idx + 1] = 30;
        pixels[idx + 2] = 45;
        pixels[idx + 3] = 255;
      }
    }

    final bounds = analyzeRgbaInkBounds(pixels, w, h, breathingPadding: 0.02);
    expect(bounds.left, closeTo(0.18, 0.02));
    expect(bounds.right, closeTo(0.82, 0.02));
    expect(bounds.contentWidth, closeTo(0.64, 0.03));
    expect(bounds.zoomBoost, greaterThan(1.35));
    expect(bounds.zoomBoost, lessThanOrEqualTo(1.65));
  });

  test('WebDAV LWW conflict-free merge preserves latest timestamp and tombstones', () {
    final local = [
      {'id': 'a1', 'comment': 'old local', 'updated_at_ms': 100, 'deleted': false},
      {'id': 'a2', 'comment': 'only local', 'updated_at_ms': 150, 'deleted': false},
      {'id': 'a3', 'comment': 'newer local', 'updated_at_ms': 300, 'deleted': false},
    ];
    final remote = [
      {'id': 'a1', 'comment': 'newer remote', 'updated_at_ms': 200, 'deleted': false},
      {'id': 'a3', 'comment': 'stale remote', 'updated_at_ms': 250, 'deleted': true},
      {'id': 'a4', 'comment': 'only remote', 'updated_at_ms': 180, 'deleted': false},
    ];

    final merged = mergeLwwById(local, remote);
    final byId = {for (final m in merged) m['id'] as String: m};
    expect(byId.length, 4);
    expect(byId['a1']!['comment'], 'newer remote');
    expect(byId['a2']!['comment'], 'only local');
    expect(byId['a3']!['comment'], 'newer local');
    expect(byId['a3']!['deleted'], isFalse);
    expect(byId['a4']!['comment'], 'only remote');
  });

  test('AI & Sync config JSON roundtrip works cleanly', () {
    const ai = RoseAiConfig(
      baseUrl: 'https://api.deepseek.com/v1',
      apiKey: 'sk-test',
      model: 'deepseek-chat',
    );
    final ai2 = RoseAiConfig.fromJson(ai.toJson());
    expect(ai2.baseUrl, ai.baseUrl);
    expect(ai2.model, ai.model);

    const sync = RoseSyncConfig(
      webdavUrl: 'https://dav.jianguoyun.com/dav/',
      webdavUser: 'u@example.com',
      zoteroUserId: '12345',
      zoteroApiKey: 'z-key',
    );
    final sync2 = RoseSyncConfig.fromJson(sync.toJson());
    expect(sync2.hasWebDav, isTrue);
    expect(sync2.hasZotero, isTrue);
    expect(sync2.zoteroUserId, '12345');
  });

  testWidgets('BYOK AiCompanionSheet renders cleanly in Prussian Dark with zero Dividers', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PrussianBlossomTheme.build(PrussianBlossomPalette.dark),
        home: Scaffold(
          body: SizedBox(
            width: 340,
            height: 600,
            child: AiCompanionSheet(
              quotedText: 'FastTuckerPlus uses SGD-based non-convex optimization.',
              pageNumber: 4,
              onSaveAsNote: (_) {},
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Divider), findsNothing);
    expect(find.text('AI 伴读 · p.4'), findsOneWidget);
    expect(find.text('精准翻译'), findsOneWidget);
    expect(find.text('公式推导'), findsOneWidget);
  });
}
