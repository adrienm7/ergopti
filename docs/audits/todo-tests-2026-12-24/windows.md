<!-- docs/audits/todo-tests-2026-12-24/windows.md -->

# Windows manual checks, one verdict per box

Audit of `TODO-tests-windows.md` at commit 1260a35e38, whose line numbers it gives. Read [README.md](README.md)
first for the classes, the limits and what was closed since.

**TOTALS** (`grep -c '^- \[ \]'` = 153; the classes add up to 153, checked by script)

| Class                 | Count |
| --------------------- | ----- |
| DONE-BY-CI            | 2     |
| STALE (whole box)     | 0     |
| DUPLICATE (whole box) | 0     |
| AUTOMATABLE           | 60    |
| CODE-LEFT             | 1     |
| HUMAN                 | 90    |

No box is wholly stale or a full duplicate. Partial staleness and overlaps are listed near the end.

**How sure the AUTOMATABLE class is**

- It is my judgment of feasibility. None of these was prototyped.
- The repo's own map, `apps/ergoptia/src/windows/diagnostics/data/field_todo_coverage.json`, marks most of these 60 "Needs a person at the PC".
- I differ because `tools/maintainer/windows-live-checks.cjs` already boots the real driver, clicks real tray rows and types through another process (`apps/ergoptia/docs/tooling/windows-maintainer-checks.md`, "How it works").
- No workflow calls that tool or `collect-windows-field-report.ps1` (grep of `.github`: no hit). A `windows-latest` job for it is the main lever.
- Injected keys are not physical keys (TODO-tests-windows.md:798). Boxes that insist on a real keyboard stay HUMAN.

Shorthand used below:

- LIVE = add a check to windows-live-checks and run it on windows-latest.
- PROOF = extend `tools/diagnostics/windows_update_proof.py`, which already runs in `ci-windows.yml:1597-1605`.

## DONE-BY-CI

- 698 | `exe_details` | `.github/actions/build-windows/action.yml:311-326` ("Verify the Ergoptia.exe version resource") compares every VersionInfo field of the built exe on Windows. The expected fields, Comments and LegalCopyright included, come from `tools/ci/windows-exe-version-info.cjs:21-49`. Not covered: the side remark that a local unstamped build reads "2024".
- 713 | `native_tls_fixture` | The unit job runs the native cases with `ERGOPTI_MANAGED_FIXTURE_ROOT_SCOPE: LocalMachine` (`ci-windows.yml:323`). They are included at `run_all.ahk:1663-1673`. `apps/ergoptia/docs/memory/windows-ahk.md:2216-2235` records "seven trust cases pass on the hosted lanes". Caveat: the CurrentUser store and its warning click are never exercised there; if that is the point, keep it HUMAN.

## CODE-LEFT

- 690 | `requalify_cohorts` | This is tooling work, not a PC check.
  - `run-windows-key-combination-cohorts.cjs:8` requires `windows-key-combination-cohort-inputs.json`. The file is absent from `tools/ci`, only `prepare_windows_key_combination_cohort_inputs.py:251` writes it, and no workflow calls either one, so "the CI lane's generated" file does not exist.
  - The updater half needs a reseal (`windows-updater-original-source.cjs:187`), and `TODO.md:742-747` says that collector stays inactive until a native launcher exists.

## AUTOMATABLE

Tray, settings and logs

- 39 | `log_export_after_flush` | LIVE: click the row after an ERROR line, read the zip and log
- 56 | `personal_shortcuts_submenu` | LIVE: walk the native menu and compare counts (walker in `test-ahk-tray-rows-read-as-text.cjs`)
- 71 | `offline_update_check` | block the hosts, dead proxy, read window and log. Today only units: `test_offline_update_check.ahk:108-198`
- 72 | `one_folder_name` | PROOF or a compiled boot over a 1.2.0 tree with a held file. The proof already checks that a personal file moves; units in `test_legacy_folder_migration.ahk` and the receiving cases cover the pieces
- 91 | `live_hotstring_switches` | LIVE: rows, then typist
- 96 | `live_tap_holds_restore` | LIVE: rows, then typist
- 100 | `live_hotstrings_restore` | LIVE: rows, then typist
- 105 | `live_ai_restore` | LIVE with a fake Ollama server on the default port
- 109 | `live_shortcuts_category` | LIVE: rows, then chords
- 113 | `live_shortcuts_restore` | LIVE: rows, then chords
- 124 | `live_metrics_switch` | LIVE: toggle twice, read today.log and hot-path lines
- 133 | `logs_export_zip` | LIVE: unpack the zip and grep it
- 196 | `configuration_titles` | LIVE menu walk plus report text. Corpus replayed in units: `test_menu_languages_and_global_separator.ahk:329,494`
- 652 | `tray_shortcut_hints` | LIVE: read the menu text after the tab
- 688 | `hot_path_span_lines` | LIVE: DEBUG, one layout switch, read the log

