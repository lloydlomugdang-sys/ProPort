# GradPort (ProPort)

Flutter app (`lib/`, `test/`) plus a Fastify/TypeScript backend (`backend/`). The app has only a student role.

## Portfolio format (student-editable)

Students change the generated portfolio's format per portfolio on **Summary → Customize Format**, so a new dean's or adviser's prescribed format needs no code change. It is stored in the portfolio's `templateOverrides`, validated in `backend/src/modules/portfolios/portfolio-template.ts`, and applied to both PDF (`portfolio-generator.service.ts`) and DOCX (`portfolio-docx.ts`):

- `sections` and `includeTableOfContents`: section order, labels, on/off, Creative Title, TOC.
- `includeSectionHeaders` (on by default): each section opens on its own header page; an uploaded Creative Title file follows it.
- `titlePage`: title, subtitle (blank by default; blank removes it), school name, seal and program on/off, plus labels, order and visibility of the title-page details (`portfolio-title-page.ts`).
- `typography`: font `noto-sans` / `arimo` (looks like Arial) / `tinos` (looks like Times), size 11 or 12, line spacing `default` / `single` / `one-half` / `double`. Arimo and Tinos live in `backend/assets/fonts/` (OFL). `default` keeps PDF double and DOCX 1.5.
- `collegeReport`: hide or reword sections and questions, for the export only. The questionnaire students answer and their saved answers never change. Students cannot add questions.

With nothing customized, the output uses the defaults (section header pages on, no title-page subtitle). The details are in `backend/docs/portfolio-templates.md`.

Flutter side: models are in `lib/services/portfolio_template.dart`. The screens are `lib/screens/portfolio/customize_portfolio_format_screen.dart` and `customize_college_report_screen.dart`. Tests are `test/portfolio_format_options_test.dart` and `backend/tests/portfolios/portfolio-format-options.test.ts`.

Not wanted for now: sharing or importing templates between students, a server-side default template, and editable margins.

## Assessment list

Students type their assessments by year level (1 to 4), then course, on **Assessment List** (Portfolio Summary, or the card menu in My Portfolios). It is stored per portfolio in `assessmentList`, validated in `backend/src/modules/portfolios/assessment-list.ts`, and printed as "List of Assessments" at the start of Accomplishments > Assessments in both PDF and DOCX, even when that folder has no files. It is hidden when Accomplishments is turned off. A new portfolio starts with the latest portfolio's list; editing title-page details never sends the list. The screen is `lib/screens/portfolio/assessment_list_screen.dart`; tests are `test/assessment_list_test.dart` and `backend/tests/portfolios/portfolio-assessment-list.test.ts`.

## Conventions

- New or changed screens must use `AppTheme` (`lib/constants/app_theme.dart`) and the `AppColors` tokens (`lib/constants/app_colors.dart`). Don't hard-code colors or text styles.
- Keep the Academic Navy look: a navy collapsing header on top-level pages (`NavyHeaderPage` in `lib/widgets/navy_header_page.dart`), cards built with `AppTheme.card()`, and primary actions pinned at the bottom (`BottomActionBar` in `lib/widgets/bottom_action_bar.dart`). The main tabs use the floating pill nav bar with the raised navy + in the middle (`GradBottomNavBar` in `lib/widgets/bottom_nav_bar.dart`); a soft pill stretches to the tapped tab, tabs shrink slightly when pressed, and the active icon lifts 2px. No looping glow, pulse or bounce on the nav. Pull to refresh on navy-header pages uses `NavyPullRefresh` (`lib/widgets/pull_refresh_indicator.dart`): no text, a random logo drawing (cap, diploma or folder) on each pull, never the Material refresh circle.
- Don't show stats, progress or features the app doesn't actually have.
- Text must pass WCAG AA contrast, at least 4.5:1 for normal text.
- Light and dark mode: `AppColors` tokens switch palettes (`AppPalette.light` / `.dark`; choice in `lib/services/appearance_controller.dart`, Settings > Appearance). Don't use `Colors.white` for surfaces (use `surface`, `inputFill`). In dark mode `primary` is a light text/icon color, so put white text on `primaryFill`, `dangerFill` or `successFill`. Tokens aren't `const`. Contrast for both palettes is checked in `test/dark_mode_test.dart`.
- Motion: use the tokens and helpers in `lib/widgets/motion.dart` instead of new `Duration`s and curves. Enter/exit uses `Motion.enter` (strong ease-out, never ease-in), UI animations stay at or under 300ms, exits are faster than entrances, nothing grows from scale 0, and no bounce. Push screens with `AppRoute.fade` (`move: false` between auth screens), open dialogs with `showAppDialog`, pass `sheetAnimationStyle: Motion.sheetStyle` to bottom sheets, wrap tappable cards in `PressableScale`, and give list entrances an `EntranceMemory` so rows don't replay when scrolled back. Honor reduced motion (`Motion.reduced`).
- Motion patterns in place (v2.7.0): a tapped card or row grows into its page with `AppRoute.grow(page, from: rowContext)` (Home category cards, Files folder rows, file rows); portfolio steps use `AppRoute.step` and the step just reached fills its bar; `AppRoute` pages and `MaterialPageRoute`s (via `PredictiveBackPageTransitionsBuilder`) support Android's predictive back swipe (`android:enableOnBackInvokedCallback` is on); tapping the open tab scrolls it to the top (`TabReselect`, pass `tabIndex` to `NavyHeaderPage`); files in a folder are grouped under pinned month headers and rows move with `SliverAnimatedRows` (`lib/widgets/animated_rows.dart`); counts use `CountUpText`; light-page loading uses `GradLoader` and the finished portfolio shows `SuccessMark` (both draw the logo art from `lib/widgets/logo_art.dart`); Light/Dark spreads from the tap (`ThemeReveal`); the profile photo opens in a full-screen viewer that springs back with no bounce.
- Smoothness: Impeller is on (`EnableImpeller` in the Android manifest; set it to false if a device shows a blank or glitchy screen). Keep widget trees the same shape while animating (no `if (done) return child` swaps, which rebuild the child), prefer `FadeTransition`/`ScaleTransition` over `Opacity` in builders, decode images at the size they're shown (`cacheWidth`), and hidden tabs run with `TickerMode` off.
- Version: every update bumps `version:` in `pubspec.yaml` (raise the build number after `+` too, so the APK installs over the old one) and `appVersion` in `lib/constants/app_version.dart` to the same number. Settings and About show it; `test/app_version_test.dart` checks they match.
- No ML Kit and no new machine learning anywhere in the project. The camera scanner (`lib/services/scanner/`) and its frame hints stay classical computer vision: plain pixel math in Dart, no models. The existing Tesseract.js OCR and the optional Gemini metadata suggestions on the backend predate the rule; don't change Gemini, or add OCR engines, without asking.

## Extracted text (OCR)

Uploaded files are read on the backend (`backend/src/infrastructure/ocr/`). PDFs use their own text layer when a page has one (letter-spaced headings are joined, unmapped glyphs dropped) and only scanned pages are OCR'd. Images are enlarged with Lanczos to about 2000px on the longest edge (at most 4x) before Tesseract, because web-sized certificates leave text too small to read. `ocr-refinement.ts` then drops logo/signature junk word by word, and re-reads the recipient-name line under "presented to" on its own at three text sizes, keeping the reading most attempts agree on. All of this is classical (scaling, filters, confidences, string rules). Heavy calligraphy can still fail; students fix it in the editable Extracted Text. Measure changes with real certificate samples before and after.
