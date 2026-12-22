<!-- apps/ergoptia/docs/design/live-tray-registrations.md -->

# Live tray commands that change registrations

A tray command applies live when every reader of what it writes asks the
published state at the press: the write publishes, the tray is rebuilt, done.
The commands that used to reload the Windows driver (about ten seconds) were the
ones whose state was turned into native registrations once at start; macOS
reloaded for a layout extension. This note says how each one follows its state
in place; each still reloads when its live path refuses.

## Rules

- **One owner per registration.** Only the module that created a hotkey turns it
  on, off or back. The owner records what it created (handle, or HotIf context
  and spec) and is the only code that can reach it.
- **Never create a variant late when its order matters.** AutoHotkey fires the
  earliest-created eligible variant of a hotkey, the global variant last. A
  variant created by a tray click after the boot would lose to every criterion
  variant created since, which is the precedence the boot order encodes. Such a
  variant is created at start whatever the switch and turned `Off` while the
  switch is off; an `Off` hotkey is not consulted by the hook.
- **Flip in one pass.** The owner flips every recorded variant in one
  main-thread pass under `Critical`, so no hotkey thread runs between two flips.
- **Fail visibly.** A flip or bind that throws is logged with the slot or spec,
  and the command falls back to the reload, whose boot reads the files already
  written: the files are the truth, the process is rebuilt from them.

## Done

- **Shortcuts category** (2026-12-12). `KeyboardShortcutsFollowCategory`
  (settings/engine/io.ahk): each keyboard slot's own registrar handle is set on or
  off with the gate, a slot the boot skipped while the gate was off is bound by the
  boot's rules, the Win broker is acquired again. A slot on a layout variant asks
  the gate at each press (`KeyboardShortcutRunLayoutChord`).
- **Shortcuts restore and clear, and the per-modifier group scopes**
  (2026-12-12). The scope takes the `"live"` option of
  `ConfigScopeCommitOperations`: `ShortcutsScopeLiveState`
  (ui/menu/menu_shortcuts.ahk) builds, before any backup, the state the boot would
  read from the rewritten config.toml (Features rows with gates and parameters,
  keyboard and script slots, tap keys, key combinations, CapsWord auto-off); a row
  none of them reads refuses the scope with nothing written. After the journal is
  settled in process, `ShortcutsScopeFollow` applies each changed slot
  (`KeyboardShortcutApplyLive`) and the category gate.
- **Ergopti emulation switch and Layout category** (2026-12-12). The owner of
  the emulation's hotkeys (modules/keymap/layout/layout_emulation_hotkeys.ahk)
  records every variant of the emulation-only block (row passthrough, `RemapKey`
  family, dead keys) with its criterion, in creation order; the boot creates them
  whatever the switch, `On` or `Off` with it. The accented chords are registered
  whatever the switch too and stand down while the emulation's hotkeys are on
  (`LayoutEmulationIsOn`, one call on modifier chords of accented keys only); the
  Win fallbacks of the remapped keys ask the same state. `LayoutEmulationFollow`
  flips every variant in one pass under `Critical` (a throw turns the flipped ones
  back and the caller reloads), publishes `RemappedList` (the emulation's table
  or an empty one; the owner keeps its table for the letter pickers), rebinds the
  keyboard slots whose key depends on it (`KeyboardShortcutsFollowLayout`) and
  acquires the Win broker again.
- **Metrics master switch** (2026-12-12). `MetricsMasterFollow`
  (ui/menu/menu_metrics_actions.ahk) runs, in place, the work the boot does for
  metrics and the shutdown drain undoes. Off: `KL_LiveStop` runs the drain
  (`KL_Stop`: capture modules, journal, ingest, ledger handle) and then releases
  the shutdown lease, the focus refresh stops and the WPM widget stands down,
  keeping its choice (`WPMWidget_StandDown`). On: the focus refresh, `KL_Init`,
  the capture modules through `KL_CaptureStart` (the list the boot uses), the
  widget when chosen and the sidecar warm-up. The category store is opened once
  per process and kept across generations. Nothing is added per key: the capture
  subscribes to the shared hook as at boot, and nothing of it is subscribed while
  metrics are off. A refused follow reloads.
- **macOS layout extension install or removal** (2026-12-12).
  `ui/layout_manager._reload_extensions` calls the live applier
  (hotstrings/engine/catalogue/extension_live.lua) instead of reloading.
  `extension_packs.rescan` scans a second generation without publishing it; the
  applier compares it with the committed one, commits it to every catalogue
  reader (`extension_packs.commit`), then, in one registry transaction,
  unregisters the removed packs' groups (`keymap.unregister_group`), loads the
  new ones, moves each bundled category a pack binds to its new file and section
  sources (`keymap.reroute_toml`) and replays the canonical preference
  projection over the posture held before, so a new pack is off as installed.
  The tiers are numeric priorities the registry sorts on first, so a group
  loaded late keeps its tier; its late group order only breaks ties at equal
  priority and length. The boot's hotstring lists, the metadata cache and the
  menu's catalogue follow. A refusal restores the corpus and the previous
  generation, is logged, and the layout manager falls back to the reload.