Keyboard and hotstrings

- 150 | `hook_stall_alarm` | suspend the process 2 s while the typist types
- 374 | `hook_reinstall_guard` | same, 10 s, plus a held Shift
- 174 | `ergopti_plus_star_key` | LIVE with the emulation selected
- 351 | `altgr_rolls` | LIVE typist rolls
- 354 | `burst_beside_other_hook` | second AHK hook script plus typist
- 358 | `hotstring_templates` | LIVE in Notepad and browsers, plus a password field
- 364 | `template_line_break` | drive the editor page, read hotstrings.toml
- 369 | `repeat_magic_own_text` | LIVE: composed layout in Notepad and Edge
- 434 | `repeat_magic_emulation` | LIVE: same setup, plus click and navigation reset
- 392 | `backspace_restore_hosts` | extend live checks `backspace-undo-hosts` / `backspace-restore-rules` (`windows-live-checks-list.cjs:2510,2595`) to the three hosts
- 404 | `copy_tap_to_combo` | LIVE: row, then chord
- 405 | `scd3_ctrl_altgr` | LIVE: chord
- 422 | `game_keys_split_event` | probe window (raw input, WM_KEYDOWN, DirectInput8); the event under test is itself injected
- 310 | `address_bar_retitle_keeps_word` | typist in Chrome, Edge and Firefox
- 317 | `address_bar_inline_completion` | same

Layout DLLs

- 214 | `studio_windows_installer` | run the setup exe elevated, probe, uninstall. `test-kbd-installer.cjs` says it proves the installer "without running it"
- 267 | `klc_kana_roya` | install MSKLC on the runner, kbdutool, then ToUnicodeEx
- 272 | `native_shortcut_key` | build and install the DLL, then map the key
- 274 | `layout_dll_package` | `test-windows-keyboard-layout.ps1` already installs and probes it (`build-windows/action.yml:105-107`); only a 32-bit probe is missing

AI

- 441 | `ollama_streaming` | fake streaming server killed mid-way
- 444 | `system_ollama_11434` | real Ollama on 11434, check that 11435 is ours
- 445 | `ollama_non_default_port` | server on another port with the process scan failing
- 446 | `ollama_long_pull` | throttled local server, over 30 min
- 461 | `api_entry_other_account` | create a second local account, restore the DPAPI blob
- 463 | `ai_agent_submenu` | LIVE menu walk with an agent available. Existing check covers only the unavailable row (`windows-live-checks-list.cjs:1696`)
- 640 | `timing_budgets` | TIM-04 only: fake server slower than 2 s, count the log line

Metrics, windows, vision, diagnostics

- 489 | `encrypted_metrics` | LIVE: type a marker, grep today.log
- 491 | `metrics_linux_ledger` | a Linux job writes a ledger, Windows replays it. Units use only hand-made rows or a transfer file (`test_klr_utc_offset_rows.ahk:167`, `test_transfer.ahk:107`)
- 492 | `metrics_export_purge` | run it on a scratch store. Only source-body checks today (`test_shortcuts.ahk:281`, `test_ngram_sources.ahk:571`)
- 496 | `wpm_widget_position` | drag by message, restart. The registry half already runs in `run-windows-receiving-scenarios.ps1`
- 498 | `typing_widget_bursts` | LIVE typist plus window visibility
- 504 | `window_toggles_no_webview2` | LIVE with WebView2 blocked, list processes
- 564 | `vision_worker_first_run` | LIVE: open the library, read the log, quit, list processes. CI today replays only the C# matcher (`build-windows/action.yml:93-95`)
- 596 | `silent_component_failures` | LIVE: rename the DLL, block WebView2
- 618, 624, 630 | `field_report_never_unseen`, `field_report_interrupted`, `input_probe_window` | LIVE: drive the report window, kill, reload, skip
- 634 | `input_probes_in_report` | run the field report on the runner

