import 'dart:io';

import 'package:flutter/services.dart';

import '../theme/prussian_blossom_theme.dart';

/// Synchronizes native Windows 11 DWM title bar colors with Prussian Blossom Light/Dark.
class WindowChrome {
  static const _channel = MethodChannel('rosepdf/window');

  static Future<void> syncTheme(PrussianBlossomPalette palette) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setTitleBarTheme', <String, Object>{
        'isDark': palette.isDark,
        'captionRgb': palette.sidebar.toARGB32() & 0x00FFFFFF,
        'textRgb': palette.foreground.toARGB32() & 0x00FFFFFF,
      });
    } catch (_) {
      // Safe no-op in tests or older Windows builds without DWM caption coloring.
    }
  }
}
