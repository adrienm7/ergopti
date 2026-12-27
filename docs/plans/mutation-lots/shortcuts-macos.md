# Mutation lot: shortcuts-macos

Branch `mutation/shortcuts-macos-tests`. Tests: macos. Rules: [README.md](README.md).

## State on 27 December, 10:25 (Paris): work stopped, confirmation to finish

The 28 files and their tests are in `tools/mutation/modules/shortcuts-macos.mutation.json`, with the
equivalents. Every file reached 100 % measured one at a time with a narrow list of tests. A second reader
then disproved 218 of the 557 equivalents: tests that kill them were added and the entries removed
(the occurrences of `replacements` added back rest on reading only).

Measured again since, with the whole list of the lot and `--check-equivalents`:

- `script_control.lua`: 2,229 of 2,229 judged, 2,123 killed, 1 timeout, the rest equivalent.
- `keyboard_shortcuts.lua`: stopped at 682 of 1,430, no survivor up to there.

Left: `keyboard_shortcuts`, `bindings`, `ui/menu/shortcuts`, `action_picker/init`, `ui/menu/utils`,
`engine/init`, `physical_shortcut_hook`, `star_slot`, `sequences`, `tap_keys`,
`physical_observation_clock`, `refusal_retry`, `input_source_conflict`, `user_workflows`, `layer_wheel`,
one at a time; the other files had no equivalent. Lines changed by the fixes of the second reading
(`action_picker`, `ui/menu/shortcuts`) may hold mutants no run has judged. Then `verify-change`, and
remove this page.

To resume, one file per run (hours in all on four processors):

```bash
node tools/mutation/run.cjs tools/mutation/modules/shortcuts-macos.mutation.json \
  --file="**/bindings.lua" --check-equivalents --report=<file outside the checkout>
```

The script `nearest-killers.cjs` of the branch `coordination`, loaded with `node -r`, makes it much faster.

## Seen and not fixed

- Linux, `shortcuts/src/linux/engine/script_chords.lua`: `M.slot_runs` does not ask `AiActions.blocked`,
  so a chord bound to an AI action is taken while the AI is off (read, not run).
- Linux, `shortcuts/ui/menu/shortcuts.lua`: a wrap family with an empty `i18n` stops the menu from
  building (latent: the shipped catalogue has none; given to `keyboard-linux`).
- Windows, `engine/sequences/runtime.ahk`: a modifier let go while suspended stays held (read, not run;
  given to `shortcuts-windows`).
- macOS, `engine/bindings.lua`, calls back into the module in the middle of another call, which no known
  native does: `start()` from a hotkey release during `stop()` leaves delivery on; `bind_pending()` goes
  on after a factory paused the layer; a `start()` nested in a factory overwrites a hotkey handle.
