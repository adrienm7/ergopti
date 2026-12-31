# settings_windows_replay_b: what is open

Base 98c476cb6f. 333 listed equivalents: 320 hold, 8 fell, 5 without a full verdict. 6214 other mutants: 6206 killed, 0 alive. Steps: 1798729549 start check-equivalents

## Stale equivalents, entries to remove: 8

- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `1`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `!Document.Has("ahk") || !_ConfigUnusedKeysRetiredSection("ahk") || TomlConfigSectionSkipKind("ahk") != "obsolete"` -> `(false)`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `||` -> `&&`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `Map("status", "unsupported", "keys", [])` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"status"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"unsupported"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"keys"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »

## Listed equivalents without a full verdict: 5

- apps/ergoptia/src/windows/settings/engine/io.ahk:2287, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2288, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2289, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2290, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2300, occurrence none, `0` -> `1`: not judged by every test, or not reached yet

## Survivors: 0



## Mutants without a verdict: 0



## Kept kills that did not hold alone: 0


