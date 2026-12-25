import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rosepdf/core/platform_profile.dart';
import 'package:rosepdf/core/rust_bridge.dart';
import 'package:rosepdf/features/ink/stylus_ink_overlay.dart';
import 'package:rosepdf/features/library/library_home_page.dart';
import 'package:rosepdf/features/reader/annotation_model.dart';
import 'package:rosepdf/features/reader/command_palette.dart';
import 'package:rosepdf/main.dart';
import 'package:rosepdf/theme/paper_presets.dart';
import 'package:rosepdf/theme/prussian_blossom_theme.dart';
import 'package:rosepdf/widgets/mac_motion.dart';

void main() {
  test('Prussian Blossom palettes preserve exact light/dark surface tokens', () {
    expect(PrussianBlossomPalette.light.background, const Color(0xFFF5F3EE));
    expect(PrussianBlossomPalette.light.sidebar, const Color(0xFFECE9E1));
    expect(PrussianBlossomPalette.light.card, const Color(0xEBFBF9F4));

    expect(PrussianBlossomPalette.dark.background, const Color(0xFF071E36));
    expect(PrussianBlossomPalette.dark.sidebar, const Color(0xFF051629));
    expect(PrussianBlossomPalette.dark.card, const Color(0xE80E2F50));
  });

  test('Normalized ink points scale faithfully and eraser hit-test works', () {
    const pt = NormalizedInkPoint(nx: 0.25, ny: 0.5, pressure: 0.8);
    expect(pt.toPageOffset(const Size(600, 800)), const Offset(150, 400));
    expect(pt.toPageOffset(const Size(1200, 1600)), const Offset(300, 800));

    final stroke = NormalizedInkStroke(
      id: 's1',
      pageNumber: 1,
      color: const Color(0xFF0E3F6E),
      normalizedWidth: 0.0034,
      isHighlighter: false,
      updatedAtMs: 100,
      points: const [
        NormalizedInkPoint(nx: 0.1, ny: 0.2, pressure: 0.7),
        NormalizedInkPoint(nx: 0.5, ny: 0.2, pressure: 0.7),
      ],
    );
    // Midpoint on segment is hit
    expect(strokeHitByEraser(stroke, const Offset(0.3, 0.21), 0.022), isTrue);
    // Far away point is missed
    expect(strokeHitByEraser(stroke, const Offset(0.8, 0.8), 0.022), isFalse);
  });

  test('All 5 paper presets are configured with expected dark/light flags', () {
    expect(PaperTintPreset.values.length, 5);
    expect(PaperTintPreset.original.applyShader, isFalse);
    expect(PaperTintPreset.ricePaper.isDark, isFalse);
    expect(PaperTintPreset.nightCyanotype.isDark, isTrue);
    expect(PaperTintPreset.warmLamplight.isDark, isTrue);
  });

  test('Desktop and Tablet profiles cleanly separate input & touch ergonomics', () {
    expect(RoseDeviceProfile.desktop.defaultPalmRejection, isFalse);
    expect(RoseDeviceProfile.desktop.relyOnHover, isTrue);
    expect(RoseDeviceProfile.desktop.headerHeight, 44.0);

    expect(RoseDeviceProfile.tablet.defaultPalmRejection, isTrue);
    expect(RoseDeviceProfile.tablet.relyOnHover, isFalse);
    expect(RoseDeviceProfile.tablet.headerHeight, greaterThan(44.0));
    expect(
      RoseDeviceProfile.tablet.splitDividerHitWidth,
      greaterThan(RoseDeviceProfile.desktop.splitDividerHitWidth),
    );
  });

  testWidgets('Minimalist LibraryHomePage renders and toggles day/night', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const RosePdfApp());
    expect(find.text('RosePDF'), findsOneWidget);
    expect(find.text('书库'), findsOneWidget);
    expect(find.text('深色 · 蓝晒'), findsOneWidget);

    await tester.tap(find.text('深色 · 蓝晒'));
    await tester.pumpAndSettle();

    expect(find.text('浅色 · 宣纸'), findsOneWidget);
  });

  testWidgets('LibraryHomePage adapts cleanly to Windows 2:3 portrait launch size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(660, 980);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const RosePdfApp());
    expect(find.byKey(const ValueKey('brand')), findsOneWidget);
    expect(find.text('全部').hitTestable(), findsOneWidget);
    expect(find.text('论文').hitTestable(), findsOneWidget);
    expect(find.text('书籍').hitTestable(), findsOneWidget);

    await tester.tap(find.text('论文').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('MacSlidingToggle & RoseCommandPalette page jump work smoothly', (
    tester,
  ) async {
    var jumpedPage = 0;
    var isPaper = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PrussianBlossomTheme.build(PrussianBlossomPalette.light),
        home: Scaffold(
          body: Column(
            children: [
              MacSlidingToggle(
                leftLabel: '书籍',
                rightLabel: '论文',
                isRightSelected: isPaper,
                onChanged: (v) => isPaper = v,
              ),
              RoseCommandPalette(
                actions: const [],
                totalPages: 42,
                onJumpToPage: (p) => jumpedPage = p,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('论文'));
    await tester.pumpAndSettle();
    expect(isPaper, isTrue);

    await tester.enterText(find.byType(TextField), '12');
    await tester.pumpAndSettle();
    expect(find.text('跳转到第 12 页'), findsOneWidget);
    expect(jumpedPage, 0);
  });

  test('RoseCoreBridge calls Rust rose_core.dll via FFI when built', () {
    final rust = RoseCoreBridge.tryLoad();
    if (rust == null) return;
    final uri = rust.buildDeepLink('9f86d081884c7d65', 7);
    expect(uri, 'rosepdf://open?doc=9f86d081884c7d65&page=7');

    final pubspec = File('pubspec.yaml');
    final fp = rust.computeFingerprint(pubspec.absolute.path);
    expect(fp, isNotNull);
    expect(fp!.docId.length, 16);
    expect(fp.fileSize, greaterThan(0));

    // End-to-end SQLite Document & Ink Stroke persistence roundtrip via Rust FFI
    final tempDir = Directory.systemTemp.createTempSync('rosepdf_ffi_test_');
    try {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}test.db';
      final doc = LibraryDocEntry(
        title: 'Tensor Decomposition',
        filePath: pubspec.absolute.path,
        docId: fp.docId,
        fileSizeBytes: fp.fileSize,
        isPaper: true,
        pageCount: 14,
        currentPage: 5,
        lastOpenedMs: 123456,
      );
      expect(
        rust.upsertDocument(dbPath, doc.toRustJson(PaperTintPreset.ricePaper)),
        isTrue,
      );
      final docs = rust.listDocuments(dbPath);
      expect(docs.length, 1);
      final restoredDoc = LibraryDocEntry.fromRustJson(docs.first);
      expect(restoredDoc.currentPage, 5);
      expect(restoredDoc.pageCount, 14);

      final stroke = NormalizedInkStroke(
        id: 'ink_test_1',
        pageNumber: 5,
        color: const Color(0xFF0E3F6E),
        normalizedWidth: 0.0034,
        isHighlighter: false,
        updatedAtMs: 5000,
        points: const [
          NormalizedInkPoint(nx: 0.1, ny: 0.2, pressure: 0.7),
          NormalizedInkPoint(nx: 0.3, ny: 0.4, pressure: 0.8),
        ],
      );
      expect(rust.saveInkStroke(dbPath, stroke.toRustJson(fp.docId)), isTrue);
      final loadedInk = rust.listInkStrokes(dbPath, fp.docId);
      expect(loadedInk.length, 1);
      final restoredStroke = NormalizedInkStroke.fromRustJson(loadedInk.first);
      expect(restoredStroke.points.length, 2);
      expect(restoredStroke.pageNumber, 5);

      expect(rust.deleteInkStroke(dbPath, 'ink_test_1', 6000), isTrue);
      expect(rust.listInkStrokes(dbPath, fp.docId), isEmpty);

      // End-to-end SQLite Annotation + Obsidian lossless Markdown merge via Rust FFI
      final annot = RoseAnnotation(
        id: 'hl_test_1',
        docId: fp.docId,
        page: 5,
        color: RoseSemanticColor.amberGold,
        rects: const [RoseNormalizedRect(x: 0.1, y: 0.2, w: 0.5, h: 0.04)],
        quotedText: 'Tensor decomposition generalizes matrix factorization.',
        comment: '核心性质 [[Tensor]]',
        updatedAtMs: 7000,
      );
      expect(rust.saveAnnotation(dbPath, annot.toRustJson()), isTrue);
      final loadedAnnots = rust.listAnnotations(dbPath, fp.docId);
      expect(loadedAnnots.length, 1);

      final md = rust.mergeObsidianNote(
        existingMarkdown: '# My Notes\n\nKeep my own thoughts.\n',
        docJson: doc.toRustJson(PaperTintPreset.ricePaper),
        annotationsJson: loadedAnnots,
      );
      expect(md, isNotNull);
      expect(md!, contains('Keep my own thoughts.'));
      expect(md, contains('> [!important] 核心定义'));
      expect(md, contains('rosepdf://open?doc=${fp.docId}&page=5'));

      expect(rust.deleteAnnotation(dbPath, 'hl_test_1', 8000), isTrue);
      expect(rust.listAnnotations(dbPath, fp.docId), isEmpty);
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });
}
