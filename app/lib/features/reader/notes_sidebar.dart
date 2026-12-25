import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import 'annotation_model.dart';

/// Floating macOS Tahoe Notes, Highlights & Formula Clips sheet content.
/// Zero straight divider lines — relies on soft tonal cards & breathing space.
class ReaderNotesSidebar extends StatelessWidget {
  const ReaderNotesSidebar({
    super.key,
    required this.annotations,
    this.clipsBaseDir,
    required this.onJumpToPage,
    required this.onEditComment,
    required this.onDeleteAnnotation,
    required this.onCopyObsidianMarkdown,
    required this.onExportObsidianFile,
    this.onAskAiAboutAnnotation,
    this.onClose,
  });

  final List<RoseAnnotation> annotations;
  final String? clipsBaseDir;
  final ValueChanged<int> onJumpToPage;
  final ValueChanged<RoseAnnotation> onEditComment;
  final ValueChanged<RoseAnnotation> onDeleteAnnotation;
  final VoidCallback onCopyObsidianMarkdown;
  final VoidCallback onExportObsidianFile;
  final ValueChanged<RoseAnnotation>? onAskAiAboutAnnotation;
  final VoidCallback? onClose;

  File? _resolveClipFile(String? relPath) {
    if (relPath == null || relPath.isEmpty || clipsBaseDir == null) return null;
    final normalized = relPath.replaceAll('/', Platform.pathSeparator);
    final file = File('$clipsBaseDir${Platform.pathSeparator}$normalized');
    return file.existsSync() ? file : null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.rose;
    final brightness = Theme.of(context).brightness;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Row(
            children: [
              Text(
                '摘录与批注',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (annotations.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: p.isDark ? 0.20 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${annotations.length}',
                    style: textTheme.labelMedium?.copyWith(
                      color: p.primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              MacTonalGroup(
                padding: const EdgeInsets.all(2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MacIconButton(
                      icon: Icons.copy_all_rounded,
                      tooltip: '复制 Obsidian Markdown',
                      size: 28,
                      iconSize: 15,
                      circular: true,
                      onPressed: onCopyObsidianMarkdown,
                    ),
                    MacIconButton(
                      icon: Icons.save_alt_rounded,
                      tooltip: '导出 Obsidian .md 笔记',
                      size: 28,
                      iconSize: 15,
                      circular: true,
                      onPressed: onExportObsidianFile,
                    ),
                  ],
                ),
              ),
              if (onClose != null) ...[
                const SizedBox(width: 4),
                MacIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '收起批注',
                  size: 28,
                  iconSize: 15,
                  circular: true,
                  onPressed: onClose,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: annotations.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(26),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: p.foreground.withValues(
                              alpha: p.isDark ? 0.08 : 0.055,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.format_quote_rounded,
                            size: 22,
                            color: p.mutedForeground.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '划选文字或框选公式即可摘录',
                          style: textTheme.bodySmall?.copyWith(
                            color: p.foreground,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '支持 5 色语义标签、3x 公式截图与 Obsidian 回链导出',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: annotations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final annot = annotations[idx];
                    final accent = annot.color.inkFor(brightness);
                    final clipFile = _resolveClipFile(annot.imageRelPath);
                    final isClip = annot.kind == RoseAnnotationKind.areaClip;

                    return GestureDetector(
                      onTap: () {
                        MacMotion.hapticTick();
                        onJumpToPage(annot.page);
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 10, 11),
                        decoration: BoxDecoration(
                          color: p.cardStrong.withValues(
                            alpha: p.isDark ? 0.56 : 0.78,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: p.isDark
                                  ? const Color(0x28000000)
                                  : const Color(0x0A102A43),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: p.isDark ? 0.20 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isClip) ...[
                                        Icon(
                                          Icons.crop_free_rounded,
                                          size: 11,
                                          color: accent,
                                        ),
                                        const SizedBox(width: 4),
                                      ] else ...[
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: accent,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                      ],
                                      Text(
                                        isClip ? '公式/图表' : annot.color.label,
                                        style: textTheme.bodySmall?.copyWith(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  'p.${annot.page}',
                                  style: textTheme.labelMedium?.copyWith(
                                    fontSize: 11,
                                    color: p.mutedForeground,
                                  ),
                                ),
                                const Spacer(),
                                if (onAskAiAboutAnnotation != null)
                                  MacIconButton(
                                    icon: Icons.auto_awesome_rounded,
                                    tooltip: 'AI 伴读解读',
                                    size: 26,
                                    iconSize: 14,
                                    circular: true,
                                    onPressed: () =>
                                        onAskAiAboutAnnotation!(annot),
                                  ),
                                MacIconButton(
                                  icon: Icons.edit_note_rounded,
                                  tooltip: '编辑批注',
                                  size: 26,
                                  iconSize: 15,
                                  circular: true,
                                  onPressed: () => onEditComment(annot),
                                ),
                                MacIconButton(
                                  icon: Icons.close_rounded,
                                  tooltip: '删除',
                                  size: 26,
                                  iconSize: 14,
                                  circular: true,
                                  onPressed: () => onDeleteAnnotation(annot),
                                ),
                              ],
                            ),
                            if (clipFile != null) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(11),
                                child: Container(
                                  color: const Color(0xFFFAF8F3),
                                  constraints: const BoxConstraints(
                                    maxHeight: 150,
                                  ),
                                  width: double.infinity,
                                  child: Image.file(
                                    clipFile,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ],
                            if (annot.quotedText != null &&
                                annot.quotedText!.isNotEmpty) ...[
                              const SizedBox(height: 7),
                              Text(
                                annot.quotedText!,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: p.foreground,
                                  height: 1.5,
                                ),
                              ),
                            ],
                            if (annot.comment != null &&
                                annot.comment!.isNotEmpty) ...[
                              const SizedBox(height: 7),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: p.foreground.withValues(
                                    alpha: p.isDark ? 0.08 : 0.05,
                                  ),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Text(
                                  annot.comment!,
                                  style: textTheme.bodySmall?.copyWith(
                                    fontSize: 12,
                                    fontStyle: FontStyle.italic,
                                    color: p.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
