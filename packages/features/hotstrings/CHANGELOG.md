<!-- packages/features/hotstrings/CHANGELOG.md -->

# @ergopti/hotstrings

## Unreleased

- Typography while typing follows the rules of each of the 21 interface languages.
- Typography while typing: the rules in `src/common/dynamic/typography/`, their data in
  `catalog/common/typography.json` and `tests/common/unit/typography_vectors.json`.
- Created from the app's shared tree: the Lua engine in `src/common/`, its two
  generated tables in `_generated/engine/`, and the cross-driver vectors in
  `tests/common/unit/`. The app still reads them at their old paths through
  module mounts.
- `matcher/opportunity.lua` and `matcher/reminder.lua`: recognise a text typed
  by hand that a hotstring produces, and decide between a reminder and an erase.
