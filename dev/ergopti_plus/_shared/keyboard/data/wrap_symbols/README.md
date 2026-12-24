# wrap_symbols (shared data)

## Purpose

Ordered catalogue of wrap-selection symbol pairs (`wrap_symbols.json`) used by the Windows, macOS and Linux drivers to build the "wrap selection" sub-menu and the typed-symbol lookup. Groups (delimiters, quotes, formatting, dashes, decorative brackets, punctuation, bars and operators, signs) carry an `i18n` key that each menu resolves to a named sub-menu; the catalogue is the SSoT so adding a new pair requires only one file edit.

## Key files

| File                | Description                                                                                                       |
| ------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `wrap_symbols.json` | Ordered `groups`, each with an `i18n` label key and a `pairs` array of `{left, right}`; rendered by every menu UI |

## Group and pair fields

| Field                       | Meaning                                                                                                                                                                                                 |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| group `default_enabled`     | The whole default-enabled policy: a pair wraps by default only in a group that declares it true (the delimiters, the quotes and the formatting marks). « Restore » returns to it; a user's choice wins. |
| group `i18n`                | The group's short name. The menu title appends sample symbols generated from the group's own pairs (`WrapPair.group_sample`), so they never drift.                                                      |
| pair `show_codepoint: true` | The menu label carries the code point (`‑  U+2011`): the dashes look alike, and a row titled `-` alone is a separator for the shared menu renderer.                                                     |

The test-wrap-symbol-catalogue-policy JS gate pins the groups, their defaults,
the ASCII punctuation coverage, the title samples and the code point labels.

## Editing rules

1. Add or reorder entries in `wrap_symbols.json`.
2. For a new group, add its `i18n` key to every locale file in `packages/services/i18n/locales/`.
3. The drivers pick up the change on next reload — no driver-side code edit needed.

## Delimiters and triggers are separate

`left` is also the canonical key of the per-pair enabled state, and `right` may
equal `left` for a symmetric pair. A delimiter may carry spaces so the output
keeps them (the French guillemets are `"« "` and `" »"`), but the key a user
types is the bare glyph, or the glyph with a non-breaking space. Every driver
therefore matches a trigger after normalisation and keeps the catalogue
delimiters for the output; the shared Lua helper is
`_shared/keyboard/engine` (`trigger_keys`, `register`). Two pairs may share a
glyph (the standard curly pair and the lower-quote pair both use `“`); the pair
later in the catalogue wins that typed key, and a disabled pair never takes a key
from an enabled one.
