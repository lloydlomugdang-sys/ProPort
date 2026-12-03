import 'package:flutter/material.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_text_styles.dart';
import '../../../services/document_models.dart';
import '../../../widgets/motion.dart';

/// A folder the student picked in [showMoveToFolderSheet].
typedef FolderChoice = ({DocumentCategory category, DocumentFolder folder});

/// Lists every folder, grouped by category, so a file saved in the wrong
/// place can be moved. The file's current folder is shown but cannot be
/// picked. Returns null when the sheet is dismissed.
Future<FolderChoice?> showMoveToFolderSheet({
  required BuildContext context,
  required DocumentRecord document,
  required List<DocumentCategory> categories,
}) {
  // The College Report is a questionnaire, not a folder of files.
  final groups = categories
      .where((c) => c.key != 'college-report' && c.folders.isNotEmpty)
      .toList(growable: false);
  return showModalBottomSheet<FolderChoice>(
    sheetAnimationStyle: Motion.sheetStyle,
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Move to folder', style: AppTextStyles.h3),
                  const SizedBox(height: 2),
                  Text(
                    document.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.divider),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  for (final category in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                      child: Text(
                        category.name,
                        style: AppTextStyles.labelMedium.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    for (final folder in category.folders)
                      _FolderTile(
                        folder: folder,
                        current:
                            category.key == document.categoryKey &&
                            folder.key == document.folderKey,
                        onTap: () => Navigator.pop(sheetContext, (
                          category: category,
                          folder: folder,
                        )),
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
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    required this.folder,
    required this.current,
    required this.onTap,
  });

  final DocumentFolder folder;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final creativeTitle = folder.key == 'creative-title';
    return ListTile(
      key: Key('move-target-${folder.key}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(
        current ? Icons.folder_rounded : Icons.folder_outlined,
        color: AppColors.primary,
        size: 22,
      ),
      title: Text(
        folder.name,
        style: AppTextStyles.bodyMedium.copyWith(
          color: AppColors.textPrimary,
          fontWeight: current ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: current
          ? Text('Current folder', style: AppTextStyles.bodySmall)
          : creativeTitle
          ? Text('One single-page file only', style: AppTextStyles.bodySmall)
          : null,
      trailing: current
          ? Icon(Icons.check_rounded, color: AppColors.primary)
          : null,
      onTap: current ? null : onTap,
    );
  }
}
