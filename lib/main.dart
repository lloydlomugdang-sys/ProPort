import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'constants/app_theme.dart';
import 'screens/auth/splash_screen.dart';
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

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const GradPortApp());
}

class GradPortApp extends StatefulWidget {
  const GradPortApp({
    super.key,
    this.authService,
    this.documentService,
    this.portfolioService,
  });

  final AuthService? authService;
  final DocumentService? documentService;
  final PortfolioService? portfolioService;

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
  }

  @override
  void dispose() {
    _collegeReportService.dispose();
    if (_ownsDocumentService) _documentService.dispose();
    if (_ownsPortfolioService) _portfolioService.dispose();
    if (_ownsAuthService) _authService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScope(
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
              theme: AppTheme.light,
              home: const SplashScreen(),
            ),
          ),
        ),
      ),
    );
  }
}
