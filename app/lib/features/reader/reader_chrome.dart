import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/platform_profile.dart';
import '../../theme/paper_presets.dart';
import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import '../ink/stylus_ink_overlay.dart';

/// Quiet live HH:mm clock string widget (tabular figures) so full-screen
/// immersive reading on OPPO Pad 5 never needs Android's system status bar.
class ReaderLiveClockText extends StatefulWidget {
  const ReaderLiveClockText({super.key, this.style});

  final TextStyle? style;

  @override
  State<ReaderLiveClockText> createState() => _ReaderLiveClockTextState();
}

class _ReaderLiveClockTextState extends State<ReaderLiveClockText> {
  Timer? _timer;
  late String _formatted;

  @override
  void initState() {
    super.initState();
    _formatted = _nowText();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      final next = _nowText();
      if (mounted && next != _formatted) {
        setState(() => _formatted = next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _nowText() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    return Text(
      _formatted,
      style: widget.style ??
          Theme.of(context).textTheme.labelMedium?.copyWith(
                color: p.mutedForeground,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
    );
  }
}

/// Top macOS Tahoe / Prussian Cyanotype Liquid Glass floating island chrome.
///
/// Uses exact geometric Stack alignment (`Alignment.centerLeft`, true
/// `Alignment.center`, `Alignment.centerRight`) with uniform capsule height so
/// all 3 islands & anchored popovers align symmetrically to the pixel.
class ReaderTopGlassBar extends StatelessWidget {
  const ReaderTopGlassBar({
    super.key,
    required this.visible,
    required this.topInset,
    required this.profile,
    required this.title,
    required this.currentPage,
    required this.totalPages,
    required this.paperPreset,
    required this.showOutline,
    required this.showNotes,
    required this.showSearch,
    required this.showAppearance,
    required this.showQuickJump,
    required this.annotationCount,
    this.showClock = false,
    this.onHoverChanged,
    required this.onBack,
    required this.onToggleOutline,
    required this.onToggleQuickJump,
    required this.onToggleSearch,
    required this.onToggleNotes,
    required this.onToggleAppearance,
    required this.onEnterZen,
  });

  final bool visible;
  final double topInset;
  final RoseDeviceProfile profile;
  final String title;
  final int currentPage;
  final int totalPages;
  final PaperTintPreset paperPreset;
  final bool showOutline;
  final bool showNotes;
  final bool showSearch;
  final bool showAppearance;
  final bool showQuickJump;
  final int annotationCount;
  final bool showClock;
  final ValueChanged<bool>? onHoverChanged;
  final VoidCallback onBack;
  final VoidCallback onToggleOutline;
  final VoidCallback onToggleQuickJump;
  final VoidCallback onToggleSearch;
  final VoidCallback onToggleNotes;
  final VoidCallback onToggleAppearance;
  final VoidCallback onEnterZen;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isNarrow = screenW < 680;
    final btnSize = profile.isTouchTablet ? 34.0 : 30.0;
    final iconSize = profile.isTouchTablet ? 18.0 : 16.5;
    final barHeight = btnSize + 8.0;
    final pageText =
        totalPages > 0 ? '$currentPage / $totalPages' : '$currentPage';

    // Reserve symmetric horizontal space so the true-centered document pill never overlaps side islands.
    final rightApproxW = isNarrow ? 156.0 : 212.0;
    final leftApproxW = showClock ? 156.0 : 96.0;
    final maxSideW = math.max(rightApproxW, leftApproxW);
    final centerMaxW = (screenW - 28.0 - maxSideW * 2.0 - 20.0).clamp(
      108.0,
      390.0,
    );
    final compactCenter = isNarrow || centerMaxW < 190.0;

    final dur = MacMotion.resolve(
      context,
      visible ? MacMotion.panel : MacMotion.exitDuration,
    );
    final curve = visible ? MacMotion.springSettle : MacMotion.exit;

    return Positioned(
      top: topInset + 10,
      left: 14,
      right: 14,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          duration: dur,
          curve: curve,
          offset: visible ? Offset.zero : const Offset(0, -0.45),
          child: AnimatedScale(
            duration: dur,
            curve: curve,
            alignment: Alignment.topCenter,
            scale: visible ? 1.0 : 0.97,
            child: AnimatedOpacity(
              duration: dur,
              curve: curve,
              opacity: visible ? 1.0 : 0.0,
              child: MouseRegion(
                onEnter: onHoverChanged != null
                    ? (_) => onHoverChanged!(true)
                    : null,
                onExit: onHoverChanged != null
                    ? (_) => onHoverChanged!(false)
                    : null,
                child: SizedBox(
                  height: barHeight,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Left Island: Navigation, Outline & subtle full-screen Clock
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: barHeight,
                              child: MacGlassCapsule(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 5),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MacIconButton(
                                      icon: Icons.arrow_back_ios_new_rounded,
                                      tooltip: '返回书库',
                                      size: btnSize,
                                      iconSize: iconSize - 2,
                                      circular: true,
                                      onPressed: onBack,
                                    ),
                                    const SizedBox(width: 2),
                                    MacIconButton(
                                      icon: Icons.view_sidebar_outlined,
                                      tooltip: profile.tooltip('目录大纲', 'Ctrl+B'),
                                      active: showOutline,
                                      size: btnSize,
                                      iconSize: iconSize,
                                      circular: true,
                                      onPressed: onToggleOutline,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (showClock && !isNarrow) ...[
                              const SizedBox(width: 8),
                              SizedBox(
                                height: barHeight,
                                child: MacGlassCapsule(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  elevated: false,
                                  child: const Center(
                                    child: ReaderLiveClockText(),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Center Island: Exact True Screen Center Document & Page Pill
                      Align(
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: centerMaxW),
                          child: _DocumentContextPill(
                            title: title,
                            pageText: pageText,
                            compact: compactCenter,
                            active: showQuickJump,
                            height: barHeight,
                            onTap: onToggleQuickJump,
                          ),
                        ),
                      ),

                      // Right Island: High-frequency Reading & View Controls
                      Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          height: barHeight,
                          child: MacGlassCapsule(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MacIconButton(
                                  icon: Icons.search_rounded,
                                  tooltip: profile.tooltip('页内搜索', 'Ctrl+F'),
                                  active: showSearch,
                                  size: btnSize,
                                  iconSize: iconSize,
                                  circular: true,
                                  onPressed: onToggleSearch,
                                ),
                                const SizedBox(width: 2),
                                MacIconButton(
                                  icon: Icons.format_quote_rounded,
                                  tooltip: profile.tooltip('摘录与批注', 'Ctrl+E'),
                                  active: showNotes,
                                  badgeCount: annotationCount,
                                  size: btnSize,
                                  iconSize: iconSize,
                                  circular: true,
                                  onPressed: onToggleNotes,
                                ),
                                const SizedBox(width: 2),
                                _PaperAppearanceOrbButton(
                                  paperPreset: paperPreset,
                                  active: showAppearance,
                                  size: btnSize,
                                  onTap: onToggleAppearance,
                                ),
                                if (!isNarrow) ...[
                                  const SizedBox(width: 2),
                                  MacIconButton(
                                    icon: Icons.fullscreen_rounded,
                                    tooltip: '专注阅读（隐藏浮层）',
                                    size: btnSize,
                                    iconSize: iconSize,
                                    circular: true,
                                    onPressed: onEnterZen,
                                  ),
                                ],
                              ],
                            ),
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
      ),
    );
  }
}

class _DocumentContextPill extends StatefulWidget {
  const _DocumentContextPill({
    required this.title,
    required this.pageText,
    required this.compact,
    required this.active,
    required this.height,
    required this.onTap,
  });

  final String title;
  final String pageText;
  final bool compact;
  final bool active;
  final double height;
  final VoidCallback onTap;

  @override
  State<_DocumentContextPill> createState() => _DocumentContextPillState();
}

class _DocumentContextPillState extends State<_DocumentContextPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return Tooltip(
      message: '快速跳页与命令面板',
      waitDuration: const Duration(milliseconds: 450),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          MacMotion.hapticTick();
          widget.onTap();
        },
        child: AnimatedScale(
          duration: dur,
          curve: MacMotion.spring,
          scale: _pressed ? 0.96 : 1.0,
          child: SizedBox(
            height: widget.height,
            child: MacGlassCapsule(
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 11 : 14,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (!widget.compact) ...[
                    Flexible(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: p.foreground,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                      ),
                    ),
                    const SizedBox(width: 9),
                  ],
                  AnimatedContainer(
                    duration: dur,
                    curve: MacMotion.spring,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: widget.active
                          ? p.primary.withValues(alpha: p.isDark ? 0.26 : 0.14)
                          : p.foreground.withValues(
                              alpha: p.isDark ? 0.10 : 0.06,
                            ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.pageText,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color:
                                widget.active ? p.primary : p.mutedForeground,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperAppearanceOrbButton extends StatefulWidget {
  const _PaperAppearanceOrbButton({
    required this.paperPreset,
    required this.active,
    required this.size,
    required this.onTap,
  });

  final PaperTintPreset paperPreset;
  final bool active;
  final double size;
  final VoidCallback onTap;

  @override
  State<_PaperAppearanceOrbButton> createState() =>
      _PaperAppearanceOrbButtonState();
}

class _PaperAppearanceOrbButtonState extends State<_PaperAppearanceOrbButton> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    final bg = widget.active
        ? p.primary.withValues(alpha: p.isDark ? 0.24 : 0.14)
        : (_pressed
            ? p.foreground.withValues(alpha: p.isDark ? 0.14 : 0.10)
            : (_hovered
                ? p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.06)
                : Colors.transparent));

    return Tooltip(
      message: '纸面色调与阅读版式',
      waitDuration: const Duration(milliseconds: 420),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {
            MacMotion.hapticImpact();
            widget.onTap();
          },
          child: AnimatedScale(
            duration: dur,
            curve: MacMotion.spring,
            scale: _pressed ? 0.91 : 1.0,
            child: AnimatedContainer(
              duration: dur,
              curve: MacMotion.spring,
              height: widget.size,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 15,
                    height: 15,
                    decoration: BoxDecoration(
                      color: widget.paperPreset.paperColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.active
                            ? p.primary
                            : p.foreground.withValues(alpha: 0.32),
                        width: widget.active ? 1.8 : 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Aa',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                          color: widget.active ? p.primary : p.foreground,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// macOS / Apple Books–style anchored frosted Appearance & Layout Popover.
class ReaderAppearancePopover extends StatelessWidget {
  const ReaderAppearancePopover({
    super.key,
    required this.visible,
    required this.topOffset,
    required this.paperPreset,
    required this.isPaperMode,
    required this.twoPageSpread,
    required this.spreadCoverPage,
    required this.splitView,
    required this.isDark,
    this.gesturesEnabled = true,
    this.autoCropEnabled = false,
    this.colorSafeShader = true,
    required this.onPaperPresetSelected,
    required this.onModeChanged,
    required this.onSelectSingleColumn,
    required this.onSelectTwoPageSpread,
    required this.onSelectSplitView,
    required this.onToggleSpreadCover,
    required this.onFitWidth,
    required this.onToggleDark,
    required this.onEnterZen,
    this.onToggleGestures,
    this.onToggleAutoCrop,
    this.onToggleColorSafeShader,
  });

  final bool visible;
  final double topOffset;
  final PaperTintPreset paperPreset;
  final bool isPaperMode;
  final bool twoPageSpread;
  final bool spreadCoverPage;
  final bool splitView;
  final bool isDark;
  final bool gesturesEnabled;
  final bool autoCropEnabled;
  final bool colorSafeShader;
  final ValueChanged<PaperTintPreset> onPaperPresetSelected;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback onSelectSingleColumn;
  final VoidCallback onSelectTwoPageSpread;
  final VoidCallback onSelectSplitView;
  final VoidCallback onToggleSpreadCover;
  final VoidCallback onFitWidth;
  final VoidCallback onToggleDark;
  final VoidCallback onEnterZen;
  final VoidCallback? onToggleGestures;
  final VoidCallback? onToggleAutoCrop;
  final VoidCallback? onToggleColorSafeShader;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final textTheme = Theme.of(context).textTheme;
    final maxW = math.min(330.0, MediaQuery.sizeOf(context).width - 28);

    return Positioned(
      top: topOffset,
      right: 14,
      child: MacSpringReveal(
        visible: visible,
        alignment: Alignment.topRight,
        hiddenOffset: const Offset(0, -0.05),
        hiddenScale: 0.93,
        child: SizedBox(
          width: maxW,
          child: MacFrostedSurface(
            borderRadius: BorderRadius.circular(24),
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Visual Paper Swatches
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    '护眼纸面',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: p.mutedForeground,
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final preset in PaperTintPreset.values)
                      _PaperSwatchCard(
                        preset: preset,
                        selected: preset == paperPreset,
                        onTap: () {
                          MacMotion.hapticTick();
                          onPaperPresetSelected(preset);
                        },
                      ),
                  ],
                ),

                const SizedBox(height: 14),

                // 2. Reading Layout Cards
                MacTonalGroup(
                  borderRadius: BorderRadius.circular(18),
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '阅读版式',
                            style: textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.mutedForeground,
                            ),
                          ),
                          const Spacer(),
                          MacSlidingToggle(
                            leftLabel: '书籍',
                            rightLabel: '论文',
                            width: 100,
                            height: 28,
                            isRightSelected: isPaperMode,
                            onChanged: onModeChanged,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _LayoutOptionChip(
                              icon: Icons.view_agenda_outlined,
                              label: '单栏',
                              selected: !twoPageSpread && !splitView,
                              onTap: onSelectSingleColumn,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _LayoutOptionChip(
                              icon: Icons.auto_stories_outlined,
                              label: '双页对开',
                              selected: twoPageSpread && !splitView,
                              onTap: onSelectTwoPageSpread,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _LayoutOptionChip(
                              icon: Icons.vertical_split_outlined,
                              label: '同文分屏',
                              selected: splitView,
                              onTap: onSelectSplitView,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _SoftActionPill(
                              icon: Icons.fit_screen_outlined,
                              label: '适应页宽',
                              onTap: onFitWidth,
                            ),
                          ),
                          if (onToggleAutoCrop != null) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: _SoftActionPill(
                                icon: Icons.crop_rounded,
                                label: autoCropEnabled ? '自动切白边 · 开' : '自动切白边',
                                active: autoCropEnabled,
                                onTap: onToggleAutoCrop!,
                              ),
                            ),
                          ],
                          if (twoPageSpread && !splitView) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: _SoftActionPill(
                                icon: Icons.book_outlined,
                                label: spreadCoverPage ? '封面单页 · 开' : '封面单页',
                                active: spreadCoverPage,
                                onTap: onToggleSpreadCover,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (onToggleColorSafeShader != null &&
                          paperPreset.applyShader) ...[
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: _SoftActionPill(
                            icon: Icons.gradient_rounded,
                            label: colorSafeShader
                                ? 'GLSL 护图着色器 · 保护彩色图表原色'
                                : 'GLSL 护图着色器 · 已关闭',
                            active: colorSafeShader,
                            onTap: onToggleColorSafeShader!,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // 3. Atmosphere & Gestures
                Row(
                  children: [
                    Expanded(
                      child: _SoftActionPill(
                        icon: isDark
                            ? Icons.wb_sunny_outlined
                            : Icons.nights_stay_outlined,
                        label: isDark ? '切换宣纸昼' : '切换蓝晒夜',
                        onTap: onToggleDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SoftActionPill(
                        icon: Icons.fullscreen_rounded,
                        label: '专注阅读',
                        onTap: onEnterZen,
                      ),
                    ),
                  ],
                ),

                if (onToggleGestures != null) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: _SoftActionPill(
                      icon: Icons.touch_app_outlined,
                      label: gesturesEnabled
                          ? '快捷手势 · 双指切笔 / 三指撤销'
                          : '快捷手势 · 已关闭',
                      active: gesturesEnabled,
                      onTap: onToggleGestures!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperSwatchCard extends StatefulWidget {
  const _PaperSwatchCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final PaperTintPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PaperSwatchCard> createState() => _PaperSwatchCardState();
}

class _PaperSwatchCardState extends State<_PaperSwatchCard> {
  bool _pressed = false;

  String get _shortLabel => switch (widget.preset) {
        PaperTintPreset.original => '原纸',
        PaperTintPreset.ricePaper => '宣纸',
        PaperTintPreset.newsprint => '新闻纸',
        PaperTintPreset.warmLamplight => '暖灯',
        PaperTintPreset.nightCyanotype => '蓝晒',
      };

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: dur,
        curve: MacMotion.spring,
        scale: _pressed ? 0.92 : (widget.selected ? 1.04 : 1.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: dur,
              curve: MacMotion.spring,
              width: 50,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.preset.paperColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.selected
                      ? p.primary
                      : p.foreground.withValues(alpha: 0.14),
                  width: widget.selected ? 2.2 : 0.9,
                ),
                boxShadow: widget.selected
                    ? [
                        BoxShadow(
                          color: p.primary.withValues(alpha: 0.26),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '文',
                style: TextStyle(
                  color: widget.preset.inkColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _shortLabel,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: widget.selected ? p.primary : p.mutedForeground,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayoutOptionChip extends StatefulWidget {
  const _LayoutOptionChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_LayoutOptionChip> createState() => _LayoutOptionChipState();
}

class _LayoutOptionChipState extends State<_LayoutOptionChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        MacMotion.hapticTick();
        widget.onTap();
      },
      child: AnimatedScale(
        duration: dur,
        curve: MacMotion.spring,
        scale: _pressed ? 0.94 : 1.0,
        child: AnimatedContainer(
          duration: dur,
          curve: MacMotion.spring,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: widget.selected ? p.cardStrong : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
            boxShadow: widget.selected
                ? [
                    BoxShadow(
                      color: p.isDark
                          ? const Color(0x38000000)
                          : const Color(0x14102A43),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 18,
                color: widget.selected ? p.primary : p.mutedForeground,
              ),
              const SizedBox(height: 4),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      fontWeight:
                          widget.selected ? FontWeight.w600 : FontWeight.w400,
                      color: widget.selected ? p.foreground : p.mutedForeground,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SoftActionPill extends StatefulWidget {
  const _SoftActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_SoftActionPill> createState() => _SoftActionPillState();
}

class _SoftActionPillState extends State<_SoftActionPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        MacMotion.hapticTick();
        widget.onTap();
      },
      child: AnimatedScale(
        duration: dur,
        curve: MacMotion.spring,
        scale: _pressed ? 0.95 : 1.0,
        child: AnimatedContainer(
          duration: dur,
          curve: MacMotion.spring,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: widget.active
                ? p.primary.withValues(alpha: p.isDark ? 0.24 : 0.14)
                : p.foreground.withValues(alpha: p.isDark ? 0.08 : 0.055),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size: 15,
                color: widget.active ? p.primary : p.mutedForeground,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: widget.active ? p.primary : p.foreground,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Anchored dead-center Quick Jump & Page Scrubber Popover aligned directly
/// beneath the true-centered Document Context Pill.
class ReaderQuickJumpPopover extends StatefulWidget {
  const ReaderQuickJumpPopover({
    super.key,
    required this.visible,
    required this.topOffset,
    required this.currentPage,
    required this.totalPages,
    required this.onJumpToPage,
    required this.onOpenCommandPalette,
    required this.onCopyDeepLink,
  });

  final bool visible;
  final double topOffset;
  final int currentPage;
  final int totalPages;
  final ValueChanged<int> onJumpToPage;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback onCopyDeepLink;

  @override
  State<ReaderQuickJumpPopover> createState() => _ReaderQuickJumpPopoverState();
}

class _ReaderQuickJumpPopoverState extends State<ReaderQuickJumpPopover> {
  double? _scrubPage;

  @override
  void didUpdateWidget(covariant ReaderQuickJumpPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible && _scrubPage != null) {
      _scrubPage = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final maxPage = math.max(1, widget.totalPages);
    final displayPage = (_scrubPage?.round() ?? widget.currentPage).clamp(
      1,
      maxPage,
    );
    final width = math.min(350.0, MediaQuery.sizeOf(context).width - 28);

    return Positioned(
      top: widget.topOffset,
      left: 0,
      right: 0,
      child: Center(
        child: MacSpringReveal(
          visible: widget.visible,
          alignment: Alignment.topCenter,
          hiddenOffset: const Offset(0, -0.06),
          hiddenScale: 0.94,
          child: SizedBox(
            width: width,
            child: MacFrostedSurface(
              borderRadius: BorderRadius.circular(24),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '快速定位',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: p.mutedForeground,
                            ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(
                            alpha: p.isDark ? 0.24 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '第 $displayPage / $maxPage 页',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: p.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  if (maxPage > 1) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          MacIconButton(
                            icon: Icons.chevron_left_rounded,
                            tooltip: '上一页',
                            size: 32,
                            circular: true,
                            onPressed: displayPage > 1
                                ? () => widget.onJumpToPage(displayPage - 1)
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 5,
                                padding: EdgeInsets.zero,
                                activeTrackColor: p.primary,
                                inactiveTrackColor:
                                    p.foreground.withValues(alpha: 0.12),
                                thumbColor: p.primary,
                                overlayColor: p.primary.withValues(alpha: 0.16),
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 8,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 15,
                                ),
                              ),
                              child: Slider(
                                min: 1,
                                max: maxPage.toDouble(),
                                value: displayPage.toDouble(),
                                onChanged: (v) =>
                                    setState(() => _scrubPage = v),
                                onChangeEnd: (v) {
                                  final target = v.round().clamp(1, maxPage);
                                  setState(() => _scrubPage = null);
                                  MacMotion.hapticTick();
                                  widget.onJumpToPage(target);
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          MacIconButton(
                            icon: Icons.chevron_right_rounded,
                            tooltip: '下一页',
                            size: 32,
                            circular: true,
                            onPressed: displayPage < maxPage
                                ? () => widget.onJumpToPage(displayPage + 1)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ] else
                    const SizedBox(height: 10),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _SoftActionPill(
                          icon: Icons.link_rounded,
                          label: '复制回链',
                          onTap: widget.onCopyDeepLink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SoftActionPill(
                          icon: Icons.keyboard_command_key_rounded,
                          label: '全部命令…',
                          onTap: widget.onOpenCommandPalette,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sculpted Prussian Cyanotype Liquid Glass Stylus Dock for OPPO Pad 5 + OPPO Pencil.
///
/// Features custom-drawn calligraphic nibs tinted live with the active ink color,
/// physical lift + luminous glow on active tool, Prussian ink-drop color jewels,
/// and an anchored glass sub-popover for nib style, curved stroke width,
/// area-eraser diameter, Hold-to-Shape snap, and palm rejection.
class ReaderStylusDock extends StatefulWidget {
  const ReaderStylusDock({
    super.key,
    required this.visible,
    required this.bottomInset,
    required this.profile,
    required this.inkMode,
    required this.clipMode,
    required this.showMarginPad,
    required this.inkTool,
    required this.penWidthIdx,
    this.penNormalizedWidth,
    this.onNormalizedWidthChanged,
    required this.palmRejection,
    required this.inkSemantic,
    required this.canUndo,
    required this.hasCurrentPageInk,
    this.isDarkPaper = false,
    this.nibStyle = RosePenNibStyle.gel,
    this.eraserSizeIdx = 1,
    this.holdToSnapShape = true,
    this.onHoverChanged,
    required this.onToggleInkMode,
    required this.onSelectTool,
    this.onSelectNibStyle,
    this.onSelectEraserSize,
    this.onToggleHoldToSnap,
    required this.onToggleClipMode,
    required this.onToggleMarginPad,
    required this.onSelectWidth,
    required this.onTogglePalmRejection,
    required this.onSelectSemanticColor,
    required this.onUndo,
    required this.onClearPageInk,
  });

  final bool visible;
  final double bottomInset;
  final RoseDeviceProfile profile;
  final bool inkMode;
  final bool clipMode;
  final bool showMarginPad;
  final RoseInkTool inkTool;
  final int penWidthIdx;
  final double? penNormalizedWidth;
  final ValueChanged<double>? onNormalizedWidthChanged;
  final bool palmRejection;
  final RoseSemanticColor inkSemantic;
  final bool canUndo;
  final bool hasCurrentPageInk;
  final bool isDarkPaper;
  final RosePenNibStyle nibStyle;
  final int eraserSizeIdx;
  final bool holdToSnapShape;
  final ValueChanged<bool>? onHoverChanged;
  final VoidCallback onToggleInkMode;
  final ValueChanged<RoseInkTool> onSelectTool;
  final ValueChanged<RosePenNibStyle>? onSelectNibStyle;
  final ValueChanged<int>? onSelectEraserSize;
  final VoidCallback? onToggleHoldToSnap;
  final VoidCallback onToggleClipMode;
  final VoidCallback onToggleMarginPad;
  final ValueChanged<int> onSelectWidth;
  final VoidCallback onTogglePalmRejection;
  final ValueChanged<RoseSemanticColor> onSelectSemanticColor;
  final VoidCallback onUndo;
  final VoidCallback onClearPageInk;

  /// 6 curated precision width presets (normalized to page width).
  static const List<double> presetNormalizedWidths = [
    0.0012,
    0.0020,
    0.0030,
    0.0044,
    0.0064,
    0.0095,
  ];
  static const List<String> presetWidthLabels = [
    '0.25',
    '0.4',
    '0.6',
    '0.9',
    '1.3',
    '2.0',
  ];

  @override
  State<ReaderStylusDock> createState() => _ReaderStylusDockState();
}

class _ReaderStylusDockState extends State<ReaderStylusDock> {
  bool _showStrokeOptions = false;

  @override
  void didUpdateWidget(covariant ReaderStylusDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.inkMode && _showStrokeOptions) {
      _showStrokeOptions = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    // Palette orbs follow paper darkness so what you pick matches what renders on Night Cyanotype!
    final inkBrightness =
        (widget.isDarkPaper || p.isDark) ? Brightness.dark : Brightness.light;
    final activeInkTint = widget.inkSemantic.inkFor(inkBrightness);
    final isTablet = widget.profile.isTouchTablet;
    final toolBtnSize = isTablet ? 40.0 : 34.0;
    final toolIconSize = isTablet ? 18.5 : 16.5;
    final activeWidthNorm = widget.penNormalizedWidth ??
        ReaderStylusDock.presetNormalizedWidths[
            widget.penWidthIdx.clamp(0, 5)];
    final activeMm = (activeWidthNorm * 200.0).clamp(0.2, 2.6);
    final activeMmLabel =
        activeMm < 0.35 ? activeMm.toStringAsFixed(2) : activeMm.toStringAsFixed(1);

    final dur = MacMotion.resolve(
      context,
      widget.visible ? MacMotion.panel : MacMotion.exitDuration,
    );
    final curve = widget.visible ? MacMotion.springSettle : MacMotion.exit;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 14 + widget.bottomInset,
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedSlide(
          duration: dur,
          curve: curve,
          offset: widget.visible ? Offset.zero : const Offset(0, 0.55),
          child: AnimatedOpacity(
            duration: dur,
            curve: curve,
            opacity: widget.visible ? 1.0 : 0.0,
            child: MouseRegion(
              onEnter: widget.onHoverChanged != null
                  ? (_) => widget.onHoverChanged!(true)
                  : null,
              onExit: widget.onHoverChanged != null
                  ? (_) => widget.onHoverChanged!(false)
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: widget.inkMode
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.end,
                children: [
                  // Progressive Disclosure Prussian Cyanotype Glass Sub-Popover
                  MacSpringReveal(
                    visible: widget.inkMode && _showStrokeOptions,
                    alignment: Alignment.bottomCenter,
                    hiddenOffset: const Offset(0, 0.14),
                    hiddenScale: 0.92,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: MacFrostedSurface(
                          borderRadius: BorderRadius.circular(24),
                          padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.inkTool == RoseInkTool.eraser) ...[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '区域橡皮直径',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.mutedForeground,
                                          ),
                                    ),
                                    const SizedBox(width: 10),
                                    MacTonalGroup(
                                      padding: const EdgeInsets.all(3),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (var i = 0; i < 5; i++)
                                            _EraserSizeChip(
                                              index: i,
                                              selected:
                                                  widget.eraserSizeIdx == i,
                                              onTap: () {
                                                MacMotion.hapticTick();
                                                widget.onSelectEraserSize
                                                    ?.call(i);
                                              },
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ] else ...[
                                // 1. Nib style + feature toggles row
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (widget.inkTool == RoseInkTool.pen &&
                                        widget.onSelectNibStyle != null)
                                      MacTonalGroup(
                                        padding: const EdgeInsets.all(3),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _NibStyleChip(
                                              label: '中性笔',
                                              selected: widget.nibStyle ==
                                                  RosePenNibStyle.gel,
                                              onTap: () {
                                                MacMotion.hapticTick();
                                                widget.onSelectNibStyle!(
                                                  RosePenNibStyle.gel,
                                                );
                                              },
                                            ),
                                            _NibStyleChip(
                                              label: '钢笔',
                                              selected: widget.nibStyle ==
                                                  RosePenNibStyle.fountain,
                                              onTap: () {
                                                MacMotion.hapticTick();
                                                widget.onSelectNibStyle!(
                                                  RosePenNibStyle.fountain,
                                                );
                                              },
                                            ),
                                            _NibStyleChip(
                                              label: '圆珠笔',
                                              selected: widget.nibStyle ==
                                                  RosePenNibStyle.ballpoint,
                                              onTap: () {
                                                MacMotion.hapticTick();
                                                widget.onSelectNibStyle!(
                                                  RosePenNibStyle.ballpoint,
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (widget.onToggleHoldToSnap != null)
                                      _SoftActionPill(
                                        icon: Icons.auto_awesome_outlined,
                                        label: widget.holdToSnapShape
                                            ? '停顿成形 · 开'
                                            : '停顿成形',
                                        active: widget.holdToSnapShape,
                                        onTap: widget.onToggleHoldToSnap!,
                                      ),
                                    _SoftActionPill(
                                      icon: Icons.pan_tool_alt_outlined,
                                      label: widget.palmRejection
                                          ? '防误触 · 仅笔写'
                                          : '触控亦可写',
                                      active: widget.palmRejection,
                                      onTap: widget.onTogglePalmRejection,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // 2. 6 Precision Pen Width Presets (0.25mm .. 2.0mm)
                                MacTonalGroup(
                                  padding: const EdgeInsets.all(3),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (var i = 0; i < 6; i++)
                                        _PrecisionWidthPresetChip(
                                          label: ReaderStylusDock
                                              .presetWidthLabels[i],
                                          strokePx: 1.0 + i * 0.85,
                                          selected: (activeWidthNorm -
                                                      ReaderStylusDock
                                                          .presetNormalizedWidths[
                                                              i])
                                                  .abs() <
                                              0.00035,
                                          inkColor: activeInkTint,
                                          onTap: () {
                                            MacMotion.hapticTick();
                                            widget.onSelectWidth(i);
                                            widget.onNormalizedWidthChanged
                                                ?.call(
                                              ReaderStylusDock
                                                  .presetNormalizedWidths[i],
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ),

                                // 3. Fine Continuous Width Slider + Live Calligraphic Preview
                                if (widget.onNormalizedWidthChanged != null) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      SizedBox(
                                        width: 36,
                                        height: 20,
                                        child: CustomPaint(
                                          painter: _CurvedNibWavePainter(
                                            color: activeInkTint,
                                            strokeWidth:
                                                (activeWidthNorm * 620.0)
                                                    .clamp(1.0, 7.0),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: SliderTheme(
                                          data: SliderTheme.of(context)
                                              .copyWith(
                                            trackHeight: 4.5,
                                            padding: EdgeInsets.zero,
                                            activeTrackColor: activeInkTint,
                                            inactiveTrackColor: p.foreground
                                                .withValues(alpha: 0.14),
                                            thumbColor: activeInkTint,
                                            overlayColor: activeInkTint
                                                .withValues(alpha: 0.18),
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                              enabledThumbRadius: 7.5,
                                            ),
                                            overlayShape:
                                                const RoundSliderOverlayShape(
                                              overlayRadius: 14,
                                            ),
                                          ),
                                          child: Slider(
                                            min: 0.0010,
                                            max: 0.0120,
                                            value: activeWidthNorm.clamp(
                                              0.0010,
                                              0.0120,
                                            ),
                                            onChanged: (v) => widget
                                                .onNormalizedWidthChanged!(v),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 44,
                                        child: Text(
                                          '${activeMmLabel}mm',
                                          textAlign: TextAlign.right,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: p.foreground,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                              const SizedBox(height: 6),
                              Text(
                                '轻敲两指切换上一工具 · 轻敲三指撤销 · 书写时自动屏蔽手掌误触',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      fontSize: 10.5,
                                      color: p.mutedForeground
                                          .withValues(alpha: 0.78),
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Main Morphing Prussian Cyanotype Glass Stylus Capsule
                  AnimatedAlign(
                    duration: MacMotion.resolve(context, MacMotion.panel),
                    curve: MacMotion.springSettle,
                    alignment: widget.inkMode
                        ? Alignment.center
                        : Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      child: MacGlassCapsule(
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.inkMode ? 9 : 6,
                          vertical: 5,
                        ),
                        child: AnimatedSize(
                          duration: MacMotion.resolve(context, MacMotion.panel),
                          curve: MacMotion.springSettle,
                          alignment: Alignment.centerRight,
                          child: widget.inkMode
                              ? _buildExpandedPalette(
                                  context,
                                  p,
                                  inkBrightness,
                                  activeInkTint,
                                  activeWidthNorm,
                                  activeMmLabel,
                                  toolBtnSize,
                                  toolIconSize,
                                )
                              : _buildCollapsedPill(
                                  context,
                                  p,
                                  activeInkTint,
                                  toolBtnSize,
                                  toolIconSize,
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedPill(
    BuildContext context,
    PrussianBlossomPalette p,
    Color activeInkTint,
    double btnSize,
    double iconSize,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MacIconButton(
          icon: Icons.all_inclusive_rounded,
          tooltip: '无界演算草稿',
          active: widget.showMarginPad,
          size: btnSize,
          iconSize: iconSize,
          circular: true,
          onPressed: widget.onToggleMarginPad,
        ),
        const SizedBox(width: 2),
        MacIconButton(
          icon: Icons.crop_free_rounded,
          tooltip: widget.profile.tooltip('框选公式/图表', 'Ctrl+Shift+S'),
          active: widget.clipMode,
          size: btnSize,
          iconSize: iconSize,
          circular: true,
          onPressed: widget.onToggleClipMode,
        ),
        const SizedBox(width: 4),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            MacMotion.hapticImpact();
            widget.onToggleInkMode();
          },
          child: Container(
            height: btnSize,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? [
                        p.primary.withValues(alpha: 0.30),
                        p.primary.withValues(alpha: 0.16),
                      ]
                    : [
                        p.primary.withValues(alpha: 0.16),
                        p.primary.withValues(alpha: 0.09),
                      ],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: p.primary.withValues(alpha: p.isDark ? 0.35 : 0.22),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 17,
                  height: 17,
                  child: CustomPaint(
                    painter: _SculptedToolPainter(
                      kind: _SculptedToolKind.pen,
                      inkColor: activeInkTint,
                      bodyColor: p.primary,
                      selected: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '批注',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExpandedPalette(
    BuildContext context,
    PrussianBlossomPalette p,
    Brightness inkBrightness,
    Color activeInkTint,
    double activeWidthNorm,
    String activeMmLabel,
    double btnSize,
    double iconSize,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Sculpted Prussian Glass Nib Well
        MacTonalGroup(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SculptedNibButton(
                kind: _SculptedToolKind.pen,
                tooltip: widget.nibStyle == RosePenNibStyle.ballpoint
                    ? '圆珠笔（点右侧波形可切钢笔）'
                    : '普鲁士钢笔（压感锋芒）',
                selected:
                    widget.inkTool == RoseInkTool.pen && !widget.clipMode,
                inkColor: activeInkTint,
                size: btnSize,
                onTap: () {
                  MacMotion.hapticImpact();
                  if (widget.inkTool == RoseInkTool.pen && !widget.clipMode) {
                    setState(() => _showStrokeOptions = !_showStrokeOptions);
                  } else {
                    widget.onSelectTool(RoseInkTool.pen);
                  }
                },
              ),
              const SizedBox(width: 2),
              _SculptedNibButton(
                kind: _SculptedToolKind.highlighter,
                tooltip: '斜头荧光笔（暗色蓝晒自适应显色）',
                selected: widget.inkTool == RoseInkTool.highlighter &&
                    !widget.clipMode,
                inkColor: activeInkTint,
                size: btnSize,
                onTap: () {
                  MacMotion.hapticImpact();
                  if (widget.inkTool == RoseInkTool.highlighter &&
                      !widget.clipMode) {
                    setState(() => _showStrokeOptions = !_showStrokeOptions);
                  } else {
                    widget.onSelectTool(RoseInkTool.highlighter);
                  }
                },
              ),
              const SizedBox(width: 2),
              _SculptedNibButton(
                kind: _SculptedToolKind.eraser,
                tooltip: '精准区域橡皮（再次点击调直径）',
                selected:
                    widget.inkTool == RoseInkTool.eraser && !widget.clipMode,
                inkColor: p.primary,
                size: btnSize,
                onTap: () {
                  MacMotion.hapticImpact();
                  if (widget.inkTool == RoseInkTool.eraser &&
                      !widget.clipMode) {
                    setState(() => _showStrokeOptions = !_showStrokeOptions);
                  } else {
                    widget.onSelectTool(RoseInkTool.eraser);
                  }
                },
              ),
              const SizedBox(width: 2),
              MacIconButton(
                icon: Icons.crop_free_rounded,
                tooltip: '框选公式/图表',
                active: widget.clipMode,
                activeLift: true,
                size: btnSize,
                iconSize: iconSize,
                circular: true,
                onPressed: widget.onToggleClipMode,
              ),
              MacIconButton(
                icon: Icons.all_inclusive_rounded,
                tooltip: '悬浮无界演算草稿',
                active: widget.showMarginPad,
                activeLift: true,
                size: btnSize,
                iconSize: iconSize,
                circular: true,
                onPressed: widget.onToggleMarginPad,
              ),
            ],
          ),
        ),

        const SizedBox(width: 8),

        // 2. Prussian Ink-Drop Color Jewels + Curved Nib Settings Pill
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final sem in RoseSemanticColor.values)
              _InkColorOrb(
                semantic: sem,
                color: sem.inkFor(inkBrightness),
                selected: widget.inkSemantic == sem &&
                    widget.inkTool != RoseInkTool.eraser,
                onTap: () {
                  MacMotion.hapticTick();
                  widget.onSelectSemanticColor(sem);
                },
              ),
            const SizedBox(width: 4),
            Tooltip(
              message: '笔触粗细与防误触设置',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  MacMotion.hapticTick();
                  setState(() => _showStrokeOptions = !_showStrokeOptions);
                },
                child: AnimatedContainer(
                  duration: MacMotion.resolve(context, MacMotion.micro),
                  curve: MacMotion.spring,
                  height: btnSize,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: _showStrokeOptions
                        ? p.primary.withValues(alpha: p.isDark ? 0.26 : 0.14)
                        : p.foreground.withValues(
                            alpha: p.isDark ? 0.09 : 0.055,
                          ),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _showStrokeOptions
                          ? p.primary.withValues(alpha: 0.4)
                          : Colors.transparent,
                      width: 0.85,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 15,
                        child: CustomPaint(
                          painter: _CurvedNibWavePainter(
                            color: _showStrokeOptions
                                ? p.primary
                                : activeInkTint,
                            strokeWidth:
                                (activeWidthNorm * 560.0).clamp(1.2, 5.2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        activeMmLabel,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _showStrokeOptions
                                  ? p.primary
                                  : p.foreground,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(width: 8),

        // 3. History & Done Cluster
        MacTonalGroup(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MacIconButton(
                icon: Icons.undo_rounded,
                tooltip: '撤销一笔（三指敲击亦可）',
                size: btnSize - 2,
                iconSize: iconSize - 1,
                circular: true,
                onPressed: widget.canUndo ? widget.onUndo : null,
              ),
              MacIconButton(
                icon: Icons.delete_sweep_outlined,
                tooltip: '清空当前页笔迹',
                size: btnSize - 2,
                iconSize: iconSize - 1,
                circular: true,
                onPressed:
                    widget.hasCurrentPageInk ? widget.onClearPageInk : null,
              ),
              const SizedBox(width: 3),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  MacMotion.hapticImpact();
                  widget.onToggleInkMode();
                },
                child: Container(
                  height: btnSize - 2,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: p.isDark
                          ? [
                              const Color(0xFF8FD4F0),
                              p.primary,
                            ]
                          : [
                              const Color(0xFF15538C),
                              p.primary,
                            ],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: p.primary.withValues(alpha: 0.32),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '完成',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.primaryForeground,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _SculptedToolKind { pen, highlighter, eraser }

/// Custom Prussian Cyanotype glass sculpted pen / highlighter / eraser tool button.
class _SculptedNibButton extends StatefulWidget {
  const _SculptedNibButton({
    required this.kind,
    required this.tooltip,
    required this.selected,
    required this.inkColor,
    required this.size,
    required this.onTap,
  });

  final _SculptedToolKind kind;
  final String tooltip;
  final bool selected;
  final Color inkColor;
  final double size;
  final VoidCallback onTap;

  @override
  State<_SculptedNibButton> createState() => _SculptedNibButtonState();
}

class _SculptedNibButtonState extends State<_SculptedNibButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 420),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedSlide(
          duration: dur,
          curve: MacMotion.spring,
          offset: widget.selected ? const Offset(0, -0.10) : Offset.zero,
          child: AnimatedScale(
            duration: dur,
            curve: MacMotion.spring,
            scale: _pressed ? 0.90 : 1.0,
            child: AnimatedContainer(
              duration: dur,
              curve: MacMotion.spring,
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: widget.selected
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: p.isDark
                            ? [
                                widget.inkColor.withValues(alpha: 0.34),
                                const Color(0xCC0D3054),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.92),
                                widget.inkColor.withValues(alpha: 0.16),
                              ],
                      )
                    : null,
                border: Border.all(
                  color: widget.selected
                      ? widget.inkColor.withValues(alpha: p.isDark ? 0.72 : 0.45)
                      : Colors.transparent,
                  width: 1.0,
                ),
                boxShadow: widget.selected
                    ? [
                        BoxShadow(
                          color: widget.inkColor.withValues(
                            alpha: p.isDark ? 0.32 : 0.18,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CustomPaint(
                  painter: _SculptedToolPainter(
                    kind: widget.kind,
                    inkColor: widget.inkColor,
                    bodyColor:
                        widget.selected ? p.foreground : p.mutedForeground,
                    selected: widget.selected,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SculptedToolPainter extends CustomPainter {
  const _SculptedToolPainter({
    required this.kind,
    required this.inkColor,
    required this.bodyColor,
    required this.selected,
  });

  final _SculptedToolKind kind;
  final Color inkColor;
  final Color bodyColor;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    switch (kind) {
      case _SculptedToolKind.pen:
        // Sculpted calligraphic fountain-pen nib with live ink-tinted tip
        final nib = Path()
          ..moveTo(w * 0.50, h * 0.08)
          ..quadraticBezierTo(w * 0.76, h * 0.38, w * 0.70, h * 0.72)
          ..lineTo(w * 0.30, h * 0.72)
          ..quadraticBezierTo(w * 0.24, h * 0.38, w * 0.50, h * 0.08)
          ..close();

        canvas.drawPath(
          nib,
          Paint()
            ..color = inkColor.withValues(alpha: selected ? 0.28 : 0.14)
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          nib,
          Paint()
            ..color = selected ? inkColor : bodyColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.55
            ..strokeJoin = StrokeJoin.round
            ..isAntiAlias = true,
        );
        // Nib slit & breather hole
        canvas.drawLine(
          Offset(w * 0.50, h * 0.14),
          Offset(w * 0.50, h * 0.44),
          Paint()
            ..color = selected ? inkColor : bodyColor
            ..strokeWidth = 1.25
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          Offset(w * 0.50, h * 0.48),
          1.7,
          Paint()..color = selected ? inkColor : bodyColor,
        );
        // Collar barrel base
        final collar = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.26, h * 0.74, w * 0.48, h * 0.18),
          const Radius.circular(3),
        );
        canvas.drawRRect(
          collar,
          Paint()..color = bodyColor.withValues(alpha: 0.72),
        );

      case _SculptedToolKind.highlighter:
        // Angled chisel-tip luminous highlighter nib
        final tip = Path()
          ..moveTo(w * 0.30, h * 0.34)
          ..lineTo(w * 0.66, h * 0.16)
          ..lineTo(w * 0.70, h * 0.46)
          ..lineTo(w * 0.30, h * 0.46)
          ..close();
        canvas.drawPath(
          tip,
          Paint()
            ..color = inkColor.withValues(alpha: selected ? 0.85 : 0.55)
            ..style = PaintingStyle.fill,
        );
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.23, h * 0.48, w * 0.54, h * 0.40),
          const Radius.circular(5),
        );
        canvas.drawRRect(
          body,
          Paint()
            ..color = bodyColor.withValues(alpha: selected ? 0.24 : 0.14)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          body,
          Paint()
            ..color = selected ? inkColor : bodyColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );

      case _SculptedToolKind.eraser:
        // Soft rounded two-tone glass eraser block tilted gracefully
        canvas.save();
        canvas.translate(w * 0.5, h * 0.52);
        canvas.rotate(-0.48);
        final block = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w * 0.74, height: h * 0.46),
          const Radius.circular(4.5),
        );
        canvas.drawRRect(
          block,
          Paint()
            ..color = bodyColor.withValues(alpha: selected ? 0.20 : 0.12)
            ..style = PaintingStyle.fill,
        );
        // Colored sleeve on right half
        final sleeve = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, -h * 0.23, w * 0.37, h * 0.46),
          const Radius.circular(4.5),
        );
        canvas.drawRRect(
          sleeve,
          Paint()
            ..color = inkColor.withValues(alpha: selected ? 0.45 : 0.22)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          block,
          Paint()
            ..color = selected ? inkColor : bodyColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SculptedToolPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.selected != selected;
}

class _NibStyleChip extends StatelessWidget {
  const _NibStyleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: dur,
        curve: MacMotion.spring,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? p.cardStrong : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: p.isDark
                        ? const Color(0x30000000)
                        : const Color(0x14102A43),
                    blurRadius: 5,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? p.primary : p.mutedForeground,
              ),
        ),
      ),
    );
  }
}

class _EraserSizeChip extends StatelessWidget {
  const _EraserSizeChip({
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  static const _labels = ['极细橡皮', '精准小橡皮', '标准区域橡皮', '大面积橡皮', '超大橡皮'];

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);
    final circleSize = 6.5 + index * 3.4;

    return Tooltip(
      message: _labels[index.clamp(0, _labels.length - 1)],
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: dur,
          curve: MacMotion.spring,
          width: 36,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.cardStrong : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Container(
            width: circleSize,
            height: circleSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (selected ? p.primary : p.mutedForeground)
                  .withValues(alpha: 0.28),
              border: Border.all(
                color: selected ? p.primary : p.mutedForeground,
                width: 1.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Prussian Glass luminous ink-drop jewel orb.
class _InkColorOrb extends StatefulWidget {
  const _InkColorOrb({
    required this.semantic,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final RoseSemanticColor semantic;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_InkColorOrb> createState() => _InkColorOrbState();
}

class _InkColorOrbState extends State<_InkColorOrb> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return Tooltip(
      message: widget.semantic.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: SizedBox(
          width: 32,
          height: 38,
          child: Center(
            child: AnimatedScale(
              duration: dur,
              curve: MacMotion.spring,
              scale: _pressed ? 0.85 : (widget.selected ? 1.18 : 1.0),
              child: AnimatedContainer(
                duration: dur,
                curve: MacMotion.spring,
                width: 22,
                height: 22,
                padding: const EdgeInsets.all(2.3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.selected
                        ? widget.color
                        : Colors.transparent,
                    width: 1.8,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: const Alignment(-0.35, -0.35),
                      radius: 0.9,
                      colors: [
                        Color.alphaBlend(
                          Colors.white.withValues(alpha: 0.38),
                          widget.color,
                        ),
                        widget.color,
                      ],
                    ),
                    boxShadow: widget.selected
                        ? [
                            BoxShadow(
                              color: widget.color.withValues(alpha: 0.45),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : [
                            const BoxShadow(
                              color: Colors.black26,
                              blurRadius: 2.5,
                              offset: Offset(0, 1),
                            ),
                          ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrecisionWidthPresetChip extends StatelessWidget {
  const _PrecisionWidthPresetChip({
    required this.label,
    required this.strokePx,
    required this.selected,
    required this.inkColor,
    required this.onTap,
  });

  final String label;
  final double strokePx;
  final bool selected;
  final Color inkColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return Tooltip(
      message: '${label}mm',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: dur,
          curve: MacMotion.spring,
          width: 48,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.cardStrong : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: p.isDark
                          ? const Color(0x36000000)
                          : const Color(0x16102A43),
                      blurRadius: 6,
                      offset: const Offset(0, 1.5),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 18,
                height: strokePx.clamp(1.2, 5.2),
                decoration: BoxDecoration(
                  color: selected ? inkColor : p.mutedForeground,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontSize: 9.5,
                      height: 1.0,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w400,
                      color: selected ? p.foreground : p.mutedForeground,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws a graceful calligraphic S-curve representing nib thickness.
class _CurvedNibWavePainter extends CustomPainter {
  const _CurvedNibWavePainter({
    required this.color,
    required this.strokeWidth,
  });

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final path = Path()
      ..moveTo(2, size.height * 0.68)
      ..cubicTo(
        size.width * 0.30,
        size.height * 0.08,
        size.width * 0.70,
        size.height * 0.96,
        size.width - 2,
        size.height * 0.34,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CurvedNibWavePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

/// macOS Tahoe Floating Inset Sheet for Outline / Notes panels.
class ReaderFloatingSheet extends StatelessWidget {
  const ReaderFloatingSheet({
    super.key,
    required this.visible,
    required this.fromLeft,
    required this.width,
    required this.topOffset,
    required this.bottomOffset,
    required this.child,
  });

  final bool visible;
  final bool fromLeft;
  final double width;
  final double topOffset;
  final double bottomOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dur = MacMotion.resolve(
      context,
      visible ? MacMotion.panel : MacMotion.exitDuration,
    );
    final curve = visible ? MacMotion.springSettle : MacMotion.exit;

    return Positioned(
      top: topOffset,
      bottom: bottomOffset,
      left: fromLeft ? 12 : null,
      right: fromLeft ? null : 12,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          duration: dur,
          curve: curve,
          offset: visible
              ? Offset.zero
              : Offset(fromLeft ? -0.18 : 0.18, 0),
          child: AnimatedScale(
            duration: dur,
            curve: curve,
            alignment: fromLeft ? Alignment.centerLeft : Alignment.centerRight,
            scale: visible ? 1.0 : 0.96,
            child: AnimatedOpacity(
              duration: dur,
              curve: curve,
              opacity: visible ? 1.0 : 0.0,
              child: SizedBox(
                width: width,
                child: MacFrostedSurface(
                  borderRadius: BorderRadius.circular(24),
                  blurSigma: 28,
                  glassOpacity: 0.66,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Zero-straight-line draggable split handle: an open breathing channel with a
/// soft floating glass grabber pill centered vertically.
class ReaderSplitHandle extends StatefulWidget {
  const ReaderSplitHandle({
    super.key,
    required this.hitWidth,
    required this.alwaysShowHandle,
    required this.onDragStart,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onDoubleTapReset,
  });

  final double hitWidth;
  final bool alwaysShowHandle;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;
  final VoidCallback onDoubleTapReset;

  @override
  State<ReaderSplitHandle> createState() => _ReaderSplitHandleState();
}

class _ReaderSplitHandleState extends State<ReaderSplitHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final active = _hovered || _dragging;
    final showGrip = active || widget.alwaysShowHandle;
    final dur = MacMotion.resolve(context, MacMotion.micro);

    return Tooltip(
      message: '左右拖动调节分屏比例 · 双击还原 50/50',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onDoubleTapReset,
          onHorizontalDragStart: (_) {
            MacMotion.hapticTick();
            setState(() => _dragging = true);
            widget.onDragStart();
          },
          onHorizontalDragUpdate: (details) =>
              widget.onDragDelta(details.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          onHorizontalDragCancel: () {
            setState(() => _dragging = false);
            widget.onDragEnd();
          },
          child: SizedBox(
            width: widget.hitWidth,
            height: double.infinity,
            child: Center(
              child: AnimatedOpacity(
                duration: dur,
                opacity: showGrip ? 1.0 : 0.0,
                child: AnimatedContainer(
                  duration: dur,
                  curve: MacMotion.spring,
                  width: _dragging ? 7.0 : (active ? 6.0 : 4.5),
                  height: _dragging ? 56.0 : (active ? 46.0 : 36.0),
                  decoration: BoxDecoration(
                    color: active
                        ? p.primary
                        : p.foreground.withValues(
                            alpha: p.isDark ? 0.24 : 0.18,
                          ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: p.primary.withValues(alpha: 0.35),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
