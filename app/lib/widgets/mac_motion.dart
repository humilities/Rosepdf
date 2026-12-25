import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/prussian_blossom_theme.dart';

/// Shared macOS / ProMotion 120Hz motion curves and durations.
abstract final class MacMotion {
  /// Fast initial response with silky, zero-bounce spring settle.
  static const Curve spring = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Duration micro = Duration(milliseconds: 130);
  static const Duration standard = Duration(milliseconds: 230);
  static const Duration panel = Duration(milliseconds: 280);

  /// Light tactile tick on Android tablets (OPPO Pad 5 linear motor).
  static void hapticTick() {
    if (Platform.isAndroid || Platform.isIOS) {
      HapticFeedback.selectionClick();
    }
  }
}

/// Frosted vibrancy container (macOS HUD / floating sheet aesthetic) calibrated
/// to Prussian Blossom's 91–92% translucent surface + specular hairline rim.
class MacFrostedSurface extends StatelessWidget {
  const MacFrostedSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.padding,
    this.blurSigma = 18.0,
    this.elevated = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double blurSigma;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final specularBorder = p.isDark
        ? const Color(0x30B8E3F7)
        : const Color(0x2E143D66);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: p.isDark
                      ? const Color(0x55020A14)
                      : const Color(0x16102A43),
                  blurRadius: 24,
                  spreadRadius: -2,
                  offset: const Offset(0, 8),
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
              color: p.card,
              borderRadius: borderRadius,
              border: Border.all(color: specularBorder, width: 0.9),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Tactile macOS icon button with smooth hover tint and physical 0.94 press scale.
class MacIconButton extends StatefulWidget {
  const MacIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = 30,
    this.iconSize = 17,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  final double iconSize;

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

    final Color bg;
    if (!enabled) {
      bg = Colors.transparent;
    } else if (widget.active) {
      bg = p.primary.withValues(alpha: p.isDark ? 0.20 : 0.13);
    } else if (_pressed) {
      bg = p.foreground.withValues(alpha: p.isDark ? 0.12 : 0.09);
    } else if (_hovered) {
      bg = p.foreground.withValues(alpha: p.isDark ? 0.07 : 0.055);
    } else {
      bg = Colors.transparent;
    }

    final Color fg = !enabled
        ? p.mutedForeground.withValues(alpha: 0.35)
        : (widget.active
            ? p.primary
            : (_hovered ? p.foreground : p.mutedForeground));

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
          child: AnimatedScale(
            scale: _pressed ? 0.93 : 1.0,
            duration: MacMotion.micro,
            curve: MacMotion.spring,
            child: AnimatedContainer(
              duration: MacMotion.micro,
              curve: MacMotion.spring,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(widget.icon, size: widget.iconSize, color: fg),
            ),
          ),
        ),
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
  });

  final String leftLabel;
  final String rightLabel;
  final bool isRightSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return Container(
      width: 96,
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.06),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: MacMotion.standard,
            curve: MacMotion.spring,
            alignment:
                isRightSelected ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 46,
              height: 22,
              decoration: BoxDecoration(
                color: p.cardStrong,
                borderRadius: BorderRadius.circular(5.5),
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
                      duration: MacMotion.micro,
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
              Expanded(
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
                      duration: MacMotion.micro,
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
        curve: MacMotion.spring,
        reverseCurve: Curves.easeInCubic,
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
