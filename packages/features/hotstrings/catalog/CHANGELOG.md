<!-- packages/features/hotstrings/catalog/CHANGELOG.md -->

# @ergopti/hotstrings-catalog

## 0.1.0

- First version on npm: `listSections` and `readSection`, and the TOML files. Each section says its
  license and its credit.

- Created from the app's `_shared/hotstrings/data/`: the shared rules in
  `common/`, the French and English packs in `languages/`. The app still reads
  them at their old paths through module mounts.
- French and English magic-key packs gain everyday, office, student and
  developer abbreviations (`ttlm★`, `tkt★`, `lgtm★`), and a French polite
  formulas section (`jrvv★`).
- French autocorrection puts back forgotten accents (`etait` → `était`) in a
  new section, with words shared with another language in a second one, off in
  the recommended set. The word forms were selected with Lexique 4.10
  (CC BY-SA 4.0, www.lexique.org).
- `apres` no longer becomes `âpres`: it becomes `après`.
- English autocorrection gains a section of common misspellings (`recieve` →
  `receive`, `definately` → `definitely`). The list was written for this
  project; public word lists only served to check it, and none is copied.
- `common/function_words.json`: the small words of five languages that say which
  one a sentence is written in.
