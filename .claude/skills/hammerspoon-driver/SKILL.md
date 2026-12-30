---
name: hammerspoon-driver
description: Apply the macOS driver's Hammerspoon and Lua invariants (hs.task GC pins, local-before-closure, async callback errors, hs.fs.dir, the purity ledger, controlled quit, absolute command paths). Use when writing, editing, or reviewing Lua under apps/ergoptia/src/macos, or for "corrige le driver macOS", "bug Hammerspoon", "fix the macOS driver".
---

# Hammerspoon driver foot-guns

Universal code rules live in `AGENTS.md`; the strict convention lint is the
formatting authority. This skill covers only the Hammerspoon and Lua semantics
that have actually broken this driver — every item below is a bug we shipped,
and most of them shipped **green**. Paths are relative to
`apps/ergoptia/src/macos/`; symbols are named instead of line numbers, which drift.

The unit suite never loads `init.lua` (running it needs a live Hammerspoon), so
boot-path logic is only reachable through static source tests — that is why so
many guards here are meta-tests rather than behavioral ones
(`tests/meta/boot/test_lua_sources_compile.lua` exists because a stray `end` in
`init.lua` shipped with CI green).

## This folder holds adapters only

`src/macos` (app and packages) holds only what calls Hammerspoon and macOS.
Data, rule tables, defaults, texts and engines go shared: skill `shared-first`.

## An unpinned `hs.task` is collected, SIGTERMed, and never calls back

An `hs.task` held only by a local is garbage-collected the moment the enclosing
function returns. Hammerspoon translates that collection into a signal to the
subprocess, so the process dies mid-run and **its completion callback never
fires**. Nothing is logged, nothing throws: whatever the task was supposed to
finish simply never happens.

Every call site must pin the task in a long-lived table before `:start()` and
release it inside the callback. The canonical root is `M._active_tasks` in
`core/process/adapters/shell_runner.lua`; a child module may pin into a root
injected by its parent (`active_tasks_gc_root` in
`ai/ui/menu/models/manager_mlx.lua`).

**The broad guard is file-granular, not call-site-granular.**
`tests/meta/lua_safety/test_gc_retention.lua` walks every driver `.lua` and only asks
whether a file that constructs a task contains an ownership spelling. One
pinned task can therefore mask an unpinned sibling. The historical
`manager_mlx` `check_task` defect is fixed and now has a dedicated guard in
`tests/meta/regressions/test_fresh_regressions_2026_07_21.lua`; do not report it as live. Still inspect
every construction/start/callback/teardown chain individually.

## `local x` declared AFTER the closure that uses it binds the nil global

In Lua a `local`'s scope starts _after_ its declaration statement. A closure
written above the `local` does not capture it as an upvalue — the name resolves
to `_G.x`, i.e. `nil`. The code reads perfectly; at call time the value is nil.

The recurring shape is the `hs.task` GC pin, because the callback needs the very
handle the constructor is returning:

```lua
-- WRONG — `task` inside the callback is the nil global
local task = hs.task.new(bin, function() _active_tasks[task] = nil end, args)

-- RIGHT — forward-declare, then assign
local task
task = hs.task.new(bin, function()
    if task then _active_tasks[task] = nil end   -- nil-guard: _active_tasks[nil] raises
end, args)
```

Both halves matter. Without the split you get `nil`; without `if task then` you
get `table index is nil` thrown _inside_ an async callback, where it is
invisible (next section). The `local task` then `task = hs.task.new(...)` pair
in `ai/ui/menu/models/manager_ollama.lua` is a reference shape.

This has bitten three times and one 2026-06-20 pass fixed **nine** sites at once,
so treat any new one as wrong until you have checked the declaration order.
Regression tests for this class must compare **source indices** (`src:find("local
task") < src:find("hs.task.new")`), never merely assert that the using line
exists — a grep-shaped test stayed green over the live bug.

## The `hs.` purity ratchet is a per-file ledger

