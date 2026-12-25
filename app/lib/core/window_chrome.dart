import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/prussian_blossom_theme.dart';

/// Synchronizes native window chrome on Windows 11 (DWM title bar) and Android
/// (edge-to-edge transparent status/navigation bars + immersive Zen mode).
class WindowChrome {
  static const _channel = MethodChannel('rosepdf/window');

  static Future<void> syncTheme(
    PrussianBlossomPalette palette, {
    bool matchReaderCanvas = false,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setSystemUIOverlayStyle(
        SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness:
              palette.isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness:
              palette.isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness:
              palette.isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
      );
      return;
    }

    if (!Platform.isWindows) return;
    final captionColor = matchReaderCanvas ? palette.background : palette.sidebar;
    try {
      await _channel.invokeMethod<void>('setTitleBarTheme', <String, Object>{
        'isDark': palette.isDark,
        'captionRgb': captionColor.toARGB32() & 0x00FFFFFF,
        'textRgb': palette.foreground.toARGB32() & 0x00FFFFFF,
      });
    } catch (_) {
      // Safe no-op in tests or older Windows builds without DWM caption coloring.
    }
  }

  static Future<void> setWindowTitle(String title) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setWindowTitle', title);
    } catch (_) {
      // Safe no-op in tests.
    }
  }

  static Future<void> setImmersiveMode(bool immersive) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      if (immersive) {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } catch (_) {
      // Safe no-op in widget tests.
    }
  }
}
