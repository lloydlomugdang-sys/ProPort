import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../services/api_client.dart';
import '../../services/college_report_scope.dart';
import '../../services/college_report_service.dart';
import '../../services/document_models.dart';
import '../../services/document_scope.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/file_list_item.dart';
import '../../widgets/filter_chip_bar.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/animated_rows.dart';
import '../../widgets/motion.dart';
import '../../utils/display_format.dart';
import '../../widgets/search_bar_field.dart';
import '../../widgets/document_image_preview.dart';
import 'document_ocr_screen.dart';
import 'document_pdf_screen.dart';
import 'college_report_screen.dart';
import 'widgets/move_to_folder_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../utils/haptics.dart';

class ViewFilesScreen extends StatefulWidget {
  const ViewFilesScreen({
    super.key,
    required this.categoryKey,
    required this.categoryName,
    this.folderKey,
    this.folderName,
  });

  final String? categoryKey;
  final String categoryName;
  final String? folderKey;
  final String? folderName;

  /// Preview switch for sticky month headers (idea 14).
  @visibleForTesting
  static bool debugGroupByMonth = false;

  @override
  State<ViewFilesScreen> createState() => _ViewFilesScreenState();
}

class _ViewFilesScreenState extends State<ViewFilesScreen> {
  // Each file plays its entrance once, so scrolling back doesn't replay it.
  final _entrances = EntranceMemory();
  static const _filterOptions = ['All', 'Images', 'PDFs'];

