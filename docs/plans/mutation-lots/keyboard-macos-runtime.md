# Mutation lot: keyboard-macos-runtime

Key event runtime and the keyboard menus. Branch `mutation/keyboard-macos-runtime`. Tests: macos. Rules: [README.md](README.md).

## State

Finished on `mutation/keyboard-macos-runtime-tests`, but for one commit that waits for `keyboard-macos-engine` on `dev` (below).

Measured on 27 December on the lot merged with `dev` `a8492b5ee3`, every mutant judged, equivalents included: **100 %** of 11,278 mutants. 11,055 are killed,
3 stopped by the time limit (loops without an end), 3 do not load, and 217 are equivalent. Each equivalent was read a second time by somebody who had not
proposed it, and its proof is in `tools/mutation/modules/keyboard-macos-runtime.mutation.json`.

Bugs fixed, each with a test seen red first. All are in the Karabiner code, which only macOS has:

- a missing conditional writer let `deploy_string` overwrite an edit the user had just made to karabiner.json;
- a chord whose first key holds the navigation layer sent F19 to the application while the driver was not listening;
- a historical block of karabiner.json damaged by hand raised instead of being refused by name;
- a second fetch during an install of Karabiner left a file of 46 MB in the cache for good;
- a stop was told « incomplete » although its refused timer was gone;
- a delay refused for its fraction did not say its bounds, and the global delay is now rounded as on Linux and Windows (`TODO.md`, item 110, to confirm);
- a key or chord of one keyboard bound to an AI action took the key while the AI was off.

## What waits for keyboard-macos-engine

**The commit about the AI must not reach `dev` without these lines of `keyboard/src/macos/engine/init.lua`**: without them, keys built while the AI is off stay
plain keys after it is switched on, until something else rebuilds the rules. They call functions of this lot, so they come after both lots are merged.

In `M.regenerate`, right after `Relayed.sync(…)`:

```lua
-- A key bound to an AI action is left unbound while the AI is off: flipping the
-- switch asks for the rules again. A flip refused while these go live is caught
-- up when they settle.
context.callbacks[#context.callbacks + 1] = Relayed.follow_ai_switch(_state.keyboards_apart,
	function(on_done) return M.regenerate(on_done) end)
```

The values `M.get_tap_timeout` and `M.get_tap_hold_timeout` answer, so that the menus show what the rules hold:

```lua
	return cfg and require("keyboard.engine.runtime.key_binding").whole_ms(tonumber(cfg.timeout_ms)) or nil
	return require("keyboard.engine.runtime.key_binding").whole_ms(_state.tap_hold_timeout_ms)
```

Two test doubles of the relay then need `follow_ai_switch = function() return function() end end`: `regeneration/test_build_inputs.lua` and
`enable_transaction/test_setting_accessors.lua`. A test of the redeployment belongs in `enable_transaction/`, one of the delays shown in `settings_document/`.
Then remove this page, its TSV and its line of the README.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                              | Mutants |
| --------------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/macos/engine/runtime/generator.lua`               |    3767 |
| `packages/features/keyboard/src/macos/engine/runtime/onboarding.lua`              |    1650 |
| `packages/features/keyboard/src/macos/engine/runtime/watchers.lua`                |    1602 |
| `packages/features/keyboard/src/macos/engine/runtime/config.lua`                  |    1471 |
| `packages/features/keyboard/src/macos/engine/runtime/legacy_release_fixtures.lua` |     674 |
| `packages/features/keyboard/src/macos/engine/runtime/install_progress.lua`        |     248 |
| `apps/ergoptia/src/macos/keyboard/ui/runtime_install_progress.lua`                |     227 |
| `packages/features/keyboard/src/macos/engine/runtime/keyboard_rules.lua`          |     188 |
| `packages/features/keyboard/src/macos/engine/runtime/relayed_actions.lua`         |     184 |
| `packages/features/keyboard/src/macos/engine/runtime/install_step_log.lua`        |     178 |
| `packages/features/keyboard/src/macos/engine/runtime/tap_dance_builder.lua`       |     174 |
| `packages/features/keyboard/src/macos/engine/runtime/tap_dance_rules.lua`         |     167 |
| `apps/ergoptia/src/macos/keyboard/ui/legacy_rules_cleanup.lua`                    |     130 |
| `packages/features/keyboard/src/macos/engine/runtime/runtime_variables.lua`       |     116 |
| `apps/ergoptia/src/macos/keyboard/ui/virtual_hid_update.lua`                      |     100 |
| `apps/ergoptia/src/macos/keyboard/ui/menu_caps_word.lua`                          |      91 |
| `packages/features/keyboard/src/macos/engine/runtime/defaults.lua`                |      85 |
| `packages/features/keyboard/src/macos/engine/runtime/key_binding.lua`             |      79 |
| `apps/ergoptia/src/macos/keyboard/ui/keyboard_map.lua`                            |      79 |
| `packages/features/keyboard/src/macos/engine/runtime/component_update.lua`        |      69 |
| `packages/features/keyboard/src/macos/engine/runtime/recommended_keys.lua`        |      65 |
| `packages/features/keyboard/src/macos/engine/runtime/capsword_rule.lua`           |      63 |
| `packages/features/keyboard/src/macos/engine/runtime/action_catalogue.lua`        |      55 |
| `packages/features/keyboard/src/macos/engine/runtime/driver_signals.lua`          |      38 |
| `packages/features/keyboard/src/macos/engine/runtime/release_partner.lua`         |      32 |
| `apps/ergoptia/src/macos/keyboard/ui/typed_layout.lua`                            |      14 |
