# settings_windows_replay_b: what is open

Base 98c476cb6f. 333 listed equivalents: 207 hold, 8 fell, 118 without a full verdict. 6214 other mutants: 6206 killed, 0 alive. Steps: 1798729549 start check-equivalents

## Stale equivalents, entries to remove: 8

- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/io.ahk:901, occurrence 12, `0` -> `1`: killed by test_rare_settings_answers.ahk « settings rare answers: a write whose file cannot be read first starts without a snapshot »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `!Document.Has("ahk") || !_ConfigUnusedKeysRetiredSection("ahk") || TomlConfigSectionSkipKind("ahk") != "obsolete"` -> `(false)`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:150, occurrence none, `||` -> `&&`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `Map("status", "unsupported", "keys", [])` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"status"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"unsupported"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:152, occurrence 1, `"keys"` -> `""`: killed by test_rare_settings_answers.ahk « settings rare answers: a retired table that is absent is not offered for cleanup »

## Listed equivalents without a full verdict: 118

- apps/ergoptia/src/windows/settings/engine/io.ahk:2287, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2288, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2289, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2290, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:2300, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3700, occurrence none, `false` -> `true`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3701, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3701, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3701, occurrence 3, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3701, occurrence none, `false` -> `true`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3701, occurrence 4, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 3, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 4, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 5, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence 6, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3706, occurrence none, `false` -> `true`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3707, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3707, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3707, occurrence 3, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3707, occurrence none, `false` -> `true`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3707, occurrence 4, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3713, occurrence 2, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3718, occurrence 27, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/io.ahk:3722, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:106, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:118, occurrence 3, `!_PathsEdWeb_StartupCurrent(SessionEpoch, g)` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:127, occurrence 1, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:158, occurrence 11, `!_PathsEdWeb_StartupCurrent(SessionEpoch, g)` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:169, occurrence 2, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:202, occurrence none, `_PathsEdWeb_Gui == g` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:233, occurrence none, `!IsSet(Msg)` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:239, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:338, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:364, occurrence none, `!` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:380, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:406, occurrence 2, `1` -> `2`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:545, occurrence none, `IsSet(_PathsEdWeb_Controller)` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:558, occurrence none, `Saved` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:568, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:568, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:568, occurrence 3, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:568, occurrence 4, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:568, occurrence 5, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:569, occurrence 3, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:588, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:589, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:590, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:591, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:607, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:607, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:614, occurrence none, `SavedController` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:624, occurrence 4, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:649, occurrence 5, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:660, occurrence 6, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:667, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:674, occurrence 7, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:677, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:692, occurrence 8, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:715, occurrence 9, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:719, occurrence 10, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:736, occurrence none, `"The failed Paths editor HWND identity is unresolved."` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:741, occurrence none, `"The failed Paths editor native window remains live."` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/ui/paths_editor/init.ahk:752, occurrence 11, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:46, occurrence none, `Section == ""` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:46, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:93, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:105, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:151, occurrence none, `||` -> `&&`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:154, occurrence none, `Entry.CaseSense := "On"` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:161, occurrence none, `SectionPath == ""` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:161, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:166, occurrence none, `!Retired && TomlConfigSectionSkipKind(SectionPath) != ""` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:166, occurrence none, `!=` -> `=`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:166, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:197, occurrence none, `_ConfigUnusedKeysRetiredSection(TOML_RenderKey(Parts[1]))` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:207, occurrence none, `_ConfigUnusedKeysRetiredSection(TOML_RenderKey(_TOML_ConfigPath(Row.Section, Row.Key)[1]))` -> `(false)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:265, occurrence none, `"_"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:368, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:373, occurrence none, `Listed.CaseSense := "On"` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:374, occurrence none, `ListedHeaders.CaseSense := "On"` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:375, occurrence none, `Candidates.CaseSense := "On"` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:378, occurrence 1, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:382, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:384, occurrence 2, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:385, occurrence 1, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:385, occurrence 2, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:395, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:404, occurrence none, `Covered` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:410, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:441, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:441, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:450, occurrence none, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:550, occurrence 2, `Outcome := "write_failed"` -> `(removed)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/migration/unused_keys.ahk:557, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:123, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:123, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:143, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:159, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:162, occurrence none, `true` -> `false`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:179, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:259, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:266, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:270, occurrence none, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:318, occurrence 1, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:318, occurrence 2, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:327, occurrence 1, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:327, occurrence 2, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:339, occurrence 1, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:339, occurrence 2, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:402, occurrence none, `"On"` -> `""`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:477, occurrence none, `Meta.Has(ConfigLeaf.SCHEMA_VERSION)` -> `(true)`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:597, occurrence 3, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:597, occurrence 4, `""` -> `"mutated"`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:605, occurrence 1, `0` -> `1`: not judged by every test, or not reached yet
- apps/ergoptia/src/windows/settings/engine/scope/scope.ahk:605, occurrence 2, `0` -> `1`: not judged by every test, or not reached yet

## Survivors: 0



## Mutants without a verdict: 0



## Kept kills that did not hold alone: 0


