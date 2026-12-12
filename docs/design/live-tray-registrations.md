<!-- docs/design/live-tray-registrations.md -->

# Live tray commands that change registrations

A tray command applies live when every reader of what it writes asks the
published state at the press: the write publishes, the tray is rebuilt, done.
The commands left reloading the Windows driver (about ten seconds) are the ones
whose state was turned into native registrations once at start. This note says
how each one follows its state in place, and what still reloads.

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

## Ergopti emulation switch and Layout category (next)

Today `modules/keymap/layout.ahk` registers the emulation's row passthrough,
`RemapKey` family (global variants) and dead keys only when `layout.ergopti_base`
is on at start, and `AccentedShortcuts_Register` in their place otherwise. The
Layout category gates the same switch through the master gate.

1. **Owner registry** `LayoutEmulationHotkeys` (a new file beside
   `layout/layout_shift_caps.ahk`): the emulation-only block registers through
   it; it records each `{criterion, spec}` in creation order and refuses a second
   initialization.
2. **Boot registers the block whatever the switch**, at its current position,
   then turns every recorded variant `Off` when the switch is off. The accented
   chords are registered whatever the switch too; their criterion stands down
   while the emulation is on (one Map lookup, on modifier chords of accented keys
   only). An emulation-off user pays nothing per key: `Off` variants are skipped.
3. **The side tables follow.** `RemapKey` also fills `RemappedList`, the accented
   key records and the Win broker's layout fallbacks. The owner keeps the
   emulation's set and publishes it or the empty set with the flip; the keyboard
   slots whose physical key depends on `RemappedList` are bound again
   (`KeyboardShortcutApplyLive`), and the broker restarted
   (`KeyboardShortcutsFollowBroker`).
4. **Toggle**: write, then flip under `Critical` in one pass; on a throw the
   variants already flipped are flipped back, the error logged, and the reload
   runs. `FeatureSwitchIsReadAtPress` keeps listing only switches with no flip.

Risk to check on the maintainer's desktop: the hook's behaviour with the
global variants present but `Off` (a modifier-key variant is excluded by
`HOTKEY_MODIFIER_KEY_NAMES`; the emulation's keys are scan codes of letters and
symbols).

## Still reloading, by design

- **Metrics master**: `KL_Init` opens the journal and capture modules once; their
  stop is the shutdown drain.
- **macOS layout extension install or removal**: the packs are discovered once
  (`extension_packs.discover`) and set the registry's tier order (personal,
  extensions, bundled) only at boot. Live needs a second discovery generation,
  the extension groups unloaded from the keymap and the load order replayed from
  the new catalogue; until then `ui/layout_manager._reload_extensions` reloads
  only when `changed_since_boot` reports a different pack set.
