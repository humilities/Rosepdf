import 'package:material_ui/material_ui.dart';

/// Semantic highlight & ink colors sampled directly from the Prussian Blossom palette.
enum RoseSemanticColor {
  amberGold(
    id: 'amber_gold',
    label: '核心定义',
    obsidianCallout: 'important',
    lightHighlight: Color(0x59EBD08A),
    darkHighlight: Color(0x40E8C682),
    lightInk: Color(0xFF94610E),
    darkInk: Color(0xFFEBD08A),
  ),
  ceruleanBlue(
    id: 'cerulean_blue',
    label: '方法公式',
    obsidianCallout: 'note',
    lightHighlight: Color(0x527EC4E2),
    darkHighlight: Color(0x3D7EC4E2),
    lightInk: Color(0xFF0E3F6E),
    darkInk: Color(0xFF7EC4E2),
  ),
  sproutGreen(
    id: 'sprout_green',
    label: '实验证据',
    obsidianCallout: 'tip',
    lightHighlight: Color(0x527CD4B3),
    darkHighlight: Color(0x3D7CD4B3),
    lightInk: Color(0xFF1F6F54),
    darkInk: Color(0xFF7CD4B3),
  ),
  coralRed(
    id: 'coral_red',
    label: '质疑局限',
    obsidianCallout: 'warning',
    lightHighlight: Color(0x52F28B94),
    darkHighlight: Color(0x3DF28B94),
    lightInk: Color(0xFFB53844),
    darkInk: Color(0xFFF28B94),
  ),
  moonViolet(
    id: 'moon_violet',
    label: '关联灵感',
    obsidianCallout: 'quote',
    lightHighlight: Color(0x52C4B8F0),
    darkHighlight: Color(0x3DC4B8F0),
    lightInk: Color(0xFF543C82),
    darkInk: Color(0xFFC4B8F0),
  );

  const RoseSemanticColor({
    required this.id,
    required this.label,
    required this.obsidianCallout,
    required this.lightHighlight,
    required this.darkHighlight,
    required this.lightInk,
    required this.darkInk,
  });

  final String id;
  final String label;
  final String obsidianCallout;
  final Color lightHighlight;
  final Color darkHighlight;
  final Color lightInk;
  final Color darkInk;

  Color inkFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkInk : lightInk;

  Color highlightFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkHighlight : lightHighlight;
}

/// Prussian Blossom Design System ("Painted Atmosphere, Living Restraint")
/// faithfully translated from `humilities/themes/DESIGN_LANGUAGE.md`.
@immutable
class PrussianBlossomPalette extends ThemeExtension<PrussianBlossomPalette> {
  const PrussianBlossomPalette({
    required this.brightness,
    required this.sidebar,
    required this.background,
    required this.card,
    required this.cardStrong,
    required this.sidebarStrong,
    required this.foreground,
    required this.mutedForeground,
    required this.primary,
    required this.primaryForeground,
    required this.codeForeground,
    required this.link,
    required this.border,
    required this.cardBorder,
    required this.homeGlow,
    required this.success,
    required this.warning,
    required this.error,
  });

  final Brightness brightness;
  final Color sidebar;
  final Color background;
  final Color card;
  final Color cardStrong;
  final Color sidebarStrong;
  final Color foreground;
  final Color mutedForeground;
  final Color primary;
  final Color primaryForeground;
  final Color codeForeground;
  final Color link;
  final Color border;
  final Color cardBorder;
  final Color homeGlow;
  final Color success;
  final Color warning;
  final Color error;

  /// 昼 · 宣纸青花 (Porcelain on Rice Paper)
  static const light = PrussianBlossomPalette(
    brightness: Brightness.light,
    sidebar: Color(0xFFECE9E1),
    background: Color(0xFFF5F3EE),
    card: Color(0xEBFBF9F4), // 92% warm archival paper
    cardStrong: Color(0xFFFFFDF8),
    sidebarStrong: Color(0xFFE3DFD5),
    foreground: Color(0xFF102A43),
    mutedForeground: Color(0xFF4D6982),
    primary: Color(0xFF0E3F6E),
    primaryForeground: Color(0xFFF7F9FB),
    codeForeground: Color(0xFF134873),
    link: Color(0xFF11528A),
    border: Color(0x26143D66),
    cardBorder: Color(0x47234F75),
    homeGlow: Color(0x1C234F75),
    success: Color(0xFF1F6F54),
    warning: Color(0xFF94610E),
    error: Color(0xFFB53844),
  );

  /// 夜 · 普鲁士蓝晒 (Night Cyanotype)
  static const dark = PrussianBlossomPalette(
    brightness: Brightness.dark,
    sidebar: Color(0xFF051629),
    background: Color(0xFF071E36),
    card: Color(0xE80E2F50), // 91% smoked sapphire
    cardStrong: Color(0xFF12385E),
    sidebarStrong: Color(0xFF03101F),
    foreground: Color(0xFFE8F1F5),
    mutedForeground: Color(0xFF8FB0CC),
    primary: Color(0xFF7EC4E2),
    primaryForeground: Color(0xFF061A2E),
    codeForeground: Color(0xFFB9E1F2),
    link: Color(0xFF8FD3F4),
    border: Color(0x2E8EC5E0),
    cardBorder: Color(0x669FD8F5),
    homeGlow: Color(0x526EC4EC),
    success: Color(0xFF7CD4B3),
    warning: Color(0xFFEBD08A),
    error: Color(0xFFF28B94),
  );