  /// Per row: whether the current swipe is past the point where it acts.
  final Map<String, ValueNotifier<bool>> _swipeReached = {};
  final _searchController = TextEditingController();
  String _query = '';
  final Set<String> _swipedAway = {};
  String _filter = 'All';
  bool _loadRequested = false;
  final Set<String> _deleting = {};
  final Set<String> _moving = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.categoryKey == 'college-report') {
      final report = CollegeReportScope.of(context);
      if (!report.loaded && !report.isLoading && report.errorMessage == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) report.load();
        });
      }
      return;
    }
    if (_loadRequested) return;
    _loadRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await DocumentScope.of(context).load();
      } catch (_) {
        // The service exposes a safe error and keeps any previously loaded list.
      }
    });
  }

  // Files deleted in the last few seconds: hidden right away, removed on
  // the server when the Undo window closes.
  final Map<String, ({Timer timer, Future<void> Function() commit})>
  _pendingDeletes = {};

  @override
  void dispose() {
    _searchController.dispose();
    for (final n in _swipeReached.values) {
      n.dispose();
    }
    // Leaving the screen ends the Undo window: finish those deletes now.
    for (final pending in _pendingDeletes.values) {
      pending.timer.cancel();
      unawaited(pending.commit());
    }
    super.dispose();
  }

  List<DocumentRecord> _visibleFiles(List<DocumentRecord> documents) {
    return documents
        .where((document) {
          if (_pendingDeletes.containsKey(document.id)) return false;
          if ((widget.categoryKey != null &&
                  document.categoryKey != widget.categoryKey) ||
              (widget.folderKey != null &&
                  document.folderKey != widget.folderKey)) {
            return false;
          }
          if (_filter == 'Images' && document.fileKind != 'image') return false;
          if (_filter == 'PDFs' && document.fileKind != 'pdf') return false;
          final query = _query.trim().toLowerCase();
          return query.isEmpty ||
              document.title.toLowerCase().contains(query) ||
              document.originalFileName.toLowerCase().contains(query) ||
              document.fileTypeLabel.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  /// Deletes with an Undo bar instead of a confirmation dialog: the file
  /// disappears right away and is removed on the server after 5 seconds,
  /// unless the student taps Undo.
  void _deleteWithUndo(DocumentRecord document) {
    AppHaptics.destructive();
    final service = DocumentScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    Future<void> commit() async {
      _pendingDeletes.remove(document.id);
      try {
        await service.delete(document.id);
      } catch (error) {
        if (mounted) setState(() {});
        messenger.showSnackBar(
          AppToast.build(
            message: error is ApiException
                ? error.message
                : 'Unable to delete the file. Please try again.',
            kind: AppToastKind.error,
          ),
        );
      }
    }

    setState(() {
      _pendingDeletes[document.id] = (
        timer: Timer(const Duration(seconds: 5), commit),
        commit: commit,
      );
    });
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppToast.build(
          message: 'Deleted “${document.originalFileName}”.',
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              final pending = _pendingDeletes.remove(document.id);
              pending?.timer.cancel();
              if (mounted) setState(() {});
            },
          ),
        ),
      );
  }

  Future<void> _moveFile(DocumentRecord document) async {
    final service = DocumentScope.of(context);
    final choice = await showMoveToFolderSheet(
      context: context,
      document: document,
      categories: service.categories,
    );
    if (choice == null || !mounted) return;
    final target = '${choice.category.name} › ${choice.folder.name}';

    // The portfolio uses a Creative Title as the section's one cover page,
    // so export fails when the folder holds more than one page.
    if (choice.folder.key == 'creative-title') {
      final occupied = service.documents.any(
        (d) =>
            d.id != document.id &&
            d.categoryKey == choice.category.key &&
            d.folderKey == 'creative-title',
      );
      if (occupied || document.pageCount > 1) {
        _showSnack(
          occupied
              ? '$target already has a file. A Creative Title must be one single-page file, so move that file out first.'
              : 'A Creative Title must be one page, and this file has ${document.pageCount} pages.',
          isError: true,
        );
        return;
      }
    }

    setState(() => _moving.add(document.id));
    try {
      await service.updateDocumentMetadata(
        document.id,
        categoryKey: choice.category.key,
        folderKey: choice.folder.key,
      );
      if (mounted) _showSnack('Moved to $target.');
    } on ApiException catch (error) {
      if (mounted) _showSnack(error.message, isError: true);
    } catch (_) {
      if (mounted) {
        _showSnack('Unable to move the file. Please try again.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _moving.remove(document.id));
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      AppToast.build(
        message: message,
        kind: isError ? AppToastKind.error : AppToastKind.success,
      ),
    );
  }

  Widget _questionnaireCard(CollegeReportService report) {
    final checking = !report.loaded && report.errorMessage == null;
    final status = report.isSaving
        ? 'Saving responses...'
        : report.dirty
        ? 'Unsaved changes'
        : report.saved != null
        ? 'Saved'
        : !report.loaded
        ? checking
              ? 'Checking saved responses...'
              : 'Unable to check saved responses.'
        : 'Not started';
    return Card(
      color: AppColors.surface,
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('College Report Questionnaire', style: AppTextStyles.h3),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  report.saved != null && !report.dirty
                      ? Icons.check_circle_outline
                      : Icons.fact_check_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(status, style: AppTextStyles.bodyMedium)),
              ],
            ),
            const SizedBox(height: 8),
            if (checking || report.isSaving) const LinearProgressIndicator(),
            if (!report.loaded && report.errorMessage != null)
              Text(report.errorMessage!, style: AppTextStyles.bodySmall)
            else if (report.saved != null)
              Text(
                report.dirty
                    ? 'Your previously saved responses will be included in your portfolio. Save your changes to update them.'
                    : 'Your saved responses will be included in your portfolio.',
                style: AppTextStyles.bodySmall,
              )
            else if (report.loaded)
              Text(
                'Use Save Responses to include your questionnaire in your portfolio. All answers are optional.',
                style: AppTextStyles.bodySmall,
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(
                report.dirty
                    ? 'Continue Editing'
                    : report.saved != null
                    ? 'View / Edit Responses'
                    : 'Answer College Report questionnaire',
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const CollegeReportScreen(),
                ),
              ),
            ),
            if (!report.loaded && report.errorMessage != null)
              TextButton(
                onPressed: () => report.load(force: true),
                child: const Text('Retry'),
              ),
          ],
        ),
      ),
    );
  }

  String _folderName(DocumentRecord document) {
    if (widget.folderName != null && document.folderKey == widget.folderKey) {
      return widget.folderName!;
    }
    for (final category in DocumentScope.of(context).categories) {
      if (category.key != document.categoryKey) continue;
      for (final folder in category.folders) {
        if (folder.key == document.folderKey) return folder.name;
      }
    }
    return '';
  }

  String _meta(DocumentRecord document) {
    final pages = document.pageCount;
    return [
      _folderName(document),
      formatShortDate(document.documentDate),
      if (pages > 1) '$pages pages',
      formatFileSize(document.sizeBytes),
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  /// Swipe right to move to another folder, left to delete (with Undo).
  /// The ⋮ menu keeps both actions for people who don't swipe.
  Widget _swipeable(DocumentRecord document) {
    final busy =
        _moving.contains(document.id) || _deleting.contains(document.id);
    final reached = _swipeReached.putIfAbsent(
      document.id,
      () => ValueNotifier(false),
    );
    return Dismissible(
      key: ValueKey('swipe-${document.id}'),
      // A light tap and a slightly bigger icon once letting go will act.
      onUpdate: (details) {
        if (details.reached == reached.value) return;
        reached.value = details.reached;
        if (details.reached) AppHaptics.selection();
      },
      direction: busy ? DismissDirection.none : DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.3,
        DismissDirection.endToStart: 0.4,
      },
      background: _swipeBackground(
        color: AppColors.primaryFill,
        icon: Icons.drive_file_move_outline,
        label: 'Move',
        alignStart: true,
        reached: reached,
      ),
      secondaryBackground: _swipeBackground(
        color: AppColors.dangerFill,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        alignStart: false,
        reached: reached,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          unawaited(_moveFile(document));
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        _swipedAway.add(document.id);
        _deleteWithUndo(document);
      },
      child: _fileItem(document),
    );
  }

  Widget _swipeBackground({
    required Color color,
    required IconData icon,
    required String label,
    required bool alignStart,
    required ValueListenable<bool> reached,
  }) {
    final content = [
      ValueListenableBuilder<bool>(
        valueListenable: reached,
        builder: (context, on, child) => AnimatedScale(
          scale: on ? 1.2 : 1,
          duration: Motion.fast,
          curve: Motion.enter,
          child: child,
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
      const SizedBox(width: 8),
      Text(
        label,
        style: AppTextStyles.bodyMedium.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 22),
      alignment: alignStart ? Alignment.centerLeft : Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: alignStart ? content : content.reversed.toList(),
      ),
    );
  }

  Widget _fileItem(DocumentRecord document) => FileListItem(
    highlight: _query,
    fileName: document.originalFileName,
    title: document.title.trim() == document.originalFileName.trim()
        ? null
        : document.title,
    meta: _meta(document),
    fileType: document.fileTypeLabel,
    year: document.documentDate.year.toString(),
    thumbnail: document.fileKind == 'image'
        ? DocumentThumbnail(documentId: document.id)
        : null,
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => document.fileKind == 'pdf'
            ? DocumentPdfScreen(document: document)
            : DocumentOcrScreen(document: document),
      ),
    ),
    onMove: _moving.contains(document.id) || _deleting.contains(document.id)
        ? null
        : () => _moveFile(document),
    onDelete: _deleting.contains(document.id) || _moving.contains(document.id)
        ? null
        : () => _deleteWithUndo(document),
  );

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// Files grouped by month, newest first. Each month's header stays pinned
  /// at the top while you scroll through that month, then the next month's
  /// header pushes it away.
  Widget _groupedList(List<DocumentRecord> visible) {
    final sorted = [...visible]
      ..sort((a, b) => b.documentDate.compareTo(a.documentDate));
    final groups = <String, List<DocumentRecord>>{};
    for (final document in sorted) {
      final date = document.documentDate;
      groups
          .putIfAbsent('${_months[date.month - 1]} ${date.year}', () => [])
          .add(document);
    }
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        for (final entry in groups.entries)
          SliverMainAxisGroup(
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _MonthHeader(entry.key, entry.value.length),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                sliver: SliverList.separated(
                  itemCount: entry.value.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) => _swipeable(entry.value[index]),
                ),
              ),
            ],
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = DocumentScope.of(context);
    final report = widget.categoryKey == 'college-report'
        ? CollegeReportScope.of(context)
        : null;
    final visible = _visibleFiles(service.documents);
    final title = widget.folderName == null
        ? widget.categoryName
        : '${widget.categoryName} • ${widget.folderName}';

    final searchAndFilters = Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SearchBarField(
            controller: _searchController,
            hintText: 'Search files...',
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 12),
          FilterChipBar(
            options: _filterOptions,
            selected: _filter,
            onSelected: (value) => setState(() => _filter = value),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: GradBackAppBar(title: title),
      // College Report is structured questionnaire data, not a file requirement.
      body: report != null
          ? RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () => report.load(force: true),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _questionnaireCard(report)),
                ],
              ),
            )
          : Column(
              children: [
                searchAndFilters,
                Expanded(
                  child: service.isLoading && !service.hasLoadedDocuments
                      ? const FileListSkeleton()
                      : visible.isEmpty
                      ? EmptyState(
                          message: 'No files found.',
                          icon: Icons.insert_drive_file_outlined,
                          subtitle:
                              service.errorMessage ??
                              'Upload a PDF, JPG, JPEG, or PNG file to this folder.',
                        )
                      : RefreshIndicator(
                          color: AppColors.primary,
                          onRefresh: () => service.load(force: true),
                          child: ViewFilesScreen.debugGroupByMonth
                              ? _groupedList(visible)
                              : AnimatedRows<DocumentRecord>(
                                  items: visible,
                                  keyOf: (document) => document.id,
                                  physics: const AlwaysScrollableScrollPhysics(
                                    parent: BouncingScrollPhysics(),
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    22,
                                  ),
                                  // A swiped row already slid away; a row
                                  // deleted from the menu closes up.
                                  removedBuilder: (_, document) =>
                                      _swipedAway.contains(document.id)
                                      ? const SizedBox.shrink()
                                      : _fileItem(document),
                                  itemBuilder: (_, document, index) =>
                                      FadeSlideIn(
                                        // Only the first screenful animates
                                        // in; rows reached by scrolling just
                                        // appear.
                                        animate:
                                            index < 8 &&
                                            _entrances.firstTime(document.id),
                                        delay: Motion.stagger(
                                          index,
                                          maxItems: 8,
                                        ),
                                        child: _swipeable(document),
                                      ),
                                ),
                        ),
                ),
              ],
            ),
    );
  }
}

class _MonthHeader extends SliverPersistentHeaderDelegate {
  _MonthHeader(this.label, this.count);

  final String label;
  final int count;

  @override
  double get minExtent => 40;

  @override
  double get maxExtent => 40;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          text: label.toUpperCase(),
          children: [
            TextSpan(
              text: '  ·  $count',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
        style: AppTextStyles.labelLarge.copyWith(
          fontSize: 12,
          letterSpacing: 0.8,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_MonthHeader old) =>
      old.label != label || old.count != count;
}
