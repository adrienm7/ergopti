<!-- docs/audits/todo-tests-2026-12-24/README.md -->

# Manual checks before 2.0.0: who can close each box (2026-12-24)

Every open box of the three `TODO-tests-*.md` files was read once, against the code, the workflows and the proofs
already in the repository at commit 1260a35e38 (`dev` fe3b39d56f plus the `v2-drawn-keyboards` branch). The aim: know
which checks a machine can take over, so that only what needs a person stays with a person.

| File                                | Boxes | Done by CI | Stale | Duplicate | Code left | A machine can do it | A person must do it |
| ----------------------------------- | ----- | ---------- | ----- | --------- | --------- | ------------------- | ------------------- |
| [TODO-tests-linux.md](linux.md)     | 78    | 0          | 1     | 1         | 0         | 25                  | 51                  |
| [TODO-tests-windows.md](windows.md) | 153   | 2          | 0     | 0         | 1         | 60                  | 90                  |
| [TODO-tests-macos.md](macos.md)     | 163   | 1          | 1     | 3         | 2         | 17                  | 139                 |
| Total                               | 394   | 3          | 2     | 4         | 3         | 102                 | 280                 |

## Limits

- The repository was read; no check was run and no workflow result was opened for these lists. « Done by CI » means that
  the job exists and checks the whole point.
- « A machine can do it » is a judgment of what the existing harnesses allow. None of these checks was tried.
- The verdicts of the boxes that were closed were read a second time before closing; the others were not.

## The rule that closes a box

A container or CI run closes a box when it covers the whole point (decision of 2026-12-24 in
[maintainer-decisions.md](../../memory/maintainer-decisions.md)). A run that covers a part only shortens the text of
the box. No Linux box is wholly covered by a run kept today; the nearest one is `kde_input_sources_live`, which lacks a
really typed next letter and the order of `kxkbrc`.

## Closed with this audit

`exe_details` (Windows), `update_window_right_margin` and `karabiner_variants_signed` (macOS), and the dead editor half
of `physical_shortcut_delivery` (Linux). `native_tls_fixture` (Windows) stays open: its warning click for the user's
own certificate store is never opened by CI.

## Where to start

1. **Windows, about 45 boxes in one job:** `tools/maintainer/windows-live-checks.cjs` already boots the real app, clicks
   real tray rows and types from another process, but no workflow calls it. A `windows-latest` job for it is the main
   lever; `tools/diagnostics/windows_update_proof.py` takes the update boxes.
2. **Linux, about 20 boxes:** the live daemon under Xvfb or a headless desktop, with the harnesses of
   `apps/ergoptia/src/linux/tests/hardware`, several of which no workflow calls.
3. **macOS, 17 boxes:** scenarios for `tools/diagnostics/macos_launch_gate.py` and a system proxy rig with
   `networksetup`. Most of the rest needs the Accessibility permission, which a hosted Mac cannot give.
