// LOCATION: lib/screens/main_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../services/document_picker.dart';
import '../services/document_scope.dart';
import '../widgets/bottom_nav_bar.dart';
import 'files/add_file_screen.dart';
import 'files/batch_review_screen.dart';
import 'files/files_screen.dart';
import 'home/home_screen.dart';
import 'profile/profile_screen.dart';
import 'settings/settings_screen.dart' show SettingsScreen;

class MainScreen extends StatefulWidget {
  const MainScreen({super.key, this.filePicker});

  static const routeName = '/main';

  final DocumentPicker? filePicker;

  /// Returns to the existing MainScreen, popping all routes above it,
  /// and ensures the Dashboard (Home) tab is selected.
  static void returnToDashboard(BuildContext context) {
    final navigator = Navigator.of(context);
    navigator.popUntil((route) {
      return route.settings.name == routeName || route.isFirst;
    });
    MainScreenState._activeInstance?.selectTab(0);
  }

  @override
  State<MainScreen> createState() => MainScreenState();
}

class MainScreenState extends State<MainScreen>
    with TickerProviderStateMixin {
  static MainScreenState? _activeInstance;

  /// Fades the newly selected tab in. Pages stay in the IndexedStack, so
  /// their state survives switching tabs.
  late final AnimationController _tabFadeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final Animation<double> _tabFade = CurvedAnimation(
    parent: _tabFadeCtrl,
    curve: Curves.easeOut,
  );

  void _fadeInTab() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _tabFadeCtrl.forward(from: 0.35);
  }

  int _currentIndex = 0;
  bool _isAddExpanded = false;

  late final AnimationController _quickActionCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _scaleAnim;
  late final DocumentPicker _filePicker;

  List<Widget> get _pages => [
    const HomeScreen(),
    const FilesScreen(),
    const ProfileScreen(),
    const SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _activeInstance = this;
    _filePicker = widget.filePicker ?? DeviceDocumentPicker();
    unawaited(_filePicker.cleanCache());
    _quickActionCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _fadeAnim = CurvedAnimation(
      parent: _quickActionCtrl,
      curve: Curves.easeOutCubic,
    );
    _slideAnim = Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _quickActionCtrl, curve: Curves.easeOutCubic),
        );
    _scaleAnim = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(parent: _quickActionCtrl, curve: Curves.easeOutCubic),
    );
    _quickActionCtrl.addStatusListener((status) {
      if (status == AnimationStatus.dismissed ||
          status == AnimationStatus.completed) {
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    if (_activeInstance == this) {
      _activeInstance = null;
    }
    _quickActionCtrl.dispose();
    _tabFadeCtrl.dispose();
    super.dispose();
  }

  void selectTab(int index) {
    if (_isAddExpanded) _closeAddMenu();
    if (_currentIndex != index) {
      setState(() => _currentIndex = index);
      _fadeInTab();
    }
  }

  void _onTabChanged(int index) {
    if (_isAddExpanded) _closeAddMenu();
    if (_currentIndex != index) _fadeInTab();
    setState(() => _currentIndex = index);
  }

  void _toggleAddMenu() {
    if (_isAddExpanded) {
      _closeAddMenu();
    } else {
      _openAddMenu();
    }
  }

  void _openAddMenu() {
    setState(() => _isAddExpanded = true);
    _quickActionCtrl.forward();
  }

  void _closeAddMenu() {
    if (!_isAddExpanded && _quickActionCtrl.value == 0) return;
    setState(() => _isAddExpanded = false);
    _quickActionCtrl.reverse();
  }

  Future<void> _onQuickActionCamera() async {
    _closeAddMenu();
    try {
      final pages = await _filePicker.pickScanPages();
      if (pages == null || pages.isEmpty || !mounted) return;

      final service = DocumentScope.of(context);
      await Navigator.push<bool>(
        context,
        PageRouteBuilder(
          pageBuilder: (_, _, _) => DocumentScope(
            documentService: service,
            child: AddFileScreen(
              initialFiles: pages,
              filePicker: _filePicker,
            ),
          ),
          transitionDuration: const Duration(milliseconds: 300),
          transitionsBuilder: (_, anim, _, child) => FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
            child: child,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to scan document. Please try again.',
            style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        ),
      );
    }
  }

  Future<void> _onQuickActionFileUpload() async {
    _closeAddMenu();
    try {
      final selected = await _filePicker.pickDocuments(allowMultiple: true);
      if (selected == null || selected.isEmpty || !mounted) return;

      if (selected.length > 20) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You can select up to 20 documents. Selected: ${selected.length}.',
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
            ),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          ),
        );
        return;
      }

      final service = DocumentScope.of(context);
      final result = await BatchReviewScreen.open(context, selected);
      if (result == true && mounted) {
        await service.load(force: true);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to read the selected file. Please try another file.',
            style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        ),
      );
    }
  }

  Widget _buildQuickActionItem({
    required IconData icon,
    required String label,
    required String detail,
    required VoidCallback onTap,
    bool gold = false,
  }) {
    return Material(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: gold ? AppColors.goldSoft : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: gold ? AppColors.goldText : AppColors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isAddExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isAddExpanded) {
          _closeAddMenu();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            SafeArea(
              top: false,
              bottom: false,
              child: FadeTransition(
                opacity: _tabFade,
                child: IndexedStack(index: _currentIndex, children: _pages),
              ),
            ),
            AnimatedBuilder(
              animation: _quickActionCtrl,
              builder: (context, _) {
                if (!_isAddExpanded && _quickActionCtrl.value == 0) {
                  return const SizedBox.shrink();
                }
                return Stack(
                  children: [
                    // Scrim over page content when quick actions are open
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: _closeAddMenu,
                        behavior: HitTestBehavior.opaque,
                        child: FadeTransition(
                          opacity: _fadeAnim,
                          child: Container(
                            color: AppColors.primaryDark.withValues(alpha: 0.38),
                          ),
                        ),
                      ),
                    ),
                    // One panel with both choices, just above the + button.
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: FadeTransition(
                        opacity: _fadeAnim,
                        child: SlideTransition(
                          position: _slideAnim,
                          child: ScaleTransition(
                            scale: _scaleAnim,
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(
                                12,
                                12,
                                12,
                                12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(22),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primaryDark.withValues(
                                      alpha: 0.22,
                                    ),
                                    blurRadius: 30,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 2,
                                      bottom: 10,
                                    ),
                                    child: Text(
                                      'Add to your files',
                                      style: GoogleFonts.poppins(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: _buildQuickActionItem(
                                            icon: Icons.camera_alt_rounded,
                                            label: 'Camera',
                                            detail: 'Scan a document',
                                            onTap: _onQuickActionCamera,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: _buildQuickActionItem(
                                            icon: Icons.upload_file_rounded,
                                            label: 'File Upload',
                                            detail: 'PDF, JPG, PNG · up to 20',
                                            onTap: _onQuickActionFileUpload,
                                            gold: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        bottomNavigationBar: GradBottomNavBar(
          currentIndex: _currentIndex,
          onTabChanged: _onTabChanged,
          onAddTapped: _toggleAddMenu,
          isAddExpanded: _isAddExpanded,
        ),
      ),
    );
  }
}
