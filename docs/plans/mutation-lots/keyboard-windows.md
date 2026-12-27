# Mutation lot keyboard-windows: to judge again

Branch `mutation/keyboard-windows-tests`. Every file reached 100 % on 2026-12-27
(46 files, about 13,560 mutants), in several runs put together, with a tool that
took one red test as a kill and did not confirm it. A repaired tool does. The
layer fix that followed also changed `combinations.ahk`, `constants.ahk` and
`nav_layer_helpers.ahk`, which were not measured again.

The configuration names 404 equivalents, one mutant each. Nothing ran on a real
Windows: try quick typing with key pairs, the Caps Lock light and the Caps Word
touchpad there.

## Command

    git checkout 56288bac93 -- tools/mutation ':!tools/mutation/modules'
    node tools/mutation/run.cjs tools/mutation/modules/keyboard-windows.mutation.json --workers=4 --quick --mutant-budget=60 --check-equivalents --report=<outside the checkout>

The tool is not committed with the lot. Then run the same command without `--quick`:
`nav_layer.ahk`, `tap_dance_keys.ahk` and the first values of
`wrap_symbols_config.ahk` need the tests that only load the file. The verdict cache
is not on GitHub, so all is judged again.

## Doubts not corrected

Read in its sources, not corrected; each needs a test that shows it first.

- `KeyCombinationChordTick` (`engine/keys/combinations.ahk`) reads the keyboard
  outside its critical section: a chord can be missed, its first key still goes out.
- `_ScriptAltGrChordDebounce` ignores a first press for 80 ms every 49.7 days.
- `engine/layers/loader.ahk`: a quoted key holding `\u001f` could be taken for a
  table path.
- macOS: a layer key released before a pair's second key that also holds the layer
  ends the layer at once; Windows and Linux keep it for the second key.
- Red now and then on a busy machine, green alone: `test_perf_counters.lua:133`
  (Linux) and `test_driver_pid_single_source.ahk`, which reads the test folder
  while another test deletes a scratch file there.
