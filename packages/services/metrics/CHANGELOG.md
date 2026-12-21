<!-- packages/services/metrics/CHANGELOG.md -->

# @ergopti/metrics

## Unreleased

- Added the ledger row format 2 (`catalog/common/ledger_rows.json`,
  `src/common/journal/row_format.lua`): one rule cuts the typing ledger into
  rows on Windows, macOS and Linux, and each keystroke keeps only the metadata
  a reader uses.
- Created from the shared metrics engine, its data and its dashboard helpers,
  served to the app at their old paths by generated mounts.
