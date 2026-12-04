import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_theme.dart';
import '../../constants/category_icons.dart';
import '../../services/document_models.dart';
import '../../services/document_scope.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/folder_row_item.dart';
import '../../widgets/motion.dart';
import '../../widgets/navy_header_page.dart';
import '../../widgets/search_bar_field.dart';
import 'add_file_screen.dart';
import 'view_files_screen.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    this.initialCategoryKey,
    this.initialFolderKey,
  });
  final String? initialCategoryKey;
  final String? initialFolderKey;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  bool _loadRequested = false;
  final Set<String> _collapsed = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadRequested) return;
    _loadRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    try {
      await DocumentScope.of(context).load(force: force);
    } catch (_) {
      // The service exposes the safe API error in this screen's error state.
    }
  }

  List<DocumentCategory> _filtered(List<DocumentCategory> categories) {
    if (_query.trim().isEmpty) return categories;
    final query = _query.toLowerCase();
    return categories
        .map(
          (category) => DocumentCategory(
            key: category.key,
            name: category.name,
            folders: category.folders
                .where((folder) => folder.name.toLowerCase().contains(query))
                .toList(growable: false),
          ),
        )
        .where(
          (category) =>
              category.folders.isNotEmpty ||
              category.name.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  void _openFolder(
    DocumentCategory category,
    DocumentFolder folder,
    BuildContext from,
  ) {
    Navigator.push(
      context,
      AppRoute.grow<void>(
        from: from,
        radius: 12,
        ViewFilesScreen(
          categoryKey: category.key,
          categoryName: category.name,
          folderKey: folder.key,
          folderName: folder.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = DocumentScope.of(context);
    final categoryKey = widget.initialCategoryKey;
    if (categoryKey != null || widget.initialFolderKey != null) {
      final matches = service.categories.where(
        (item) => item.key == categoryKey,
      );
      return ViewFilesScreen(
        categoryKey: categoryKey,
        folderKey: widget.initialFolderKey,
        categoryName: categoryKey == null
            ? 'Creative Titles'
            : matches.isEmpty
            ? 'Files'
            : matches.first.name,
      );
    }
    final categories = _filtered(service.categories);
    final totalFiles = service.summary.totalCount;
    final categoryCount = service.categories.length;
    final subtitle = service.categories.isEmpty
        ? 'Your documents, by category'
        : '$totalFiles ${totalFiles == 1 ? 'file' : 'files'} in '
              '$categoryCount ${categoryCount == 1 ? 'category' : 'categories'}';
    final isLoading = service.isLoading && service.categories.isEmpty;
    final hasError = service.errorMessage != null && service.categories.isEmpty;

    return NavyHeaderPage(
      tabIndex: 1,
      title: 'Files',
      subtitle: subtitle,
      pinned: service.categories.isEmpty
          ? null
          : SearchBarField(
              controller: _searchController,
              hintText: 'Search folders...',
              flat: true,
              onChanged: (value) => setState(() => _query = value),
            ),
      collapsePinned: true,
      onRefresh: () => _load(force: true),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        100 + MediaQuery.paddingOf(context).bottom,
      ),
      fullBody: isLoading
          ? const FilesScreenSkeleton()
          : hasError
          ? _LoadError(
              message: service.errorMessage!,
              onRetry: () => _load(force: true),
            )
          : null,
      child: service.categories.isEmpty
          ? SizedBox(
              height: (MediaQuery.sizeOf(context).height - 360).clamp(
                320.0,
                double.infinity,
              ),
              child: AppEmptyState(
                title: 'No files yet',
                description:
                    'Upload and organize your academic records, certificates, and portfolio documents here.',
                actionLabel: 'Add File',
                actionIcon: Icons.add_rounded,
                onAction: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddFileScreen()),
                ),
                footnote: 'Supports PDF, JPG, and PNG files.',
              ),
            )
          : categories.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(top: 24),
              child: AppEmptyState(
                title: 'No matching folders',
                description:
                    'No folders found matching "$_query". Try a different search term.',
                icon: Icons.search_off_rounded,
                actionLabel: 'Clear Search',
                actionIcon: Icons.clear_rounded,
                onAction: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, category) in categories.indexed)
                  FadeSlideIn(
                    delay: Duration(milliseconds: 40 * index.clamp(0, 6)),
                    child: _CategorySection(
                      category: category,
                      fileCount: service.summary.categoryCount(category.key),
                      forceExpanded: _query.trim().isNotEmpty,
                      expanded: !_collapsed.contains(category.key),
                      onToggle: () => setState(() {
                        if (!_collapsed.remove(category.key)) {
                          _collapsed.add(category.key);
                        }
                      }),
                      countForFolder: (folder) =>
                          service.summary.folderCount(category.key, folder.key),
                      onFolderTap: (folder, from) =>
                          _openFolder(category, folder, from),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.category,
    required this.fileCount,
    required this.expanded,
    required this.forceExpanded,
    required this.onToggle,
    required this.countForFolder,
    required this.onFolderTap,
  });

  final DocumentCategory category;
  final int fileCount;
  final bool expanded;
  final bool forceExpanded;
  final VoidCallback onToggle;
  final int Function(DocumentFolder folder) countForFolder;

  /// Opens a folder; `from` is the tapped row, which grows into the page.
  final void Function(DocumentFolder folder, BuildContext from) onFolderTap;

  @override
  Widget build(BuildContext context) {
    final open = expanded || forceExpanded;
    final folderCount = category.folders.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: AppTheme.card(radius: 16),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: forceExpanded ? null : onToggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.primaryFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          categoryIcon(category.key),
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              category.name,
                              style: GoogleFonts.poppins(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              '$folderCount ${folderCount == 1 ? 'folder' : 'folders'}',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: fileCount == 0
                              ? AppColors.background
                              : AppColors.goldSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '$fileCount ${fileCount == 1 ? 'file' : 'files'}',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: fileCount == 0
                                ? AppColors.textMuted
                                : AppColors.goldText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: Motion.fast,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: forceExpanded
                              ? AppColors.cardBorder
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Motion.enter,
                alignment: Alignment.topCenter,
                child: !open
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(height: 1, color: AppColors.divider),
                          if (category.folders.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: AppEmptyState(
                                isCompact: true,
                                title: 'No folders in this category',
                                description: '',
                                icon: Icons.folder_open_rounded,
                              ),
                            )
                          else
                            for (final (index, folder)
                                in category.folders.indexed) ...[
                              Builder(
                                builder: (rowContext) => FolderRowItem(
                                  name: folder.name,
                                  count: countForFolder(folder),
                                  onTap: () => onFolderTap(folder, rowContext),
                                  isGrouped: true,
                                ),
                              ),
                              if (index < category.folders.length - 1)
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  indent: 60,
                                  endIndent: 14,
                                  color: AppColors.divider,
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
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppEmptyState(
          title: 'Unable to load files',
          description: message,
          icon: Icons.cloud_off_outlined,
          actionLabel: 'Try Again',
          actionIcon: Icons.refresh_rounded,
          onAction: onRetry,
        ),
      ),
    );
  }
}
