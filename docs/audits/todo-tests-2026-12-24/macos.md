<!-- docs/audits/todo-tests-2026-12-24/macos.md -->

# macOS manual checks, one verdict per box

Audit of `TODO-tests-macos.md` at commit 1260a35e38, whose line numbers it gives. Read [README.md](README.md)
first for the classes, the limits and what was closed since.

## Totals (163 open boxes by grep; the classes add up to 163)

DONE-BY-CI 1 | STALE 1 | DUPLICATE 3 | CODE-LEFT 2 | AUTOMATABLE 17 | HUMAN 139

Path short forms: `D/` = apps/ergoptia/src/macos/, `LT/` = D/launcher/Tests/ErgoptiPlusTests/, `cim` = .github/workflows/ci-macos.yml, `cov` = D/diagnostics/data/field_todo_coverage.json, `gate` = tools/diagnostics/macos_launch_gate.py.

## Non-HUMAN entries

**DONE-BY-CI**

- 466 | `update_window_right_margin` | An XCTest lays out the real NSPanel in every locale and asserts both margins for the offer, checking, downloading and installing states: LT/CatalogUpdateUserDriverTests.swift:436-450 and 452-490. The margin is 20 pt (UpdatePromptPanel.swift:49). It runs in the full Swift suite, cim:1960 (launcher-native cell).

**STALE**

- 486 | `karabiner_variants_signed` | It waits for a Developer ID build that will never exist. ADR 011:73 says "Ergopti does not get an Apple Developer ID", and tools/build/create_macos_signing_identity.sh:23-29 describes the self-signed certificate used instead. The nearest live check is the launch-gate scenario `karabiner_config` (gate:45-51, eight preset/switch vectors, private file generation only) on the package the run built (cim:2601). TODO.md:703-704 repeats the same wrong premise.

**DUPLICATE**

- 148 | `l43_karabiner_signature` | Same report step as 149 item_116_toolchain: `field_toolchain.karabiner_signature` is in both (cov:517 and cov:527). Move the expected value `strict_only:finder_detritus` into 149 before removing it.
- 407 | `capture_owner_two_reloads` | Covered by the "Reload takeover" part of 154 owned_karabiner_runtime (five reloads, never `refused`). Its extras (dot green within 30 s, no `clock_start_refused`) should move there.
- 463 | `altgr_emulated` | Covered by 165 layout_emulation ("Option levels… follow Ergopti➕"); same guided step (cov:670 and cov:1343).

**CODE-LEFT**

- 480 | `embedded_runtime_rename_regrant` | The rename is not made. `engine_bundle` is still "Hammerspoon.app" in apps/ergoptia/src/\_shared/core/text/data/identifiers.json, and TODO.md:153 is still open. Only the notice code exists (EmbeddedEngineRename.swift). It becomes a HUMAN check once the rename ships.
- 220 | `scpt_recompile` | **Look at this one before 2.0.0.** The tracked D/apps/Encryptor.app/Contents/Resources/Scripts/main.scpt is out of date.
  - Its last non-move commit is from spring 2026; main.applescript changed on 2026-12-07 (7038d09b44).
  - The .scpt has 0 mentions of `encryptor_convert` and 4 of `openssl … -pass pass:`; the source calls the helper. So the compiled script lacks the authenticated-container fix and still puts the password in an openssl argument.
  - I found no scpt recompile step in build_macos_app.sh, only tools/dev/recompile-applescripts.py. I did not open a built package.
  - A hosted Mac can do the recompile (osacompile); no maintainer machine is needed.

**AUTOMATABLE** (no existing run does the whole point)

