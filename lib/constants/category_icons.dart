import 'package:flutter/material.dart';

/// Icon for a document category, shared by Files and the portfolio screens.
IconData categoryIcon(String key) {
  switch (key) {
    case 'cv':
    case 'curriculum-vitae':
      return Icons.badge_outlined;
    case 'scholastic-record':
    case 'scholastic':
      return Icons.school_outlined;
    case 'certificates':
      return Icons.workspace_premium_outlined;
    case 'accomplishments':
      return Icons.emoji_events_outlined;
    case 'other-achievements':
      return Icons.star_outline_rounded;
    case 'college-report':
      return Icons.assignment_outlined;
    case 'creative-title':
    case 'creative-titles':
      return Icons.bookmarks_outlined;
    default:
      return Icons.folder_outlined;
  }
}
