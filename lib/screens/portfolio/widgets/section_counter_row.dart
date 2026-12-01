// LOCATION: lib/screens/portfolio/widgets/section_counter_row.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../constants/app_colors.dart';
import '../../../constants/category_icons.dart';

/// Single row in the "Sections Included" list on the Portfolio Summary screen.
/// Left: section name. Right: item count (bold if > 0).
class SectionCounterRow extends StatelessWidget {
  const SectionCounterRow({
    super.key,
    required this.name,
    required this.count,
    this.isLast = false,
  });

  final String name;
  final int count;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final empty = count == 0;
    return Column(
      children: [
        Opacity(
          opacity: empty ? 0.6 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: empty ? AppColors.background : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    categoryIcon(_iconKey),
                    size: 17,
                    color: empty ? AppColors.textMuted : AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    name,
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minWidth: 28),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: empty ? AppColors.background : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    count.toString(),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: empty ? AppColors.textMuted : AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!isLast)
          const Divider(
            height: 1,
            indent: 60,
            endIndent: 16,
            color: AppColors.divider,
          ),
      ],
    );
  }

  /// Picks an icon from the section name, since sections can be renamed.
  String get _iconKey {
    final lower = name.toLowerCase();
    if (lower.contains('creative')) return 'creative-title';
    if (lower.contains('curriculum') || lower.contains('resume')) {
      return 'curriculum-vitae';
    }
    if (lower.contains('tor') ||
        lower.contains('transcript') ||
        lower.contains('scholastic')) {
      return 'scholastic-record';
    }
    if (lower.contains('certificate')) return 'certificates';
    if (lower.contains('accomplishment')) return 'accomplishments';
    if (lower.contains('achievement')) return 'other-achievements';
    if (lower.contains('college report')) return 'college-report';
    return '';
  }
}
