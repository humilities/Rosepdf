import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../theme/paper_presets.dart';

/// Manages the Prussian Blossom GLSL Fragment Shader (`shaders/paper_tint.frag`)
/// that preserves true hues on colored figures, plots, and photos while tinting
/// neutral paper & text — with automatic ColorFilter.matrix fallback where
/// `ImageFilter.isShaderFilterSupported` is unavailable.
class PaperTintFilter extends StatelessWidget {
  const PaperTintFilter({
    super.key,
    required this.preset,
    required this.child,
    this.enableColorSafeShader = true,
  });

  final PaperTintPreset preset;
  final Widget child;
  final bool enableColorSafeShader;

  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _loadingFuture;

  /// Preloads the GLSL shader asset once (safe no-op in headless widget tests).
  static Future<ui.FragmentProgram?> ensureLoaded() {
    if (_cachedProgram != null) return Future.value(_cachedProgram);
    if (_loadingFuture != null) return _loadingFuture!;
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return Future.value(null);
    }
    _loadingFuture = ui.FragmentProgram.fromAsset('shaders/paper_tint.frag')
        .then<ui.FragmentProgram?>((prog) {
          _cachedProgram = prog;
          return prog;
        })
        .catchError((_) => null);
    return _loadingFuture!;
  }

  /// True when the Impeller GPU shader filter can run right now for [preset].
  static bool canUseGpuShader(PaperTintPreset preset, {bool enabled = true}) {
    return enabled &&
        preset.applyShader &&
        ui.ImageFilter.isShaderFilterSupported &&
        _cachedProgram != null;
  }

  /// Builds an Impeller `ui.ImageFilter.shader` bound to [preset]'s paper & ink colors.
  static ui.ImageFilter? shaderImageFilterFor(PaperTintPreset preset) {
    final prog = _cachedProgram;
    if (prog == null || !preset.applyShader) return null;
    if (!ui.ImageFilter.isShaderFilterSupported) return null;

    final shader = prog.fragmentShader();
    // Float 0..1 = uSize (auto-bound by ImageFilter.shader)
    // Sampler 0  = uTexture (auto-bound by ImageFilter.shader)
    shader
      ..setFloat(2, preset.paperColor.r)
      ..setFloat(3, preset.paperColor.g)
      ..setFloat(4, preset.paperColor.b)
      ..setFloat(5, preset.inkColor.r)
      ..setFloat(6, preset.inkColor.g)
      ..setFloat(7, preset.inkColor.b)
      ..setFloat(8, preset.isDark ? 1.0 : 0.0);
    return ui.ImageFilter.shader(shader);
  }

  /// Fallback matrix filter for platforms without Impeller shader ImageFilter.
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
    if (!preset.applyShader) return child;
    if (canUseGpuShader(preset, enabled: enableColorSafeShader)) {
      final imgFilter = shaderImageFilterFor(preset);
      if (imgFilter != null) {
        return ImageFiltered(imageFilter: imgFilter, child: child);
      }
    }
    final filter = colorFilterFor(preset);
    if (filter == null) return child;
    return ColorFiltered(colorFilter: filter, child: child);
  }
}
