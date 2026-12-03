import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';
import '../constants/app_theme.dart';
import 'motion.dart';

class FileListItem extends StatelessWidget {
  const FileListItem({
    super.key,
    required this.fileName,
    required this.fileType,
    required this.year,
    required this.onTap,
    this.title,
    this.meta,
    this.thumbnail,
    this.onDelete,
    this.onRename,
    this.onMove,
    this.highlight,
  });

  final String fileName;
  final String fileType;
  final String year;
  final VoidCallback onTap;

  /// Title the student gave the file. Shown above the file name.
  final String? title;

  /// Details line, such as "Seminars · Sep 14, 2026 · 240 KB".
  final String? meta;
  final Widget? thumbnail;
  final VoidCallback? onDelete;
  final VoidCallback? onRename;

  /// Moves the file to another folder. Hidden when null.
  final VoidCallback? onMove;

  /// Search text to mark in the title and file name.
  final String? highlight;

  /// [text] with every match of [highlight] marked with a soft gold
  /// background, so search results show why they matched.
  Widget _marked(
    String text, {
    required TextStyle style,
    required int maxLines,
  }) {
    final query = highlight?.trim().toLowerCase() ?? '';
    if (query.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final at = lower.indexOf(query, start);
      if (at < 0) break;
      if (at > start) spans.add(TextSpan(text: text.substring(start, at)));
      spans.add(
        TextSpan(
          text: text.substring(at, at + query.length),
          style: TextStyle(
            backgroundColor: AppColors.gold.withValues(alpha: 0.35),
            color: AppColors.textPrimary,
          ),
        ),
      );
      start = at + query.length;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  IconData get _icon {
    final l = fileName.toLowerCase();
    if (l.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (l.endsWith('.png') || l.endsWith('.jpg') || l.endsWith('.jpeg')) {
      return Icons.image_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  String get _typeLabel {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return fileType.toUpperCase();
    return fileName.substring(dot + 1).toUpperCase();
  }

  Color get _iconColor {
    final l = fileName.toLowerCase();
    if (l.endsWith('.pdf')) return AppColors.danger;
    if (l.endsWith('.png') || l.endsWith('.jpg') || l.endsWith('.jpeg')) {
      return AppColors.secondary;
    }
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    final heading = title?.trim();
    final showTitle = heading != null && heading.isNotEmpty;
    return PressableScale(
      scale: 0.98,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
          decoration: AppTheme.card(radius: 16),
          child: Row(
            children: [
              _buildThumb(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showTitle)
                      _marked(
                        heading,
                        maxLines: 2,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                          height: 1.3,
                        ),
                      ),
                    _marked(
                      fileName,
                      maxLines: showTitle ? 1 : 2,
                      style: showTitle
                          ? GoogleFonts.poppins(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            )
                          : GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta ?? '$fileType • $year',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert,
                  color: AppColors.textMuted,
                  size: 20,
                ),
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                itemBuilder: (_) => [
                  if (onRename != null)
                    PopupMenuItem(
                      value: 'rename',
                      child: Row(
                        children: [
                          Icon(
                            Icons.edit_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Rename',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onMove != null)
                    PopupMenuItem(
                      value: 'move',
                      child: Row(
                        children: [
                          Icon(
                            Icons.drive_file_move_outline,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Move to folder',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onDelete != null)
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Delete',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onSelected: (v) {
                  if (v == 'delete') onDelete?.call();
                  if (v == 'rename') onRename?.call();
                  if (v == 'move') onMove?.call();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Small page-shaped tile with the file type, or the image itself.
  Widget _buildThumb() {
    return Container(
      width: 42,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: thumbnail != null
          ? thumbnail!
          : Column(
              children: [
                Expanded(
                  child: Center(
                    child: Icon(_icon, color: _iconColor, size: 20),
                  ),
                ),
                Container(
                  width: double.infinity,
                  color: _iconColor,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _typeLabel,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: GoogleFonts.poppins(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      // Dark mode's file colors are light, so the label
                      // turns dark to stay readable.
                      color: AppColors.isDark
                          ? AppColors.background
                          : Colors.white,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
