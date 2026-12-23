---
name: i18n
description: Add or change user-facing text in all 21 locales through the i18n package (en.json first, backfill, generated driver mount, translation gates). Use for UI labels, dialogs, menus, tooltips, onboarding, WebView pages or messages, a missing or unused locale key, or "ajoute une traduction", "texte de l'interface", "traduis", "add a UI string", "translate".
---

# User-facing text

`AGENTS.md` makes developer text English and routes user-facing French through
this skill. French is not hardcoded: every user-facing string goes through the
i18n system in **all 21 languages**. This includes WebView UIs (metrics,
download window, onboarding), not just native menus.

Never hardcode a UI string anywhere. There is exactly one narrow exception, and
it is documented in code where it applies: a fatal pre-boot error modal that
fires before i18n can be loaded.

## Where the strings live

```
packages/services/i18n/locales/
├── en.json    ← canonical key set (tracked)
└── fr.json … zh.json   (20 more, tracked)
```

The drivers read a generated, byte-identical mount of this folder at
`apps/ergoptia/src/_shared/core/i18n/data/locales/` (restructure plan
section 9.12): edit the package, never the mount, and run `npm run gen`.
The Windows driver keeps its gitignored self-healing `*.tsv` fast-parse cache
beside the mount — never edit it, never commit it.

21 locales: `ar cs da de en es fr he hi it ja ko nl no pl pt ru sv tr uk zh`.

The `.tsv` files are a regenerated parse cache (`project-locale-fast-cache`).
Only the `.json` is the source. Editing a `.tsv` does nothing durable.

## Procedure

1. Add the key to **`en.json` first** — it is the canonical key set that every
   other locale is diffed against.
2. Propagate to the other 20. `python tools/locale/check_locales.py --fix` is the
   backfill tool; review what it writes rather than trusting it blindly.
3. Reference the key from code via the i18n accessor — never inline the text.
4. Run `npm run gen` so the drivers' mount matches the package, then the gate:
   `npm run test:js` carries the translations audit (`tools/lint/audit-translations.cjs`,
   no unused key) and `tools/test/test-locale-catalogue-complete.cjs` (every locale
   has every key of `en.json`).

A missing key in one locale fails CI. Adding an English string "temporarily"
with the intent to translate later does not survive the gate — do it in the same
commit.

## English texts are American

`en.json` and every other English text a user reads is American: color, behavior,
license, canceled, catalog, "check a box". `tools/lint/american-english.toml` holds
the words and the exceptions; `npm run lint:american-english` checks the texts for
users and the commit hook the lines you add elsewhere. `npm run fix:american-english`
rewrites them. A British spelling that is right (a word the user types, a quotation)
goes to the exceptions of that file, with its reason. Keys keep their spelling.

## Reviewing

When reviewing a diff that adds UI, check for the string literal, not the key:
a hardcoded French label reads naturally and slips through review precisely
because it looks correct to a French speaker.
