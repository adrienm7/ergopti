<!-- docs/audits/todo-tests-2026-12-24/linux.md -->

# Linux manual checks, one verdict per box

Audit of `TODO-tests-linux.md` at commit 1260a35e38, whose line numbers it gives. Read [README.md](README.md)
first for the classes, the limits and what was closed since.

TOTALS: DONE-BY-CI 0 | STALE 1 | DUPLICATE 1 | AUTOMATABLE 25 | CODE-LEFT 0 | HUMAN 51 = 78

Limits: read-only. I ran nothing and did not look at any CI run result; "in CI" means the workflow file calls it. AUTOMATABLE is my judgment of feasibility from the harnesses that exist, not a tried run.
Path short forms: HW = apps/ergoptia/src/linux/tests/hardware, CI = .github/workflows/ci-linux.yml.

**STALE (1)**

- 121 | `physical_shortcut_delivery` | STALE. Its "editor's capture and save (picker window)" half was removed by the maintainer on 2026-12-01 (docs/memory/maintainer-decisions.md:3248).
  - docs/tooling/linux-field-report-coverage.md, row `physical_shortcut_delivery`, says "Drop this point with its TODO-tests-linux.md line".
  - The delivery half is in CI: HW/layouts/run_physical_shortcut_container.py, called by HW/run_container_proofs.sh:33, step at CI:3074. It covers one suppression, hotstring, tap-hold and layer as other owners, and output reaching mousepad.
  - Not covered: the script's docstring does not name the magic key, and the input is the kernel model, not a real keyboard.
  - If you drop the line, remove its entry in apps/ergoptia/src/linux/diagnostics/data/field_todo_coverage.json too and regenerate the coverage doc. A unit test ties the two.

**DUPLICATE (1)**

- 80 | `tray_reading_font` | DUPLICATE of 106 reading_windows. Both pick OpenDyslexic, check that open windows change, and check that the menu keeps the desktop font.
  - Line 80 adds only the row's label (read by the field run's `reading_font_row`, HW/../../diagnostics/engine/field_check/tray_check.lua:345) and "on GNOME, KDE and COSMIC". Move those three words to 106 before deleting.

**AUTOMATABLE (25)**: no workflow does these as a whole today

- 60 | `offline_update_check` | WebKit window under Xvfb in a network namespace with no route; read page and log.
- 61 | `address_bar_retitle_keeps_word` | Firefox and Chromium under Xvfb and headless sway, uinput typing, AT-SPI readback.
- 63 | `keep_awake_component_status` | container: hide then restore tesseract and libxcb, read tray rows with HW/menu/sni_host.py.
- 67 | `keep_awake_start_notice` | live daemon plus HW/desktop/notification_server.py. HW/desktop/run_keep_awake_logind.sh covers only the inhibitor and is in no workflow.
- 71 | `log_export_zip` | click the row over D-Bus in the live daemon; check zip, clipboard, notification, file-manager call.
- 74 | `tray_suspend_row` | HW/run_daemon_live.lua types and shows the tray, but never clicks Suspend; add click, type, click.
- 75 | `configuration_titles` | run the field run's tray check (tray_check.lua:346-361) against the live daemon.
- 76 | `debug_logs_rows` | same (tray_check.lua:368 on), plus a click on "Journal détaillé" and a config.toml read.
- 81 | `raw_telemetry` | Xvfb with xrandr virtual monitors, network namespace, WireGuard interface; count the rows.
- 104 | `item50_cascade` | partial today: HW/run_daemon_live.lua:426-449 proves fb+Space and fb+Enter at three arrows only. Add ★, 1 and 2 arrows, consumed variants, composed layout.
- 125 | `predictions_stop` | HW/core/fake_llm_server.py needs a delay option; uinput mouse, wheel, touchpad, F5; second window under openbox.
- 128 | `local_server_rows_paused` | HW/core/fake_local_server.py plus the model page in real WebKit.
- 185 | `small_native_units` | extend HW/desktop/run_take_note.sh (in no workflow) with the read-only folder, run as non-root, and the broken handler.
- 240 | `direct_xkb_levels` | install the fixture in headless GNOME the way HW/hotstrings/run_user_layout_wayland_live.lua does.
- 243 | `one_shot_modifiers` | GTK and Qt editors under Xvfb, as HW/layouts/run_layout_typing_live.sh does (in no workflow).
- 247 | `shortcut_key_carriage` | same harness: installed layout, then emulation.
- 255 | `typing_burst_widget` | HW/metrics/run_wpm_readouts_live.lua draws the widget in CI from fed stats; drive it from the real daemon with uinput keys, pointer and setxkbmap options.
- 277 | `kde_input_sources_live` | closest to done, but not whole.
  - `HW/core/run_input_sources_live.sh kde|kde-x11` passed 15/15 on both in docs/audits/linux-container-proofs/2026-11-10-layouts/input_sources_kde.txt and input_sources_kde-x11.txt.
  - Missing: a really typed next letter and the kxkbrc order check. Add both and run it in an ubuntu:26.04 container.
