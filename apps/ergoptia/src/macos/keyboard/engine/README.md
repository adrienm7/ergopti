# Karabiner bridge

## Purpose

This module generates ErgoptiPlus complex modifications and merges them into the user's existing `karabiner.json`. It also persists the ErgoptiPlus remapping preferences stored in the shared `tap_hold.toml` (`packages/features/tap-hold/catalog/common/SCHEMA.md`; an old `config_karabiner.toml` is carried over once).

Its tap-holds and chords are configured under the same "Tap-Holds" menu
Windows uses.

## Runtime modes

[ADR 011](https://github.com/adrienm7/ergopti/blob/dev/apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md) defines two modes.
Owned is the default since the release after 1.0.9; shared stays as a
hand-written `[karabiner] runtime = "shared"` until it is retired. The sections
after this one describe the shared mode's merge and lease, which the owned mode
reuses for its own file.

- **Shared (legacy, hand-written fallback).** Onboarding installs the official
  Karabiner-Elements 16.0.0 application and ErgoptiPlus merges its token-scoped
  rules into the user's `karabiner.json`. Karabiner-Elements is then shared,
  multi-process infrastructure: its UI and menubar process, root Core Service
  (called `karabiner_grabber` before v15.7), console user server, user/session
  agents, observers, watchers, extensions and
  `Karabiner-VirtualHIDDevice-Daemon`/DriverKit helpers are never owned, killed,
  unloaded, launched or restarted by ErgoptiPlus, and the user's personal rules
  stay active alongside the generated ones.
- **Owned (decided 2026-09-29, the default).** No Karabiner-Elements
  application. Ergoptia runs its own background runtime: the unmodified pqrs
  VirtualHIDDevice plus a self-signed headless fork of Karabiner-Elements
  16.3.0 (Core-Service, Console-User-Server, `karabiner_cli`) that also streams
  the physical keys to the keystats. It runs only while Tap-Hold is on, reads a
  complete configuration owned by Ergoptia instead of the user's
  `~/.config/karabiner`, and, through the menu option « close other Karabiner
  instances » (on by default), quits any other active Karabiner while it runs.
  The HS-274 delivery plan lists the work packages that build it.

  Lua side (WP6 and WP7): `../adapters/runtime/owner.lua` admits the runtime (pinned
  artifact, install, VirtualHIDDevice version through `../adapters/runtime/vhid.lua`,
  launchd jobs, other running Karabiner) and names every refusal, then requests
  the physical capture. The signed launcher's installed-source role owns the
  Console (ADR 011, decision 8), so the owner spawns no process and is ready
  only when the capture admits its first stream. It is reached unless
  `tap_hold.toml` holds `[karabiner] runtime = "shared"`
  (`Config.RUNTIME_DEFAULT` is `owned`). `../adapters/karabiner/ke_paths.lua` selects the command line tool of
  the runtime once, `Generator.deploy_owned_config` writes the complete file
  under `~/Library/Application Support/Ergoptia/karabiner/`, and
  `onboarding.health_check("owned")` checks the owned install. The real ports
  (`diagnostics/adapters/runtime_owner_ports.lua`) observe read-only, bind the consented
  closer of another Karabiner (`keyboard/adapters/karabiner/coexistence.lua`, Karabiner's
  own quit steps, hidden `[karabiner] close_other_instances`, default `true`) and
  the capture port (`diagnostics/adapters/runtime_capture_port.lua` over
  `layouts/adapters/installed_physical_source.lua`). The artifact comes from
  `vendor/remap-runtime/manifest.json`, which pins `16.3.0-ergopti.6`, the
  hosted `runtime-artifact` job's digest, published under the prerelease
  `remap-runtime-v16.3.0-ergopti.6` and written by the `apply` command of
  `tools/build/remap-runtime/artifact/remap_runtime_publish.py`; `../adapters/runtime/artifact_fetch.lua`
  downloads and verifies it into
  `~/Library/Application Support/Ergoptia/RemapRuntime/` on the first
  admission and reuses it after. A missing runtime is offered once by itself:
  the launcher's install role (`keyboard/adapters/runtime/install.lua`) runs that
  helper behind one administrator prompt, which publishes the files, starts the
  Core service and loads the VirtualHIDDevice job (installing pqrs' pinned
  package first when no driver is installed); a Tap-Holds row retries it. The
  artifact is the signed privileged
  helper `Ergoptia-Runtime-Installer.app` with the runtime products sealed in its
  `Contents/Resources/OwnedRuntime/` (the `runtime-artifact` job runs
  `remap_runtime_build.py --package-owned`); the launcher's administrator install
  stages that helper from `<version>/payload/` once the receipt names the pinned digest. `../adapters/runtime/activation.lua` is the
  maintainer's rule: while Ergoptia runs and is not paused ours runs and closes
  the user's Karabiner, which a notification and a Tap-Holds row say; a pause
  or a quit stops ours and gives theirs back when Ergoptia closed it. An owned boot also removes the rules
  an earlier shared-mode build merged into the user's `karabiner.json`. The Swift lease
  worker and guardian accept the owned `ergoptia_remap_cli` next to the shared
  tool, and the guardian record names the runtime. When another
  VirtualHIDDevice version blocks the runtime (`virtual_hid_incompatible`), a
  Tap-Holds row offers the driver-only update: after an explicit confirmation
  (`keyboard/ui/virtual_hid_update.lua`), `../adapters/runtime/vhid_update.lua` downloads the
  manifest's pinned pqrs package, checks its size and digest, then one
  administrator shell checks the digest and pqrs' installer signature again on
  a root-owned copy before `/usr/sbin/installer`, and pqrs' manager asks macOS
  to activate it; the driver reloads after the report.

## « Ergoptia uses Karabiner »

`[karabiner] integration_enabled` in `tap_hold.toml` is the switch
(default on, `Config.INTEGRATION_ENABLED_DEFAULT`); a value that is not a
boolean refuses the whole file like a corrupt one. The older `[karabiner]
enabled` is never read: builds before 2026-09-22 wrote `enabled = false` on
first launch without asking, so honoring it would silently turn remapping off
after an update. A save drops it. It is read before any lease or guardian work:
off means no generation token, no lease worker, and every rule carrying the
exact ErgoptiPlus marker removed from `karabiner.json` by
`../adapters/runtime/managed_rule_removal.lua`. That removal cuts exact byte spans instead of
re-encoding the file, so personal rules stay byte-identical, and it refuses any
document it cannot prove. Turning the switch off removes the rules only after
the exact lease reported `STOPPED` and the off decision was persisted. The
Configuration rows « Ergoptia uses Karabiner » and « Remove Ergoptia from
Karabiner » acted on the user's own Karabiner-Elements and were deleted with
the owned default; the key is now only written by hand, and
`M.set_enabled` keeps its transaction until shared mode is retired; turning it
off also removes Ergoptia's rules from `karabiner.json` when it already is off.

## Virtual keyboard type

`[layout] virtual_keyboard` in `config.toml` (Automatic, ISO or ANSI; declared
once in the shared features manifest as `layout.virtual_keyboard`, tray row in
the Keyboard layout menu) sets Karabiner's
`virtual_hid_keyboard.keyboard_type_v2`. Automatic resolves to ANSI
(`Layout.AUTOMATIC_VIRTUAL_KEYBOARD_PRODUCT`), which passes an Apple ISO
keyboard's ISO key pair through unswapped (issue #99); an explicit choice is
deployed as written and is never replaced by the active layout's keycode
convention, which only tells which keycode a key arrives as. Every regeneration
reads the choice through the source the boot registers
(`set_virtual_keyboard_source`) and names the generated outputs for that
product (`Layout.product_key_name`); choosing a value in the menu persists it
and requests a regeneration.

## Exact-lease lifecycle

Every generated ErgoptiPlus rule is gated by two generation-specific Karabiner variables:

- `ergopti_mode_<token>` is `0` off, `1` active or `2` paused.
- `ergopti_revoked_<token>` is a monotone tombstone; once it is `1`, no late
  writer can reactivate that generation.

`../adapters/karabiner/lease_controller.lua` starts a headless mode of the signed `ErgoptiPlus`
launcher and waits for protocol acknowledgments before publishing state
transitions. Its outer role owns only the Hammerspoon pipes and an exact direct
inner child. The inner role owns only its private socket and each exact direct
`karabiner_cli` child that it creates, signals and reaps. No role enumerates or
signals an existing Karabiner process. Closing Hammerspoon's pipe through normal
quit, reload, Force Quit or a crash makes the surviving native role fence the
captured variables. If the inner or outer role itself disappears, its exact
peer/wait relationship triggers a replacement fence. A heartbeat restores the
desired mode if the shared Core Service restarts and loses runtime variables.
Every CLI attempt is bounded; exact revocation retries until it is proven and
can survive subsequent Hammerspoon teardown.

All other Ergopti engine variables are generation-scoped too. The generator
rewrites the logical `layer_active`, `capsword`, and `ke_held_*` names to
`ergopti_<logical-name>_<token>` in both producers and consumers. Hammerspoon's
asynchronous gesture and CapsWord tasks capture that exact name before launch,
so a late child from generation A cannot mutate generation B or a user's bare
personal variable. Stock variables such as
`system.use_fkeys_as_standard_function_keys` remain intentionally unrenamed.

Deployment is fail-closed: new rules require both the fresh mode and an
unrevoked tombstone, and dependent Hammerspoon resources are started only after
`READY`. Enabling is transactional too: the preference remains disabled until
`READY` and durable persistence both succeed; every earlier failure fences the
fresh exact generation. Pause, resume and stop are acknowledged operations.
Stale callbacks and stale native workers can affect only their captured token.

## User-config isolation

The generator removes or replaces only rules carrying an exact ErgoptiPlus marker. Profiles, devices, parameters, virtual-HID settings, and personal complex modifications are preserved. Historical unleased ErgoptiPlus blocks are migrated only when their complete structure can be proven; ambiguous rules are left untouched and deployment fails instead of deleting user data.

Publication uses the filesystem adapter's proven atomic-write path. The complete
merged file is staged beside the resolved target and renamed into place, so
Karabiner never observes a partially written JSON document. Symlink routes are
revalidated around publication and ambiguous staging artifacts are retained for
diagnosis. Stock Karabiner does not participate in an ErgoptiPlus lock or
compare-and-swap protocol, so ErgoptiPlus makes no claim that it can preserve a
personal edit made concurrently between its read and rename.

`tap_hold.toml` is the single runtime truth for ErgoptiPlus remapping preferences after first launch. Defaults are recomputed only when the user explicitly resets them.

## Ports used

| Port          | Usage                                                                            |
| ------------- | -------------------------------------------------------------------------------- |
| `FileSystem`  | Read/write `tap_hold.toml`, inspect and atomically deploy `karabiner.json`       |
| `Storage`     | Persist ErgoptiPlus preferences between sessions                                 |
| `ShellRunner` | Retain the signed native lease worker and its detached exact-revocation fallback |

## Canonical data

Karabiner-Elements is macOS-specific, so its action definitions live beside the driver:

- `keyboard/data/actions.json` — canonical action dictionary
- `keyboard/data/tap_hold_keys.json` — tap/hold key definitions
- `keyboard/data/mod_combos.json` — two-modifier tap, hold, and chord slots

The navigation layer is not static data: `keyboard/engine/layers/nav_layer.lua` builds
its rule from the user's `layers.toml` on every regeneration (no file, no rule).
`keyboard/data/legacy_layer_keys.json` is the hand-written layer every
release before that appended verbatim; it is never deployed, only compared, to
prove and remove an older unleased ErgoptiPlus block.

The module optionally supplies its live managed output keycodes to `modules.keystats.kc_bridge`; that set remains empty unless an exact lease has acknowledged `READY`. It is diagnostic only: the keystats never suppresses a credit because a keycode is a managed output, since the same keycode is also a real key (HS-274).

## Lifecycle API

| Function                       | Description                                                                              |
| ------------------------------ | ---------------------------------------------------------------------------------------- |
| `M.init(file_system)`          | Load preferences and data, migrate proven legacy rules, and start an enabled lease       |
| `M.regenerate()`               | Build and merge a fresh token-scoped rule set, then start its lease                      |
| `M.pause()` / `M.resume()`     | Request an acknowledged pause transition for the active generation                       |
| `M.set_enabled(value)`         | Enable or disable only ErgoptiPlus remapping; off removes its rules                      |
| `M.guardian_state()`           | Guardian state for diagnostics: ready, requires_approval, unavailable, not_used, unknown |
| `M.set_approval_presenter(fn)` | Register the boot's Login Items steps, offered before the approval banner                |
| `M.stop()`                     | Stop ErgoptiPlus resources and revoke its exact lease                                    |
| `M.shutdown(reason)`           | Revoke the exact lease for quit or reload without touching shared Karabiner processes    |
| `M.open_gui()`                 | Open the stock Karabiner-Elements UI on an explicit user request                         |

Menu setters update the in-memory ErgoptiPlus configuration and call `M.regenerate()`; they never take ownership of the Karabiner application or services.
