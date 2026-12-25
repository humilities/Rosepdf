import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/prussian_blossom_theme.dart';

/// Shared macOS Tahoe / ProMotion 120Hz motion curves, durations, and haptics.
abstract final class MacMotion {
  /// Fast initial response with silky, zero-bounce spring settle.
  static const Curve spring = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Organic spring settle for floating islands, popovers, and sheets.
  static const Curve springSettle = Cubic(0.18, 1.0, 0.32, 1.0);

  /// Crisp accelerated exit for receding chrome and dismissing popovers.
  static const Curve exit = Cubic(0.4, 0.0, 1.0, 1.0);

  static const Duration micro = Duration(milliseconds: 130);
  static const Duration standard = Duration(milliseconds: 230);
  static const Duration panel = Duration(milliseconds: 290);
  static const Duration exitDuration = Duration(milliseconds: 180);

  /// Honors OS reduce-motion accessibility settings cleanly.
  static Duration resolve(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }

  /// Light tactile tick on Android tablets (OPPO Pad 5 linear motor).
  static void hapticTick() {
    if (Platform.isAndroid || Platform.isIOS) {
      HapticFeedback.selectionClick();
    }
  }

  /// Slightly firmer tactile confirmation for primary tool switches on tablet.
  static void hapticImpact() {
    if (Platform.isAndroid || Platform.isIOS) {
      HapticFeedback.lightImpact();
    }
  }
}

/// True translucent Prussian Cyanotype Liquid Glass container (macOS Tahoe /
/// iPadOS Liquid Glass optical refraction + strong frosted BackdropFilter blur).
class MacFrostedSurface extends StatelessWidget {
  const MacFrostedSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.padding,
    this.blurSigma = 28.0,
    this.elevated = true,
    this.surfaceColor,
    this.glassOpacity,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool elevated;
  final Color? surfaceColor;

  /// Optional translucency override (0.0–1.0). Defaults to true liquid glass (~0.52 dark / ~0.64 light).
  final double? glassOpacity;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final defaultAlpha = p.isDark ? 0.52 : 0.64;
    final alpha = (glassOpacity ?? defaultAlpha).clamp(0.18, 0.96);

    final baseColor = surfaceColor ??
        (p.isDark
            ? const Color(0xFF0A2746).withValues(alpha: alpha)
            : const Color(0xFFFAF8F2).withValues(alpha: alpha));

