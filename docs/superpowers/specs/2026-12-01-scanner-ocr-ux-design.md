# Camera scanner and OCR reading UX

Requested by lloyd on 2026-12-01. Mockups: https://claude.ai/artifact/LgVyTwRmkRbm54dHBg2y4B

## Intent

Students scan certificates and records with the in-app camera, then the backend reads the text and suggests the details. The flow works but is hard to use: a second scan replaces the first page, the camera gives little guidance, and reading shows only a small spinner. Make scanning and reading easier without changing what the scanner or the OCR engine do.

## Hard constraint

No ML Kit and no machine learning added. The scanner stays classical CV. Brightness and blur hints use plain pixel statistics. The backend's Tesseract OCR and optional Gemini suggestions are not touched.

## Chosen items (lloyd picked 1–4 and 6–8; item 5, the Review screen redesign, is out)

1. **Camera hints.** The pill above the shutter says "Point at a document", "Too dark · Add light or turn on flash", "Blurry · Hold the phone still", "Hold steady…", "Ready · capturing…" (Auto on) or "Ready · Tap to capture" (Auto off). Dark = mean luminance below a threshold for 3 frames in a row. Blurry = a document is found but Laplacian variance of the centre region is below a threshold for 3 frames. Hints are advice only; the shutter always works.
2. **Auto-capture.** On by default, with an Auto/Manual pill in the top bar. When the outline is stable for 1 second a gold ring fills around the shutter and it captures. After a capture it waits for the page to change (outline lost, or the quad moves far) before it can auto-capture again, so it never re-shoots the same page.
3. **Flash.** A torch button in the top bar. Off by default (flash mode is set to off, not auto). If the phone has no torch, the button hides and a snackbar says so. The torch state survives the camera restart after review.
4. **Multi-page scan.** After Review → Use Scan, the camera reopens with a page stack (thumbnail and count) on the left and "Done (N)" on the right, up to the page limit (10 minus pages already attached). Closing with pages asks "Discard N scanned pages?". Add a File gets all pages as one document, and its page card gets a "Scan pages" button next to the gallery button. The + menu's camera action passes all pages too.
6. **Reading card.** Add a File shows a card "Reading document..." with "Reading text from N page(s) to fill in the details." After 10 s it adds "This is taking longer than usual. The server may still be waking up." A "Skip, I'll type the details" button stops waiting (the stale result is ignored) and leaves a retry button.
7. **"From scan" tags.** Each field filled by reading shows a small "From scan" chip (or "AI suggestion" when Gemini made it) with an ×; tapping it clears that field. The reading message becomes a card that leads with "Filled N details from your scan".
8. **Extracted Text.** Copy button and word count, Save enabled only when the text changed, a discard warning when leaving with unsaved edits, Save and Extract Again pinned at the bottom. Fix the wrong copy: "Extracting text locally" → server wording, and drop "For this demo".

## Approaches considered

- Multi-page inside the scanner screen (chosen): one camera session, matches the mockup, no repeated permission/startup delay.
- Re-open the scanner from Add a File for every page: no scanner changes, but slow (camera restart each page) and auto-capture can't help.
- Blur/dark via the existing live detector isolate vs. a separate cheap pass on the main isolate: chose a separate pure function (`assessFrameQuality`) called in `LiveScanController.process`, injectable for tests.

## Left to the builder

Exact thresholds (documented in code, conservative), widget structure, test layout. Keep existing test keys and existing message strings that tests rely on.
