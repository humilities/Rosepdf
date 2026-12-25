import 'package:material_ui/material_ui.dart';

import 'core/window_chrome.dart';
import 'features/library/library_home_page.dart';
import 'theme/paper_presets.dart';
import 'theme/prussian_blossom_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RosePdfApp());
}

class RosePdfApp extends StatefulWidget {
  const RosePdfApp({super.key});

  @override
  State<RosePdfApp> createState() => _RosePdfAppState();
}

class _RosePdfAppState extends State<RosePdfApp> {
  bool _isDark = false;
  PaperTintPreset _paperPreset = PaperTintPreset.ricePaper;

  @override
  void initState() {
    super.initState();
    WindowChrome.syncTheme(PrussianBlossomPalette.light);
  }

  void _toggleDark() {
    setState(() {
      _isDark = !_isDark;
      if (_isDark && !_paperPreset.isDark) {
        _paperPreset = PaperTintPreset.nightCyanotype;
      } else if (!_isDark && _paperPreset.isDark) {
        _paperPreset = PaperTintPreset.ricePaper;
      }
    });
    WindowChrome.syncTheme(
      _isDark ? PrussianBlossomPalette.dark : PrussianBlossomPalette.light,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RosePDF',
      debugShowCheckedModeBanner: false,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      theme: PrussianBlossomTheme.build(PrussianBlossomPalette.light),
      darkTheme: PrussianBlossomTheme.build(PrussianBlossomPalette.dark),
      home: LibraryHomePage(
        isDark: _isDark,
        onToggleDark: _toggleDark,
        paperPreset: _paperPreset,
        onPaperPresetChanged: (p) => setState(() => _paperPreset = p),
      ),
    );
  }
}
