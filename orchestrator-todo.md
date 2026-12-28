# Orchestrator TODO (maintainer's requests, kept up to date; done items are removed)

Updated: 28 December 2026, 10:05 Paris. Mirrors the section « Maintainer's requests in progress » of TODO.md on dev; this copy on branch `coordination` is updated at once, TODO.md with each landing.

## Requests of the maintainer, not done yet
- [ ] Feature freeze until the prerelease (decided 28 Dec 09:10): sessions only finish, repair, merge.
- [ ] Land batch-2 on dev (local b30 `batch2` 977e5111da; Lua port of corrector-2's rules merged, word-context equal on Java, LuaJIT and Lua 5.4; JS gate check running, then its push hook ~1 h). Contains: keyboard-more-4-b1 (lambda fix), batch-1 (clips-2, reviews-2, loops, roadmap, corrector-2 model, 7 mutation lots, parity-to-phones, ci-green-21, corrector-computers), speed-2-b1, settings-2-b1, ios-comfort-2-b2, core-clipboard, core-layouts, core-tap-hold, core-hotstrings, parity-to-computers, restructure-final part 1, dev 726a445b87, ci-green-25, ci-green-23-shrink, APK budget 1,065,632, site-final picks with the approved privacy page, keyboard-bar-yields (option B, merged with settings' Tools.order), phone pictures drawn again.
- [ ] Then land on dev, merged onto batch-2: keyboard-bar-yields f8d810f883 (Android 14 turn repair; merge conflicts in Clavier.onCreateInputView/onStartInputView: keep Opening.begins + regain() with the repair), keyboard-feel-2 (b1d44ee268 local / 8a3cada2d6), keyboard-hardware-3-b2 (from 267806746c), features-documented-b2 (from ed9348f0e1), restructure-final parts 2–4 (a665417b59), shared-core-study d14b99e225 (re-init 3 ratchets on the tip).
- [ ] dev CI green → prerelease v2.0.0-dev.1. Open blockers: Windows « g » key lost in keymap-gestures (CI session); Mac capacity. Maintainer's yes: one rerun of a Mac job failed only on a GitHub download when it is the last red.
- [ ] Paste TODO.md's night section (/tmp/w/todo-section.md content, 132+ lines) into TODO.md with the landing.
- [ ] Then, alone in the repository: `_shared` → `common` rename and the rest of the restructuring (restructure-final session; blockers in docs/plans/restructure-final.md §5), one more green CI → second prerelease.
- [ ] Grammar, spelling and conjugation correction ON BY DEFAULT on the phones (Android, iOS) and the computers (Windows, macOS, Linux), same answers everywhere (« tu a fait » → « tu as fait »): French and English now (session « grammar correction », branch `grammar-default` from corrector-computers; lands after the prerelease); rules as data per language.
- [ ] Grammar correction for every other language (German, Spanish, Italian, Portuguese, Dutch, …), from the same per-language rule data.
- [ ] Keep every restructuring script: rename-shared-to-common.cjs becomes tools/maintainer/rename-folder.cjs (anchor or path + new name, keep rules as data per move), beside move-folder.cjs and move-to-package.cjs, test on planted trees, drill script kept, documented in tools/maintainer/README and a skill; the structure-plan tools (tools/audit/structure/*) are kept and fixed, the 2026-11 rules moved out as data.
- [ ] No repository path written in code: every path from manifest/paths.json (readers exist for JS, Python, shell, Lua, AutoHotkey; missing: Swift, Java/Kotlin, Go, workflows); repo-path-literals ratchet 9,494 literals in 2,162 files → 0, lowered in each commit, then a hard gate. Plan in docs/plans/restructure-final.md §5.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain (delete only branches checked as landed).
- [ ] Keep this list and TODO.md up to date: every request of the maintainer goes in, every done item goes out.

## Decisions of the maintainer (28 Dec 08:50)
Mac rerun on download failure: yes. Geometry floor site-en/de 276 → 272: yes. APK budget « whole file » 1,065,632: yes. Android bar: option B (« Laisser mon texte tranquille » gives way when room is short). Privacy text of the phone keyboard: approved (per the site session).

## Open sessions
CI, restructure-final, site, keyboard-more (Android 14 turn repair), keyboard-feel, keyboard-hardware, self-doc, grammar correction (new, lands after the prerelease).