    final specularRim = p.isDark
        ? const Color(0x66A8E4FF)
        : const Color(0x3C143D66);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevated
            ? [
                // Deep atmospheric drop shadow
                BoxShadow(
                  color: p.isDark
                      ? const Color(0x70010814)
                      : const Color(0x1B102A43),
                  blurRadius: 32,
                  spreadRadius: -5,
                  offset: const Offset(0, 12),
                ),
                // Prussian cyanotype optical caustic rim glow
                BoxShadow(
                  color: p.isDark
                      ? const Color(0x247EC4E2)
                      : const Color(0x12FFFFFF),
                  blurRadius: 10,
                  spreadRadius: -1,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? [
                        Color.alphaBlend(
                          const Color(0x369EDEFB),
                          baseColor,
                        ),
                        baseColor,
                        Color.alphaBlend(
                          const Color(0x28041428),
                          baseColor,
                        ),
                      ]
                    : [
                        Color.alphaBlend(
                          const Color(0x78FFFFFF),
                          baseColor,
                        ),
                        baseColor,
                        Color.alphaBlend(
                          const Color(0x1ED8D2C5),
                          baseColor,
                        ),
                      ],
                stops: const [0.0, 0.44, 1.0],
              ),
              border: Border.all(color: specularRim, width: 1.0),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped macOS Tahoe Prussian Cyanotype Liquid Glass capsule.
class MacGlassCapsule extends StatelessWidget {
  const MacGlassCapsule({
    super.key,
    required this.child,
    this.padding,
    this.blurSigma = 28.0,
    this.elevated = true,
    this.glassOpacity,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool elevated;
  final double? glassOpacity;

  @override
  Widget build(BuildContext context) {
    return MacFrostedSurface(
      borderRadius: BorderRadius.circular(999),
      padding: padding,
      blurSigma: blurSigma,
      elevated: elevated,
      glassOpacity: glassOpacity,
      child: child,
    );
  }
}

/// Soft recessed optical glass well — groups related controls without straight lines.
class MacTonalGroup extends StatelessWidget {
  const MacTonalGroup({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.padding,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.isDark
            ? const Color(0x227EC4E2)
            : const Color(0x10102A43),
        borderRadius: borderRadius,
        border: Border.all(
          color: p.isDark
              ? const Color(0x24A8E4FF)
              : const Color(0x18143D66),
          width: 0.7,
        ),
      ),
      child: child,
    );
  }
}

/// Spring-anchored reveal wrapper for macOS popovers and floating sub-panels.
class MacSpringReveal extends StatelessWidget {
  const MacSpringReveal({
    super.key,
    required this.visible,
    required this.child,
    this.alignment = Alignment.center,
    this.hiddenOffset = const Offset(0, -0.05),
    this.hiddenScale = 0.94,
  });

  final bool visible;
  final Widget child;
  final Alignment alignment;
  final Offset hiddenOffset;
  final double hiddenScale;

  @override
  Widget build(BuildContext context) {
    final dur = MacMotion.resolve(
      context,
      visible ? MacMotion.standard : MacMotion.exitDuration,
    );
    final curve = visible ? MacMotion.springSettle : MacMotion.exit;

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        duration: dur,
        curve: curve,
        offset: visible ? Offset.zero : hiddenOffset,
        child: AnimatedScale(
          duration: dur,
          curve: curve,
          alignment: alignment,
          scale: visible ? 1.0 : hiddenScale,
          child: AnimatedOpacity(
            duration: dur,
            curve: curve,
            opacity: visible ? 1.0 : 0.0,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Tactile macOS icon button with smooth hover tint, concentric pill option,
/// optional badge / dot, subtle active lift, and physical 0.92 press scale.
class MacIconButton extends StatefulWidget {
  const MacIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = 30,
    this.iconSize = 17,
    this.circular = false,
    this.showDot = false,
    this.badgeCount = 0,
    this.activeLift = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  final double iconSize;
  final bool circular;
  final bool showDot;
  final int badgeCount;
  final bool activeLift;

  @override
  State<MacIconButton> createState() => _MacIconButtonState();
}

class _MacIconButtonState extends State<MacIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final enabled = widget.onPressed != null;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    final Color bg;
    if (!enabled) {
      bg = Colors.transparent;
    } else if (widget.active) {
      bg = p.primary.withValues(alpha: p.isDark ? 0.22 : 0.13);
    } else if (_pressed) {
      bg = p.foreground.withValues(alpha: p.isDark ? 0.13 : 0.09);
    } else if (_hovered) {
      bg = p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.06);
    } else {
      bg = Colors.transparent;
    }

    final Color fg = !enabled
        ? p.mutedForeground.withValues(alpha: 0.35)
        : (widget.active
            ? p.primary
            : (_hovered ? p.foreground : p.mutedForeground));

    final liftY = (widget.activeLift && widget.active && !_pressed)
        ? -1.5
        : (_hovered && enabled && !_pressed && widget.activeLift ? -0.8 : 0.0);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 420),
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTap: enabled
              ? () {
                  MacMotion.hapticTick();
                  widget.onPressed?.call();
                }
              : null,
          child: AnimatedContainer(
            duration: dur,
            curve: MacMotion.spring,
            transform: Matrix4.translationValues(0, liftY, 0),
            child: AnimatedScale(
              scale: _pressed ? 0.92 : 1.0,
              duration: dur,
              curve: MacMotion.spring,
              child: AnimatedContainer(
                duration: dur,
                curve: MacMotion.spring,
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(
                    widget.circular ? widget.size / 2 : 8,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Icon(widget.icon, size: widget.iconSize, color: fg),
                    if (widget.badgeCount > 0)
                      Positioned(
                        top: 2,
                        right: 1,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 14),
                          height: 14,
                          padding: const EdgeInsets.symmetric(horizontal: 3.5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            widget.badgeCount > 99
                                ? '99+'
                                : '${widget.badgeCount}',
                            style: TextStyle(
                              color: p.primaryForeground,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          ),
                        ),
                      )
                    else if (widget.showDot)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: p.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Multi-segment macOS sliding-thumb pill selector (2 or more equal options).
class MacPillSegmentedControl<T> extends StatelessWidget {
  const MacPillSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = 30,
  });

  final List<(T value, String label)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final idx = options.indexWhere((o) => o.$1 == selected).clamp(
      0,
      options.length - 1,
    );
    final count = options.length;
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * idx / (count - 1));

    return Container(
      height: height,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.055),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final thumbW = constraints.maxWidth / count;
          return Stack(
            children: [
              AnimatedAlign(
                duration: MacMotion.resolve(context, MacMotion.standard),
                curve: MacMotion.spring,
                alignment: Alignment(alignX, 0),
                child: Container(
                  width: thumbW,
                  height: double.infinity,
                  decoration: BoxDecoration(
                    color: p.cardStrong,
                    borderRadius: BorderRadius.circular((height - 5) / 2),
                    border: Border.all(
                      color: p.border.withValues(alpha: p.isDark ? 0.5 : 0.35),
                      width: 0.6,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: p.isDark
                            ? const Color(0x32000000)
                            : const Color(0x14102A43),
                        blurRadius: 6,
                        offset: const Offset(0, 1.5),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final option in options)
                    Expanded(
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (option.$1 != selected) {
                              MacMotion.hapticTick();
                              onChanged(option.$1);
                            }
                          },
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: MacMotion.resolve(
                                context,
                                MacMotion.micro,
                              ),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .copyWith(
                                    fontSize: 12,
                                    fontWeight: option.$1 == selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: option.$1 == selected
                                        ? p.foreground
                                        : p.mutedForeground,
                                  ),
                              child: Text(option.$2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Authentic macOS/iOS sliding thumb segmented toggle (e.g. 书籍 | 论文).
class MacSlidingToggle extends StatelessWidget {
  const MacSlidingToggle({
    super.key,
    required this.leftLabel,
    required this.rightLabel,
    required this.isRightSelected,
    required this.onChanged,
    this.width = 96,
    this.height = 26,
  });

  final String leftLabel;
  final String rightLabel;
  final bool isRightSelected;
  final ValueChanged<bool> onChanged;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final thumbW = (width - 4) / 2;
    final thumbH = height - 4;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.06),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: MacMotion.resolve(context, MacMotion.standard),
            curve: MacMotion.spring,
            alignment:
                isRightSelected ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: thumbW,
              height: thumbH,
              decoration: BoxDecoration(
                color: p.cardStrong,
                borderRadius: BorderRadius.circular(thumbH / 2),
                border: Border.all(
                  color: p.border.withValues(alpha: p.isDark ? 0.5 : 0.4),
                  width: 0.6,
                ),
                boxShadow: [
                  BoxShadow(
                    color: p.isDark
                        ? const Color(0x30000000)
                        : const Color(0x12102A43),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (isRightSelected) {
                        MacMotion.hapticTick();
                        onChanged(false);
                      }
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: MacMotion.resolve(context, MacMotion.micro),
                        style: Theme.of(context).textTheme.bodySmall!.copyWith(
                              fontSize: 11.5,
                              fontWeight: !isRightSelected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: !isRightSelected
                                  ? p.foreground
                                  : p.mutedForeground,
                            ),
                        child: Text(leftLabel),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (!isRightSelected) {
                        MacMotion.hapticTick();
                        onChanged(true);
                      }
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: MacMotion.resolve(context, MacMotion.micro),
                        style: Theme.of(context).textTheme.bodySmall!.copyWith(
                              fontSize: 11.5,
                              fontWeight: isRightSelected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: isRightSelected
                                  ? p.foreground
                                  : p.mutedForeground,
                            ),
                        child: Text(rightLabel),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Subtle macOS document-opening transition (gentle scale settle + cross-fade).
Route<T> buildMacPageRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 210),
    pageBuilder: (_, _, _) => page,
    transitionsBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: MacMotion.springSettle,
        reverseCurve: MacMotion.exit,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}
