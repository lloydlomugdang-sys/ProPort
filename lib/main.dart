import 'package:flutter/material.dart';
import 'widgets/theme_reveal.dart';
import 'package:flutter/services.dart';
import 'constants/app_colors.dart';
import 'constants/app_theme.dart';
import 'screens/auth/splash_screen.dart';
import 'services/appearance_controller.dart';
import 'services/auth_scope.dart';
import 'services/auth_service.dart';
import 'services/college_report_scope.dart';
import 'services/college_report_service.dart';
import 'services/document_picker.dart';
import 'services/document_scope.dart';
import 'services/document_service.dart';
import 'services/portfolio_export_service.dart';
import 'services/portfolio_scope.dart';
import 'services/portfolio_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // Read the saved Light/Dark choice before the first frame, so the app
  // never flashes the wrong colors. Give up quickly and use System.
  final appearance = AppearanceController(store: SecureAppearanceStore());
  await appearance.load().timeout(
    const Duration(milliseconds: 600),
    onTimeout: () {},
  );
  runApp(GradPortApp(appearance: appearance));
}

class GradPortApp extends StatefulWidget {
  const GradPortApp({
    super.key,
    this.authService,
    this.documentService,
    this.portfolioService,
    this.appearance,
  });

  final AuthService? authService;
  final DocumentService? documentService;
  final PortfolioService? portfolioService;

  /// Light/Dark choice. Without one the app follows the phone and does not
  /// save changes (tests).
  final AppearanceController? appearance;

  @override
  State<GradPortApp> createState() => _GradPortAppState();
}

class _GradPortAppState extends State<GradPortApp> {
  late final AuthService _authService;
  late final CollegeReportService _collegeReportService;
  late final DocumentService _documentService;
  late final PortfolioService _portfolioService;
  late final bool _ownsAuthService;
  late final bool _ownsDocumentService;
  late final bool _ownsPortfolioService;
  late final AppearanceController _appearance;
  late final bool _ownsAppearance;

  @override
  void initState() {
    super.initState();
    _ownsAuthService = widget.authService == null;
    _ownsDocumentService = widget.documentService == null;
    _ownsPortfolioService = widget.portfolioService == null;
    _authService = widget.authService ?? AuthService();
    _collegeReportService = CollegeReportService(authService: _authService);
    _portfolioService =
        widget.portfolioService ?? PortfolioService(authService: _authService);
    _documentService =
        widget.documentService ?? DocumentService(authService: _authService);
    _ownsAppearance = widget.appearance == null;
    _appearance = widget.appearance ?? AppearanceController();
    _appearance.addListener(_onAppearanceChanged);
  }

  /// Every screen reads [AppColors] while it builds, so after a palette
  /// change all of them build again, including routes under the top one.
  void _onAppearanceChanged() {
    AppColors.use(_appearance.brightness);
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void dispose() {
    _appearance.removeListener(_onAppearanceChanged);
    if (_ownsAppearance) _appearance.dispose();
    _collegeReportService.dispose();
    if (_ownsDocumentService) _documentService.dispose();
    if (_ownsPortfolioService) _portfolioService.dispose();
    if (_ownsAuthService) _authService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppearanceScope(
      controller: _appearance,
      child: AuthScope(
        authService: _authService,
        child: PortfolioScope(
          portfolioService: _portfolioService,
          exporter: DevicePortfolioExporter(authService: _authService),
          child: DocumentScope(
            documentService: _documentService,
            child: CollegeReportScope(
              service: _collegeReportService,
              child: MaterialApp(
                navigatorKey: DeviceDocumentPicker.navigatorKey,
                title: 'GradPort',
                debugShowCheckedModeBanner: false,
                theme: AppTheme.current,
                // Colors switch in one frame; a theme cross-fade would mix
                // old and new tokens.
                themeAnimationDuration: Duration.zero,
                builder: (context, child) => ThemeReveal(child: child!),
                home: const SplashScreen(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
