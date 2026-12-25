import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosepdf/core/rust_bridge.dart';
import 'package:rosepdf/main.dart';
import 'package:rosepdf/theme/paper_presets.dart';
import 'package:rosepdf/theme/prussian_blossom_theme.dart';

void main() {
  test('Prussian Blossom palettes preserve exact light/dark surface tokens', () {
    expect(PrussianBlossomPalette.light.background, const Color(0xFFF5F3EE));
    expect(PrussianBlossomPalette.light.sidebar, const Color(0xFFECE9E1));
    expect(PrussianBlossomPalette.light.card, const Color(0xEBFBF9F4));

    expect(PrussianBlossomPalette.dark.background, const Color(0xFF071E36));
    expect(PrussianBlossomPalette.dark.sidebar, const Color(0xFF051629));
    expect(PrussianBlossomPalette.dark.card, const Color(0xE80E2F50));
  });

  test('All 5 paper presets are configured with expected dark/light flags', () {
    expect(PaperTintPreset.values.length, 5);
    expect(PaperTintPreset.original.applyShader, isFalse);
    expect(PaperTintPreset.ricePaper.isDark, isFalse);
    expect(PaperTintPreset.nightCyanotype.isDark, isTrue);
    expect(PaperTintPreset.warmLamplight.isDark, isTrue);
  });

  testWidgets('LibraryHomePage renders and toggles Prussian Blossom day/night', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const RosePdfApp());
    expect(find.text('RosePDF'), findsOneWidget);
    expect(find.text('画中有界，静中见活'), findsOneWidget);
    expect(find.text('昼 · 宣纸青花'), findsOneWidget);

    await tester.tap(find.text('昼 · 宣纸青花'));
    await tester.pumpAndSettle();

    expect(find.text('夜 · 普鲁士蓝晒'), findsOneWidget);
  });

  test('RoseCoreBridge calls Rust rose_core.dll via FFI when built', () {
    final rust = RoseCoreBridge.tryLoad();
    if (rust == null) return; // Allows running before cargo build --release
    final uri = rust.buildDeepLink('9f86d081884c7d65', 7);
    expect(uri, 'rosepdf://open?doc=9f86d081884c7d65&page=7');

    final pubspec = File('pubspec.yaml');
    final fp = rust.computeFingerprint(pubspec.absolute.path);
    expect(fp, isNotNull);
    expect(fp!.docId.length, 16);
    expect(fp.fileSize, greaterThan(0));
  });
}
