<!-- docs/howto/debug-a-windows-keyboard-stall.md -->

# Debug a Windows keyboard stall

Windows silently removes a low-level keyboard hook whose callback runs longer
than its `LowLevelHooksTimeout`: keys then stop answering or lag until the hook
is back. The driver's guard,
`apps/ergoptia/src/windows/platform/input/keyboard_hook_guard.ahk`, reinstalls it
while the keyboard is idle and runs a stall watchdog.

1. Open the logs, under `%LOCALAPPDATA%` in the folder that
   `apps/ergoptia/src/_shared/core/fs/data/paths/app_dirs.toml` names
   (`[logs.windows]`).
2. Search for `[HotPath] Keyboard hook stall`: the line names the culprit.
   `Main thread busy` only means late timers behind a thread that still
   pumps messages, not a stall.
3. Collect a field report with
   `powershell -ExecutionPolicy Bypass -File tools/dev/field-report/collect-windows-field-report.ps1`
   (`-LogsDir` when the logs moved). It scrubs the logs, records the other
   remappers, the CPU per driver and any second driver, and writes its
   analysis beside them. `python3 tools/dev/field-report/field-todo-summary.py --os windows --report <folder>`
   gives the verdict per field point.
4. Reproduce: suspend the driver process in Process Explorer while typing;
   the watchdog must log the stall and the hook must come back.
5. Tune only through `apps/ergoptia/src/_shared/core/timing/data/constants.toml`
   (`[adapters]`, the `keyboard_hook_*` intervals), never with a literal.
6. A fix that adds a long synchronous path must serve the hook as the menu
   renderer does (`KeyboardHookGuard_ServeHook`). The background is in
   [Windows and AutoHotkey](../../apps/ergoptia/docs/memory/windows-ahk.md) and the live checks in
   [Windows maintainer checks](../../apps/ergoptia/docs/tooling/windows-maintainer-checks.md).
