# Camera scanner and OCR reading UX Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Items 1–4 and 6–8 of the spec: camera hints, auto-capture, flash, multi-page scan, reading card, "From scan" tags, Extracted Text polish.

**Architecture:** Frame quality is a pure function over `GrayscaleFrame`; `LiveScanController` keeps smoothed `tooDark`/`blurry` flags. The scanner screen owns auto-capture, torch and the page list and pops `List<String>`. `DocumentPicker.pickScanPages` returns all pages; Add a File and the + menu use it.

**Tech Stack:** Flutter, `camera` 0.12, `image`, flutter_test with `FakeScannerCamera`.

**Spec:** `docs/superpowers/specs/2026-12-01-scanner-ocr-ux-design.md`

## Global Constraints

- No ML Kit, no models, no new packages.
- `AppTheme`/`AppColors` only; WCAG AA text contrast.
- Keep keys `live-scan-shutter`, `live-scan-close`, `live-scan-outline`, `ocr-reviewed-text`, `extract-again-button`, and the Add a File message strings tests assert.
- Page limit stays 10 per document, 15 MB per page, 45 MB total.

## Review Focus

- Auto-capture must not re-shoot the same page right after the camera reopens → test: after one auto capture and return, a stable same quad does not capture again until the outline is lost.
- Closing the scanner (X or system back) with pages must ask first; with no pages it closes at once → tests for both.
- Torch unsupported (setTorch throws) must not crash and must hide the button → test with a fake that throws.
- Skip during reading must ignore the late result (no fields filled after skip) → test.
- Scanning more pages when 9 are attached allows only 1 more (maxPages passed = 1) → test.

---

### Task 1: Frame quality + controller flags
**Files:** Create `lib/services/scanner/frame_quality.dart`; modify `live_scan_controller.dart`; test `test/frame_quality_test.dart`, `test/live_scan_controller_test.dart`.
**Produces:** `class FrameQuality {double brightness; double sharpness; bool get isDark; bool get isBlurry}`, `FrameQuality assessFrameQuality(GrayscaleFrame)`, `LiveScanController({..., FrameQualityAssessor? quality})`, getters `bool tooDark`, `bool blurry`.
- [ ] Tests: black frame → isDark; sharp text pattern not blurry; box-blurred same pattern blurry; controller flags only after 3 consecutive frames and clear on a good frame; blurry only while a document is found.
- [ ] Implement, run, commit.

### Task 2: Scanner screen — hints, auto-capture, torch, multi-page
**Files:** `scanner_camera.dart` (add `bool get supportsTorch`, `Future<void> setTorch(bool)`), `live_document_scanner_screen.dart`, `test/helpers/fake_scanner_camera.dart`, `test/live_scanner_screen_test.dart`.
**Produces:** `LiveDocumentScannerScreen({cameraFactory, liveController, reviewBuilder, int maxPages = 1, bool initialAutoCapture = true})`, pops `List<String>?`.
- [ ] Tests: hint texts per state; auto capture after 1 s stable; no re-capture of same page; manual mode never auto captures; torch toggle and unsupported torch; multi-page Done returns pages in order; close with pages asks; maxPages 1 pops right after first accept.
- [ ] Implement, run, commit.

### Task 3: Picker + Add a File + + menu
**Files:** `document_picker.dart` (`Future<List<PickedDocument>?> pickScanPages({int maxPages = 10})`), `add_file_screen.dart`, `main_screen.dart`, tests in `test/camera_document_scan_test.dart` / `test/document_screens_test.dart`.
- [ ] Tests: scan tap fills all pages; "Scan pages" appends and passes remaining limit; + menu forwards all pages.
- [ ] Implement, run, commit.

### Task 4: Reading card, Skip, From scan tags
**Files:** `add_file_screen.dart`; tests in `test/document_screens_test.dart`.
- [ ] Tests: card shows page count; slow-server note after 10 s; Skip ignores late result and shows retry; chips appear on filled fields and × clears the field.
- [ ] Implement, run, commit.

### Task 5: Extracted Text screen
**Files:** `document_ocr_screen.dart`; tests in `test/document_screens_test.dart`.
- [ ] Tests: Copy puts text on clipboard; word count; Save disabled until edited; leaving with edits shows discard dialog; processing copy no longer says "locally".
- [ ] Implement, run full suite, compare with baseline failures, commit, push.