Startup, updates, developer

- 664 | `update_download_window` | PROOF: read progress, press Cancel and the close box
- 695 | `updater_install` | PROOF nearly covers it: real download, swap, restart, clean folder (`windows_update_proof.py:200-300`). Missing: the three vendor scripts and the `-File` command line
- 697 | `github_api_blocked` | block api.github.com, serve the Atom feed (`local_github.py` answers no feed today)
- 686 | `boot_menu_timings` | base-versus-candidate boots exist (`bench.yml:232-243`, manual, report only); add the toggle measure
- 704 | `developer_mode` | launch, taskkill, save and double-click on the runner
- 722 | `ai_off_variant_reload` | `bench-ahk-startup.cjs --ai-off-interleave` exists but `bench.yml` never passes it; the live reload timing is still to add
- 763 | `msvc_native_rebuild` | `bench.yml:43-85` installs the pinned MSVC and reproduces the navigation DLL. The PAC evaluator and Lua host are built on the runner and kept as artifacts (`ci-windows.yml:166-187`, `build-windows/action.yml:113-133`). Left: pin those two and commit the results

## Partly stale or overlapping text (class unchanged; edit when touched)

- 163: the last instruction (move the `KL.NetWifi` poll) is already done by d4eddf087c and 5a718fe4aa; the read now runs on the native DLL's thread.
- 428: "Run `test_game_keys.ahk` and the `_RemapHeldEmit` meta-test (never run in the cloud)" is outdated. `test_game_keys.ahk` is in `run_all.ahk:1022`, and `test_rows_policy.ahk:262-366` covers `_RemapHeldEmit`. The game part stays.
- 530: "The menu itself keeps the system font" contradicts 188 and `apps/ergoptia/src/windows/tray/adapters/menu_font.ahk`. The label is now « Police des fenêtres et menus ».
- 704: `ErgoptiPlus.ahk` is now `Ergoptia.ahk`, the only .ahk at the driver root. 698 also uses the old exe name.
- 578: preset « Anti-veille dans VS Code » is now « Acceptation auto + anti-veille (VS Code) » (`fr.json:7831`).
- 96, 105: « Rétablir les recommandations » is not in fr.json; the label is « ↺ Restaurer les valeurs conseillées » (`fr.json:1788`). 85 and 100 use the same old wording.
- 733: "once `public_key_spki_base64` is provisioned" is satisfied: the key is in `apps/ergoptia/src/_shared/updater/data/asset_signing.json`, `enforcement` still `off`.
- Overlaps:
  - 733 and 754 both end by setting `required`.
  - 779 repeats part of 509 step 3 and adds the switch.
  - 407 and 505 (manual step 1) both check Win+S.
  - 39 and 133 can share one export check.
  - 42 and 609 can share one field-report pass.

## HUMAN (90)

- Tray, live switches, menus judged by eye or needing a gesture (8):
  - 35 | `tray_menu_style`
  - 42 | `field_report_aggregate`
  - 47 | `toast_names_ergoptia`
  - 65 | `deferred_submenu_probe`
  - 79 | `live_tray_tap_holds`
  - 85 | `live_tray_more`
  - 118 | `live_emulation_switch`
  - 188 | `tray_reading_font`
- Real keyboard, firmware, long typing days (17):
  - 50 | `copilot_key`
  - 143 | `window_switch_native_key`
  - 158 | `browser_address_bar_stall`
  - 163 | `stall_memory_pressure`
  - 226 | `neo_held_levels`
  - 277 | `composed_layout_keyboard`
  - 281 | `right_ctrl_held`
  - 284 | `left_alt_win_held`
  - 287 | `firmware_ctrl_v_macro`
  - 380 | `native_delimiters_packaging`
  - 397 | `one_shot_modifiers`
  - 401 | `key_chords`
  - 407 | `win_ctrl_shortcuts`
  - 408 | `ctrl_through_secure_desktop`
  - 410 | `terminal_capture_hardware`
  - 411 | `physical_shortcut_delivery`
  - 420 | `sticky_run_command_pickers`