  bool get isDark => brightness == Brightness.dark;

  @override
  PrussianBlossomPalette copyWith({
    Brightness? brightness,
    Color? sidebar,
    Color? background,
    Color? card,
    Color? cardStrong,
    Color? sidebarStrong,
    Color? foreground,
    Color? mutedForeground,
    Color? primary,
    Color? primaryForeground,
    Color? codeForeground,
    Color? link,
    Color? border,
    Color? cardBorder,
    Color? homeGlow,
    Color? success,
    Color? warning,
    Color? error,
  }) {
    return PrussianBlossomPalette(
      brightness: brightness ?? this.brightness,
      sidebar: sidebar ?? this.sidebar,
      background: background ?? this.background,
      card: card ?? this.card,
      cardStrong: cardStrong ?? this.cardStrong,
      sidebarStrong: sidebarStrong ?? this.sidebarStrong,
      foreground: foreground ?? this.foreground,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      codeForeground: codeForeground ?? this.codeForeground,
      link: link ?? this.link,
      border: border ?? this.border,
      cardBorder: cardBorder ?? this.cardBorder,
      homeGlow: homeGlow ?? this.homeGlow,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
    );
  }

  @override
  PrussianBlossomPalette lerp(
    ThemeExtension<PrussianBlossomPalette>? other,
    double t,
  ) {
    if (other is! PrussianBlossomPalette) return this;
    return PrussianBlossomPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardStrong: Color.lerp(cardStrong, other.cardStrong, t)!,
      sidebarStrong: Color.lerp(sidebarStrong, other.sidebarStrong, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground: Color.lerp(
        primaryForeground,
        other.primaryForeground,
        t,
      )!,
      codeForeground: Color.lerp(codeForeground, other.codeForeground, t)!,
      link: Color.lerp(link, other.link, t)!,
      border: Color.lerp(border, other.border, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      homeGlow: Color.lerp(homeGlow, other.homeGlow, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

class PrussianBlossomTheme {
  static const List<String> editorialSerifFallback = [
    'Source Serif 4',
    'Noto Serif SC',
    'PT Serif',
    'Georgia',
  ];

  static const List<String> uiSansFallback = [
    'Inter',
    'Noto Sans SC',
    'Segoe UI',
    'Microsoft YaHei UI',
  ];

  static const List<String> monoFallback = [
    'JetBrains Mono',
    'Consolas',
    'Noto Sans SC',
  ];

  static ThemeData build(PrussianBlossomPalette p) {
    final colorScheme = ColorScheme(
      brightness: p.brightness,
      primary: p.primary,
      onPrimary: p.primaryForeground,
      secondary: p.link,
      onSecondary: p.primaryForeground,
      error: p.error,
      onError: p.primaryForeground,
      surface: p.background,
      onSurface: p.foreground,
      surfaceContainerLow: p.sidebar,
      surfaceContainer: p.cardStrong,
      outline: p.border,
      outlineVariant: p.cardBorder,
    );

    // Day/night optical weight compensation from DESIGN_LANGUAGE.md §8
    final headingWeight = p.isDark ? FontWeight.w600 : FontWeight.w700;
    final bodyLetterSpacing = p.isDark ? 0.12 : 0.0;

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.background,
      dividerColor: p.border,
      fontFamily: uiSansFallback.first,
      fontFamilyFallback: uiSansFallback.sublist(1),
      textTheme: TextTheme(
        displaySmall: TextStyle(
          fontFamily: editorialSerifFallback.first,
          fontFamilyFallback: editorialSerifFallback.sublist(1),
          fontSize: 30,
          height: 1.25,
          fontWeight: headingWeight,
          letterSpacing: -0.3,
          color: p.foreground,
        ),
        headlineSmall: TextStyle(
          fontFamily: editorialSerifFallback.first,
          fontFamilyFallback: editorialSerifFallback.sublist(1),
          fontSize: 22,
          height: 1.32,
          fontWeight: headingWeight,
          color: p.foreground,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: p.foreground,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.6,
          fontWeight: FontWeight.w400,
          letterSpacing: bodyLetterSpacing,
          color: p.foreground,
        ),
        bodySmall: TextStyle(
          fontSize: 12.5,
          height: 1.5,
          color: p.mutedForeground,
        ),
        labelMedium: TextStyle(
          fontFamily: monoFallback.first,
          fontFamilyFallback: monoFallback.sublist(1),
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: p.codeForeground,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: p.cardBorder, width: 1),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.cardStrong,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.cardBorder),
        ),
        textStyle: TextStyle(color: p.foreground, fontSize: 12),
      ),
      extensions: [p],
    );
  }
}

extension PrussianBlossomContext on BuildContext {
  PrussianBlossomPalette get rose =>
      Theme.of(this).extension<PrussianBlossomPalette>() ??
      PrussianBlossomPalette.light;
}
