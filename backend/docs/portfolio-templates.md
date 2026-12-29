# SO3: configurable supported portfolio structure

The single structural source of truth is
`src/config/portfolio-templates.json`. It is trusted, operator-managed data,
not a document-design language. PDF, DOCX, their TOCs, and Flutter's
summary/logical preview consume its effective active template. Uploaded file
classification and the folder taxonomy remain independent and unchanged.

## Supported schema and activation

The catalog contains `templates`. Each version has exactly:

- `id`: stable lowercase identifier; `name`: plain display text.
- `version`: positive integer, unique with `id`.
- `status`: `active` or `inactive`.
- `includeTableOfContents`: boolean.
- `sections`: all six existing category keys, each once, with `key`, plain-text
  `label`, unique nonnegative integer `order`, and boolean `enabled`, `required`,
  `generateCreativeTitle`.

Exactly one template is active for the single institutional scope. Every version
is validated, including inactive ones. Missing/unknown/duplicate section keys,
duplicate order/version, malformed booleans, extra properties, markup/control
characters, and ambiguous activation fail configuration loading. A validated,
sorted, frozen snapshot is resolved once at process startup, not repeatedly from
MongoDB during export. TypeScript's JSON import includes the catalog in compiled
output. A configuration change requires a normal backend build/restart; it does
not require changing either generator, a database migration, or an app rebuild.

There is no admin role or authorized settings UI in this repository. Therefore
there is **no template mutation endpoint** and no student template selection.
Only operators with repository/deployment configuration access manage this file.
Authenticated `GET /api/v1/portfolios/template` returns the safe effective
configuration in the usual `{data:{template},meta:{requestId}}` envelope. Flutter
loads it on entering summary/preview, coalesces concurrent reads, and clears its
cache on account change. Load failures show retry, never guessed local defaults.
Exports always use the backend's current effective template; a preview/file
already open is a snapshot and must be reopened after an operator activates a
different backend version.

## Example supported change (later test-backend QA, not production)

1. Copy version 1 as version 2 with the same `id`; mark version 1 `inactive` and
   version 2 `active`. Preserve all six section entries.
2. Give version 2 this `order`/`enabled` configuration:

   | Key | Order | Enabled |
   | --- | ---: | --- |
   | curriculum-vitae | 10 | true |
   | certificates | 20 | true |
   | accomplishments | 30 | true |
   | scholastic-record | 40 | true |
   | other-achievements | 50 | false |
   | college-report | 60 | true |

3. Keep or edit supported labels/booleans. Run typecheck, lint, and the portfolio
   tests before restarting the **test** backend. Do not edit the generator files.
4. Reopen the summary/preview in the Android test app and generate both formats.
   Confirm the new order, TOC targets, one applicable Creative Title per section,
   original evidence page order and saved College Report responses. Inspect the
   same files in a PDF reader and Microsoft Word. This physical QA is pending.

The shipped version 1 keeps the category order, enables
all sections and TOC, and retains applicable Creative Titles. `required` defaults
to false: no authoritative new mandatory-answer/section policy is invented.
Required flags are exposed to validation/planning and clients as advisory
metadata, **not** new missing-section export blockers. Existing title-page,
evidence, form-PDF and ownership validation still applies.

## Inclusion and Creative Titles

- Disabled sections contribute no pages, title, TOC entry, storage reads or
  College Report rendering. Stored artifacts/responses are never changed.
- Enabled sections follow template order. Folder/date/creation/id ordering and
  ordered attachment pages within a section remain deterministic.
- Optional `creativeTitles` maps on the existing owned portfolio record hold
  student-authored plain text (supported section keys, at most 200 characters).
  Summary's **Edit Section Creative Titles** action saves through existing
  owner-scoped PATCH; reopening/prefilling/exporting preserves it. Blank text
  clears a saved title. Disabling a section or title rule retains that text.
- `generateCreativeTitle:true` uses that saved text once before the section's
  evidence, even with multiple files. No upload is required. No text is invented
  when none is saved. Old single-page Creative Title uploads still serve as the
  cover when there is no saved text. Multiple legacy covers, a multipage cover,
  or both a saved title and legacy cover fail actionably rather than discard any.
- Chapter pages (`includeSectionHeaders`, student-editable, on by default):
  every section opens on a "CHAPTER N" page with its name in large type, so each
  content type (CV, Certificates, ...) is clearly labelled. A typed Creative
  Title becomes that page's heading with the section name under it. An uploaded
  Creative Title file comes right after it and fills its page. Folders in
  Certificates and Accomplishments (and in any section with several folders)
  also open on their own page. Turning chapter pages off keeps the lettered
  folder headings, and only a typed Creative Title gets a page.
