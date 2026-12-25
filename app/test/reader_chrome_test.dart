import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rosepdf/core/platform_profile.dart';
import 'package:rosepdf/features/ink/stylus_ink_overlay.dart';
import 'package:rosepdf/features/reader/margin_scratchpad.dart';
import 'package:rosepdf/features/reader/reader_chrome.dart';
import 'package:rosepdf/theme/paper_presets.dart';
import 'package:rosepdf/theme/prussian_blossom_theme.dart';
import 'package:rosepdf/widgets/mac_motion.dart';

void main() {
  test('Area vector eraser cleanly slices a stroke into two sub-strokes', () {
    final stroke = NormalizedInkStroke(
      id: 'line_1',
      pageNumber: 1,
      color: const Color(0xFF7EC4E2),
      normalizedWidth: 0.0034,
      isHighlighter: false,
      updatedAtMs: 100,
      points: const [
        NormalizedInkPoint(nx: 0.10, ny: 0.50, pressure: 0.7, tMs: 0),
        NormalizedInkPoint(nx: 0.50, ny: 0.50, pressure: 0.7, tMs: 50),
        NormalizedInkPoint(nx: 0.90, ny: 0.50, pressure: 0.7, tMs: 100),
      ],
    );

    // Erase the middle circle (radius 0.10 around x=0.50)
    final result = eraseStrokeByArea(stroke, const Offset(0.50, 0.50), 0.10);
    expect(result, isNotNull);
    expect(result!.length, 2);
    expect(result[0].points.first.nx, closeTo(0.10, 1e-4));
    expect(result[0].points.last.nx, closeTo(0.40, 1e-3));
    expect(result[1].points.first.nx, closeTo(0.60, 1e-3));
    expect(result[1].points.last.nx, closeTo(0.90, 1e-4));

    // Far-away eraser does not touch stroke
    expect(
      eraseStrokeByArea(stroke, const Offset(0.50, 0.90), 0.05),
      isNull,
    );
  });

  test('Dark cyanotype paper resolves vivid visible colors for all 5 semantic inks', () {
    for (final sem in RoseSemanticColor.values) {
      final hl = resolveVisibleStrokeColor(
        sem.highlightFor(Brightness.dark),
        isHighlighter: true,
        isDarkPaper: true,
      );
      expect(hl.a, greaterThanOrEqualTo(0.40));
      expect(HSLColor.fromColor(hl).lightness, greaterThanOrEqualTo(0.55));

      // Even if a light-mode dark ink color is drawn/viewed on dark paper, it lifts cleanly
      final liftedPen = resolveVisibleStrokeColor(
        sem.inkFor(Brightness.light),
        isHighlighter: false,
        isDarkPaper: true,
      );
      expect(HSLColor.fromColor(liftedPen).lightness, greaterThan(0.55));
    }
  });

  test('Hold-to-Shape snaps a nearly straight hand-drawn stroke to a clean line', () {
    final pts = [
      for (var i = 0; i <= 12; i++)
        NormalizedInkPoint(
          nx: 0.1 + i * 0.05,
          ny: 0.4 + (i.isEven ? 0.002 : -0.002),
          pressure: 0.7,
          tMs: i * 15,
        ),
    ];
    final snapped = trySnapStrokeToShape(pts, const Size(1000, 1000));
    expect(snapped, isNotNull);
    expect(snapped!.first.ny, closeTo(snapped.last.ny, 1e-4));
  });

  testWidgets(
    'OPPO Pad 5 top islands align dead-center with QuickJump, show live clock, and sculpted Prussian glass pen dock works',
    (tester) async {
      // OPPO Pad 5 landscape logical viewport (~1120 x 800)
      tester.view.physicalSize = const Size(1120, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var inkMode = false;
      var showAppearance = false;
      var showQuickJump = false;
      var showScratchpad = false;
      var selectedPreset = PaperTintPreset.nightCyanotype;
      var selectedTool = RoseInkTool.pen;
      var nibStyle = RosePenNibStyle.gel;
      var selectedWidthIdx = 2;
      var normalizedWidth = 0.0030;
      var eraserSizeIdx = 2;
      var holdToSnap = true;
      var palmRejection = true;
      var jumpedPage = 0;
      var notebooks = <DocInfiniteNotebookMeta>[];
      int? selectedNotebookSlot;

      await tester.pumpWidget(
        MaterialApp(
          theme: PrussianBlossomTheme.build(PrussianBlossomPalette.dark),
          home: StatefulBuilder(
            builder: (context, setState) {
              return Scaffold(
                body: Stack(
                  children: [
                    if (showScratchpad)
                      FloatingInfiniteScratchpad(
                        currentPage: 4,
                        activeStoragePageKey: selectedNotebookSlot == null
                            ? kMarginScratchpadPageOffset + 4
                            : kDocNotebookSlotBase + selectedNotebookSlot!,
                        activeTitle: selectedNotebookSlot == null
                            ? 'p.4 · 无界草稿'
                            : notebooks
                                .firstWhere(
                                  (n) => n.slotId == selectedNotebookSlot,
                                )
                                .title,
                        notebooks: notebooks,
                        selectedNotebookSlotId: selectedNotebookSlot,
                        paperPreset: selectedPreset,
                        stylusOnlyPalmRejection: palmRejection,
                        tool: selectedTool,
                        nibStyle: nibStyle,
                        holdToSnapShape: holdToSnap,
                        eraserRadiusPx: 22,
                        strokeColor: RoseSemanticColor.ceruleanBlue
                            .inkFor(Brightness.dark),
                        normalizedBaseWidth: normalizedWidth,
                        strokes: const [],
                        viewportSize: const Size(1120, 800),
                        safeTop: 72,
                        safeBottom: 88,
                        onSelectPageQuickScratchpad: () =>
                            setState(() => selectedNotebookSlot = null),
                        onSelectNotebook: (id) =>
                            setState(() => selectedNotebookSlot = id),
                        onCreateNotebook: (title) => setState(() {
                          final slot = notebooks.length + 1;
                          notebooks = [
                            ...notebooks,
                            DocInfiniteNotebookMeta(
                              slotId: slot,
                              title: title,
                              updatedAtMs: 100,
                            ),
                          ];
                          selectedNotebookSlot = slot;
                        }),
                        onDeleteNotebook: (id) => setState(() {
                          notebooks =
                              notebooks.where((n) => n.slotId != id).toList();
                          if (selectedNotebookSlot == id) {
                            selectedNotebookSlot = null;
                          }
                        }),
                        onStrokeCommitted: (_) {},
                        onAreaErased: (_) {},
                        onClearScratchpad: () {},
                        onClose: () => setState(() => showScratchpad = false),
                      ),
                    ReaderTopGlassBar(
                      visible: true,
                      topInset: 4,
                      profile: RoseDeviceProfile.tablet,
                      title: 'cuFastTuckerPlusTC_A_Stochastic_Parallel_Paper',
                      currentPage: 4,
                      totalPages: 16,
                      paperPreset: selectedPreset,
                      showOutline: false,
                      showNotes: false,
                      showSearch: false,
                      showAppearance: showAppearance,
                      showQuickJump: showQuickJump,
                      annotationCount: 4,
                      showClock: true,
                      onBack: () {},
                      onToggleOutline: () {},
                      onToggleQuickJump: () =>
                          setState(() => showQuickJump = !showQuickJump),
                      onToggleSearch: () {},
                      onToggleNotes: () {},
                      onToggleAppearance: () =>
                          setState(() => showAppearance = !showAppearance),
                      onEnterZen: () {},
                    ),
                    ReaderStylusDock(
                      visible: true,
                      bottomInset: 6,
                      profile: RoseDeviceProfile.tablet,
                      inkMode: inkMode,
                      clipMode: false,
                      showMarginPad: showScratchpad,
                      inkTool: selectedTool,
                      penWidthIdx: selectedWidthIdx,
                      penNormalizedWidth: normalizedWidth,
                      onNormalizedWidthChanged: (w) =>
                          setState(() => normalizedWidth = w),
                      palmRejection: palmRejection,
                      inkSemantic: RoseSemanticColor.ceruleanBlue,
                      canUndo: true,
                      hasCurrentPageInk: true,
                      isDarkPaper: true,
                      nibStyle: nibStyle,
                      eraserSizeIdx: eraserSizeIdx,
                      holdToSnapShape: holdToSnap,
                      onToggleInkMode: () =>
                          setState(() => inkMode = !inkMode),
                      onSelectTool: (t) => setState(() => selectedTool = t),
                      onSelectNibStyle: (s) => setState(() => nibStyle = s),
                      onSelectEraserSize: (i) =>
                          setState(() => eraserSizeIdx = i),
                      onToggleHoldToSnap: () =>
                          setState(() => holdToSnap = !holdToSnap),
                      onToggleClipMode: () {},
                      onToggleMarginPad: () =>
                          setState(() => showScratchpad = !showScratchpad),
                      onSelectWidth: (i) =>
                          setState(() => selectedWidthIdx = i),
                      onTogglePalmRejection: () =>
                          setState(() => palmRejection = !palmRejection),
                      onSelectSemanticColor: (_) {},
                      onUndo: () {},
                      onClearPageInk: () {},
                    ),
                    ReaderAppearancePopover(
                      visible: showAppearance,
                      topOffset: 70,
                      paperPreset: selectedPreset,
                      isPaperMode: true,
                      twoPageSpread: false,
                      spreadCoverPage: false,
                      splitView: false,
                      isDark: true,
                      onPaperPresetSelected: (p) =>
                          setState(() => selectedPreset = p),
                      onModeChanged: (_) {},
                      onSelectSingleColumn: () {},
                      onSelectTwoPageSpread: () {},
                      onSelectSplitView: () {},
                      onToggleSpreadCover: () {},
                      onFitWidth: () {},
                      onToggleDark: () {},
                      onEnterZen: () {},
                    ),
                    ReaderQuickJumpPopover(
                      visible: showQuickJump,
                      topOffset: 70,
                      currentPage: 4,
                      totalPages: 16,
                      onJumpToPage: (p) => setState(() => jumpedPage = p),
                      onOpenCommandPalette: () {},
                      onCopyDeepLink: () {},
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      // Zero Material Divider straight lines
      expect(find.byType(Divider), findsNothing);
      // Subtle live clock pill is visible in full-screen immersive mode
      expect(find.byType(ReaderLiveClockText), findsOneWidget);

      // Verify exact true horizontal geometric centering of Document Pill & QuickJump Popover!
      final centerPillFinder = find.ancestor(
        of: find.text('4 / 16'),
        matching: find.byType(MacGlassCapsule),
      );
      final pillCenterX = tester.getCenter(centerPillFinder.first).dx;
      expect(pillCenterX, closeTo(560.0, 2.0));

      // Open Quick Jump Popover & verify it aligns dead-center directly beneath the pill
      await tester.tap(find.text('4 / 16'));
      await tester.pumpAndSettle();
      expect(find.text('快速定位'), findsOneWidget);
      final quickJumpCard = find.ancestor(
        of: find.text('快速定位'),
        matching: find.byType(MacFrostedSurface),
      );
      expect(tester.getCenter(quickJumpCard.first).dx, closeTo(560.0, 2.0));
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pumpAndSettle();
      expect(jumpedPage, 5);

      // Open Appearance popover, switch paper swatch, then close it
      await tester.tap(find.text('Aa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('暖灯'));
      await tester.pumpAndSettle();
      expect(selectedPreset, PaperTintPreset.warmLamplight);
      await tester.tap(find.text('Aa'));
      await tester.pumpAndSettle();

      // Expand Sculpted Prussian Glass Stylus Dock
      await tester.tap(find.text('批注'));
      await tester.pumpAndSettle();
      expect(find.text('完成'), findsOneWidget);

      // Open floating infinite scratchpad & create a per-document saved infinite notebook
      await tester.tap(find.byTooltip('悬浮无界演算草稿'));
      await tester.pumpAndSettle();
      expect(find.text('p.4 · 无界草稿'), findsOneWidget);
      await tester.tap(find.text('p.4 · 无界草稿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 新建'));
      await tester.pumpAndSettle();
      expect(find.text('无界笔记 1'), findsWidgets);

      // Open nib sub-popover & test 6 precision width presets + 3 nib styles
      await tester.tap(find.byTooltip('笔触粗细与防误触设置'));
      await tester.pumpAndSettle();
      expect(find.text('中性笔'), findsOneWidget);
      expect(find.text('1.3'), findsOneWidget);
      await tester.tap(find.text('1.3'));
      await tester.pumpAndSettle();
      expect(normalizedWidth, closeTo(0.0064, 1e-4));

      await tester.tap(find.text('圆珠笔'));
      await tester.pumpAndSettle();
      expect(nibStyle, RosePenNibStyle.ballpoint);

      // Switch to Area Eraser & verify 5-step eraser size picker appears
      await tester.tap(find.byTooltip('精准区域橡皮（再次点击调直径）'));
      await tester.pumpAndSettle();
      expect(selectedTool, RoseInkTool.eraser);
      expect(find.byTooltip('超大橡皮'), findsOneWidget);
    },
  );
}
