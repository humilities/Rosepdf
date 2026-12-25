import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../theme/prussian_blossom_theme.dart';
import '../../widgets/mac_motion.dart';
import 'annotation_model.dart';

/// Collapsible right-hand macOS Notes, Highlights & Formula Clips drawer.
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
  });

  final List<RoseAnnotation> annotations;
  final String? clipsBaseDir;
  final ValueChanged<int> onJumpToPage;
  final ValueChanged<RoseAnnotation> onEditComment;
  final ValueChanged<RoseAnnotation> onDeleteAnnotation;
  final VoidCallback onCopyObsidianMarkdown;
  final VoidCallback onExportObsidianFile;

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
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          child: Row(
            children: [
              Text(
                '摘录与批注',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (annotations.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '${annotations.length}',
                  style: textTheme.labelMedium?.copyWith(
                    color: p.mutedForeground,
                    fontSize: 11.5,
                  ),
                ),
              ],
              const Spacer(),
              MacIconButton(
                icon: Icons.copy_all_rounded,
                tooltip: '复制 Obsidian Markdown',
                size: 26,
                iconSize: 15,
                onPressed: onCopyObsidianMarkdown,
              ),
              MacIconButton(
                icon: Icons.save_alt_rounded,
                tooltip: '导出 Obsidian .md 笔记',
                size: 26,
                iconSize: 15,
                onPressed: onExportObsidianFile,
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: annotations.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.format_quote_rounded,
                          size: 26,
                          color: p.mutedForeground.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '划选文字或框选公式即可摘录',
                          style: textTheme.bodySmall?.copyWith(
                            color: p.foreground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '支持 5 色语义标签、公式截图与 Obsidian 回链导出',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(10),
                  itemCount: annotations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final annot = annotations[idx];
                    final accent = annot.color.inkFor(brightness);
                    final clipFile = _resolveClipFile(annot.imageRelPath);
                    final isClip = annot.kind == RoseAnnotationKind.areaClip;

                    return InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () {
                        MacMotion.hapticTick();
                        onJumpToPage(annot.page);
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                        decoration: BoxDecoration(
                          color: p.background.withValues(
                            alpha: p.isDark ? 0.65 : 0.72,
                          ),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: p.border, width: 0.8),
                        ),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                width: 3,
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (isClip) ...[
                                          Icon(
                                            Icons.crop_free_rounded,
                                            size: 12,
                                            color: accent,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          isClip ? '公式/图表' : annot.color.label,
                                          style: textTheme.bodySmall?.copyWith(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'p.${annot.page}',
                                          style: textTheme.labelMedium
                                              ?.copyWith(
                                                fontSize: 11,
                                                color: p.mutedForeground,
                                              ),
                                        ),
                                        const Spacer(),
                                        MacIconButton(
                                          icon: Icons.edit_note_rounded,
                                          tooltip: '编辑批注',
                                          size: 22,
                                          iconSize: 14,
                                          onPressed: () =>
                                              onEditComment(annot),
                                        ),
                                        MacIconButton(
                                          icon: Icons.close_rounded,
                                          tooltip: '删除',
                                          size: 22,
                                          iconSize: 13,
                                          onPressed: () =>
                                              onDeleteAnnotation(annot),
                                        ),
                                      ],
                                    ),
                                    if (clipFile != null) ...[
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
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
                                      const SizedBox(height: 4),
                                      Text(
                                        annot.quotedText!,
                                        maxLines: 4,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: p.foreground,
                                          height: 1.45,
                                        ),
                                      ),
                                    ],
                                    if (annot.comment != null &&
                                        annot.comment!.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.sidebar.withValues(
                                            alpha: 0.7,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(6),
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
                            ],
                          ),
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