- 288 | `one_folder_name` | container with seeded old folders, `chattr +i`, and a read of the dialog. tools/diagnostics/linux_update_proof.py does not check the folders.
- 314 | `backspace_restore` | HW/container_session.py with mousepad and a terminal, timed Backspaces.
- 368 | `unit_start_limit` | hosted runner with lingering systemd user manager, .deb, uinput blacklisted (base: HW/layouts/phys_live_guest.sh, in no workflow).
- 378 | `tray_kde_hover_radio` | the field run's hover, radio and live-emulation checks replay a KDE panel over D-Bus. HW/run_field_tray_check.lua does it on a fixture menu but no workflow calls it; CI:3264 only does cached double clicks. Run it against the live daemon.
- 394 | `layout_manager_stays_open` | live daemon plus layout manager in WebKit; check window, log, and a hotstring after install and uninstall. The Plasma session itself would need headless KWin.
- 398 | `repeat_magic_emulation` | container_session.py with a source layout that has both keys.
- 399 | `repeat_magic_text_bound` | same, 256 characters into a GTK field.

**CODE-LEFT: 0 boxes.** Real unfinished code sits outside the boxes: "Layout matrix plan", lines 404-421, three plain bullets under "Still to build".

**HUMAN (51)**

- Anti-sleep, OCR, Copilot, on-screen workflows (6):
  - 62 | `keep_awake_wayland_region`
  - 64 | `keep_awake_library_window`
  - 65 | `keep_awake_ocr_capture`
  - 66 | `keep_awake_auto_click`
  - 72 | `user_workflows`
  - 73 | `user_workflow_screen_steps`
- Games (3):
  - 68 | `game_chat_vision`
  - 70 | `game_chat_mode`
  - 397 | `game_keys_held`
- Typing in real apps and browsers, tester machine (5):
  - 69 | `typography_while_typing`
  - 79 | `address_bar_inline_completion`
  - 391 | `arch_kde_core_inactive`
  - 392 | `paste_until_taken`
  - 393 | `focus_keys_no_wait`
- Tray look and state on real panels (5):
  - 77 | `tray_shortcut_hint`
  - 78 | `tray_row_icons`
  - 151 | `tray_host_missing`
  - 191 | `tray_icon_missing`
  - 381 | `tray_problem_rows`
- GNOME/KDE/COSMIC sessions, focus, clipboard, startup (6):
  - 84 | `wayland_focus`
  - 113 | `layout_emulation_w1_w4`
  - 146 | `clipboard_manager_hint`
  - 350 | `gnome_50_focus_extension`
  - 355 | `gnome_wayland_clipboard`
  - 361 | `wm_session_startup`
- Physical input, touchpad, USB, session health (6):
  - 99 | `physical_acceptance`
  - 203 | `input_policies`
  - 250 | `incremental_swipes`
  - 260 | `eject_removable_disk`
  - 384 | `virtual_devices_touchpad`
  - 387 | `session_health`
- Orca and windows (9):
  - 106 | `reading_windows`
  - 119 | `owned_gtk_host`
  - 159 | `update_windows`
  - 167 | `layout_tool_pages`
  - 172 | `metrics_views`
  - 196 | `pickers_prompts`
  - 211 | `layout_editor_window`
  - 295 | `accessibility_orca`
  - 323 | `preview_announcements`
- Layout install and download (2):
  - 265 | `x11_layout_install`
  - 400 | `optimot_download`
- AI connectors and Ollama timings (3):
  - 134 | `managed_ollama_cold_start`
  - 140 | `ollama_archive_first_install`
  - 282 | `agent_desktop_connectors`
- Packages, updates, GitHub forms (6):
  - 327 | `app_metadata`
  - 334 | `bug_report_link`
  - 341 | `field_report_window`
  - 373 | `opensuse_rpm`
  - 395 | `appimage_self_update`
  - 396 | `feed_only_update_install`

HUMAN entries with a slice CI could take: 77 (hint labels), 146 (CopyQ on X11), 151 and 191 (D-Bus icon name and log), 327 (`apt show`, copyright, `appstreamcli`), 373 (`zypper install` of the .rpm; CI:5601 uses dnf only, the openSUSE lot runs install.sh), 384 (udev and libinput class of the virtual keyboard), 395 (FUSE self-update).

**Text in the file that is wrong or outdated**

- 280-281: "GNOME is proved in CI by `run_input_sources_live.sh gnome`" is false: no workflow calls that script. "No hosted runner starts a Plasma session with kded": the kde-x11 mode already starts kwin_x11 and kded6 in a container.
- 396: "once `public_key_spki_base64` is provisioned": it is now filled in apps/ergoptia/src/\_shared/updater/data/asset_signing.json, but `enforcement` is still "off". The remaining step is the release run.
- 57-58: "Container and CI proofs are not physical evidence" contradicts the 2026-11-10 decision that a container proof closes a Linux check (maintainer-decisions.md:3301). I stayed strict and closed nothing on it; the maintainer should say which rule holds for 2.0.0.
- Renamed labels, check still valid: 60 "Rechercher les mises à jour" is now "Vérifier les mises à jour"; 66 "Anti-veille dans VS Code" is now "Acceptation auto + anti-veille (VS Code)" (also in 63); 271 "Raccourcis sur les lettres accentuées" is now "Raccourcis sur é è ê à ★ (en accès direct)" (packages/services/i18n/locales/fr.json).
