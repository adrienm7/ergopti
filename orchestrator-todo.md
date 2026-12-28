# Orchestrator TODO (maintainer's requests, kept up to date; done items are removed)

Updated: 28 December 2026, 15:25 Paris. Mirrors the section « Maintainer's requests in progress » of TODO.md on dev; this copy on branch `coordination` is updated at once, TODO.md with each landing.

## Requests of the maintainer, not done yet
- [ ] Feature freeze until the prerelease (decided 28 Dec 09:10): sessions only finish, repair, merge.
- [ ] Push batch-2 as branch `batch-2` (local b30 `batch2`; keyboard-feel-2-b1 8a3cada2d6 merged in at b8dd9ce058; every Android test passes; KeyboardView floor holds, 91.67 % with 5 new tests 4a59f84fb1; last red: bench « 7 draw, the same again.bytes » 0.9 KiB for 864 B, brought by feel-2's merge (0.8 KiB before it): the feel session is asked for keyboard-feel-2-b2, budget unchanged). Contains: keyboard-more-4-b1 (lambda fix), batch-1 (clips-2, reviews-2, loops, roadmap, corrector-2 model, 7 mutation lots, parity-to-phones, ci-green-21, corrector-computers), speed-2-b1, settings-2-b1, ios-comfort-2-b2, core-clipboard, core-layouts, core-tap-hold, core-hotstrings, parity-to-computers, restructure-final part 1, dev 726a445b87, ci-green-25, ci-green-23-shrink, APK budget 1,065,632, site-final picks with the approved privacy page, keyboard-bar-yields (option B, merged with settings' Tools.order), phone pictures drawn again.
- [ ] Then land on dev, merged onto batch-2: keyboard-bar-yields f8d810f883 (Android 14 turn repair; merge conflicts in Clavier.onCreateInputView/onStartInputView: keep Opening.begins + regain() with the repair), keyboard-hardware-3-b2 (from 267806746c), features-documented-b2 (from ed9348f0e1), restructure-final parts 2–5 (head 12ffdb6c, with tools/maintainer/rename-folder.cjs), shared-core-study d14b99e225 (re-init 3 ratchets on the tip), ci-green-26 FINAL acd665bc1d (642 of 642 on hosted Windows; NOT a6a50e76c9), then ci-green-27 (SHA to come: the Windows clipboard bitmap test and the WebKit walk race seen in dev run 52292179704). batch-3 is the one push to dev, after dev run 52292179704 ends.
- [ ] dev CI green → prerelease v2.0.0-dev.1. Windows « g » key repaired in ci-green-26 acd665bc1d; Mac capacity. Maintainer's yes: one rerun of a Mac job failed only on a GitHub download when it is the last red.
- [ ] Paste TODO.md's night section (/tmp/w/todo-section.md content, 132+ lines) into TODO.md with the landing.
- [ ] Then, alone in the repository: `_shared` → `common` rename and the rest of the restructuring (restructure-final session; blockers in docs/plans/restructure-final.md §5), one more green CI → second prerelease.
- [ ] Grammar, spelling and conjugation correction ON BY DEFAULT on the phones (Android, iOS) and the computers (Windows, macOS, Linux), same answers everywhere (« tu a fait » → « tu as fait »): French and English now (branch `grammar-default` 77a8d1d8be pushed, gates green but Android deferred on a Maven 429; lands after the prerelease; left: a switch in the computers' menus, real-device checks, subjunctive, nous/vous, participle gender, person slips in the mistake generator); rules as data per language.
- [ ] Grammar correction for every other language (German, Spanish, Italian, Portuguese, Dutch, …), from the same per-language rule data.
- [ ] Keep every restructuring script: rename-shared-to-common.cjs becomes tools/maintainer/rename-folder.cjs (anchor or path + new name, keep rules as data per move), beside move-folder.cjs and move-to-package.cjs, test on planted trees, drill script kept, documented in tools/maintainer/README and a skill; the structure-plan tools (tools/audit/structure/*) are kept and fixed, the 2026-11 rules moved out as data.
- [ ] No repository path written in code: every path from manifest/paths.json (readers exist for JS, Python, shell, Lua, AutoHotkey; missing: Swift, Java/Kotlin, Go, workflows); repo-path-literals ratchet 9,494 literals in 2,162 files → 0, lowered in each commit, then a hard gate. Plan in docs/plans/restructure-final.md §5.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain (delete only branches checked as landed).
- [ ] Keep this list and TODO.md up to date: every request of the maintainer goes in, every done item goes out.

## Decisions of the maintainer (28 Dec 08:50)
Mac rerun on download failure: yes. Geometry floor site-en/de 276 → 272: yes. APK budget « whole file » 1,065,632: yes. Android bar: option B (« Laisser mon texte tranquille » gives way when room is short). Privacy text of the phone keyboard: approved (per the site session).

## Open sessions
CI, restructure-final, keyboard-more (Android 14 turn repair), keyboard-feel, keyboard-hardware, self-doc, grammar correction (new, lands after the prerelease).

## Found, to fix after the freeze
- Android run-tests: JaCoCo `destfile` appends to `out/coverage-*.exec`; a record cut short by a full disk breaks every later report (« UTFDataFormatException »). Remove the records at the start of a run (fix + regression test, after the freeze).
