import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/document_models.dart';
import '../../services/document_scope.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/document_image_preview.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/unsaved_changes_guard.dart';

class _DocumentPage {
  const _DocumentPage({
    required this.pageNumber,
    required this.documentId,
    this.attachmentId,
    required this.fileName,
  });

  final int pageNumber;
  final String documentId;
  final String?
  attachmentId; // null indicates primary document content (Page 1)
  final String fileName;
}

class DocumentOcrScreen extends StatefulWidget {
  const DocumentOcrScreen({super.key, required this.document});

  final DocumentRecord document;

  @override
  State<DocumentOcrScreen> createState() => _DocumentOcrScreenState();
}

class _DocumentOcrScreenState extends State<DocumentOcrScreen> {
  final _reviewedTextController = TextEditingController();
  late final PageController _pageController;
  int _currentPageIndex = 0;
  bool _loadRequested = false;
  bool _isLoadingOcr = true;
  bool _isProcessing = false;
  bool _isSaving = false;
  String? _errorMessage;
  String? _successMessage;
  DocumentOcrResult? _ocr;
  late final List<_DocumentPage> _pages;
  // The text as last loaded or saved, to tell whether the student edited it.
  String _savedText = '';

  bool get _hasUnsavedText =>
      _ocr?.isReady == true && _reviewedTextController.text != _savedText;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _pages = _buildPageList(widget.document);
    _reviewedTextController.addListener(_textChanged);
  }

  String _lastSeenText = '';
  void _textChanged() {
    final text = _reviewedTextController.text;
    if (text == _lastSeenText) return; // Cursor moves only.
    _lastSeenText = text;
    if (mounted) setState(() {});
  }

  static int _wordCount(String text) => RegExp(r'\S+').allMatches(text).length;

  Future<void> _copyText() async {
    final text = _reviewedTextController.text;
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _showSnack('Text copied.');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadRequested) return;
    _loadRequested = true;
    final cached = DocumentScope.of(context).ocrFor(widget.document.id);
    if (cached != null) {
      _applyResult(cached);
      _isLoadingOcr = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOcr());
  }

  @override
  void dispose() {
    _reviewedTextController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  List<_DocumentPage> _buildPageList(DocumentRecord document) {
    // Page 1 is always the primary document content.
    final list = <_DocumentPage>[
      _DocumentPage(
        pageNumber: 1,
        documentId: document.id,
        attachmentId: null,
        fileName: document.originalFileName,
      ),
    ];

    if (document.attachments != null && document.attachments!.isNotEmpty) {
      final hasExplicitOrder = document.attachments!.any((a) => a.order > 0);
      final additional = hasExplicitOrder
          ? document.attachments!.where((a) => a.order > 0).toList()
          : document.attachments!
                .where((a) => a.id != '1' && a.id != 'att-1' && a.id != 'att_0')
                .toList();

      if (additional.isEmpty && document.attachments!.length > 1) {
        for (int i = 1; i < document.attachments!.length; i++) {
          final att = document.attachments![i];
          list.add(
            _DocumentPage(
              pageNumber: list.length + 1,
              documentId: document.id,
              attachmentId: att.id,
              fileName: att.originalFileName,
            ),
          );
        }
      } else {
        additional.sort((a, b) => a.order.compareTo(b.order));
        for (final att in additional) {
          list.add(
            _DocumentPage(
              pageNumber: list.length + 1,
              documentId: document.id,
              attachmentId: att.id,
              fileName: att.originalFileName,
            ),
          );
        }
      }
    }

    return list;
  }

  Future<void> _loadOcr() async {
    if (!mounted) return;
    setState(() {
      _isLoadingOcr = _ocr == null;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      final result = await DocumentScope.of(
        context,
      ).loadOcr(widget.document.id);
      if (mounted) _applyResult(result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _errorMessage = _messageFor(error));
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Unable to load extracted text. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingOcr = false);
    }
  }

  Future<void> _requestExtraction() async {
    if (_isProcessing || _isSaving) return;
    if (_ocr?.isReady == true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Extract text again?'),
          content: const Text(
            'Running extraction again will replace the current reviewed text.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Extract Again'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final wasReady = _ocr?.isReady == true;
    final retainedText = _reviewedTextController.text;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      final result = await DocumentScope.of(
        context,
      ).extractText(widget.document.id);
      if (!mounted) return;
      _applyResult(result);
      setState(() => _successMessage = 'Text extracted successfully.');
      _showSnack('Text extracted. Review it before saving changes.');
    } on ApiException catch (error) {
      final isBusy = error.code == 'OCR_BUSY' || error.statusCode == 503;
      if (wasReady || isBusy) {
        if (mounted) {
          setState(() {
            _reviewedTextController.text = retainedText;
            _errorMessage = _messageFor(error);
          });
        }
      } else {
        await _refreshFailedStatus();
        if (mounted) {
          setState(() {
            _reviewedTextController.text = retainedText;
            _errorMessage = _messageFor(error);
          });
        }
      }
    } catch (_) {
      if (wasReady) {
        if (mounted) {
          setState(() {
            _reviewedTextController.text = retainedText;
            _errorMessage = 'Unable to extract text. Please try again.';
          });
        }
      } else {
        await _refreshFailedStatus();
        if (mounted) {
          setState(() {
            _reviewedTextController.text = retainedText;
            _errorMessage = 'Unable to extract text. Please try again.';
          });
        }
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _refreshFailedStatus() async {
    try {
      final result = await DocumentScope.of(
        context,
      ).loadOcr(widget.document.id);
      if (mounted) _applyResult(result);
    } catch (_) {
      // Preserve the original safe extraction error.
    }
  }

  Future<void> _save() async {
    if (_isSaving || _isProcessing) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      final result = await DocumentScope.of(
        context,
      ).saveReviewedText(widget.document.id, _reviewedTextController.text);
      if (!mounted) return;
      _applyResult(result);
      setState(() => _successMessage = 'Text changes saved.');
      _showSnack('Text changes saved.');
    } on ApiException catch (error) {
      if (mounted) setState(() => _errorMessage = _messageFor(error));
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _errorMessage = 'Unable to save text changes. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _applyResult(DocumentOcrResult result) {
    _ocr = result;
    if (result.isReady) {
      _savedText = result.reviewedText ?? result.rawText ?? '';
      _reviewedTextController.text = _savedText;
    }
    setState(() {});
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
    );
  }

  String _wordCountLabel() {
    final words = _wordCount(_reviewedTextController.text);
    final count = words == 1 ? '1 word' : '$words words';
    return _hasUnsavedText ? '$count · not saved yet' : count;
  }

  String _messageFor(ApiException error) {
    if (error.code == 'SCANNED_PDF_OCR_NOT_SUPPORTED') {
      return 'This PDF looks like a scanned image. Upload its pages as JPG or PNG images so the text can be read.';
    }
    if (error.code == 'OCR_BUSY' || error.statusCode == 503) {
      return error.message.isNotEmpty
          ? error.message
          : 'Server is busy processing another document. Please try again in a few moments.';
    }
    return error.message;
  }

  @override
  Widget build(BuildContext context) {
    final isImage = widget.document.fileKind == 'image';

    final ready =
        (_ocr?.status ?? DocumentOcrStatus.notProcessed) ==
        DocumentOcrStatus.ready;

    return UnsavedChangesGuard(
      hasChanges: () => _hasUnsavedText && !_isSaving,
      title: 'Discard text changes?',
      message:
          'You edited the extracted text but did not save it. If you leave now, the edits will be lost.',
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: const GradBackAppBar(title: 'Document Details'),
        bottomNavigationBar: ready
            ? BottomActionBar(
                child: Row(
                  children: [
                    Expanded(
                      child: SecondaryButton(
                        key: const Key('extract-again-button'),
                        label: _isProcessing
                            ? 'Extracting...'
                            : 'Extract Again',
                        onPressed: (_isProcessing || _isSaving)
                            ? null
                            : _requestExtraction,
                        isLoading: _isProcessing,
                        icon: Icons.document_scanner_outlined,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: PrimaryButton(
                        key: const Key('ocr-save-button'),
                        label: 'Save Changes',
                        onPressed: _hasUnsavedText && !_isProcessing
                            ? _save
                            : null,
                        isLoading: _isSaving,
                        icon: Icons.save_outlined,
                      ),
                    ),
                  ],
                ),
              )
            : null,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Top Section: Actual Document Preview ─────────────
                if (isImage) _buildImageSection() else _buildPdfSection(),

                const SizedBox(height: 16),

                // ── Document Metadata Card ───────────────────────────
                _DocumentCard(document: widget.document),

                const SizedBox(height: 20),

                // ── Extracted Text Section Header ────────────────────
                Text(
                  'Extracted Text',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 10),

                // ── Stored OCR or Extraction Content ─────────────────
                ..._statusContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageSection() {
    if (_pages.length > 1) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            SizedBox(
              height: 320,
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pages.length,
                onPageChanged: (index) =>
                    setState(() => _currentPageIndex = index),
                itemBuilder: (context, index) {
                  final page = _pages[index];
                  return Container(
                    padding: const EdgeInsets.all(8),
                    color: AppColors.background.withValues(alpha: 0.5),
                    child: DocumentImagePreview(
                      documentId: page.documentId,
                      attachmentId: page.attachmentId,
                      fit: BoxFit.contain,
                      maxHeight: 304,
                      borderRadius: BorderRadius.circular(12),
                      showFullScreenOnTap: true,
                      cacheWidth: 1080,
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.divider)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _currentPageIndex > 0
                        ? () => _pageController.previousPage(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                          )
                        : null,
                    tooltip: 'Previous page',
                  ),
                  Text(
                    'Page ${_currentPageIndex + 1} of ${_pages.length}',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _currentPageIndex < _pages.length - 1
                        ? () => _pageController.nextPage(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                          )
                        : null,
                    tooltip: 'Next page',
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Single page image document
    final singlePage = _pages.first;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(10),
      child: DocumentImagePreview(
        documentId: singlePage.documentId,
        attachmentId: singlePage.attachmentId,
        fit: BoxFit.contain,
        maxHeight: 320,
        borderRadius: BorderRadius.circular(12),
        showFullScreenOnTap: true,
        cacheWidth: 1080,
      ),
    );
  }

  Widget _buildPdfSection() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AppColors.filePdf.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.picture_as_pdf_rounded,
              color: AppColors.filePdf,
              size: 36,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.document.originalFileName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'PDF Document • ${(widget.document.sizeBytes / 1024).toStringAsFixed(1)} KB',
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _statusContent() {
    if (_isLoadingOcr && _ocr == null && _reviewedTextController.text.isEmpty) {
      return const [OcrTextSkeleton(lineCount: 6)];
    }

    final status = _ocr?.status ?? DocumentOcrStatus.notProcessed;
    if (status == DocumentOcrStatus.ready) {
      final failedPages = _ocr?.failedPageNumbers ?? const <int>[];
      return [
        if (failedPages.isNotEmpty) ...[
          _MessageCard(
            message:
                '${failedPages.length == 1 ? 'Page ${failedPages.first}' : 'Pages ${failedPages.join(', ')}'} could not be read. You can review the readable pages below or tap Extract Again to retry.',
            isError: true,
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Review and edit the extracted text',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    _wordCountLabel(),
                    key: const Key('ocr-word-count'),
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('ocr-copy-button'),
              onPressed: _reviewedTextController.text.trim().isEmpty
                  ? null
                  : _copyText,
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.inputBorder),
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('ocr-reviewed-text'),
          controller: _reviewedTextController,
          readOnly: _isProcessing,
          minLines: 12,
          maxLines: null,
          maxLength: 200000,
          decoration: InputDecoration(
            hintText: 'Extracted text will appear here.',
            filled: true,
            fillColor: AppColors.inputFill,
            alignLabelWithHint: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.inputBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.inputBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: AppColors.inputBorderFocus,
                width: 1.5,
              ),
            ),
          ),
        ),
        if (_isProcessing) ...[
          const SizedBox(height: 12),
          const _MessageCard(
            message: 'Reading the text again. This may take a moment.',
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          _MessageCard(message: _errorMessage!, isError: true),
        ],
        if (_successMessage != null) ...[
          const SizedBox(height: 12),
          _MessageCard(message: _successMessage!),
        ],
      ];
    }

    if (status == DocumentOcrStatus.processing || _isProcessing) {
      return [
        const _MessageCard(
          message: 'Reading the text on the server. This may take a moment.',
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: 'Extracting Text',
          onPressed: _requestExtraction,
          isLoading: true,
        ),
        if (!_isProcessing) ...[
          const SizedBox(height: 12),
          SecondaryButton(
            label: 'Refresh Status',
            onPressed: _loadOcr,
            icon: Icons.refresh,
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          _MessageCard(message: _errorMessage!, isError: true),
        ],
      ];
    }

    final failed = status == DocumentOcrStatus.failed;
    return [
      AppEmptyState(
        isCompact: true,
        title: failed
            ? 'Text extraction did not complete'
            : 'No extracted text yet.',
        description: failed
            ? 'The last text extraction did not complete. Your original file is unchanged.'
            : 'Extract text to search, copy, or include readable content in your portfolio.',
        icon: failed
            ? Icons.error_outline_rounded
            : Icons.document_scanner_outlined,
        actionLabel: failed ? 'Try Again' : 'Extract Text',
        actionIcon: Icons.document_scanner_outlined,
        onAction: _requestExtraction,
      ),
      if (_errorMessage != null) ...[
        const SizedBox(height: 12),
        _MessageCard(message: _errorMessage!, isError: true),
      ],
      if (_successMessage != null) ...[
        const SizedBox(height: 12),
        _MessageCard(message: _successMessage!),
      ],
    ];
  }
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({required this.document});

  final DocumentRecord document;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Icon(
            document.fileKind == 'pdf'
                ? Icons.picture_as_pdf_outlined
                : Icons.image_outlined,
            color: document.fileKind == 'pdf'
                ? AppColors.filePdf
                : AppColors.fileImage,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  document.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  document.originalFileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isError
            ? AppColors.danger.withValues(alpha: 0.08)
            : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError
              ? AppColors.danger.withValues(alpha: 0.3)
              : AppColors.cardBorder,
        ),
      ),
      child: Text(
        message,
        style: GoogleFonts.poppins(
          fontSize: 13,
          color: isError ? AppColors.danger : AppColors.textSecondary,
        ),
      ),
    );
  }
}
