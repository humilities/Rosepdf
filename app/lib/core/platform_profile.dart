import 'dart:io';

/// Explicit UX & ergonomic contract separating Windows Desktop from Android Tablet
/// (specifically calibrated for OPPO Pad 5: 12.1" 7:5 ReadFit 120Hz + OPPO Pencil).
class RoseDeviceProfile {
  const RoseDeviceProfile({
    required this.isTouchTablet,
    required this.defaultPalmRejection,
    required this.headerHeight,
    required this.iconButtonSize,
    required this.splitDividerHitWidth,
    required this.showKeyboardHints,
    required this.relyOnHover,
  });

  final bool isTouchTablet;

  /// Tablets default to stylus-only ink (palm rejection ON) so fingers keep scrolling;
  /// Desktop defaults to OFF so mouse users can immediately test ink strokes.
  final bool defaultPalmRejection;

  final double headerHeight;
  final double iconButtonSize;
  final double splitDividerHitWidth;
  final bool showKeyboardHints;

  /// Desktop reveals secondary actions on pointer hover; tablets must never hide
  /// critical controls behind hover states.
  final bool relyOnHover;

  static const desktop = RoseDeviceProfile(
    isTouchTablet: false,
    defaultPalmRejection: false,
    headerHeight: 44.0,
    iconButtonSize: 30.0,
    splitDividerHitWidth: 10.0,
    showKeyboardHints: true,
    relyOnHover: true,
  );

  static const tablet = RoseDeviceProfile(
    isTouchTablet: true,
    defaultPalmRejection: true,
    headerHeight: 52.0,
    iconButtonSize: 38.0,
    splitDividerHitWidth: 20.0,
    showKeyboardHints: false,
    relyOnHover: false,
  );

  static RoseDeviceProfile current() {
    if (Platform.isAndroid || Platform.isIOS) {
      return tablet;
    }
    return desktop;
  }

  String tooltip(String label, [String? shortcut]) {
    if (showKeyboardHints && shortcut != null && shortcut.isNotEmpty) {
      return '$label ($shortcut)';
    }
    return label;
  }
}
