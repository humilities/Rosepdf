import 'package:material_ui/material_ui.dart';

import '../../theme/paper_presets.dart';

/// Builds a calibrated ColorFilter for the selected Prussian Blossom / Newsprint
/// reading sheet preset. Passed directly into `pdfrx`'s `pageImageColorFilter`
/// so page images adopt archival warmth or night cyanotype without tinting UI chrome.
class PaperTintFilter extends StatelessWidget {
  const PaperTintFilter({
    super.key,
    required this.preset,
    required this.child,
  });

  final PaperTintPreset preset;
  final Widget child;

  static ColorFilter? colorFilterFor(PaperTintPreset p) {
    if (!p.applyShader) return null;
    final pr = p.paperColor.r;
    final pg = p.paperColor.g;
    final pb = p.paperColor.b;
    final ir = p.inkColor.r;
    final ig = p.inkColor.g;
    final ib = p.inkColor.b;

    final sr = pr - ir;
    final sg = pg - ig;
    final sb = pb - ib;

    return ColorFilter.matrix(<double>[
      sr, 0, 0, 0, ir * 255.0,
      0, sg, 0, 0, ig * 255.0,
      0, 0, sb, 0, ib * 255.0,
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final filter = colorFilterFor(preset);
    if (filter == null) return child;
    return ColorFiltered(colorFilter: filter, child: child);
  }
}