- 15 | `start_at_login_after_update` | After macos-update-proof.yml's update, call the launcher's `--login-startup` status/enable/disable (`SMAppService.mainApp`, LoginStartupWorker.swift:76). No workflow or diagnostic calls it today; LoginStartupWorkerTests cover the mapping only. The menu tick stays human.
- 40 | `pac_real` | `networksetup` with a local PAC server (dead relay, then DIRECT). Nothing in CI sets a system PAC; the current tests inject the settings (LT/ManagedProxyRouteWorkerTests.swift:84-103).
- 122 | `managed_ollama_0406` | Nearly done. CI already pulls and infers through pac-inline, pac-url and explicit-proxy (cim:1422-1447), but from a private registry (macos_managed_ollama_receiving.py:4-7). Missing: the real registry hosts (`field_network_hosts`). That CI step can also be `[DEFERRED]` by a release profile.
- 131 | `owned_ollama_pulls` | Same harness, plus one real-registry pull through the driver's own start path.
- 133 | `test_models` | One complete Ollama and one MLX download on an arm64 runner. The cold bootstrap (cim:2919) installs MLX; it is not a model download check.
- 157 | `pac_unusable` | `networksetup` with an unreachable PAC URL, then an Ollama pull and the MLX install.
- 158 | `ollama_real_pac` | Same PAC rig, against the real blob host.
- 222 | `config_nfd_paths` | Launch-gate scenario with paths.toml naming `Données` in NFC and in NFD on APFS. Saving and the menu wording need a file-module probe or a person.
- 281 | `shortcut_key_carriage` | Add Command and Control bits to tools/test/macos-layout-bundle-native.cjs:42-46 (only shift, caps_lock and alt_right today; run at cim:2245). This proves what the layout types, not what an app receives.
- 299 | `karabiner_layout_actions` | Time the two phases in the real engine on a runner. I assumed `hs.keycodes.map` needs no permission.
- 304 | `one_folder_name` | Launch-gate scenarios seeding the old folders, plus one locked with `chflags uchg`. The migration runs at D/init.lua:199, before the Accessibility wait. The rename drill runs only the Lua tests (tools/ci/rename-drill.cjs:141).
- 334 | `migrations_registry_parse` | Launch the app twice in the gate and read "Registry parse cache miss" then "hit". It loads at D/init.lua:1466, before the first-launch guard at 1497.
- 367 | `app_metadata` | On the built app: `plutil`, `codesign --verify`, `mdls`. The appearance in Finder stays a quick look.
- 424 | `encryptor_libressl` | Run tools/test/test-encryptor-convert.cjs on a Mac with `/usr/bin/openssl`. Depends on 220 for the app itself.
- 449 | `engine_menu_bar_hammer` | In the launch gate, list the engine's status items and Dock activation policy. Today only the preference keys are tested (LT/EmbeddedRuntimeIconPreferenceTests.swift:8).
- 452 | `app_icon_quick_look` | `qlmanage` or `NSWorkspace` icon render on macOS 15 and 26, checking for a white plate. Today only the source PNG is checked (test-macos-app-icon-shape.cjs).
- 487 | `config_folder_dot_config` | Launch-gate scenario with the old configuration folder and with a custom `ConfigDirPath`. Natural to build with 304.

## HUMAN (139)

Many need Accessibility, which gate:20-22 says hosted runners cannot grant without interactive approval.

- **Updates, rename, permissions, login (11):**
  - 16 | `managed_http_stage_named`
  - 17 | `offline_update_check`
  - 18 | `install_without_reprompt`
  - 20 | `rename_ergoptia_upgrade`
  - 21 | `permissions_assistant_rename_flow`
  - 59 | `developer_app_login_item`
  - 64 | `update_windows`
  - 114 | `two_copies_accessibility`
  - 203 | `network_updates`
  - 455 | `accessibility_guidance_app`
  - 482 | `tcc_allow_attribution`
- **Remap runtime install, repair, lease (16):**
  - 14 | `remap_install_no_loop`
  - 19 | `owned_runtime_reinstall_upgrade`
  - 22 | `remap_install_progress`
  - 48 | `mrt004_service_repair`
  - 115 | `owned_install_launcher`
  - 120 | `owned_install_stale_journal`
  - 135 | `remap_guardian`
  - 145 | `l24_key_events`
  - 152 | `lease_117_140`
  - 153 | `lease_deploy_write`
  - 154 | `owned_karabiner_runtime`
  - 212 | `installed_app`
  - 217 | `vhid_offer`
  - 284 | `issue_106_runtime_admission`
  - 329 | `owned_runtime_wp9`
  - 483 | `runtime_custody_line`
