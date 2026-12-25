import 'package:material_ui/material_ui.dart';

import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../ink/stylus_ink_overlay.dart';

/// Virtual SQLite page offset so every PDF page `p` gets its own persistent
/// dot-grid derivation sheet (`page = kMarginScratchpadPageOffset + p`).
const int kMarginScratchpadPageOffset = 100000;

/// Per-page archival dot-grid margin scratchpad synced to the active PDF page.
/// Lets OPPO Pad 5 / Windows users derive equations next to dense IEEE papers
/// without altering or distorting the original PDF page coordinates.
class PageMarginScratchpad extends StatelessWidget {
  const PageMarginScratchpad({
    super.key,
    required this.currentPage,
    required this.paperPreset,
    required this.stylusOnlyPalmRejection,
    required this.tool,
    required this.strokeColor,
    required this.normalizedBaseWidth,
    required this.strokes,
    required this.onStrokeCommitted,
    required this.onStrokeErased,
    required this.onClearScratchpad,
    required this.onClose,
  });

  final int currentPage;
  final PaperTintPreset paperPreset;
  final bool stylusOnlyPalmRejection;
  final RoseInkTool tool;
  final Color strokeColor;
  final double normalizedBaseWidth;
  final List<NormalizedInkStroke> strokes;
  final ValueChanged<NormalizedInkStroke> onStrokeCommitted;
  final ValueChanged<NormalizedInkStroke> onStrokeErased;
  final VoidCallback onClearScratchpad;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final sheetBg = paperPreset.applyShader
        ? paperPreset.paperColor
        : p.background;
    final dotColor = (paperPreset.applyShader
            ? paperPreset.inkColor
            : p.foreground)
        .withValues(alpha: 0.16);

    return Container(
      color: sheetBg,
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: p.sidebar.withValues(alpha: 0.72),
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Icon(Icons.grid_on_rounded, size: 14, color: p.primary),
                const SizedBox(width: 6),
                Text(
                  'p.$currentPage · 页边演算区',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: p.foreground,
                        fontSize: 11.5,
                      ),
                ),
                const Spacer(),
                MacIconButton(
                  icon: Icons.delete_sweep_outlined,
                  tooltip: '清空本页演算区',
                  size: 24,
                  iconSize: 14,
                  onPressed: strokes.isEmpty ? null : onClearScratchpad,
                ),
                MacIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '收起演算区',
                  size: 24,
                  iconSize: 14,
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      size: size,
                      painter: _DotGridPainter(dotColor: dotColor),
                    ),
                    PageInkOverlay(
                      pageNumber: kMarginScratchpadPageOffset + currentPage,
                      pageSize: size,
                      inkEnabled: true,
                      stylusOnlyPalmRejection: stylusOnlyPalmRejection,
                      tool: tool,
                      strokeColor: strokeColor,
                      normalizedBaseWidth: normalizedBaseWidth * 1.4,
                      strokes: strokes,
                      onStrokeCommitted: onStrokeCommitted,
                      onStrokeErased: onStrokeErased,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.dotColor});
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    const step = 20.0;
    for (double y = step; y < size.height; y += step) {
      for (double x = step; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}
