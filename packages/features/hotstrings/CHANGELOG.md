<!-- packages/features/hotstrings/CHANGELOG.md -->

# @ergopti/hotstrings

## 0.1.0

- First version on npm: the web adapter and the catalog it reads, by family, with the license of each
  section that was built from data of others.

- `matcher/automatic_space.lua`: whether a space follows a hotstring the magic key expanded,
  and what the next character does to it, on `tests/common/unit/automatic_space_vectors.json`.
- `matcher/sentence_language.lua`: a rule kept out because a word of another
  language fires it (`même`, kept out for English) fires again where the words
  before it show that the sentence is not in that language.
- Typography while typing follows the rules of each of the 21 interface languages.
- Typography while typing: the rules in `src/common/dynamic/typography/`, their data in
  `catalog/common/typography.json` and `tests/common/unit/typography_vectors.json`.
- Created from the app's shared tree: the Lua engine in `src/common/`, its two
  generated tables in `_generated/engine/`, and the cross-driver vectors in
  `tests/common/unit/`. The app still reads them at their old paths through
  module mounts.
- `matcher/opportunity.lua` and `matcher/reminder.lua`: recognize a text typed
  by hand that a hotstring produces, and decide between a reminder and an erase.
