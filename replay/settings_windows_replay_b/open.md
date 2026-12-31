# settings_windows_replay_b: what is open

Base 98c476cb6f. 333 listed equivalents: 325 hold, 8 fell, 0 without a full verdict. 6214 other mutants: 6206 killed, 0 alive. Steps: 1798758122 start prove-kept

## Stale equivalents, entries to remove: 8

- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `1`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `!Document.Has("ahk") || !_ConfigUnusedKeysRetiredSection("ahk") || TomlConfigSectionSkipKind("ahk") != "obsolete"` -> `(false)`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `||` -> `&&`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `Map("status", "unsupported", "keys", [])` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"status"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"unsupported"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"keys"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »

## Listed equivalents without a full verdict: 0



## Survivors: 0



## Mutants without a verdict: 0



## Kept kills that did not hold alone: 0


