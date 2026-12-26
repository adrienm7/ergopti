# Mutation lot core-macos: handover

Branch `mutation/core-macos` at `1df87c4b99`, closed: every commit is pushed. Lane
`macos`, configuration `tools/mutation/modules/core-macos.mutation.json` (14 targets,
103 files: `{ergoptia.macos}/core`, `clipboard` and
`metrics/adapters/clipboard_telemetry.lua`).

    node tools/mutation/run.cjs tools/mutation/modules/core-macos.mutation.json --workers=4 --report=core-macos.json

## State

- Complete run of 93 files on `be76d9bb90`: 27,608 mutants, 27,288 killed, 270
  equivalents with their reasons, 44 timeouts, 5 invalid, 1 survivor. That one was
  settled and its two files measured again at 100 %.
- The 10 files added since (`core/process`, the clipboard files) were measured one
  by one: 100 % of 2,145 mutants, no equivalent.
- No survivor is left, so there is no survivor list. The whole configuration was
  not run again as one since `be76d9bb90`: do it after the merge.

## Repairs, each with a test seen red

`d024e59c9e`, `c740b00259`, `3a808f78aa`, `58b44fc150`, `9cfdfc42db`, `b39a7eb953`,
`b72e2b501a`, `634c69ad77`, `8f63566e97`, `671d2cb0f1`, `e456b01ab2`, `cab42f9e3c`,
`34ccd8f2da`.

## At the merge with dev

- The branch started on dev `30acefd8fc`. Conflicts seen on 2026-12-25:
  `core/fs/adapters/file_system.lua`, `ledger_rewrite_files.lua` (keep dev's
  `flush = nil`), `os_api_purity_ledger.lua`,
  `tests/support/core/fs/memory_world.lua` and `memory_native.lua`; regenerate the
  site figures, the quality baseline, the folder bounds and
  `docs/platform-parity-table.md`.
- `f4f14689f0` settles the tests that dev's changes broke, except three purity
  counts to set again in `os_api_purity_ledger.lua`.
- `clipboard/` is a generated copy of `packages/services/clipboard/src/macos`: edit
  both.

## Not pushed, and not needed

The local drafts branch `mutation/core-macos-drafts` (old working notes, refused by
the hook). Its Swift test package lives on in `mutation/swift`.
