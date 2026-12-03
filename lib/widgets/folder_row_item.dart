import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';
import 'motion.dart';

/// Tappable folder row used in the Files screen.
///
/// When [isGrouped] is true, renders seamlessly inside a parent category section
/// card without redundant nested cards, borders, shadows, or bottom margins.
class FolderRowItem extends StatelessWidget {
  const FolderRowItem({
    super.key,
    required this.name,
    required this.count,
    required this.onTap,
    this.onDelete,
    this.isGrouped = false,
  });

  final String name;
  final int count;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final bool isGrouped;

  @override
  Widget build(BuildContext context) {
    final isEmpty = count == 0;
    final rowContent = Padding(
      padding: EdgeInsets.symmetric(
        vertical: 10,
        horizontal: isGrouped ? 14 : 14,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: isEmpty ? AppColors.background : AppColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isEmpty ? Icons.folder_open_rounded : Icons.folder_rounded,
              color: isEmpty ? AppColors.textMuted : AppColors.primary,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              style: GoogleFonts.poppins(
                fontSize: 13.5,
                fontWeight: isEmpty ? FontWeight.w500 : FontWeight.w600,
                color: isEmpty
                    ? AppColors.textSecondary
                    : AppColors.textPrimary,
              ),
            ),
          ),
          if (isEmpty)
            Text(
              'Empty',
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                count.toString(),
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          const SizedBox(width: 6),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete folder',
              icon: Icon(Icons.close, size: 18, color: AppColors.textMuted),
              onPressed: onDelete,
            )
          else
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textMuted,
            ),
        ],
      ),
    );

    if (isGrouped) {
      return Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: rowContent),
      );
    }

    return PressableScale(
      scale: 0.98,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: rowContent,
          ),
        ),
      ),
    );
  }
}
