# Lua lines and functions no test runs, by mutation lot

Full measure of 30 December, 06:15 Paris time, on `coverage-lua` dc9cd08f68, before the rename of `_shared` into `common`: line numbers and paths are those of that commit. 2,188 lines and 291 functions. From the session « coverage of Lua ».

Format: file, unrun lines / unrun functions, where. P = packages/, A = apps/ergoptia/src/.

ENTRY-POINTS, 1,548 lines
- A macos/init.lua 1407/147: the whole start (left to integration-14, as you say)
- A macos/tap_hold/ui/menu_tap_holds.lua 48/11: 142-144, 168, 200, 226, 252, 289, 372, 599, 931-952, 1225, 1326, 1382, 1441-1451, 1501-1516, 1570, 1607-1622
- A linux/tap_hold/ui/dance_rows.lua 31/5: 25-72, 102
- A linux/tap_hold/ui/menu_tap_holds.lua 31/7: 45-49, 66, 129, 166, 201-207, 219-228, 266, 316, 328, 337, 401-414
- A linux/tap_hold/ui/delay_prompts.lua 22/6: 83-112
- A macos/tap_hold/ui/: menu_tap_keys.lua 4/0 (80, 148), tap_holds_status.lua 3/0 (127), slot_picker.lua 2/0 (123)
- A linux/tap_hold/ui/home_row.lua 0/1 (61)

SHARED-DICTIONARY, 281 lines (P features/dictionary/src/)
- common/engine/word_owner.lua 76/16: 57-60, 80, 90-171, 185-210, 216-244
- macos/engine/word_downloads.lua 72/20: 19-133
- linux/engine/word_downloads.lua 31/10: 23-28, 35-68, 88-104
- common/engine/words/: user_words 19/2 (29-34, 99-118, 156), packed 12/1 (27-30, 47-57), text 12/0 (71-74, 86, 99-102, 124-126), suggest 11/1 (193-207), service 8/1 (82, 106, 119), host 6/4 (108, 141-147), mend 3/0 (70, 202), engine 2/1 (155, 239), context 1/1 (232), homophones 1/0 (108), distant 0/1 (24)
- common/engine/words/data/: inflate 10/0 (163, 263, 306, 326-341), vocabulary 4/1 (209-222, 493), keys 1/0 (94), letters 1/0 (47); grammar/conjugations 3/0 (86, 176, 193)
- common/engine/word_files.lua 3/0 (84, 145); macos/engine/dictionary_layer.lua 5/1 (203, 473-476)

METRICS-MACOS, 103 lines (P services/metrics/src/macos/ unless A)
- engine/init.lua 24/4: 594, 600, 1242-1245, 1677, 2034, 2045, 2222, 2246, 2269-2273, 2340-2401, 2434, 2454, 2533
- engine/system/watchers.lua 20/1: 226, 266, 389, 422, 442, 517, 537, 553, 720, 838, 899
- A macos/metrics/ui/metrics_apps/init.lua 19/0: 113, 353, 388, 391, 406, 524, 547, 574, 686, 712, 1258
- A macos/metrics/ui/metrics_typing/init.lua 10/0: 156, 352, 801, 916, 1004
- engine/capture/physical_capture.lua 8/1 (526, 617, 685, 927); engine/journal/log_manager.lua 8/6 (547, 1575, 1733, 1745, 2021, 2452, 2693, 3130, 3377, 3392); engine/reader/export.lua 5/0 (506, 557, 730); adapters/kc_bridge.lua 4/0 (218, 569); engine/context_tracker.lua 2/2 (338, 349, 786, 1143)
- A macos/metrics/ui/wpm/widget.lua 2/0 (111); capture/physical_history_session.lua 1/0 (85); adapters/transfer_host.lua 0/1 (172); journal/purge_offline.lua 0/1 (164); privacy/vault.lua 0/1 (197)

KEYBOARD-MACOS-ENGINE, 24/1: P features/keyboard/src/macos/engine/init.lua. Only 1880 is open; the rest are the no-input blocks below.
SETTINGS, 17: A macos/onboarding/ui/init.lua 7/1 (1323-1329); A _shared/settings/engine/migration/migrate.lua 3/0 (1915, 1923); P features/apps/src/macos/engine/picker.lua 3/0 (454, 600); A linux/onboarding/ui/bridge.lua 2/0 (323); A macos/settings/engine/preferences/preferences.lua 2/0 (975, 1099)
HOTSTRINGS-LINUX, 13 (P features/hotstrings/src/linux/engine/): dynamic/manager 4/0 (570-573), word_reset 4/4 (508-528), catalogue/config 3/0 (919, 1917), device_finder 1/0 (292), expander/magic_key_space 1/1 (193). Daemon: A linux/ergopti_hotstrings.lua 9/3 (90, 171-178, 3443-3446, 3499). UI: A linux/hotstrings/ui/menu/hotstrings.lua 2/0 (164)
METRICS-LINUX, 11 (P services/metrics/src/linux/engine/): reader/sqlite_reader 4/0 (116, 212, 534), journal/sqlite_writer 2/0 (820), system/metrics 2/1 (149, 420), focus_guard 1/0 (510), ledger_rebuild 0/1 (205); A linux/metrics/ui/: menu/metrics.lua 2/0 (98), metrics_typing/bridge.lua 0/1 (180)
MENU, 6: A macos/menu/ui/transactions/recoverable_file_moves.lua 5/0 (527, 554-556); A _shared/menu/engine/click_intent.lua 1/0 (100)
DIAGNOSTICS, 6/1: A macos/diagnostics/adapters/field_probe_ports.lua (866-872, 950)
HOTSTRINGS-MACOS: A macos/hotstrings/ui/hotstring_editor/init.lua 762-763 = first M.is_open, dead, redefined at 846: delete it
AI-MACOS-MODELS, 2/1: manager_ollama.lua (372, 621, 702). AI-MACOS-API, 0/2: network_env.lua (81, 99). TAP-HOLD, 0/4: common home_row_editor.lua (82, 127, 135), linux engine.lua (87)
GENERATED: P services/metrics/_generated/queries.lua 2114; A _shared/menu/engine/_generated/capability_names.lua 9-10

DEAD LEFTOVER: hotstrings/ui/menu/counter.lua:30 invalidate_cache does nothing; preferences_transaction (settings) still calls it. Remove both together.

BLOCKS NO INPUT REACHES, 106, all in tools/coverage/lua/reasons.json with the reason: hotstrings-macos 18, keyboard-macos-engine 17, platform-lua 13, ai-macos-models 12, keyboard-macos-runtime 7, core-text-b 5, actions-macos-engine 4, ai-macos-api 4, core-linux 3, ai-macos-menu 3, hotstrings-common 3, keyboard-macos-adapters 3, shortcuts-macos 3, actions-macos-shortcuts 2, shortcuts-lua 2, ai-linux 2, and 1 each in ai-common-servers, core-shared, keyboard-lua, layouts, linux-process.
The short list of what no test host can run: EMPTY. Two of the 106 are already run by a test, but from a copy of the file (linux core/fs/engine/paths.lua:189, sqlite_process_worker.lua:42). The other 104 are guards no input reaches: remove them, or keep them on purpose. Check each before deleting: of the 18 I went through, one reason was false (the line was reachable, and now has a test).
