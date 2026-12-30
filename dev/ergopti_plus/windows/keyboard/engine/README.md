# tap_holds (AHK)

## Purpose

Implements tap-vs-hold disambiguation for keys that have dual roles: a short press (tap) fires one action while a held press activates a layer or modifier. Covers the full navigation layer (arrows, word/line/document navigation, window management, volume), CapsWord, and per-key timing constants shared across all sub-modules.

## Ports used (`_shared/core/ports/`)

| Port             | Usage                                                                           |
| ---------------- | ------------------------------------------------------------------------------- |
| `KeyboardHook`   | `#HotIf`-gated hotkeys for every tap/hold key                                   |
| `TimerScheduler` | Hold-threshold timers (`TAP_MIN_DURATION_MS`) used to distinguish tap from hold |

## Shared data (`packages/features/tap-hold/catalog/common/`)

- `packages/features/tap-hold/catalog/common/defaults.toml` — cross-driver timing and disambiguation defaults that seed the user config at first boot (consumed by both the AHK loader and, going forward, the macOS Karabiner generator)

## Public API

| File                   | Description                                                            |
| ---------------------- | ---------------------------------------------------------------------- |
| `keys/constants.ahk`   | `TAP_MIN_DURATION_MS` global and `TapMinDurationMs()` accessor         |
| `keys/space.ahk`       | Space tap-to-space / hold-to-modifier                                  |
| `keys/tab.ahk`         | Tab tap-to-tab / hold-to-layer                                         |
| `keys/lalt.ahk`        | LAlt tap-to-action / hold-to-nav-layer                                 |
| `keys/rctrl.ahk`       | RCtrl tap-to-action / hold-to-modifier                                 |
| `layers/nav_layer.ahk` | Full navigation layer hotkeys, including a `1-0` repeat-multiplier row |

## Init pattern

```ahk
; Included by Ergoptia.ahk
#Include keyboard/engine/keys/constants.ahk   ; must come first
#Include keyboard/engine/keys/space.ahk
#Include keyboard/engine/layers/nav_layer.ahk
; …etc.
```

`keys/constants.ahk` must be included before any other tap-hold file because the timing globals (`TAP_MIN_DURATION_MS`) are referenced at hotkey-body evaluation time. The `TapMinDurationMs()` wrapper guards against hotkey bodies firing before the auto-execute section has assigned the global.
