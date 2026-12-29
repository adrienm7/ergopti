# Orchestrator TODO (maintainer's requests, kept up to date; done items are removed)

Updated: 29 December 2026, 09:10 Paris. Mirrors the section « Maintainer's requests in progress » of TODO.md on dev; this copy on branch `coordination` is updated at once, TODO.md with each landing.

## Requests of the maintainer, not done yet
- [ ] Feature freeze until the prerelease (decided 28 Dec 09:10): sessions only finish, repair, merge.
- [ ] Push batch-3 to dev (in the pre-push hook since 08:55 Paris). batch-3 tip acfc93334a = batch-2 648fc708d0 + keyboard-hardware-3-b2 2429be909b + keyboard-bar-yields f8d810f883 + ci-green-26 acd665bc1d + ci-green-27 6cfcba4139 + features-documented-b3 7d12fb9fa2 + ci-green-28 d37107ddb0 (iOS: 155 tests, 0 failures by hand) + check-scans records. Send the dev SHA to the CI session, which follows the run.
- [ ] dev CI green → prerelease v2.0.0-dev.1 → send the APK. Maintainer's yes: one rerun of a Mac job failed only on a GitHub download when it is the last red.
- [ ] Windows update proof (decided 29 Dec, « deux tests »): two blocking proofs on ci-green-29 after the dev push. (A) from the published 1.2.1-dev.7, click after « Driver fully initialised », limit written in the script; (B) from the current build, click during its slow start.
- [ ] Paste TODO.md's night section (/tmp/w/todo-section.md content) into TODO.md with the landing.
- [ ] Then, alone in the repository: restructure-final parts 2–5 (head 12ffdb6c, with tools/maintainer/rename-folder.cjs), `_shared` → `common` rename and the rest of the restructuring; shared-core-study d14b99e225 (re-init 3 ratchets on the tip); one more green CI → second prerelease.
- [ ] Grammar, spelling and conjugation correction ON BY DEFAULT on the phones and the computers, French and English now (branch `grammar-default` 51341a2475; lands after the prerelease; left: a switch in the computers' menus, real-device checks, subjunctive, nous/vous, participle gender, person slips in the mistake generator).
- [ ] English autocorrection with no magic key: « u » → « you », « i » → « I » (done on `grammar-default` 51341a2475; after the prerelease; left: real-device checks).
- [ ] Grammar correction for every other language, from the same per-language rule data.
- [ ] Keep every restructuring script (rename-folder.cjs done on restructure-final; structure-plan tools kept and fixed, 2026-11 rules as data).
- [ ] No repository path written in code: every path from manifest/paths.json (missing readers: Swift, Java/Kotlin, Go, workflows); repo-path-literals ratchet 9,494 → 0, then a hard gate.
- [ ] touch-keyboard npm package is at its size budget (two catalog files kept out of it); the next data added needs room.
- [ ] Emulator run (android-emulator.yml) on the dev tip: the home row repair on Android 14 to 16 is not yet confirmed there.
- [ ] Archive each session once its work is on dev; at the end only main, dev, gh-pages, sparkle-appcasts, coordination branches remain.
- [ ] Keep this list and TODO.md up to date.

## Open sessions
CI (follows the dev run, then ci-green-29), restructure-final, grammar, keyboard-hardware and self-doc (both done; archived once dev holds batch-3).

## Found, to fix after the freeze
- Android run-tests: JaCoCo appends to `out/coverage-*.exec`; a record cut by a full disk breaks later reports. Remove the records at the start of a run.
- Merging iOS settings.toml by union kept a row both used and skipped (fixed in 79cd9818de); the AHK gate leaves untracked apps/ergoptia/src/windows/tests/.ergopti_native_retirement_child_*.ahk behind.