- Real applications and system prompts (6):
  - 180 | `paste_woken_readers`
  - 302 | `typography_while_typing`
  - 348 | `windows_security_prompt`
  - 382 | `terminal_backspace_restore`
  - 387 | `emoji_backspace_restore`
  - 505 | `manual_steps_1_4`
- Games (3):
  - 324 | `game_chat_vision`
  - 333 | `game_chat_mode`
  - 428 | `game_keys_held`
- Layout tools, Studio, UAC installs (9):
  - 62 | `custom_layout_resave`
  - 203 | `layout_tool_pages`
  - 210 | `seeded_editors_paused`
  - 219 | `layout_capabilities`
  - 229 | `layout_editor_host`
  - 231 | `studio_maximized`
  - 234 | `studio_window`
  - 256 | `studio_my_typing`
  - 782 | `optimot_download`
- Workflows, vision, anti-sleep, two monitors or scales (8):
  - 186 | `user_workflows`
  - 187 | `user_workflow_screen_steps`
  - 551 | `keep_awake_export_host`
  - 569 | `anti_sleep_library`
  - 575 | `capture_to_text`
  - 578 | `anti_sleep_copilot_click`
  - 583 | `keep_awake_texts`
  - 587 | `auto_click_display_scales`
- AI: hardware, visual, accounts (5):
  - 450 | `ollama_cold_start`
  - 455 | `predictions_stop_on_activity`
  - 459 | `ai_tooltip_both`
  - 464 | `remote_authentication`
  - 766 | `provider_flags_live_key`
- Touchpad, desktops, metrics display (6):
  - 469 | `incremental_swipes`
  - 484 | `wg003_two_accounts`
  - 487 | `virtual_desktops`
  - 493 | `wpm_tray_readout`
  - 502 | `brightness_retired_shortcuts`
  - 537 | `metrics_views_wpm`
- Screen readers, reading comfort, language (9):
  - 507 | `machine_translations_review`
  - 509 | `screen_readers`
  - 530 | `reading_font_spacing`
  - 658 | `cold_tray_language`
  - 667 | `pickers_prompts`
  - 676 | `updates_window`
  - 681 | `missing_tray_logo`
  - 770 | `plain_language_ja_zh`
  - 779 | `screen_reader_previews_switch`
- Diagnostics windows, signed-in GitHub (4):
  - 602 | `report_bug_suggest_feature`
  - 609 | `field_report_window`
  - 644 | `edd1_pause_configuration`
  - 703 | `github_issue_signed_in`
- Network, native boundaries, crash watch, quiet PC (5):
  - 709 | `corporate_network`
  - 716 | `native_receiving`
  - 726 | `reload_access_violation`
  - 730 | `release_quiet_pc`
  - 741 | `studio_speed_bounds`
- Release, signing, vendors, testers, media (10):
  - 293 | `bundle_workspace_leak`
  - 295 | `disk_growth_112`
  - 733 | `feed_only_update_install`
  - 737 | `real_scene_clips`
  - 749 | `signpath_application`
  - 754 | `update_signing_key`
  - 758 | `layout_dll_signing`
  - 774 | `virustotal_submissions`
  - 776 | `tester_followups`
  - 778 | `appimage_retest`

Notes on HUMAN boxes:

- 380 is too vague to class ("Items 34, 37, 102 and 129"). `run-compiled-user-hotstrings.ps1` and live check `handwritten-delimiters` cover part of it; it needs rewriting before anyone can tick it.
- 411 cannot pass as shipped: `PhysicalShortcutDeliveryAvailable()` returns false by maintainer decision (`physical_delivery.ahk:46`). It does not test anything 2.0.0 ships.
- 726: `bench.yml` already does 35 source-driver reloads per run and keeps crash dumps. The access violation remains unexplained.
- 730 is a composite; its live-checks part would move to CI with the LIVE job.
- 79, 85 and 118 are mostly automatable; gestures, Win+L and the speed comparison keep them here.
