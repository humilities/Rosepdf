import 'package:material_ui/material_ui.dart';

/// Reading sheet tint presets driven by `shaders/paper_tint.frag`.
enum PaperTintPreset {
  original(
    id: 'original',
    label: '原纸直出',
    subtitle: '保留 PDF 原始印刷色彩',
    paperColor: Color(0xFFFFFFFF),
    inkColor: Color(0xFF111111),
    isDark: false,
    applyShader: false,
  ),
  ricePaper(
    id: 'rice_paper',
    label: '宣纸青花',
    subtitle: 'Prussian Blossom 温润宣纸',
    paperColor: Color(0xFFF5F3EE),
    inkColor: Color(0xFF102A43),
    isDark: false,
    applyShader: true,
  ),
  newsprint(
    id: 'newsprint',
    label: '新闻纸温白',
    subtitle: 'Newsprint Editorial 纸书感',
    paperColor: Color(0xFFF4F2EC),
    inkColor: Color(0xFF231917),
    isDark: false,
    applyShader: true,
  ),
  warmLamplight(
    id: 'warm_lamplight',
    label: '暖灯夜读',
    subtitle: '低蓝光琥珀台灯暗面',
    paperColor: Color(0xFF1E1C1A),
    inkColor: Color(0xFFDFD9CF),
    isDark: true,
    applyShader: true,
  ),
  nightCyanotype(
    id: 'night_cyanotype',
    label: '普鲁士夜晒',
    subtitle: '深海蓝晒与花瓣柔白',
    paperColor: Color(0xFF071E36),
    inkColor: Color(0xFFE8F1F5),
    isDark: true,
    applyShader: true,
  );

  const PaperTintPreset({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.paperColor,
    required this.inkColor,
    required this.isDark,
    required this.applyShader,
  });

  final String id;
  final String label;
  final String subtitle;
  final Color paperColor;
  final Color inkColor;
  final bool isDark;
  final bool applyShader;
}