`tests/meta/architecture/test_port_adapter_coverage.lua` counts every code
**line** matching `%f[%w]hs%.` (and `io.open` / `os.execute`) per tree, outside
every `adapters/` folder.
Comment lines do not count. Each driver file's count must equal its entry in
`tests/meta/architecture/os_api_purity_ledger.lua`: a rise fails as a
regression, a fall fails until the entry is lowered to it, and a file absent
from the ledger may make no such call.

- Moving OS-calling code between trees (a feature's `ui/` and its `engine/`)
  moves entries; it adds no OS call, so lower one entry and add the other in
  the same change, and say so.
- **Never quote the counts from memory.** The failure lists every file whose
  count differs, measured against admitted.

Prefer routing the call through an adapter. Never raise an entry or add a file
to make a change pass without a note saying why the call cannot go through a
port.

Corollary: `adapters/` is the OS-isolation layer, not "exactly the ports".
Relocating an adapter such as `shell_runner` into an `engine/` folder for
folder parity with Windows spikes the counters and is rejected by this ratchet.

## Errors thrown inside async callbacks vanish

A throw inside an `hs.timer` callback is swallowed whole by Hammerspoon's
runloop; a throw inside an `hs.task` / `ShellRunner` completion callback is eaten
by the `pcall` that invokes it. In both cases the callback body **aborts at the
failing line** and every later statement silently never runs. This is how
Ollama predictions stopped appearing for weeks with no error anywhere.

`install_runtime_error_capture()` in `core/logger/engine/logger.lua` mitigates
part of it:
it wraps `hs.timer.{doAfter,new,doEvery,delayed.new}` callbacks in `xpcall`
(logging ERROR + traceback) and tees `print()` into the file log. **Do not remove
it.** Two limits worth knowing:

- `init.lua` installs it once the log path is resolved. Anything scheduled
  before that call is unguarded.
- It covers `hs.timer` constructors and `print()` — nothing else. Eventtaps are
  not covered. `core/process/adapters/shell_runner.lua` and
  `core/network/adapters/http_client.lua` contain visible `xpcall` boundaries;
  the latter is guarded by `test_http_client_reports_callback_throws.lua`. Re-read the live adapter before
  claiming a callback error is swallowed: this fact changed after the original
  audit.

Because of this, a regression test for anything async must encode the root cause
**behaviorally**. A "the call chain exists" grep is a false green; two
regressions have already hidden behind one.

## `hs.fs.dir` returns TWO values, and throws

`hs.fs.dir(path)` returns an iterator **and** a directory state object that the
iterator requires as its first argument (real Hammerspoon checks a `<<directory>>`
userdata metatable and aborts with _"directory metatable expected, got nil"_ on
the first step). It also **throws** on a missing or permission-denied directory.

So `local ok, it = pcall(hs.fs.dir, dir)` followed by `for x in it do` drops the
state and crashes at boot. The only blessed form is the iterator expression
directly in a generic-for, inside a pcall'ed closure — already centralized in
`core/fs/engine/dir.lua`. Use its `entries(dir)` (or `try_entries`) rather than
re-deriving it.

Guard: `tests/meta/lua_safety/test_fs_dir_iterator_contract.lua` asserts per
file that every `hs.fs.dir` reference flows into a generic-for, that `entries`
wraps its loop in pcall, and pins the test stub to the faithful
`(iterator, state)` arity.

That last assertion is the real lesson: the original `hs` stub returned a single
stateless iterator, so the buggy pattern "worked" and CI stayed green over a
guaranteed production crash. **A stub must model the real API's return arity and
its state requirement.** A second trap compounded it — an earlier meta-test
asserted the _buggy spelling_ was present. Assert the invariant, never a
particular phrasing of the code.

## Every user exit goes through `TerminationCoordinator`

`os.exit()` terminates the Lua state immediately and **never runs
`hs.shutdownCallback`**, so a direct call skips the module stops, the
Karabiner lease revocation, the keystats flush and the helper-process kills.
The failure shows up later: a detached `mlx_lm.server` surviving, or the last
minutes of keystrokes lost. Every one of those once shipped as a _missed
sibling_ of a fix applied to only one quit path.

Today every controlled exit and reload (menubar Quit, the `script_quit`
gesture, the launcher, uninstall, the release install) calls
`TerminationCoordinator.request_user_exit(<reason>)` or `request_reload`
(`core/lifecycle/engine/shutdown/termination_coordinator.lua`). It fences the
lease, runs `teardown_all_resources` from `init.lua`, drains the native log and
only then exits; `hs.shutdownCallback` (`shutdown_all_resources`) stays the
backstop for an uncontrolled shutdown.

**Never add an `os.exit` or `hs.reload` call site**; add a teardown step to
`teardown_all_resources` and, when it must also run on an uncontrolled
shutdown, to `shutdown_all_resources`. Guards: `tests/meta/shutdown/`
(`test_init_shutdown_quit_ke.lua`, `test_menu_quit_karabiner_ownership.lua`,
`test_menu_quit_mlx_teardown.lua`).

## Other traps

- **No blocking work inside an `hs.eventtap` callback.** macOS disables an
  overrun tap. `hs.timer.doAfter(0, …)` leaves the originating callback but runs
  later on the same Hammerspoon main loop; it is suitable for a short ordered
  handoff, not for shell, filesystem, Accessibility, or heavy work. Blocking
  work needs an owned asynchronous task/native worker and a completion
  protocol. Guards include
  `tests/meta/runloop/test_interactive_actions_do_not_block_runloop.lua` and
  `tests/unit/diagnostics/engine/reports/test_crash_report_deferred_off_hot_path.lua`.
- **Every command by its absolute path, never a login shell.** A user's
  aliases and PATH (an eza `ls`, Homebrew coreutils named `rm` or `find`)
  must never change what the driver runs: write `/bin/rm`, `/usr/bin/find`,
  `/usr/bin/defaults`, `/usr/sbin/lsof` in `hs.task.new`, `hs.execute`,
  `io.popen`, `os.execute` commands and in the `subprocess` argv of embedded
  Python; take Python from `ai/adapters/python_interpreter.lua`; run
  `/bin/sh -c`, never `-l`/`-i`. Rule and guards: skill `cross-driver-parity`
  ("Commands are named by absolute paths on every OS"). A test fake rewrites
  the absolute path in a copy, never a folder prepended to PATH; the runners
  poison PATH (`_shared/tests/lua/core/runner_poisoned_path.lua`).
- **A discarded `hs.timer.doAfter` handle never fires.** Hammerspoon
  collects it first, silently. Use `core.events.timer_scheduler` (in
  `init.lua`, `schedule_boot_deferral`) or keep the handle in an owner. Guard:
  `tests/meta/lua_safety/test_init_boot_deferrals_owned.lua`.
- **`string.format("%q", path)` is not shell quoting.** `%q` escapes for a _Lua_
  literal and leaves `$`, backticks and `!` live for `/bin/sh`. Every driver path
  is user-configurable. Use `text_utils.shell_quote`
  (`_shared/core/text/engine/utils_core.lua`). Guard:
  `tests/meta/shell_quoting/test_shell_quoting_not_lua_q.lua` (it found 41 sites in 15 files).
- **`%` in a gsub REPLACEMENT raises.** Any outside-world value (app name, magic
  key, URL fragment, release tag) used as a gsub replacement must go through
  `text_utils.escape_gsub_replacement`. This class has bitten four times. Guard:
  `tests/meta/lua_safety/test_gsub_replacement_escaping.lua`.
- **Splitting a stateful module?** Add it to the force-reload list in
  `tests/helpers/init.lua`. Modules capture `local hs = hs` at require time, so a
  cached instance silently ignores a freshly injected stub and assertions see
  stale state.

## Guard the whole class

The recurring failure on this driver is not the missing guard — it is the ONE
sibling site that was missed. Widening a guard has paid off four times: the
`hs.task` GC pin was an 8-file allowlist until converting it to a whole-tree scan
found 5 unpinned files nobody had reported. When you fix any item above, grep the
entire driver for the same pattern and fix them together.
