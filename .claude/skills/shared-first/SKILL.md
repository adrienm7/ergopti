---
name: shared-first
description: Put every new feature, setting, default, list, text, rule or engine in the shared module first, generate it into each system, and guard it with shared cases that every port replays. Use before adding or porting any behavior, setting or data, on any system (Windows, macOS, Linux, Android, iOS, site), or for "nouvelle fonctionnalité", "porte sur", "ajoute un réglage", "add a feature", "port this to", "new setting".
---

# Shared first

The maintainer's rule (27 December 2026): nothing is written twice. Code
shared by every system lives once; a system's folder (`src/windows`,
`src/macos`, `src/linux`, `src/android`, `src/ios`, the same folders in
`packages/*/src`, the site's adapters) holds only that system's adapters,
which call its own APIs. The plan and its figures are in
`docs/plans/shared-core.md`.

## Before writing a line

1. **Is it data?** Settings ids, defaults, ranges, lists of words or keys,
   texts, limits and rule tables go into the owning module's data
   (`packages/<module>/catalog`, `config.schema.json`, the phone settings
   `packages/features/touch-keyboard/catalog/common/settings/pages.json`, an
   i18n catalogue), never into a system folder.
   Each system reads it at run time or gets it generated: Android through
   `make-data.cjs` (`Shared.Settings`, `Shared.Defaults`), the computer
   drivers through `codegen-config-keys.cjs`, iOS from the catalogue.
2. **Is it an engine?** Pure computation (parsing, matching, correcting,
   deciding) is written once. The maintainer chose (27 December 2026) one
   Rust core, the crate `ergopti_core`, called by JNI on Android, a static
   library on iOS, the one Windows DLL through `DllCall`, a Lua C module on
   macOS, LuaJIT FFI on Linux and WebAssembly on the site. It lives in
   `packages/core/ergopti-core` (the sums first; its README says how to add an
   engine and its adapters). Never start a new port of an engine
   into a system language. A port already in progress keeps its shared cases,
   so the core can replace it.
3. **Is it glue?** Hooks, injection, windows, menus, files and permissions
   stay in the system folder, as thin as possible, behind the shared engine's
   interface.

## Checklist for a new behavior

- Shared data or shared engine first, as above.
- One shared case file (`packages/<module>/tests/common/...`) that every
  implementation replays: the core's tests and each system's binding test.
  A behavior with no shared case cannot be ported.
- A setting gets one default, in its catalogue; a system reads the generated
  constant (`Shared.Defaults.<ID>` on Android), never a literal.
- Measure what is still duplicated, before and after:
  `node tools/audit/shared-core-inventory.cjs` (behaviors, lines per
  language, which languages replay the shared cases, data written twice).

## Gates

- `npm run test:adapter-only-folders`: a new list of strings, named number
  constant, text or regex in a system folder fails. A value of the system's
  own API says so on its line: `system-api: <reason>`.
- `npm run test:cross-language-duplicates`: the same string set, constant,
  regex or text in two systems' folders fails, whatever the languages.
- `npm run test:phone-pages`: Android and iOS show the same pages, sections and
  rows, in the same order (`packages/features/touch-keyboard/catalog/common/settings/pages.json`, the one manifest of the
  phones). What a system lacks is grayed there, never hidden: `platforms`,
  `"unavailable": "grey"`, `reason_key` (a `platform_reason.*` of the i18n
  package), and `"pending": true` when nobody wrote it yet; the list of those
  only shrinks. A page, a section, a row, and a line of a slot (`lines`) take
  these fields. A row Android draws by code says `"byCode": ["android"]`;
- `npm run test:phone-setting-ids`: a setting a phone stores must be declared
  in the shared pages (with `platforms` when only some systems have it), or
  its line says `local-state: <reason>`.
- `npm run test:phone-setting-defaults`: a phone setting default typed again
  in Java, or one that disagrees with `pages.json`, fails; the existing
  copies are a ratchet that only goes down (`--shrink` after a migration).
- `node tools/audit/shared-literal-inventory.cjs`: the values the macOS and
  Linux drivers type by hand, ratcheted.
- `npm run test:config-key-literals`: config keys and menu command ids
  spelled by hand, ratcheted.

A ratchet only goes down. Creating a new ratchet for debt that exists today
is fine; raising one never is.
