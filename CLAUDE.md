# GradPort (ProPort)

Flutter app (`lib/`, `test/`) plus a Fastify/TypeScript backend (`backend/`). The app has only a student role.

## Portfolio format (student-editable)

Students change the generated portfolio's format per portfolio on **Summary → Customize Format**, so a new dean's or adviser's prescribed format needs no code change. It is stored in the portfolio's `templateOverrides`, validated in `backend/src/modules/portfolios/portfolio-template.ts`, and applied to both PDF (`portfolio-generator.service.ts`) and DOCX (`portfolio-docx.ts`):

- `sections` and `includeTableOfContents`: section order, labels, on/off, Creative Title, TOC.
- `titlePage`: title, subtitle (blank removes it), school name, seal and program on/off, plus labels, order and visibility of the title-page details (`portfolio-title-page.ts`).
- `typography`: font `noto-sans` / `arimo` (looks like Arial) / `tinos` (looks like Times), size 11 or 12, line spacing `default` / `single` / `one-half` / `double`. Arimo and Tinos live in `backend/assets/fonts/` (OFL). `default` keeps PDF double and DOCX 1.5.
- `collegeReport`: hide or reword sections and questions, for the export only. The questionnaire students answer and their saved answers never change. Students cannot add questions.

With nothing customized, the output is the same as before. The details are in `backend/docs/portfolio-templates.md`.

Flutter side: models are in `lib/services/portfolio_template.dart`. The screens are `lib/screens/portfolio/customize_portfolio_format_screen.dart` and `customize_college_report_screen.dart`. Tests are `test/portfolio_format_options_test.dart` and `backend/tests/portfolios/portfolio-format-options.test.ts`.

Not wanted for now: sharing or importing templates between students, a server-side default template, and editable margins.