- **Tap-holds, one-shots, layouts, game and magic keys (20):**
  - 44 | `minimum_tap`
  - 45 | `lalt_one_shot`
  - 46 | `pair_press_order`
  - 127 | `taphold_word_reset`
  - 130 | `onboarding_number_row`
  - 155 | `layout_rows`
  - 163 | `bundle_remove`
  - 164 | `layout_extension_live`
  - 165 | `layout_emulation`
  - 186 | `ctrl_capslock`
  - 231 | `input_policies`
  - 240 | `pause_ends_capsword`
  - 278 | `one_shot_modifiers`
  - 420 | `thumb_one_shot_shift`
  - 484 | `karabiner_ledger_network_share`
  - 485 | `recording_field_karabiner`
  - 488 | `game_keys_letters`
  - 489 | `repeat_magic_emulation`
  - 490 | `repeat_magic_text_bound`
  - 491 | `optimot_download`
- **Typing, hotstrings, address bars, dictionary (14):**
  - 35 | `address_bar_inline_completion`
  - 36 | `address_bar_word_start`
  - 37 | `address_bar_retitle_keeps_word`
  - 47 | `clipboard_manager_hint`
  - 50 | `hotstrings_unread_focus_window_mode`
  - 183 | `hotstrings_asa`
  - 187 | `dropped_letters`
  - 198 | `typing`
  - 339 | `hotstrings_boot_publication`
  - 341 | `autocorrection_sections`
  - 346 | `delimiter_transactions`
  - 350 | `backspace_restore`
  - 436 | `typography_while_typing`
  - 444 | `dictionary_layer`
- **Tray menu and its dots (13):**
  - 49 | `hotstrings_taps_down_dot`
  - 51 | `tap_holds_title_red_dot`
  - 52 | `menu_header_pill_centred`
  - 54 | `tray_suspend_row`
  - 55 | `tray_shortcut_hint`
  - 56 | `tray_reading_font`
  - 57 | `configuration_titles`
  - 58 | `debug_logs_rows`
  - 191 | `menus`
  - 348 | `agent_composed_menu`
  - 358 | `tray_icon_missing`
  - 416 | `dictionary_switches_save`
  - 459 | `tap_holds_greyed_without_runtime`
- **Keep-awake, screenshots, workflows, game chat (13):**
  - 23 | `game_chat_vision`
  - 24 | `game_chat_mode`
  - 25 | `user_workflows`
  - 26 | `user_workflow_screen_steps`
  - 27 | `keep_awake_library_add`
  - 28 | `keep_awake_screencapturekit`
  - 29 | `keep_awake_library_window`
  - 30 | `keep_awake_ocr_capture`
  - 31 | `keep_awake_auto_click`
  - 32 | `keep_awake_empty_apps`
  - 33 | `keep_awake_start_notice`
  - 34 | `screenshot_escape_silent`
  - 103 | `small_native_units`
- **AI and local servers (12):**
  - 42 | `managed_ollama_proxy_relay`
  - 71 | `pickers_prompts`
  - 128 | `ai_inline_autotype`
  - 129 | `api_entries_backup`
  - 132 | `mlx_http_stack`
  - 184 | `omlx_8181`
  - 201 | `ai_real_model`
  - 209 | `issue_100_99`
  - 221 | `predictions_stop`
  - 241 | `local_server_rows_paused`
  - 428 | `mtplx_install`
  - 432 | `ai_runtime_benchmark`