- `generateCreativeTitle:false` deliberately excludes both the optional text
  cover and legacy creative-title artifact from this export only.
- PDF TOC numbers are measured from the actual filtered page plan. DOCX entries
  link to bookmarks and end in Word page-number fields, which stay blank until
  Word updates them (Ctrl+A, then F9), so a number is never invented. TOC can
  be omitted cleanly. Empty sections add no generic metadata/cover pages.

Legacy portfolios without `creativeTitles` or a template association use the
current effective template. This is not a historical template snapshot system.
The additive optional map needs no index change, migration or production seed.
The College Report's separate 10-section/62-item questionnaire template is not
repurposed as a portfolio template and its source wording remains unchanged.

## Safety, performance and limits

Both generators share `planPortfolioSections`; rendering-specific code remains
separate. No owner ID, template ID, HTML, CSS or executable structure is accepted
from students. Evidence reads/rendering stay sequential and bounded. Existing
font caching, no-form PDF reserialization avoidance, direct raster PNG reuse,
PNG ZIP storage, source limits and explicit unsupported/corrupt failures remain.
Disabling College Report also avoids its database read. No export timeouts were
increased and no dependencies were added.

Global PDF sizing/margins/body typography: **DEFERRED UNTIL INTERVIEW**, unchanged.
Unsupported: arbitrary page layouts, complex unimplemented formatting, new
artifact types/sections, font/margin editors, drag-and-drop design, user HTML/CSS,
scripting, AI interpretation of future dean instructions, student activation,
per-college active scopes and historical template pinning. Such changes need
separate approval and implementation; SO3 covers the supported structure only.

## Page design (version 2, Dec 28 2026)

PDF and DOCX follow the page order and layout of a senior's approved portfolio,
not its colors or artwork; nothing from that portfolio is stored in the repository.

- Title page: a seal at each margin with the school name in script (Pinyon
  Script, only when it is typed in mixed case) and the program between them; the
  course block; the title; "by" the student; and "Presented to" the instructor.
  Built-in labels are not printed; a label the student rewords is. Long details
  first use up the open space, then a second page (DOCX asks to shorten them).
- Contents: "Chapter N: name", then folders, then files, with dot leaders.
- Chapter and folder pages: plain white, with dark Poppins headings that shrink to
  fit, never splitting a word. No background or accent color, so portfolios do not
  all carry one student's design (lloyd, Dec 29 2026).
- Pictures, and one-page PDFs in Certificates and Other Achievements, sit under
  their heading with the description and reflection below them. Prose is
  justified; lines typed with a dash or bullet become bullets. All other PDFs
  keep their pages whole, one per sheet, above a 40pt strip for the page number.
- Projects in Accomplishments open with a title page.
- Body text is Arimo 12 at 1.5 lines. PDF page numbers sit at the bottom right,
  except on the title, contents, chapter and cover pages. No running heads.
- College Report: italic prompts, 9pt tables with thin black rules, `/` marks.

`designVersion` tells which built-in defaults a saved format was made with. The
app saves a full copy of the defaults it showed, so a copy without the number is
compared with the first design's defaults, and those values follow the current
design (`upgradeTemplateOverrides`). Anything the student changed is kept.

## Student-editable title page, font and College Report (per portfolio)

When a dean or adviser prescribes a different format, students change it in the
app (Summary → Customize Format). It is saved per portfolio in
`templateOverrides`, next to `sections` and `includeTableOfContents`:

- `designVersion`: optional integer, see above.
- `includeSectionHeaders`: boolean, see above.
- `titlePage`: `title`, `subtitle` (empty removes the line; empty by default, and
  a saved copy of the old `Standard Title Page` placeholder counts as empty), `institution`,
  `showProgram`, `showSeal`, and `fields` (`key` from `fullName`,
  `yearAndSection`, `schedule`, `instructorName`, `course`, `courseCode`,
  `semesterAndYear`; optional `label`, `order`, `enabled`).
- `typography`: `fontFamily` (`noto-sans`, `arimo`, `tinos`), `fontSize`
  (`11`, `12`), `lineSpacing` (`default`, `single`, `one-half`, `double`).
  Arimo and Tinos are OFL fonts in `backend/assets/fonts/`, metric-compatible
  with Arial and Times New Roman. `default` is 1.5 lines in both formats.
- `collegeReport`: `sections` (`id`, optional `enabled`, `prompt`) and
  `questions` (`key`, optional `enabled`, `text`). These change the export only;
  the questionnaire students answer and their saved answers are unchanged. A
  section whose questions are all hidden is left out.

`GET /portfolios/template` returns the defaults as `titlePage`, `typography` and
`collegeReport`. Every value is validated as plain text or a fixed choice; no
HTML, CSS or arbitrary fonts are accepted. Unset values keep the defaults.
