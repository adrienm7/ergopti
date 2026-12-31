# coverage_windows_end: what is left

Branch `mutation/coverage_windows_end`, e94e620d5703f16e93f350ba5bf39be598260518, on GitHub through its hook. integration-22 is in it, integration-23 is not.

Whole Windows measure of 31 December, 13:00 Paris (`node tools/mutation/ahk-line-coverage.cjs --report=<json>`): 156,750 of 156,878 lines run, 99.92 %, 128 left. It was not measured whole again after the later commits.

- `metrics`: 1 line, the prefetch of a linked folder; only a real Windows runs it, its reason is in the ledger.
- `menu`: 76 lines, owned by the two menu sessions.
- `ai`: 18 lines, owned by the two ai sessions.
- `settings/engine` and its migration: 8 lines, owned by the settings session.
- `updater`: 3 lines, owned by the updater session.
- The areas of the main orchestrator: 22 lines, among them `Ergoptia.ahk` 870 and 1808.
- `tools/mutation/modules/settings-windows.mutation.json`: 25 equivalents whose source line is gone; `menu-windows-tray-clipboard`: 2. Not removed, they belong to other lots.
- `packages/features/touch-keyboard/src/common/emoji_catalogue.js` (the new emoji search) was never judged by mutation. Its entry `src/node/index.js` was: 37 mutants, 34 killed, 3 equivalents.
- `docs/plans/mutation-lots/outside_lots_pages.md` line 30 still says that this entry is to measure.
- `key-combination-cohorts-run.test.js`, « a run past its time is killed »: failed once under load, passed three times alone. Cause not looked for.
- Not run in this container, CI has to: `ergopti-core` (no cargo), ios, swift-launcher, the native Linux updater, HTTP, nix and portable network gates, the two Windows proxy end-to-end gates.
- To try on a real Windows: the metrics prefetch with a data folder that is a link; a new metrics identity is written and read back at the first start. Nothing particular on macOS or Linux.
