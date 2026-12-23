<!-- packages/features/hotstrings-web/CHANGELOG.md -->

# @ergopti/hotstrings-web

## Unreleased

- A rule whose output is its own trigger now masks the shorter rules under it, as
  in the three drivers; it used to let them fire.
- `TypographyEngine`: apostrophes, quotation marks, no-break spaces, ellipses and
  dashes while typing, the browser port of the shared rules.
- Moved to `packages/features/hotstrings-web` with the module template: the
  code is in `src/web/`, the tests in `tests/web/unit/`; the package entry and
  its editor entry keep their names.