- **Windows, pages, VoiceOver (11):**
  - 77 | `layout_tool_pages`
  - 94 | `metrics_views`
  - 121 | `engine_dialog_icon`
  - 190 | `window_toggles`
  - 206 | `pages_light_dark`
  - 226 | `native_ui_receiving`
  - 233 | `reading_windows`
  - 248 | `layout_editor_window`
  - 312 | `accessibility_voiceover`
  - 363 | `preview_announcements`
  - 481 | `diagnostics_without_window`
- **Metrics, gestures, shortcuts, apps (8):**
  - 38 | `raw_telemetry`
  - 123 | `physical_shortcut_delivery`
  - 156 | `apple_shortcuts`
  - 185 | `l46_gestures`
  - 194 | `typing_burst_widget`
  - 214 | `app_cloner`
  - 473 | `physical_heatmap`
  - 476 | `swipe_tabs_one_per_gesture`
- **Performance, logs, network facts of a real Mac (14):**
  - 53 | `log_export_zip`
  - 109 | `rerun_2026_11_02`
  - 134 | `timed_reload`
  - 139 | `main_thread_holds`
  - 146 | `l32_memory`
  - 147 | `l42_off_company_network`
  - 149 | `item_116_toolchain`
  - 150 | `composer_l52`
  - 151 | `keystats_cache`
  - 159 | `log_only_20261030`
  - 188 | `production_profile`
  - 189 | `refused_taps_rollbacks`
  - 412 | `keystats_single_start`
  - 469 | `log_recovery_and_placeholders`
- **Report windows and GitHub forms (4):**
  - 373 | `bug_report_link`
  - 380 | `field_report_window`
  - 391 | `field_report_window_stays`
  - 401 | `field_report_interrupted_notice`
- **Audit scenario registers (3):**
  - 290 | `recovery_scenarios`
  - 293 | `flow_scenarios`
  - 296 | `deep_device_scenarios`

## HUMAN entries whose text is partly wrong (still open, wording to fix)

- 123 physical_shortcut_delivery: "the editor captures and saves the slot" is dead. The « Raccourcis physiques » editor was removed on 2026-12-01 (docs/memory/maintainer-decisions.md:3248); slots are edited in config.toml. Delivery itself is still live.
- 71 pickers_prompts: the clause "physical shortcuts window closes on Escape (PCK-19)" is dead for the same reason.
- 233 reading_windows: "The menu itself keeps the system font" contradicts 56 tray_reading_font. The label is now « Police des fenêtres et menus » (fr.json:3466).
- 48 mrt004_service_repair: the label `com.ergoptiplus.runtime.core` is the former one; it is now `fr.ergopti.ergoptia.runtime.core` (identifiers.json, service_labels).
- 284 issue_106: "latest runtime ergopti.6" is outdated; the pinned runtime is 16.3.0-ergoptia.9 (D/tests/unit/keyboard/engine/test_runtime_manifest.lua:91).
- 16, 17, 20, 21: the menu row is « Vérifier les mises à jour » (fr.json:3215), not « Rechercher ».
- 58: the row is « Console {@app} » (fr.json:3255), not « Console Hammerspoon ».
- Several entries still name `ErgoptiPlus.app` or `ErgoptiPlus_errors_*.log`. The log prefix is now `Ergoptia_errors_` (app_dirs.toml), so the grep in 154 reads the wrong file and would pass falsely.

## Partial CI coverage (kept HUMAN)

- 18, 20, 21: macos-update-proof.yml proves a real Sparkle install, relaunch and bundle rename from published releases, but not the menu consent path, the grants or the runtime.
- 312, 77, 94, 64: accessibility.yml's VoiceOver job walks web targets in Chromium, only for main, PRs to main or manual runs (its `if:` line). It never covers the running driver.
- 135, 212: guardian registration and retirement run in CI (cim:2684), but not over an earlier build's record.

## Overlaps worth merging (not strict duplicates)

14 with 22; 35 with 37; 17 with the offline part of 64; 363 with step 3 of 312; 131 with 133; 147 with 157.

Lines 504-510 ("Layout matrix plan") list unfinished code without checkboxes, so they are outside the 163.
