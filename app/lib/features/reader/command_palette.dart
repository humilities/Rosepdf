import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';

class PaletteAction {
  const PaletteAction({
    required this.icon,
    required this.title,
    this.shortcut,
    this.keywords = '',
    required this.onExecute,
  });

  final IconData icon;
  final String title;
  final String? shortcut;
  final String keywords;
  final VoidCallback onExecute;
}

/// Spotlight / macOS Tahoe-style frosted Command Palette (`Ctrl+K`).
/// Typing a number directly offers "跳转到第 N 页".
class RoseCommandPalette extends StatefulWidget {
  const RoseCommandPalette({
    super.key,
    required this.actions,
    required this.totalPages,
    required this.onJumpToPage,
  });

  final List<PaletteAction> actions;
  final int totalPages;
  final ValueChanged<int> onJumpToPage;

  static Future<void> show(
    BuildContext context, {
    required List<PaletteAction> actions,
    required int totalPages,
    required ValueChanged<int> onJumpToPage,
  }) {
    MacMotion.hapticImpact();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '命令面板',
      barrierColor: Colors.black.withValues(alpha: 0.20),
      transitionDuration: MacMotion.standard,
      pageBuilder: (_, _, _) => Align(
        alignment: const Alignment(0, -0.28),
        child: Material(
          color: Colors.transparent,
          child: RoseCommandPalette(
            actions: actions,
            totalPages: totalPages,
            onJumpToPage: onJumpToPage,
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: MacMotion.springSettle,
          reverseCurve: MacMotion.exit,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<RoseCommandPalette> createState() => _RoseCommandPaletteState();
}

class _RoseCommandPaletteState extends State<RoseCommandPalette> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';
  int _selectedIdx = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<PaletteAction> _filteredActions() {
    final q = _query.trim().toLowerCase();
    final results = <PaletteAction>[];

    // Direct page jump when typing a number (or `p 12` / `p12`)
    final pageMatch = RegExp(r'^p?\s*(\d+)$').firstMatch(q);
    if (pageMatch != null) {
      final pageNum = int.tryParse(pageMatch.group(1)!);
      if (pageNum != null &&
          pageNum >= 1 &&
          (widget.totalPages == 0 || pageNum <= widget.totalPages)) {
        results.add(
          PaletteAction(
            icon: Icons.subdirectory_arrow_right_rounded,
            title: '跳转到第 $pageNum 页',
            shortcut: 'Enter',
            onExecute: () => widget.onJumpToPage(pageNum),
          ),
        );
      }
    }

    for (final action in widget.actions) {
      if (q.isEmpty ||
          action.title.toLowerCase().contains(q) ||
          action.keywords.toLowerCase().contains(q)) {
        results.add(action);
      }
    }
    return results;
  }

  void _runAction(PaletteAction action) {
    Navigator.of(context).pop();
    MacMotion.hapticTick();
    action.onExecute();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final items = _filteredActions();
    final safeSelected = items.isEmpty
        ? 0
        : _selectedIdx.clamp(0, items.length - 1);

    return KeyboardListener(
      focusNode: FocusNode(),
      onKeyEvent: (event) {
        if (event is! KeyDownEvent) return;
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            items.isNotEmpty) {
          setState(() => _selectedIdx = (safeSelected + 1) % items.length);
        } else if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            items.isNotEmpty) {
          setState(
            () => _selectedIdx =
                (safeSelected - 1 + items.length) % items.length,
          );
        } else if (event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
        }
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
        child: MacFrostedSurface(
          borderRadius: BorderRadius.circular(24),
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Soft tonal search well — zero straight Divider line
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.foreground.withValues(
                    alpha: p.isDark ? 0.08 : 0.055,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: p.mutedForeground,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        onChanged: (v) => setState(() {
                          _query = v;
                          _selectedIdx = 0;
                        }),
                        onSubmitted: (_) {
                          if (items.isNotEmpty) _runAction(items[safeSelected]);
                        },
                        style: Theme.of(context).textTheme.bodyMedium,
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '输入命令或页码（如 12）...',
                          hintStyle: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardStrong.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'ESC',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(fontSize: 10, color: p.mutedForeground),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          '没有匹配的命令',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        itemCount: items.length,
                        itemBuilder: (_, idx) {
                          final item = items[idx];
                          final selected = idx == safeSelected;
                          return MouseRegion(
                            onEnter: (_) => setState(() => _selectedIdx = idx),
                            child: GestureDetector(
                              onTap: () => _runAction(item),
                              child: AnimatedContainer(
                                duration: MacMotion.micro,
                                curve: MacMotion.spring,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? p.primary.withValues(
                                          alpha: p.isDark ? 0.20 : 0.11,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 17,
                                      color: selected
                                          ? p.primary
                                          : p.mutedForeground,
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              fontSize: 13.5,
                                              fontWeight: selected
                                                  ? FontWeight.w500
                                                  : FontWeight.w400,
                                            ),
                                      ),
                                    ),
                                    if (item.shortcut != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.foreground.withValues(
                                            alpha: 0.06,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          item.shortcut!,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                fontSize: 10.5,
                                                color: p.mutedForeground,
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
