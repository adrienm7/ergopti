<!-- TODO-tests-windows.md -->

# ErgoptiPlus checks on a real Windows PC

The Windows checks only a real PC can answer; code work stays in [TODO.md](TODO.md).

## To confirm on the Windows PC

Run by the PC agent from a fresh `dev` on a `fix/windows-pc-<date>` branch; push the branch, the coordinator
integrates. Every commit keeps the AHK UTF-8 BOM and passes the Windows lane
(`gh workflow run ci.yml --ref <branch> -f os_lanes=windows`). Rules and ported work:
[PC handoff](apps/ergoptia/docs/tooling/windows-pc-agent-handoff.md). A container or CI run
closes a point when it covers the whole of it; a run that covers a part only shortens its text
([decision](docs/memory/maintainer-decisions.md), 2026-12-24). Order:

1. The full AHK suite on 2026-11-23 (`node tools/test/ahk-parallel.cjs --fresh`, four workers, 3.3 GB free):
   19,549 of 19,561, 9 skipped; the 11 failures under load (full-snapshot-obsolete-parent, config-personal-file-
   case-alias, clipboard-restore-debt-native-cas, selection-capture-native-control-focus) pass alone
   (`--rerun-failures`), the twelfth, the OS-call purity ratchet, was fixed. The owned daemon's proxy (743181a933)
   has still not run live.
2. Field report: run with Windows PowerShell 5.1 on 2026-11-23 beside a developer driver
   (`powershell -ExecutionPolicy Bypass -File tools/dev/field-report/collect-windows-field-report.ps1 -NoPush`): network,
   composer and `driver_reload` (3,890 ms) pass, no error; the idle CPU of 7.9 % was the developer source watcher
   (fixed, 2.1 % after); the commit left a stale index (fixed). Left: the `pwsh` run (PowerShell 7 is not installed
   on the PC), and the boot cost (3,010 ms at start, 3,895 ms after the reload, budget 2,500 ms) measured on an idle
   PC before reading it as a regression: this one ran beside a terminal, an editor and 3.3 GB of free RAM.
3. The game keys below (`game_keys_split_event`, `game_keys_held`): the split event read by a probe window and the
   held keys in a scan-code game.
4. The checks below and the [standing checks](apps/ergoptia/docs/tooling/windows-maintainer-checks.md#standing-checks) 1 to 15
   (`node tools/maintainer/windows-live-checks.cjs` runs the automatable ones). On 2026-11-23 its 41 checks pass:
   five had stale expectations (the « 🌐 Layouts and emulation » menu, the magic key that follows the OS layout
   family, the terminator a Backspace gives back, a migration read before the boot's save) and were fixed;
   `backspace-restore-rules` and TIM-01 in `reload-command` are new.

### After pulling dev on 2026-12-30

- [ ] <!-- field-point: paste_keeps_formatting --> **Plain paste, then a normal paste:** copy formatted text, paste it
      plain, then paste normally: the second paste keeps the formatting.
- [ ] <!-- field-point: long_expansion_clipboard --> **Clipboard after a long hotstring:** copy a text, expand a long
      hotstring in Notepad, then paste: the text copied before comes out.
- [ ] <!-- field-point: pause_with_held_modifier --> **Pause while a modifier is held:** pause with AltGr held, then
      with a one-shot Shift waiting, and resume: no key stays stuck.
- [ ] <!-- field-point: distance_family_kept --> **« Réduction des distances » survives a restart:** in French, turn the
      family on and restart: no « Unused settings » window, and the family is still on.
- [ ] <!-- field-point: first_expansion_speed --> **First expansion after a start:** with the French packs on, it feels
      immediate.
- [ ] <!-- field-point: circumflex_rule_text --> **« ê » dead-key rule without an emulated layout:** with the rule on,
      « même » stays right when it is typed after an expansion.
- [ ] <!-- field-point: smaller_exe_texts --> **The smaller exe (interface keys written once):** install it on a PC that
      never had it, then update from the previous version; the texts show in a language other than German.

### After pulling dev on 2026-12-21

- [ ] <!-- field-point: new_catalogue_actions --> **New actions of the catalogue (2026-12-23):** bind each from the
      action picker. (1) Scroll up, down, left and right, then the three clicks and the double click, from a Ctrl
      shortcut: the page scrolls, never zooms. (2) Top and bottom halves, the four quarters and « center » on two
      screens of different scales, from a maximized window too: no gap at the edges, the taskbar stays free. (3) Keep
      on top twice. (4) Sleep on a laptop with modern standby and on a desktop PC. (5) Log out, restart and shut down
      with an unsaved Notepad document: each asks first, and Notepad can still hold the session. (6) Wi-Fi and
      Bluetooth off, then on, without a UAC prompt. (7) « Read the selection aloud » reads it and stops on the second
      press. (8) « Show hidden files » twice, with two Explorer windows and a tab open: each follows without F5. (9)
      « Stop the media » in a music player.
- [ ] <!-- field-point: tray_menu_style --> **Tray menu style (`feat-windows-menu-style`, d4babc89):** on Windows 11, the
      tray menu and every submenu have small rounded corners and a thin border, with the default reading font as well;
      with Windows in dark mode the menu and its owner-drawn rows are dark, and switching Windows to light mode (no
      restart) turns them light at the next open. On Windows 10 the corners stay square and the log says why.
- [ ] <!-- field-point: log_export_after_flush --> **Log export after a flush (9c92b30a):** Débogage › « Exporter les
      logs (zip) » clicked just as the tray menu closes, also right after an ERROR line: the zip is written and selected,
      and the log has no « today's log could not be flushed before it is read ».
- [ ] <!-- field-point: field_report_aggregate --> **One aggregated field report (b4b9992f, 44a1b46e):** Débogage ›
      « Lancer le field report (tous les tests) »: at the end the window names `report.json` and shows each failed
      step's reason; « Afficher dans l'Explorateur » opens the results folder with `report.json` selected; « Copier le
      rapport » copies the whole text (`report.txt`). Send that `report.json`: it decides the startup-time and network
      (PAC, proxy, download) failures of the maintainer's run.
- [ ] <!-- field-point: toast_names_ergoptia --> **Notifications say Ergoptia (93fad06a):** from a source run and from
      the exe, a driver notification (for example « Ergoptia démarrera à l'ouverture de session. ») has the header
      « Ergoptia » with the Ergoptia logo, never « AutoHotkey 64-bit »; no window or toast names AutoHotkey.
- [ ] <!-- field-point: copilot_key --> **Copilot key (e62b6108, fd1d9e08, c0f7ff1d):** its Tap-Holds row is right
      after « Ctrl droite »; give it a tap and a hold: a tap runs the tap, a hold runs the hold, Start never opens and
      neither Win nor Shift stays down; a keyboard that releases the key at once logs it once and the submenu says
      only its tap works. Bind the « Copilot » action to a shortcut or gesture: it opens what Windows' Copilot key
      setting names. Right-hand tap-holds offer a tap on « Ctrl droite » and AltGr's hold offers Maj (clem3109's
      report).
- [ ] <!-- field-point: personal_shortcuts_submenu --> **Personal shortcuts submenu and counts (0dcb4e58, d1942188,
      25085058):** in Raccourcis, « Raccourcis personnels › » is a submenu in the group of « Combinaisons de touches › »
      and « Raccourcis de gestion du script › », with no separator, and « ↳ Éditer le fichier… » is the row just
      under it. Raccourcis Alt, Ctrl, Ctrl+Maj and Win, « Raccourcis personnels », « ↳ Symboles encadrant la
      sélection », « Combinaisons de touches » and « Raccourcis de gestion du script » show in parentheses the count
      their submenu ticks; switch one entry and reopen: the count follows.
- [ ] <!-- field-point: custom_layout_resave --> **The Lab's custom layout in the emulation picker (d2b9c734):** a
      layout saved before this change is grayed (« saved without its compiled form »): open it in the Lab and save it
      again, then « Disposition à émuler » lists it under its title after the built-in rows; choose it: it types.
      « Partir de » (2026-12-25): save two layouts, choose « Nouvelle »: both are first in the list, « Ouvrir cette
      disposition » opens one under its own name and saving updates that file, not a copy.
- [ ] <!-- field-point: deferred_submenu_probe --> **Slow AI and layout submenus (2026-12-21):** open the IA and
      Disposition submenus after a reload, then export the logs: send the `Deferred submenu '<list>' probe:` lines,
      which name the slowest parts of a `Menu.deferred_build` over its budget (no cause is known yet).

### Live tray commands (2026-12-09)

- [ ] <!-- field-point: offline_update_check --> **Offline update check is a calm notice (maintainer report 2026-12-18):** (1) Cut the network (airplane mode or unplug), then tray › « Rechercher les mises à jour »: the window shows « Pas de connexion Internet » and « Impossible de vérifier les mises à jour sans connexion Internet. Réessayez une fois connecté. », with neither « Signaler » nor « Ouvrir le journal du jour », and no second network-failure window opens. (2) `Ergoptia_errors_<date>.log` gains no line; the day's log has one INFO line « One-click check: offline, GitHub unreachable (network cause unreachable (winhttp_direct_host_unreachable)) ». (3) Leave the network off past a background check: no balloon, no dialog. (4) Behind the company proxy with the proxy unreachable: the proxy sentence shows, still without Report. (5) Reconnect and check again: the normal answer.
- [ ] <!-- field-point: one_folder_name --> **App-named folders (1.2.1, maintainer decision 2026-12-16)**
      ([rules](apps/ergoptia/src/common/core/fs/data/paths/app_dirs.toml)): with 1.2.0 data in `%LOCALAPPDATA%\Ergopti`, start 1.2.1:
      the configuration, logs, cache and `ollama` are in `%LOCALAPPDATA%\Ergoptia`, `%LOCALAPPDATA%\Ergopti` is gone
      (or holds only `app_cloner`, the clones' profiles, whose shortcuts still open), a name an older `ergopti_plus`
      folder also held keeps the `Ergopti` copy (the other is under `Ergoptia\before-folder-migration\`), and the log
      lists each move; a custom `LogsDirPath` ending in `Ergopti` is used as it is. With a file of the old folder held
      open by another program, the start stops with a message naming both folders; close it and start again.
- [ ] <!-- field-point: live_tray_tap_holds --> **Tray commands without a reload:** with the driver running, change a tap-hold key's tap, hold and delay, the
      lone tap window, the one-shot Shift timeout, « Désactiver » on one key and on all, the Gestures switch and the
      TapHolds category switch: no « Rechargement… » notice, the tray shows the change at once and the key or
      gesture behaves accordingly at the next press. Then give Win+★ (or another Win slot on a remapped key) a new
      action, assign a new Win slot, and press Win+★ again: it still opens its action (before, the first live slot
      change left every Win broker chord dead until the next reload).
- [ ] <!-- field-point: live_tray_more --> **More tray commands without a reload (2026-12-09):** with the driver running, use Gestures › « Rétablir les
      recommandations » then « Tout effacer », pick a letter for « è » and then « Désactivé », switch the AltGr layer,
      an emulated row and « Encadrer la sélection », the three metrics filters, the excluded applications, the
      at-rest encryption and the Hotstrings master (with the dead key ê and the multiple punctuation off): no
      « Rechargement… » notice, the tray shows the change at once and the next gesture, Ctrl+è chord, key or
      keystroke follows it; with the emulation off (AZERTY), Ctrl+è sends the picked letter at once too.
- [ ] <!-- field-point: live_hotstring_switches --> **Hotstring switches without a reload (2026-12-12):** with the driver running, switch « ê comme touche
      morte », the multiple punctuation (« ... » → « … ») and the programmable hotstrings on and off from their rows,
      then switch Réduction des distances, Autocorrection française, Hotstrings dynamiques and the Hotstrings master
      with those sections on: no « Rechargement… » notice, and « êa », « abc... » and a personal programmable trigger
      follow each switch at the next keystroke.
- [ ] <!-- field-point: live_tap_holds_restore --> **Tap-Holds restore and clear without a reload (2026-12-12):** with the driver running, use Tap-Holds ›
      « Rétablir les recommandations », then « Tout effacer », then « Rétablir » again: no « Rechargement… » notice,
      the tray shows the keys at once, the next hold of a restored key (Space, Alt) holds its modifier or layer, a
      cleared key types only its letter, and the lone tap window and one-shot timeout rows show their defaults.
- [ ] <!-- field-point: live_hotstrings_restore --> **Hotstrings restore and clear without a reload (2026-12-12):** with the driver running, give a category a
      delay in « Paramètres des hotstrings », switch the space delimiter off, then use Hotstrings › « Tout effacer »
      and « Rétablir les recommandations »: no « Rechargement… » notice, the tray shows the sections at once, the next
      keystroke follows them (a cleared section types its trigger unexpanded, a restored one expands it), the space
      expands again and the category waits its default delay.
- [ ] <!-- field-point: live_ai_restore --> **AI restore without a reload (2026-12-12):** with the AI on, set the Ollama port, a navigation modifier and
      « Mots minimum » to non-default values, then use IA › « Rétablir les recommandations »: no « Rechargement… »
      notice, the IA submenu shows the defaults at once, the next prediction comes from the default port, and the
      arrows alone move through the predictions.
- [ ] <!-- field-point: live_shortcuts_category --> **Shortcuts category without a reload (2026-12-12):** give a Ctrl slot (Raccourcis › a « Ctrl + … » row) an
      action, switch Raccourcis off: no « Rechargement… » notice, the chord reaches the application again; switch it
      back on: the slot runs its action at the next press, and so does a slot given an action while the category was
      off.
- [ ] <!-- field-point: live_shortcuts_restore --> **Shortcuts restore and clear without a reload (2026-12-12):** give a Win slot and a Ctrl slot custom actions and
      turn a personal shortcut on, then use Raccourcis › « Tout effacer (comportement du système) »: no
      « Rechargement… » notice, both chords reach the application at the next press and the personal shortcut is off;
      « Restaurer les valeurs conseillées » brings the shipped slots back at once (Win+A…); a modifier group's own
      rows act the same on its slots only.
- [ ] <!-- field-point: live_emulation_switch --> **Ergopti emulation switch and Layout category without a reload (2026-12-12):** with the built-in Ergopti
      emulation selected, turn its base-layer row (« Dispositions et émulation ») off: no « Rechargement… » notice, letters type the
      host layout's at once, Ctrl+é (AZERTY) sends Ctrl+C again and Win+L locks on the host's L; turn it back on: the
      next keys type Ergopti, dead keys (^, ¨) compose, Ctrl+C on Ergopti's C copies, a Ctrl slot on a remapped letter
      runs its action. Same with the category switch of that submenu. Then type a long paragraph and compare the
      `RemapEmit` hot-path lines of the log with a run before the flip: no slower key.
      « Disposition des raccourcis » (2026-12-24), on AZERTY then on QWERTY, Ergopti emulated: the first
      choice reloads the app, the next ones do not; Ctrl+C, V, X, Z are on the keys of that keyboard, Win+L locks on its
      L, Win+Shift+S captures the screen on its S, AltGr still types; the keys type Ergopti; « Cette disposition » gives
      its own shortcuts back.
- [ ] <!-- field-point: live_metrics_switch --> **Metrics master switch without a reload (2026-12-12):** with metrics on and the WPM widget shown, turn
      « Métriques » off: no « Rechargement… » notice, the widget disappears, the log shows the keystats shutdown
      stages and « Metrics switched off live », and typing adds nothing to `today.log`. Turn it back on (accept the
      warning): the widget comes back once you type, `today.log` grows again, the dashboards open with the new rows.
      Repeat both ways twice, then quit: the exit drain is clean. Compare the `KL.Flush` and `KL.ContextRefresh`
      hot-path lines with a run before the switch: no slower key.

### Logs

- [ ] <!-- field-point: logs_export_zip --> **« Exporter les logs (zip) » (maintainer, 2026-11-25):** to send logs, use only Débogage › « Exporter les logs
      (zip) »: it writes one `Ergopti-logs_<date>_<time>.zip` to the Downloads folder (the Desktop without one),
      selects it in File Explorer, puts its path on the clipboard and says so in a notification; the archive holds
      the day logs and errors files of the last three days, `bootstrap.log` and `crash_reports\*.json` when they exist
      and nothing else, and no expanded hotstring text (search the extracted files for `Auto-expand: '` and
      `KL_LogHotstring: trigger='`: no match). The old `ErgoptiPlus_<topic>.log` files are gone from
      `%LOCALAPPDATA%\Ergoptia\logs` after the first start.

### Typing latency and window switches (field report, 2026-12-09)

- [ ] <!-- field-point: window_switch_native_key --> **No native key after a window switch (tester, v1.1.3, AZERTY with the Ergopti emulation):** with Space,
      Left Shift, Left Ctrl, Left Alt, AltGr and Right Ctrl as tap-holds, switch window (Alt+Tab, a click, the taskbar)
      and type at once, twenty times in a row and across several applications (browser, Word, Explorer, a terminal):
      no AZERTY character appears (« :p » for p), and no key is late. A window that runs elevated or is still opening
      types the same. Then Débogage › « Exporter les logs (zip) » and send the zip: look for
      `[HotPath] Slow GameKeys.ForegroundDecide` (the decision of a new window, now outside the keyboard hook) and any
      other `[HotPath] Slow` line.
- [ ] <!-- field-point: hook_stall_alarm --> **Keyboard hook stall alarm (`platform/input/keyboard_hook_guard.ahk`, its AHK tests with a simulated slow
      callback and the Node contract):** the start line of `KeyboardHookGuard` states LowLevelHooksTimeout (300 ms
      without a registry value, else the value capped at 1000 ms). Suspend the driver's process for 2 s in Process
      Explorer while typing, then resume: one `[HotPath]` ERROR « Keyboard hook stall » with the held range, the
      timeout and a culprit (« no [HotPath] segment » here), then « reinstalled (after a stall) » within
      `keyboard_hook_reinstall_idle_ms` of the next pause rather than at the next minute's tick; the same suspension
      without typing logs a WARNING « no key leaked » and no reinstall. In the tester's zip after a « :p », read the
      stall line's culprit.
- [ ] <!-- field-point: browser_address_bar_stall --> **No stall in a browser's address bar through the day (#119, metrics on):** with Chrome and Edge open for
      hours, type in the address bar and in pages, twenty words at a time: no native character before the Ergopti
      one, no late key, the layout applied at once. Open the tray menu for a few seconds while moving the pointer:
      the log says « behind a native menu », not « Keyboard hook stall ». Any remaining « Keyboard hook stall » line
      names a culprit (a segment, or a timer span such as `Layout.Poll`, `KL.Flush`, `Process.FocusPoll`); send it.
- [ ] <!-- field-point: stall_memory_pressure --> **No stall from the UIA worker or the metrics warm-up on a PC out of memory (maintainer's
      field report, 2026-12-17):** with « Taper un symbole encadre la sélection » on and the PC above 90 % of memory in use (a browser
      with many tabs, an IDE), type through the day. No « Keyboard hook stall » names `UIA.SelectionPoll` or
      `UIA.WorkerSpawn`; the log says once « UIA probe worker start deferred: system memory is N% in use » and
      « … start resumed » when memory frees. With no metrics window open, « Metrics sidecar warm-up deferred: system
      memory is N% in use » replaces « warm-up started » while memory is short, and a warm-up that runs shows no
      « KLR cache saved » in prefetch.log within an hour of the previous one (Débogage › « Niveau de log » à DEBUG). Every remaining
      stall line names a culprit such as `KL.NetWifi`, `KL.IngestTick` or `KL.Sensors`, or « no [HotPath] segment
      explains it » with its window event count: send the errors log, then wrap a selection to check it still works.
      No stall names `KL.NetWifi`: the Wi-Fi read left the hook's thread on 2026-12-23.
- [ ] <!-- field-point: ergopti_plus_star_key --> **Ergopti+ ★ key (maintainer, 2026-12-09):** with « Ergopti+ » chosen, the key where Ergopti has j types ★, a
      ★ hotstring fires, the key beside P types j, AltGr+Shift on that key starts the ¨ dead key (¨ then e gives ë);
      with « Ergopti », the first key types j and the second starts ¨.

### Layouts and Ergopti Studio

- [ ] <!-- field-point: paste_woken_readers --> **Pastes beside clipboard history (2026-12-13):** with Win+V
      history on (and, if installed, Ditto or another clipboard manager), expand a pasting hotstring 50 times in
      Notepad and in the Run dialog (Win+R, a classic Edit), run « Coller sans mise en forme » and an LLM paste a few
      times: every expansion lands, none is missing or replaced by the previous clipboard, Win+V lists none of the
      payloads, and the clipboard holds the user's own copy afterwards. A refusal is logged as « a clipboard reader
      kept the lock » with the holder's process; note which one if it appears.
- [ ] <!-- field-point: user_workflows --> **User workflows (maintainer, 2026-11-25):** Shortcuts › « Workflows personnalisés… » opens the workflow window; create a workflow (type text, wait 500 ms, send Ctrl+A, notification), test-run it (each step is highlighted in turn), assign it to a shortcut slot, a gesture and a tap-hold key, and to a hotstring « ;wf1 » (the trigger is erased, the workflow runs) and a hotstring « ;wf2 » with « Effacer le déclencheur » unchecked (« ;wf2 » and its end character stay, then the workflow runs); Escape stops a running « wait 10 s »; pressing the shortcut twice runs it once; add a shell step: it runs with no prompt; export it, delete it, import the file: its shell step is refused with a notice until « Approve » in the editor (or an edit of the step); a step that fails (open a missing file) stops with a notice naming it. With Narrator on, the window is usable from the keyboard alone. Run once a workflow with one step of every kind that does not read the screen (`send_keys`, `type_text`, `wait`, `open` of an app, a URL and a file, `focus_app`, `clipboard_get`, `clipboard_set`, `mouse_move`, `mouse_click`, `run_action`, `notify`, `shell`, `set_variable`, `if` on « app_front » and on « matches », `repeat`): each takes effect in order, and a `{{copied}}` set by `clipboard_get` is typed by `type_text`.
- [ ] <!-- field-point: workflow_action_values --> **Workflow steps with a value (2026-12-23):** in the workflow window
      add « Run an Ergopti action » steps: « Search the web », « Wrap with » and one AI action (« Choose the value… » opens the
      same prompt as a shortcut's), « Run a program » (`C:\Windows\notepad.exe`) and « Run a custom workflow ». Run it: each step acts, the
      nested workflow ends before the next step, and Escape stops both. « Shut down » asks first. Export it, import it
      again: the program waits for « Approve ».
- [ ] <!-- field-point: menu_row_entries --> **Menu rows named by their entry (2026-12-23):** in the action picker choose
      « Run a menu command » and bind: a section of a hotstring category (« off »), « open the file » of a category, a
      wrap symbol and an AI prompt profile. Each one does what its menu row does. Rename the section in its file, or
      delete the custom symbol: the shortcut now says that the entry is no longer in the menu.
- [ ] <!-- field-point: user_workflow_screen_steps --> **User workflow screen steps (maintainer, 2026-11-25):** on a window showing a button captured in the editor and the word « Envoyer »: `wait_for` the image and the text each end as soon as they show, and stop the run after `timeout_ms` with the « not found » notice naming the step when absent; `click_target` clicks the button by image and by text (left, right and middle) and the pointer lands on it; `capture` full, window and region (drawn by hand; Escape in the selection stops the run) stores a PNG path that a `notify` « {{shot}} » shows and that opens; `ocr` full, window and region puts the text read in its variable (type it into an editor); an `if` « visible » runs its « then » when the target shows and its « else » when not. On a 100 % and a 150 % monitor, through ScreenVision (`shortcuts/engine/workflows/screen.ahk`); quit Ergopti during a `wait_for`: no `powershell.exe` of the worker remains.
- [ ] <!-- field-point: tray_reading_font --> **Tray menu in the reading font (maintainer, 2026-11-24):** in Configuration › Accessibilité pick
      « OpenDyslexic »: at the next opening the whole tray menu, submenus included, is drawn in OpenDyslexic at the
      system menu size, the row reads « Police des fenêtres et menus : OpenDyslexic (dyslexie) »; the hovered row is
      highlighted as usual, disabled rows and section titles are gray, check marks, submenu arrows, the row icons
      and the right-hand shortcut column are in place, Alt-free mnemonics still run their row (press the underlined
      letter with the menu open), and Narrator reads each row. With high contrast on, the rows use its colors. Pick
      « Atkinson Hyperlegible », then « Par défaut »: the menu follows, and « Par défaut » looks exactly as before
      (no owner-drawn row; `TrayMenuFont` logs only its ready line).
- [ ] <!-- field-point: configuration_titles --> **Configuration titles and Débogage logs rows (maintainer, 2026-11-24):** the Configuration submenu reads
      « — Réinitialisation — » over the restore and clear rows, « — Fichiers et assistant — » over « Nettoyer
      config.toml », the paths and the wizard, « — Réseau — » over the download proxy and « — Accessibilité — » over
      the window font and spacing, each group set apart by one separator. Débogage's Logs section opens with
      « Afficher une fenêtre à chaque erreur », then a separator; « Journal détaillé » replaces the log-level
      selector (unchecked INFO, checked DEBUG in `script.log_level`), and with it unchecked « Signaler un bug » ends its
      warnings with « Detailed log: off — turn on Debug › Detailed log and reproduce for more detail ».
- [ ] <!-- field-point: layout_tool_pages --> Layout tool pages (LTP-01 to LTP-07, 2026-11-21), Narrator on, interface in English and the Configuration
      menu's reading font set to Atkinson Hyperlegible: « Install or remove layouts… » shows that font and Narrator
      reads it in English (LTP-01, LTP-02), as Ergopti Studio. Tab to « Use » or « Update » on an installed layout
      and press Space: after the answer the focus is still on that row; Escape closes the window (LTP-06, LTP-07).
      Pause the driver, open Ergopti Studio: the editor shows the last source, « Save » and « Emulate without
      installing » answer at once, and the emulation types only after the resume (LTP-03). Do not install or remove
      a layout you need.
- [ ] <!-- field-point: seeded_editors_paused --> Seeded editors and paused configuration windows (LTP-09, LTP-10, 2026-11-21), same reading font: the personal
      information editor and the config-folder editor show that font (LTP-09). Pause the driver, open the physical
      shortcuts editor, change one row and save: the page answers at once and the shortcut acts only after the resume;
      the unused configuration keys cleanup also answers while paused (LTP-10).
- [ ] <!-- field-point: studio_windows_installer --> **Layout editor's Windows installer (2026-11-15):** from the Studio (site or app), « Format » « Windows
      installer (.zip) » then « Download » on Ergopti, unzip, run `kbdergop-setup.exe` as administrator: the layout is
      listed and types as with the tool's own installer; edit `layout.ini` (a space, an extra key or line) and run it
      again: it refuses before writing anything; uninstall from Settings → Apps leaves no `a0nn040c` key, and
      `HKCU\Keyboard Layout\Substitutes` and `Preload` no longer name it. Use a build after 2026-12-24: every
      earlier one (v1.0.10 to v1.2.0) stopped with « The recorded keyboard layout identifier is out of range ». The
      fix was run under Wine from a 64-bit build only, so this is the shipped 32-bit file's first run. See
      packages/layout/generator/docs/layout-windows-dll.md « Windows check », step 6.
- [ ] <!-- field-point: layout_capabilities --> Layout capabilities (2026-11-19): with French AZERTY selected and no layout emulated, « Couches émulées »
      AltGr on types Ergopti's AltGr symbols over AZERTY, Ctrl+é sends the chosen letter's chord and the number
      row order applies; with Ergo-L emulated from Studio (« Émuler »), the same rows apply on top of it. A
      Studio-installed DLL shows in Settings > Apps and in « Installer ou retirer des dispositions… » (LCP-05): its
      « Désinstaller » asks first, « Non » changes nothing, « Oui » raises one UAC prompt and leaves no
      `Keyboard Layouts` key. Re-saving the source under another `dll_name` with « Installer et utiliser » removes the old DLL
      first (LCP-06). With `ergopti_ansi` emulated from the registry, Ctrl+è sends the chosen letter (LCP-07).
- [ ] <!-- field-point: neo_held_levels --> Neo-family held levels (2026-11-20): with Neo 2 emulated from Studio, Caps Lock holds Mod3 (it never toggles)
      and AltGr holds Mod4, also once a user tap-hold or remap is bound to either key: an AHK static label is created
      before the emulation's, so it may take the key first.
- [ ] <!-- field-point: layout_editor_host --> Layout editor host (2026-11-12): the real UAC install of a source's DLLs, typing, switching and the uninstall
      (Settings > Apps and « Remove »), in source and compiled mode.
- [ ] <!-- field-point: studio_maximized --> Ergopti Studio opens maximized (2026-11-17), at 100 %, 150 % and 200 % display scale: the title bar and its
      buttons are reachable, « Restore » gives a window inside the screen; the page is dark in the dark theme,
      « Comparer » included, and « Analyse de la disposition » spans the editor's width in columns.
- [ ] <!-- field-point: studio_window --> Ergopti Studio window: « Create or edit a layout… », the layout manager's « Layout editor » and the top-level
      « 🎨 Ergopti Studio… » row (right after « Keyboard layout ») open one window titled exactly « Ergopti Studio »; a
      second request brings it to the front with its unsaved work; « Close » closes it; an install from it refreshes
      an open layout manager.
      Tabs: « Comparer » shows the layout ranking for a built-in corpus within a second, an imported layout is still
      listed after closing and reopening the window, and « Analyse my typing » then selects « My typing ».
      Autosave: in « Éditer », « + » opens a second layout in its own tab; edit both, end the driver from the Task
      Manager, start it again and reopen « Ergopti Studio »: both tabs and their unsaved edits are back, from
      `layout_sources\studio_workspace.json`; « Export all » writes `ergopti-studio-layouts.zip` to the Downloads
      folder and « Import » of that file reopens every layout.
      Formats: « Open » in WebView2's file chooser lists .json, .klc and .kbe files, opens a KLAnext JSON
      (packages/layout/layouts/catalog/platforms/web/kla_iso) and a UTF-16 .klc, and refuses a KbdEdit .kbe with the « KbdEdit encrypts » message.
      Downloads: the XKB, KLC, DLL, macOS bundle, « KLA / KLAnext JSON » and « Kalamine TOML » downloads land in the
      Downloads folder, a second download of the same file is named « name (2).ext », and the `.klc` opens in MSKLC.
      Navigation layer: the Tap-Holds menu's « Edit the navigation layer… » row and a gesture bound to « Navigation
      layer » open the Studio on its « nav » layer, holding the current layer key, with the user's layers.toml
      bindings; « Apply the navigation layer » then changes the layer live, and layers.toml starts with « # source: »
      and « # body-fnv1a32: ».
      Optimizer: the « Optimiser » tab opens the optimizer; after « Analyse my typing », « My typing » is its chosen
      corpus; « Optimize » with 10 s runs to « Done » with a score, the window staying responsive (Web Workers); « Open
      in the editor » opens the result in a new tab of « Éditer » and « Compare with other layouts » adds it in «
      Comparer »; its choices are back after closing and reopening the window.
- [ ] <!-- field-point: studio_my_typing --> « Ma frappe » at once (2026-11-17): open Ergopti Studio once and wait for « Ma frappe » (the worker writes
      `metrics\cache\studio_ngrams.json`), restart the driver, type a few words, reopen the Studio: « Ma frappe » is
      the chosen corpus of « Comparer » and « Analyse de la disposition » within a second (the saved read), then its
      counts change a little when the worker ends (30 s or more on a 1 GB store) without changing a corpus picked
      meanwhile. After the dashboard's « Purge », the next Studio open shows no saved read before the worker's.
      Fresh read (moved from TODO.md, 2026-12-09): read the next Studio reads in the store's `prefetch.log` and note
      each catch-up's time; since 2026-11-20 a worker writes through a copy-on-write overlay
      (`SQLite_OpenCopyOnWrite`) and replays only the app-days the tail changed (`KLR_ReplayScopeBegin`), so a
      catch-up of a small tail should take about 35 to 40 s on a 1.1 GB store instead of 94 to 140 s, and the
      image save should no longer delay the window. The replay of each touched app-day stays whole by design
      (`apps/ergoptia/docs/memory/windows-ahk.md`, « project-metrics-projection-is-restored-not-rebuilt »).
- [ ] <!-- field-point: klc_kana_roya --> KLC with Kana and Roya columns (direct KLC compiler): the `export-klc` of
      `apps/ergoptia/src/common/tests/corpus/layouts/source/direct_levels.toml` (`npm run layout-source`) writes
      shift states 8, 9, 16 and 17 with F12 on `VK_KANA` and Caps Lock on `VK_OEM_FJ_ROYA`. Check that MSKLC's
      `kbdutool` builds it (MSKLC is not installed on the PC yet), and that with the DLL installed F12+B types « ka »
      and Caps Lock+A types ←.
- [ ] <!-- field-point: native_shortcut_key --> Native carriage of `shortcut_key`: a source with `keys.<code>.shortcut_key` exported to KLC and built into the
      DLL carries the shortcut VK; with the DLL installed, the shortcut sends that VK.
- [ ] <!-- field-point: layout_dll_package --> Layout DLL package: install the CI-built `Ergopti_windows_layout.zip` on the PC (the MSVC builder stays strict
      and needs the ARM64 C++ tools the PC lacks, decided 2026-11-17), then a native 32-bit typing check of the wow64
      image.
- [ ] <!-- field-point: composed_layout_keyboard --> Composed layout on a real keyboard (Debug > "Test the composed layout").

### From the 2026-12-08 handover

- [ ] <!-- field-point: right_ctrl_held --> **Right Ctrl held as Ctrl** (tester, v1.1.2, mechanical keyboard; 17c495468e): with « Ctrl droite : tap = Suppr.
      / hold = Ctrl », RCtrl+← and RCtrl+→ move by word as LCtrl does. Ask the tester to retry; on a failure, send
      Débogage › Historique des touches after RCtrl+←.
- [ ] <!-- field-point: left_alt_win_held --> **Left Alt and Win held as themselves** (a10c94f9fd): LAlt tap = Backspace / hold = Alt: Alt+Tab, Alt+F4, and a
      lone tap in Notepad opens no menu; Win tap = action / hold = Win: Win+E, Win+←, Win+Shift+S, and a lone tap
      opens no Start menu.
- [ ] <!-- field-point: firmware_ctrl_v_macro --> **Firmware Ctrl+V macro under any Shift** (same tester, still « V » in v1.1.3 with every Shift, the laptop's
      own included; `macro-ctrl-shift-v`): AZERTY with the Ergopti emulation, Left Ctrl tap « Coller » hold Ctrl. In a
      text editor holding rich text in the clipboard, hold each of left Shift, right Shift, the laptop's Shift and Space
      held as Shift, and press the macro key: each pastes as plain text (Ctrl+Shift+V), never « V », and nothing is
      pasted twice (no « Coller » tap). The macro key alone still pastes. With the debug log, the V shows the `^+`
      variant, not `*`.
- [ ] <!-- field-point: bundle_workspace_leak --> **Bundle workspace leak** (82b927faa7, b8653f8b73, 4c611d370c): on the reporter's PC after v1.1.3, the ~1,900
      `bundle.workspace-*` folders (79 GB) are swept and no new one appears per launch.
- [ ] <!-- field-point: disk_growth_112 --> **Disk growth, issue #112:** the screen-vision queue under `%LOCALAPPDATA%\Ergoptia\cache\vision\<pid>\` kept
      every `capture-N.png`; it is bounded now (`[screen_vision] capture_keep_requests`, dead-process queues swept at
      start, the queue folder deleted at stop). Confirm with the reporter which subfolder weighed 16 GB, and that no
      other file in `%LOCALAPPDATA%\Ergoptia` grows without bound.

### Typing, hotstrings and shortcuts

- [ ] <!-- field-point: typography_while_typing --> **Typography while typing (2026-12-22):** (1) Hotstrings ›
      « Typographie »: switch it on. In Notepad, Word and a browser field, on AZERTY, type `L'important, c'est le
      "détail"... Non ?`: it reads « L’important, c’est le « détail »… Non ? », with no-break spaces (the line
      never breaks before the ? or after the «). (2) Type `l'` then Backspace at once: `l'` comes back straight
      and `eau` after it stays straight. (3) Type fast for a minute: no letter is lost or swapped around a
      converted sign. (4) `12:30`, `https://example.org`, ` :)` and a password field keep what is typed. (5) In
      Windows Terminal, VS Code and a remote desktop: nothing converts. (6) Wait five seconds inside an open
      quotation, then close it: it closes with ` »`.
- [ ] <!-- field-point: address_bar_retitle_keeps_word --> **A title change keeps the word being typed (maintainer,
      2026-12-09: « ab » of « abc★ » was lost in an address bar):** add a personal hotstring « abc★ » → « alphabet ».
      In Chrome, Edge and Firefox, click the address bar and type « abc★ » while the bar retitles the window (its
      suggestion list opens): « alphabet », nothing of « abc » left. The same in a page's search field that retitles
      its tab while you type. Then type « ab », Tab, « c★ »: « c’est » (Tab starts a word); the same with Shift+Tab,
      Enter and a click in another field, and after switching to another window. Windows keys the buffer on the
      focused control's HWND, never its title: this confirms it never lost the word.
- [ ] <!-- field-point: address_bar_inline_completion --> **Address bar inline completion (2026-12-12):** add a personal hotstring « gith » → « GitHub » with
      `auto_expand`, and visit github.com once. In Chrome's, Edge's and Firefox's address bar, type « gith » (the bar
      completes « gith|ub.com » with the end selected): « GitHub » with nothing of « gith » before it (before the
      fix: « gGitHub »). A personal « abc★ » there leaves nothing of « abc » either. In a page's search box the
      expansion is as immediate as before, and with Débogage › DEBUG the log shows « An inline completion of 6
      character(s) is selected » for the address bar only. Type the next word straight after the trigger: its
      letters come after the expansion, never inside it.
- [ ] <!-- field-point: game_chat_vision --> **Chat detection on screen (game chat phase 2, maintainer idea of 2026-12-07):** a windowed or borderless game
      listed with chat keys « T, Enter ». (1) Its submenu › « Détecter son chat à l'écran… »: the hint shows, the game
      comes back; press T, draw around the chat input box: `<config>\game_chat\<game>.png` exists and
      `[layout.game_chat_vision]` holds fractions matching the box. (2) Open the chat with the mouse: chat mode and the
      indicator within about half a second. (3) Let the game close its chat (send with its own button): game mode
      within about half a second, WASD moves. (4) With the debug log, note one look's time and whether the interval
      backs off (over 60 ms doubles it up to 2 s). (5) Exclusive fullscreen: the submenu shows the fullscreen reason
      greyed and the chat key still switches alone. (6) « Ne plus détecter son chat à l'écran » removes the PNG and
      the setting; the looks stop.
- [ ] <!-- field-point: game_chat_mode --> **Game mode and chat mode (maintainer decision, 2026-12-07):** AZERTY with the Ergopti emulation, English
      (US) also installed; list a QWERTY-only game (Minecraft) in « Touches de jeu » and set its chat keys to « T,
      Enter ». (1) Focus the game: the window's layout becomes US, WASD moves, Shift sprints, a key binding records the
      QWERTY key, no hotstring fires. (2) Press T: the chat opens with no stray character and « Chat : Ergopti » shows
      at the top; type « déjà ça » and a hotstring: Ergopti types them. (3) Enter: the message is sent, the label
      goes, the layout is US again and WASD moves. (4) T then Escape: the chat closes and the keys move again. (5) Open
      the chat, Alt+Tab to another window: it types AZERTY/Ergopti; Alt+Tab back: game mode. (6) Open the chat, close
      it with the mouse, press AltGr+`: game mode comes back. (7) Remove US: the menu shows the no-QWERTY reason and
      the keys keep their physical place. (8) With « physical » and the Ergopti system layout installed, chat mode
      switches the window to the Ergopti layout and game mode to US. (9) An application added to « Applications sans
      hotstrings » expands nothing while the emulation types. (10) In the chat, a hotstring preview or an AI
      suggestion shows beside the label, which stays centered at the top; Shift+Enter (left or right Shift) makes a
      new line; Win+L with the chat open, unlock, Enter: the message is sent (no Win left held); pause then resume
      with the chat open: the label goes with the pause and comes back. Note whether a key typed right after the chat
      key is still QWERTY and whether the label shows over an exclusive-fullscreen game.
- [ ] <!-- field-point: windows_security_prompt --> Windows Security prompt (2026-11-19, SFC-01): open a credential prompt (`\\<host>\share` for an unknown host
      in Explorer), type a hotstring trigger in its user-name box: nothing expands, no AI suggestion shows and
      keystats records nothing; the same trigger in Notepad expands.
- [ ] <!-- field-point: altgr_rolls --> AltGr rolls and script shortcuts (2026-11-17): on Ergopti+, AltGr held over J then I types `("`, over the
      `)` key then I types `)#`, and the `chevron_equal` roll works again; AltGr then Enter alone pauses, but « (# »
      then Enter or Backspace with AltGr still down types Enter or erases, and never pauses or reloads.
- [ ] <!-- field-point: burst_beside_other_hook --> Non-text keys during a burst beside another AutoHotkey hook (2026-11-20, `burst-holds-non-text-keys`): with a
      second AutoHotkey script that installs a keyboard hook running, roll an expanding trigger straight into a
      letter, Backspace and a letter, then into Ctrl+Left: the Backspace erases the letter typed before it and the
      caret moves after the expansion, never inside it.
- [ ] <!-- field-point: hotstring_templates --> Hotstring output templates (issue #113; the AHK engine, providers and executor landed on 2026-12-03, and the
      202 corpus replays and the executor, source, counter and chord tests pass on 2026-12-09): a personal entry with
      `{clipboard}` and `{date:YYYY-MM-DD}` expands in Notepad and in a browser field, and is refused in a password
      field (the trigger stays, one WARNING); `{key:ctrl+a}{key:ctrl+x}{key:ctrl+v}` cuts and pastes back;
      `{wait:2s}` waits without freezing typing elsewhere; `{url}` and `{domain}` in Chrome, Edge, Firefox and Brave;
      `{counter:x}` rises once per success and not after a refusal.
- [ ] <!-- field-point: template_line_break --> A template with a line break saves and reopens (fixed 2026-12-09: the save renamed `{enter}` to `{Enter}`,
      which the editor then refused, so the entry could never be saved): write « Bonjour », Enter, « {clipboard} »,
      tick « Modèle (variables et actions) », save, reopen: the field shows the line break, no error, and
      `hotstrings.toml` holds `{enter}`; a ticked entry written with the Tab or arrow command chips becomes `{tab}`
      and `{key:left}`.
- [ ] <!-- field-point: repeat_magic_own_text --> Repeat and magic keys with their own text (`layouts/engine/keylayout/source_emulation.ahk`, its 12 AHK tests
      pass on 2026-12-09): in a composed layout, a magic rule whose text is 256 characters (an emoji with a surrogate
      pair among them) types it whole in Notepad and in Edge with one press, and the keys typed right after still
      reach Ergopti (Windows did not drop the hook for `LowLevelHooksTimeout`); a repeat key with its own character
      types it at the start of a field, where there is nothing to repeat.
- [ ] <!-- field-point: hook_reinstall_guard --> Keyboard hook reinstall guard (`platform/input/keyboard_hook_guard.ahk`, its six AHK tests and the Node
      contract pass on 2026-12-09): with the debug log, hold LShift past one
      `[adapters] keyboard_hook_reinstall_interval_ms` tick: no reinstall is logged and the Shift still holds; leave
      the PC idle past `keyboard_hook_reinstall_idle_ms`: one reinstall per tick, and a tap-hold or AltGr key held
      right after it behaves as before; make Windows drop the hook (suspend the driver's process for 10 s in
      Process Explorer while typing, then resume): typing comes back at the next idle tick.
- [ ] <!-- field-point: native_delimiters_packaging --> Items 34, 37, 102 and 129: the Windows native cases of native delimiter transactions and packaging with both
      extension TOML files.
- [ ] <!-- field-point: terminal_backspace_restore --> Immediate-Backspace restoration in Windows Terminal: `sru` + Space then Backspace types `sru ` back (the
      trigger and its Space) through the paced terminal capture, an OpenTUI prompt such as Claude Code included. The
      live check `backspace-undo-hosts` passed on 2026-11-23 in an edit, Notepad and a conhost console; conhost names
      its client as the window's owner, so the console took the atomic path, and the check does not drive the user's
      own Windows Terminal.
- [ ] <!-- field-point: emoji_backspace_restore --> Immediate-Backspace restoration of an emoji per host (2026-11-17): an expansion ending in « 👍🏽 », then
      Backspace, gives the trigger back with nothing left of the expansion in a classic Edit (Win+R), the Store
      Notepad, WordPad and Edge or an Electron app, and so does one ending in « 🇫🇷 »; the DEBUG log names the
      host family (« Undo: N Backspace step(s) in a richedit host »); a letter typed before the trigger stays, in Word
      too.
- [ ] <!-- field-point: backspace_restore_hosts --> Backspace restore in Notepad, Edge and Windows Terminal (2026-11-19). The rules themselves pass with real keys
      in an edit control on 2026-11-23 (`node tools/maintainer/windows-live-checks.cjs --only backspace-restore-rules`:
      `c★` gives `c`, `asa` + Space, comma or Enter gives `asa` and that terminator, a Backspace 1.5 s later or after
      Escape and the option off each delete one character). Left: the same in those three hosts, and the window's
      choices and free entry (« Other value… », 50 to 10000 ms) taking effect without a reload.
- [ ] <!-- field-point: magic_key_space --> Space after ★ (hotstrings.magic_key_space_enabled, off by default,
      Hotstrings > Parameters), in Word, Edge, Notepad and a chat: `fb★` gives `Facebook` and a space; a comma right after
      gives `Facebook,`; Space right after adds none; Backspace removes the space alone, a second one at once gives `fb`
      back; Enter right after sends without the space, once (Notepad keeps it); nothing in Windows Terminal; off, no space.
- [ ] <!-- field-point: typed_sums --> Result after « = » (hotstrings.typed_sums_enabled, off by default,
      Hotstrings > Parameters), in Word, Edge, Notepad and a chat: `12 + 30 =` gives `12 + 30 = 42`, `10/4=` gives
      `10/4=2,5` (typography French) or `2.5` (English); Backspace right after gives `12 + 30 =` back; `1.2.3 + 1 =`
      and `f(2)+3 =` give nothing more; nothing in a password field; off, nothing.
- [ ] <!-- field-point: one_shot_modifiers --> One-shot modifiers (2026-11-13): the sticky delay row accepts 0 and shows « no time limit », and the one-shot
      Shift and `sticky_*` captures then wait with no InputHook timeout; `sticky_altgr` types the AltGr level on the
      Ergopti layout, through Kana on a Kana-style layout; a tap-hold key set to tap `sticky_altgr` and hold AltGr
      types one AltGr character after a tap.
- [ ] <!-- field-point: key_chords --> Key chords, first: assign a « Chord (simultaneous) » slot and check that it fires and that both orders follow the
      symmetry setting (the harness never reached the wait path); then rolling text with a chord on Space, AltGr alone
      and real LCtrl+AltGr on AZERTY, SC138 and AltGr characters on Kana, and a tap-hold key held during an expansion.
- [ ] <!-- field-point: copy_tap_to_combo --> Shortcuts > Key combinations > « Copy tap → combo », then a chord fires the copied action.
- [ ] <!-- field-point: scd3_ctrl_altgr --> SCD-3 (2026-11-13): with a non-Ergopti layout emulated and « Ctrl+B » set to an action, Ctrl+AltGr+B runs it;
      with the slot set to nothing, Ctrl+AltGr+B sends Ctrl+B.
- [ ] <!-- field-point: win_ctrl_shortcuts --> Win+S, Win+E, Win+H and Ctrl+B on a real keyboard (Ctrl+B now wraps the line in parentheses).
- [ ] <!-- field-point: ctrl_through_secure_desktop --> Hold LCtrl through Ctrl+Alt+Del or UAC, come back, press AltGr: it stays AltGr. Confirm raw 0x21D in the log for an
      AltGr press: it unblocks the `left_ctrl` + `alt_gr` pair and the terminal recipe alias.
- [ ] <!-- field-point: terminal_capture_hardware --> Item 49: the terminal-capture hardware list. Item 91: held-alone-then-joined order, AltGr hook provenance.
- [ ] <!-- field-point: physical_shortcut_delivery --> Physical shortcut delivery (`shortcuts/engine/physical_delivery.ahk`; its 9 tests in
      `tests/unit/shortcuts/engine/test_physical_shortcut_delivery.ahk` pass on 2026-12-09). The editor window is
      removed (maintainer decision of 2026-12-01), so a binding is a `physical_<mods>_<code>` key written by hand
      under `[shortcuts.keyboard]`. `PhysicalShortcutDeliveryAvailable()` stays false until these pass, in an
      isolated driver with the getter flipped: (1) press the bound key on an ISO and an ANSI board, with AZERTY and
      Ergopti layouts: the action runs once and the key's character is not typed; nothing runs while paused, after
      the driver quit, with AltGr held, or for the same key sent synthetically; (2) bind a position a tap-hold, a tap
      key, a key combination, a script shortcut or the layout emulation already holds: the boot refuses it with
      `collision` in the log.
- [ ] <!-- field-point: sticky_run_command_pickers --> Sticky keys, `run_command` in a console, `open_path` through both pickers, the vision backend list, and a real
      vLLM on port 8000.
- [ ] <!-- field-point: game_keys_split_event --> **Game keys, the split event** (unproven, `GameKeys_TryHold` with
      `physical`): with the emulation over AZERTY, a probe window logging `WM_INPUT` MakeCode and VKey, the
      `WM_KEYDOWN` lParam scan code, `WM_CHAR` and a DirectInput8 device reads the physical scan code, the Ergopti
      letter's VK and the Ergopti character for one `{vkXXscYYY}` event. If a game or an API sees the VK and the scan
      code disagree, the fallback is the installed Ergopti layout per game window (`GameKeys_PassThrough`, already
      wired when it is installed): name the titles that need it.
- [ ] <!-- field-point: game_keys_held --> **Game keys held** ([decision](docs/memory/maintainer-decisions.md#touches-de-jeu-held-keys-a-choice-per-game-2026-11-26)):
      in a scan-code game (DirectInput or raw input) over AZERTY with the emulation, WASD-like movement holds and stops
      on release, Shift+key (sprint) holds too, binding a key records it, a pause releases a held key, chat types
      Ergopti, ★ and typographic signs still type; in a game listed with « physical » and the Ergopti system layout
      installed, the window switches to it and back (the first key after a focus change may still be emulated). Run
      `test_game_keys.ahk` and the `_RemapHeldEmit` serialization meta-test there (never run in the cloud).
- [ ] <!-- field-point: repeat_magic_emulation --> **Repeat and magic keys of a real layout**
      ([design](packages/layout/format/docs/magic-and-repeat-keys.md)): with a layout that has a repeat and a magic key emulated, each
      types its rule from the hotstring buffer (`HSE_Buffer`; the AutoHotkey cases were written from source, never
      run); a click or a navigation key resets the buffer, so the key types nothing until a character is typed.

### AI

- [ ] <!-- field-point: ollama_streaming --> Live Ollama, « Afficher en streaming » on (PAR-12, enabled 2026-11-20): predictions grow token by token, the
      row never shows TAIL_CORRECTED or NEXT_WORDS, Tab mid-stream types the row shown, and a stream killed mid-way
      (stop Ollama) brings the spinner back before the buffered retry.
- [ ] <!-- field-point: system_ollama_11434 --> System Ollama on 11434, AI on: Ergopti's listens on 11435, the other is untouched (f016081056, 597cbbe983).
- [ ] <!-- field-point: ollama_non_default_port --> Ollama or oMLX on a non-default port with the process scan failing: still found.
- [ ] <!-- field-point: ollama_long_pull --> Managed Ollama pull longer than 30 minutes (OLL-02, 2026-11-20): on a line throttled so the first model takes
      over 30 minutes (Windows Settings metered connection plus a large model, or a throttling proxy), enable the AI
      with no runtime installed and accept the install, then later pull a second large model from the model selector:
      both pulls finish, and the log names no `bootstrap_timeout`, `model_pull_timeout` or menu pull failure.
- [ ] <!-- field-point: ollama_cold_start --> Managed Ollama cold start on a quiet PC (OLL-06, 2026-11-20): after a reboot, with nothing else running, turn
      the AI on and time the start of the owned runtime to its readiness (the AI menu dot turning ready, and the
      `LLM.managed` log lines of the start and of the version answer); repeat right after a fresh runtime install,
      while Defender scans it. The report needs both figures to choose one readiness bound with
      macOS (30 s today, against what is left of the 30 min install budget here).
- [ ] <!-- field-point: predictions_stop_on_activity --> Predictions stop on activity: with a slow model, type, pause, and during the spinner move the mouse by a few
      pixels, turn the wheel, use a precision-touchpad scroll, Alt+Tab, press F5: each cancels the request and hides
      the tooltip at once (no 100 px threshold, no grace window). Tab, the validation digits and the cycle chords still
      act on a shown prediction; a still mouse keeps it.
- [ ] <!-- field-point: ai_tooltip_both --> AI tooltip « both » mode: with a hotstring tooltip showing, the prediction draws under its rows in one stack and
      the rows leave on their own expiry.
- [ ] <!-- field-point: api_entry_other_account --> Restored API entry under another account (2026-11-13): restore a configuration backup holding a DPAPI API key
      under a second Windows account; the entry is grayed with « Edit » only, and a new key makes it work.
- [ ] <!-- field-point: ai_agent_submenu --> AI Agent submenu: an installed driver shows its composed menu.
- [ ] <!-- field-point: remote_authentication --> Remote authentication: exercise real IBM and Google token services; local request/refusal tests do not qualify
      their live responses.

### Gestures, metrics and UI

- [ ] <!-- field-point: held_click_elevated --> **A held click in front of an elevated window, to check on a real PC** (2026-12-27). Hold a click with a gesture,
      put an elevated window in front, pause the driver, then read `GetAsyncKeyState(VK_LBUTTON)`. `Click` returns
      nothing, so a button-up that Windows drops in silence may count as released: `GestureReleaseLeftClick`
      (`packages/features/gestures/src/windows/engine/click.ahk`) then forgets a button that is still down. If it reads
      down, the release must check the button and keep its owner, as it does when `Click` raises.
- [ ] <!-- field-point: incremental_swipes --> **Windows incremental swipes (raw touchpad reader):** on a Precision Touchpad, after « Configurer
      automatiquement » so the slots are routed to Ergopti: 1. The log at start has
      `Touchpad raw reports registered`, and at the first touch `Touchpad <handle>: N finger(s), X x Y units per mm`
      (not `reports no physical size`); X and Y match the pad's width and height (logical span over millimeters). 2. With
      `swipe_3_left`/`swipe_3_right` incremental (the default) and tab_next/tab_prev bound, a slow three-finger swipe
      across the pad in a browser steps one tab per 3.5 mm, starting after 3.5 mm; coming back half a step reverses;
      a debug log shows `swallowed` for the shortcut and the tab count equals the steps, never one more. 3. A quick
      short swipe (under the first step) still switches exactly one tab (the deferred shortcut, `fires once` at the
      lift). 4. Change the step to 10.0 and 1.0 from the slot's submenu: the distance per tab follows without a
      restart; set the slot to « Action unique (x1) »: one tab per swipe, no step. 5. Four-finger swipes (x1 by
      default) still act once; three-finger taps unchanged; swipes on a slot Windows does not route to Ergopti do
      nothing extra. 6. Pause Ergopti mid-swipe: no further step; resume: the next swipe steps from zero.
      Unplug/replug an external Precision Touchpad: `forgotten` then a fresh descriptor log. 7. Note in the log
      whether the shortcut (`shortcut swallowed`/`deferred`) arrives before or after the lift, to confirm the handoff
      window (300 ms) is enough.
- [ ] <!-- field-point: wg003_two_accounts --> WG-003 two-account check: as a standard user, run the first-run wizard's gesture registration and answer UAC
      with a different administrator account; the standard user's PrecisionTouchPad values change (and its backup is
      theirs), the administrator's hive is untouched, and the touchpad restart still reports success.
- [ ] <!-- field-point: virtual_desktops --> Virtual desktops: on Windows 11 and Windows 10 switch desktops (Win+Ctrl+Left/Right) and confirm one
      `space_change` per switch in today.log and the dashboard's desktop-change KPI, and none from Alt+Tab.
- [ ] <!-- field-point: encrypted_metrics --> Encrypted metrics: update a PC that has a 1.2.0 history, type a unique marker in Notepad, wait two minutes: a
      notification asks to note the recovery code, and neither `by_device\<id>\today.log` nor `data.sql` holds a readable
      text once the log says « At-rest migration finished », while the dashboard keeps its totals and counts the marker.
- [ ] <!-- field-point: metrics_linux_ledger --> Metrics ledgers: the Windows reader replays a Linux `by_device/` ledger.
- [ ] <!-- field-point: metrics_export_purge --> Metrics export and purge (`KL_RunMetricsMaintenance`): only source contracts check that path.
- [ ] <!-- field-point: wpm_tray_readout --> WPM notification-area readout: tick Metrics > « WPM in menu bar », type: a second icon shows the number (source
      color after a hotstring, neutral otherwise), hides when typing stops and on pause; restart Explorer: it comes
      back; quit: it leaves, and so does the icon of Ergopti; at 100, 125, 150 and 200 %, on a light and on a dark
      taskbar, the number stays sharp and centered.
- [ ] <!-- field-point: wpm_widget_position --> WPM widget: drag it, restart, and check it comes back where it was (the old split position keys are no longer
      read, so it starts once at its default); the pill and the graph each keep their own place. On a 200 % screen then a
      100 % one, the graph stays the same, sharp, its label whole and centered. Edit it in graph mode, enlarge it to the end,
      turn the graph off: the pill stands where the bottom-right corner of the graph was.
- [ ] <!-- field-point: settings_edges --> **Settings at their edges:** (1) application on the root of a drive, « start at login » on, new session: it starts,
      and its row stands in the startup applications of Windows. (2) `config.toml` held open by another program while a new
      version starts: the settings are kept. (3) Close the window of the paths while it still opens: no error. (4) Clone an
      application, then pick it in the list of applications beside a program run as administrator. (5) Finish the first-start
      wizard with gestures on: the permission window comes, then the application restarts by itself.
- [ ] <!-- field-point: metrics_vault_files --> **Files of the statistics vault:** transfer the statistics to a file that exists: Windows asks before
      it replaces it, and opens in Documents. Import a name that does not exist: it is refused. Keep a copy: a new folder
      can be made in the dialog.
- [ ] <!-- field-point: metrics_passwords_kept_out --> **Passwords stay out of the statistics** ([steps](docs/plans/mutation-lots/metrics-windows-ingest.md)):
      type a rare word in the password field of Edge, Chrome and Firefox, of a credential window and of a WPF or UWP
      application, once by going from the user name with Tab and typing at once: it is nowhere in `today.log` or `data.sql`,
      while a word typed next in an ordinary field is counted. Then lock `data.sql` in another program, type, free it: an
      error in the log, and every event stored once.
- [ ] <!-- field-point: typing_widget_bursts --> Typing-speed widget bursts (TWD-2, 2026-11-16): with the widget on, type a sentence in Notepad: it shows; an
      arrow, F5, Ctrl+C, Ctrl alone, Alt alone, Win alone, a click, a one-pixel mouse move or a wheel turn hides it at
      once; Shift and AltGr (alone, held, together; AltGr's own LCtrl is no lone Ctrl), Backspace, Enter and Tab keep
      it; an AltGr character counts as typed text. Then, while typing without a stop: switch the metrics off, then hide
      the widget from its own row (it goes at once, without a flash, and stays away until it is switched on again); pause
      (the widget and the number near the clock both go, then come back); resize it in pill and in graph mode (never empty,
      no error in the log).
- [ ] <!-- field-point: brightness_retired_shortcuts --> Brightness joined source; retired Metrics shortcuts across a three-OS full save and an installed upgrade (63,
      71).
- [ ] <!-- field-point: window_toggles_no_webview2 --> Ten window-toggle actions, also without WebView2 (native fallbacks): no orphan WebView2 process.
- [ ] <!-- field-point: manual_steps_1_4 --> Manual steps 1 to 4 of [windows-maintainer-checks.md](apps/ergoptia/docs/tooling/windows-maintainer-checks.md) (Win+S,
      Backspace word start, Versions Retry, pair popup).
- [ ] <!-- field-point: machine_translations_review --> Review the machine translations of 1 November (curl, proxy, token exchange, WebView2, chord and case-twin keys).

- [ ] <!-- field-point: screen_readers --> **Accessibility with Narrator and NVDA** ([audit](docs/audits/accessibility/README.md)): CI now covers the web windows and the native windows' names, roles and states (NVDA in `accessibility.yml`, UI Automation and MSAA in `test_native_keyboard_walk.ahk`) and NVDA hearing the preview notice; this check keeps what needs the running driver: the tray, the real previews while typing, and Narrator's voice. 1. Tray: Win+B

      reaches the icon; its name is « Ergoptia », and « Ergoptia (paused) » after a pause from the menu and after
      a pause taken while CapsLock holds the navigation layer; the menu opens with Shift+F10 or the menu key; every
      item and submenu is read and runs from the keyboard. 2. Open Studio, the metrics, the hotstring settings and
      the onboarding: the focus lands inside the page when the window opens (else call the WebView2 controller's
      `MoveFocus`), Tab walks every control in order and Escape closes. 3. Type a trigger with a preview, then ask
      an AI prediction: Narrator and NVDA each say the preview once (not the struck-through alternates) and the
      selected prediction when it is complete (the tooltip window is a polite live region); with no screen reader
      running nothing changes; say whether the speech interrupts typing or lags. 4. The error dialog, the download
      window and the config cleanup open without focus: is anything read? 5. Windows high contrast (Settings >
      Accessibility > Contrast themes), switched while Ergopti+ runs: the next hotstring and AI tooltips take the
      theme's tooltip colors with no tint; which native windows keep fixed colors, and do the Studio's bars and heatmap stay visible (`forced-colors`). 6. Text size at 150 % then 225 % (Settings > Accessibility > Text size): the tooltips' text grows without clipping;
      then reopen the update check, the Releases window, the hotstring settings, the action picker and the
      Encryptor: their text is larger too (fourth pass), say which ones clip or wrap a label;
      display scale 200 %: clipped text in native windows. 9. With Narrator on, type until the WPM widget shows,
      reach it with the Narrator key + arrows: it says « 72 WPM » (the speed); press the Spotlight shortcut: « Mouse
      pointer highlighted » is said once. 7. The hotstring settings window: the four « ↺ »
      buttons read « Restore default: Delay (ms) » and so on, the color swatch is not read as a progress bar. 8. Fields named by their label: the Win + G link editor (« Link: »), the Releases window's channel picker
      (« Update channel ») and notes (« Changelog »), the input check's field.

- [ ] <!-- field-point: reading_font_spacing --> Reading font and spacing (field report of 2026-11-24): leave the typing
      dashboard open and choose Configuration > « Police des fenêtres » OpenDyslexic: the open dashboard turns to
      it at once, its title reads as a word (no « M é t r i q u e s ») and its toolbar keeps its rows;
      « Espacement du texte des fenêtres » « Aéré » spreads lines, letters and words at once; « Par défaut » for
      both gives the dashboard back. Configuration > setup wizard: its first screen offers both lists above the
      languages, a choice there restyles the wizard at once and ticks the same menu row. The menu itself keeps the
      system font (a tray menu would need owner-drawn rows).
- [ ] <!-- field-point: metrics_views_wpm --> Metrics views and WPM readouts (MET-01 to MET-03, MET-06 to MET-08, MET-13 to MET-19, 2026-11-21): 1. With the tray
      readout on, type a burst then stop: the readout falls to nothing about 5 s after the last key, not 15 s
      (MET-01). 2. Accept an AI suggestion in an app listed in the metrics exclusions and in a private browser
      window: the pill and the tray readout stay off; in an ordinary window they turn the AI color (MET-02). 3. Open the typing dashboard and the diagnostics, close both, change Configuration > reading font or spacing,
      reopen them: both show the new font (MET-03). 4. Interface in English: the dashboards read `12,345` and `1.2M`
      and a date change reads « Reading the selected period… » with Narrator (MET-06, MET-07). 5. Narrator on, the
      WPM widget in compact then graph mode at the same speed: Narrator names both « N WPM », never « ErgoptiPlus WPM
      Graph » (MET-08). 6. Interface in English: hovering a card definition or a chart point reads English, never
      « Précision » or « Acceptées » (MET-12).
      Graph » (MET-08). 6. Wait 10 s without typing, then type one letter: the pill shows « 0 » at once (MET-18). 7. In the typing dashboard pick a past range with no typing: every card reads « No data », not « Computing… »
      (MET-13). 8. Tab to the activity calendar's « Chart values »: Narrator reads each day and its count (MET-16). 9. Open the dashboard in English from a French session: the banners read English (MET-15). 10. With the
      metrics folder's `cache\reader.sqlite` held open by another program, press Reset: the status line says the
      reset failed and the figures stay (MET-19).
      Graph » (MET-08).
- [ ] <!-- field-point: keep_awake_export_host --> Keep-awake and the layout editor's export host (SNU-01 to SNU-03, SNU-07, SNU-11, 2026-11-21): 1. Start
      Simulate activity (keep-awake): the cursor moves every 1 to 5 s and comes back 0.2 s later; the log holds
      « Keep-awake started. ». Leave it 3 min, stop it: « Keep-awake stopped. », and after the next metrics rebuild
      the typing dashboard counts about 3 min of keep-awake time today (it read 0 before). 2. Start it again, pause
      the driver after 1 min, resume after 1 min: the minute before the pause is counted once and keep-awake comes
      back. 3. In the layout editor window, with `vendor/ergopti_lua_export.exe` present, rename
      `packages/layout/layouts/src/common/engine/composer/export_step.lua` in a copy of the install and download the XKB files: the
      editor says « This target cannot be generated from the current layout. », not a generic error code. 4. Start
      keep-awake, quit the driver from the tray after 2 min and start it again: the log holds « Keep-awake
      stopped. » after « Exit accepted », and the dashboard counts those 2 min today (they were lost before).

### Anti-sleep auto-clicker

- [ ] <!-- field-point: vision_worker_first_run --> **PowerShell vision worker, first live run:** `vendor/ergopti_screen_vision_worker.ps1` never runs in CI (the C#
      assembly builds and replays the matcher corpus there, run 47759100333). Start Ergopti, open « Anti-veille ›
      Bibliothèque… »: the log names the worker started under `%LOCALAPPDATA%\Ergoptia\cache\vision\<pid>\` and its
      ready answer (capture and OCR ok); quit Ergopti: no `powershell.exe` of the worker remains
      (`Get-Process powershell`), and the queue folder holds at most `[screen_vision] capture_keep_requests` captures.
- [ ] <!-- field-point: anti_sleep_library --> **Anti-sleep library window:** « Anti-veille › Bibliothèque… »: create, duplicate, rename, delete and make
      active a preset (each change shows « Saved. » and survives a close and reopen); « Ajouter » with a caption on
      « Simple »: the text row appears at once; « Ajouter un bouton… » on a real Copilot prompt: its thumbnail
      appears, then Ctrl+M clicks it; an imported JPEG, GIF (first frame) and HEIC become library PNGs; a preset
      exported here imports on macOS and Linux with its images, and the other way round. A refused edit shows
      « Not saved: <reason>. », never nothing.
- [ ] <!-- field-point: capture_to_text --> **Ctrl+O « Capture → texte »:** draw a two-line region: the clipboard holds both lines; Escape and an empty
      drag change nothing; a blank region keeps the clipboard with « aucun texte reconnu ». At 100 % and 150 % on two
      monitors: the overlay's rectangle matches the captured pixels.
- [ ] <!-- field-point: anti_sleep_copilot_click --> **Anti-sleep auto-click on a real Copilot prompt:** choose « Anti-veille dans VS Code » and press Ctrl+M with
      a Copilot « Autoriser une fois » / « Allow once » prompt on screen: it is clicked once by its caption (light,
      dark and red themes), the pointer returns, the counter rises by one; a captured image target is clicked the
      same way; the same prompt in another app, a UAC or system « Allow » dialog, a locked screen and a paused
      Ergopti are never clicked; the first physical input ends the mode. At 100 % and 150 %.
- [ ] <!-- field-point: keep_awake_texts --> **Keep-awake texts name no key (maintainer, 2026-12-10):** press Ctrl+M: the tray balloon reads « ☕ Anti-veille
      actif » with no shortcut; move the action to another shortcut, start it from there: the same balloon. The
      metrics window's keep-awake tips, the « Anti-veille › Bibliothèque… » subtitle and its « Utiliser pour
      l’anti-veille » button name no key either.
- [ ] <!-- field-point: auto_click_display_scales --> **Auto-click across display scales:** the C# matcher (`native/ergopti_screen_vision_matcher.cs`) builds and
      replays its 9 base, 10 fractional, 17 resize and 54 ratio vectors on 2026-12-09, but `DisplayScaleAt`
      (`MonitorFromPoint` and `GetDpiForMonitor`) has never read a real monitor. Capture a button into the library at
      125 %, switch the display to 150 % (and the other way round, then 100 % against 150 %): the worker's ready answer
      names the new `display_scale`, the image's `capture_scale` is kept, and Ctrl+M still clicks the button once; on
      two monitors at different scales, the button is found on each.

### Pause, startup, updates and network

- [ ] <!-- field-point: silent_component_failures --> **Silent component failures (fixed 2026-11-25, never run on Windows):** with WebView2 removed or blocked
      (rename `%LOCALAPPDATA%\Microsoft\EdgeWebView`, or run without its runtime), raise an error (Débogage): a
      message box names the error and the errors file instead of a vanishing notification; « Diagnostic » opens the
      redacted report as an HTML page in the browser and a notice names its file. Rename `ergopti_nav_owner.dll`
      next to the driver and reload: the tray's first row is the 🔴 keyboard core row, its click explains what is
      degraded; restore the DLL and reload: the row and its separator are gone.
- [ ] <!-- field-point: report_bug_suggest_feature --> **Report a bug and Suggest a feature (2026-11-24):** the diagnostics window's « Report a bug » opens the bug
      form with Driver « Windows » chosen in its dropdown, above Operating system, and a Diagnostics field in readable
      English lines (Warnings and errors first, then the checks, the permissions and, last, the « Settings that differ
      from the defaults », no table and no `healthcheck.` key); Ctrl+V into the required Full report field pastes the
      complete report. Debug > Suggest a feature: the form reads the running version, not `unknown`, and Driver «
      Windows »; only the title and « Your proposal » are required. Whether GitHub selects a dropdown option from the
      link was not checked live: if Driver stays empty, report it.
- [ ] <!-- field-point: field_report_window --> **Field report progress window (2026-11-24):** Debug > « Lancer le
      field report (tous les tests) » opens the « Field report » window at once: each step reads waiting, then
      running, then its verdict (Narrator says each change without moving the focus), the steps not run here read
      « not run here » with their reason. At the end: the verdict, the counts and « Saved in: » the results folder;
      « Show in File Explorer » opens that folder, « Copy report » puts the complete report on the clipboard, « Create a
      GitHub issue » opens the bug form with the version, Driver « Windows » and the `check=field_report` line, and
      Ctrl+V into Full report pastes the complete report. Run it again and click « Stop the run »: the log says
      « cancelled by the person » and the report is interrupted. The window follows the Configuration menu's reading
      font and light or dark appearance.
- [ ] <!-- field-point: field_report_never_unseen --> **Field report never goes on unseen (2026-12-09):** during « Lancer le field report », press Escape, then
      click « Fermer », then the window's close box: each time a question « Le field report est encore en cours.
      L'arrêter ? » appears above it with « Continuer » focused, and the window stays where it is. Press Enter: the
      run goes on. Ask once more and click « Arrêter le field report »: the window closes and the log says « The
      person stopped the field report run from its window ». During a run, put another window in front: at the next
      step (not an input probe) the field report window comes back in front.
- [ ] <!-- field-point: field_report_interrupted --> **Interrupted field report told at the next start (2026-12-09):** start « Lancer le field report » and, during
      the run, choose « Recharger » in the tray (or quit Ergopti, or end its process in the Task Manager). At the next
      start a window « Field report interrompu » says « Le field report s'est arrêté au test N sur M (step title) : »
      with the cause (reloaded, quit, or stopped without closing the run) and the folder of the partial report;
      « Afficher dans l'Explorateur » opens that folder. Reload once more: nothing is shown again. A run you stopped
      yourself is never told.
- [ ] <!-- field-point: input_probe_window --> **Input probe window explains and can be skipped (2026-12-09):** during « Lancer le field report », the «
      Vérification de la saisie » window says that Ergopti types a short test by itself, counts down, and has «
      Passer ce test » underneath; clicking it ends the step as skipped (`skipped_by_person` in the report) without
      a dialog, and the run goes on. From the Tests menu the same click closes the check without a message.
- [ ] <!-- field-point: input_probes_in_report --> **Input probes inside the field report (2026-11-24):** during « Lancer le field report », a notification
      « Une mesure de saisie démarre dans quelques secondes… » appears about 4 s before each of `field_send_probe` and
      `field_hook_probe`; without touching the keyboard both pass (or the hook one fails with `rehook_no` when another
      AutoHotkey hook runs), and they read under « Mesurer SendEvent et SendInput » and « Enregistrer l'ordre des
      hooks clavier » instead of « Run separately ». Holding Shift when it starts makes the step a skip
      `not_started_keys_held`.
- [ ] <!-- field-point: timing_budgets --> TIM-04: an AI prediction whose first display takes over 2 s logs « Over budget: prediction.display » once.
      TIM-01 is automated (the live check `reload-command` counts one « Reload completed in N ms » per reload, none
      for the plain start, and the over-budget warnings against `driver_reload_ms`); TIM-05 passed on 2026-11-23 (the
      field report's `driver_reload` pass, 3,890 ms, followed by the rest of the run).
- [ ] <!-- field-point: edd1_pause_configuration --> EDD-1, a pause stops typing, not configuration: paused, save once from each editor (prompt, paths, hotstrings
      window, layout manager install/select/remove, action picker, model page choice, download and removal, magic key
      capture), from the AI scope restore and the hotstring order rows, and from the AI menu's local server rows with
      LM Studio or oMLX running (a model choice, then an address and a key in their dialogs); each writes the file at
      once, the Layout rows stay live, the AI submenu shows the change before the resume, and nothing that acts on
      typing (hotstrings, remaps, tap-holds, predictions) runs until the resume, after which each change applies and
      the local servers are searched again. A click that still waits (API entry test, test prediction, local server
      rescan, touchpad auto-configure, programmable hotstrings) shows the paused notice once.
- [ ] <!-- field-point: tray_shortcut_hints --> Tray shortcut hints (maintainer, 2026-11-24): with the preset chords, right-click the icon: « Suspendre »,
      « Recharger » and « Quitter » show « AltGr + Entrée », « AltGr + ⌫ » and « AltGr + Échap »
      right-aligned in the accelerator column, and paused « Suspendre » keeps its tick. Set « AltGr + ⌫ » to
      « Aucun » in Shortcuts > « Raccourcis de gestion du script »: after the reload « Recharger » has no
      hint; set « AltGr + Entrée » to Recharger: « Recharger » shows « AltGr + Entrée »; turn the chords' switch off:
      no row shows a hint. The hints have no keyboard role: pressing Enter in the open menu still runs the row.
- [ ] <!-- field-point: cold_tray_language --> Cold tray in the configured language (TRAY-01, 2026-11-20): with Ergopti set to English and Narrator on, start
      the driver and right-click the icon as soon as it appears: Suspend, Reload and Quit read in English, never «
      Suspendre », « Recharger », « Quitter », and Narrator names the icon « Ergoptia », never `ErgoptiPlus.exe`. On a
      first run (no `config.toml`), the icon shown beside the wizard reads « ErgoptiPlus — Starting… », is named «
      Ergoptia », and a click on it brings the wizard forward. Left-click the icon too and note what it does (TRAY-02:
      nothing today, where macOS and Linux open the menu).
- [ ] <!-- field-point: update_download_window --> Update download window (UPD-05, UPD-07, 2026-11-21): Update from the Updates window opens the download
      window, whose bar follows the bytes received; its Cancel stops the update, its close box does not (the update
      installs once verified).
- [ ] <!-- field-point: pickers_prompts --> Pickers and prompts (PCK-08, PCK-11, PCK-15 to PCK-17, PCK-19, PCK-21, PCK-22, 2026-11-21): with Ergopti in
      English, Metrics > exclude applications: the list's headers read « Application » and « Process », never
      « Processus », and a Word document open shows « Microsoft Word », never the document's name (PCK-21). Tray >
      clean unused settings: the window comes to the front with the keyboard, and Escape closes it. Open a shortcut's
      action picker from the tray and type at once, Narrator on: the search field has the keyboard (PCK-16). With
      `config.toml` read-only, pick an action: the picker stays open for another pick (PCK-15). Click « Other
      value… » of the AI temperature twice in a row: one input box only, brought forward (PCK-17). The model
      selector and the physical shortcuts window close on Escape (PCK-19). In Arabic, the action picker and the
      prompt editor lay out right to left (PCK-22).
- [ ] <!-- field-point: updates_window --> Updates window (UPD-01, UPD-03, UPD-04, 2026-11-21): with Narrator on, About > Check for updates: Narrator
      reads « Checking for updates on the … channel » then the answer without a focus move, and Escape closes the
      window while the page has the focus. On a test build fed by a local release mirror whose `.sha256` does not
      match the asset, Update ends on « The integrity check of v… failed: nothing was installed. », never « Check
      your internet connection »; nothing is replaced.
- [ ] <!-- field-point: missing_tray_logo --> Missing tray logo (TRAY-05, 2026-11-21): in a copy of the install, move `img\logo\logo_simple_disabled.ico` away
      and start the driver: running, the usual logo; pause: the tray draws the Windows warning sign (user32.dll icon
      101), not the running logo, Narrator names it « Ergoptia (paused, icon file missing, reinstall Ergoptia) » in
      the configured language, and the log holds one error naming the file, not one per pause; resume: the logo
      comes back. Put the file back.
- [ ] <!-- field-point: boot_menu_timings --> Boot and menu timings: a toggle must not rebuild 1000 rows; compare base and candidate with interleaved smoke
      boots (summed `process_cpu`); the 2026-11-16 smoke boots gave `Boot complete` between 5.9 and 8.7 s.
- [ ] <!-- field-point: hot_path_span_lines --> Hot-path span lines: at DEBUG, switch the layout once; the field log then holds a `layout.switch` pair beside the
      `tray.fill` and `hotstring.expand` ones already seen.
- [ ] <!-- field-point: requalify_cohorts --> Requalify the key-combination cohort after the structure migration: the native key-combination run
      (`run-windows-key-combination-cohorts.cjs`) needs the CI lane's generated
      `windows-key-combination-cohort-inputs.json`.
- [ ] <!-- field-point: updater_install --> Updater: install a build with 5d6beccf83, update: the exe restarts, the three scripts are in
      `%LOCALAPPDATA%\Ergoptia\vendor\`, the command line shows `-File`, no `-EncodedCommand`.
- [ ] <!-- field-point: github_api_blocked --> api.github.com blocked: the update check's Atom fallback reports the version.
- [ ] <!-- field-point: github_issue_signed_in --> "Create a GitHub issue" signed in opens the form with no "Whoops" page (4e63c54c8a).
- [ ] <!-- field-point: developer_mode --> Developer mode: a source-mode driver ignores `taskkill /PID` without `/F` (2026-11-17; File > Exit closes it
      cleanly), and `run-windows-dev.ps1` closes the exe with the same `taskkill /IM`: check that the exe does close.
      `tools\dev\run-app\run-windows-dev.ps1` with the exe running closes the exe, the tray appears, saving
      an `.ahk` reloads once; `npm run dev:windows` from Git Bash and cmd; double-click `ErgoptiPlus.ahk` with and
      without the exe (expected lines in `apps/ergoptia/docs/design/developer-mode.md`).
- [ ] <!-- field-point: corporate_network --> Corporate network (item 62; 1d15b51e66, 7c001b2456): Debug > diagnostics (`github_api`, `proxy_pac`), a model
      pull behind a PAC (and with the PAC unreachable, d20d328751; behind `PROXY dead:3128; DIRECT` it goes direct
      after the 1 s probe), the Windows security warning for the native CA case, Kerberos, TLS inspection and
      revocation.
- [ ] <!-- field-point: native_tls_fixture --> Native Windows TLS fixture (`apps/ergoptia/docs/memory/windows-ahk.md`): `X509Store.Add` on the CurrentUser root store blocks
      on the Windows security warning, so a person runs the native cases with `--interactive` (10 s to click); local
      runs report them NOT EXECUTED at `ChangeTrust(true)`.
- [ ] <!-- field-point: native_receiving --> Native receiving: replay refused writes, native timer admission, stale epochs and physical cleanup at the
      retained runtime, editor and diagnostics boundaries
      ([native UI audit](docs/audits/platform-parity/2026-11-05-native-ui/report.md)); the flow scenarios WCP-002 (a
      paste into a new foreground window, real key emission) and a DPAPI blob of another Windows account
      ([flow review](docs/audits/platform-parity/2026-11-04-flows/report.md)); the account-context and PnP scenarios
      of each module coverage register ([18-scope review](docs/audits/platform-parity/2026-11-04-deep/report.md)).
- [ ] <!-- field-point: ai_off_variant_reload --> **AI-off variant, live reload timing (step 7 of
      `apps/ergoptia/docs/design/windows-ai-parse-split.md`):** on a source run with the AI off, then on, time a live reload (the
      boot log's stage lines) and run a field report; the off variant should save about 300 ms of parse (277 ms for
      the graph alone, paired median). Record the figures in TODO.md's « Windows boot, what is left ».
- [ ] <!-- field-point: reload_access_violation --> **No access violation at reload:** one reload of 2026-12-12 ended
      with an AutoHotkey 2.0.26 access violation (0xc0000005, offset 0xdbbd) while registering the Shift layer, not
      reproduced on 6 further reloads; through a day of reloads, a crash report under `crash_reports\` with that
      offset is sent with the log.
- [ ] <!-- field-point: start_under_typing --> **A key struck while the driver starts (maintainer decision, 2026-12-29:
      measure here before any code changes):** AutoHotkey 2.0.26 can die on a key that comes before the first statement
      (`apps/ergoptia/docs/memory/windows-ahk.md`, `project-ahk-key-before-the-first-statement`). Seen under Wine only.
      (1) Event Viewer › Windows Logs › Application: count the « Application Error » events of Ergoptia or AutoHotkey, with
      their exception code and fault offset; `0xc000041d` or `0xc0000005` at offset `0x5f01e` is this fault. (2) In a
      session where nobody types, reload the driver 1,000 times while a script sends F24 every 15 ms. For each start
      write whether a driver still runs 10 s later, not its exit code alone. (3) The same 1,000 reloads without the
      keys. Report the dead starts of both, with the exit codes. No dead start with the keys: leave it for V3.
      Some: the ~740 hotkeys are created from the script.
- [ ] <!-- field-point: release_quiet_pc --> **[RELEASE] Before publishing, on a quiet PC with no resident driver:**
      the whole AHK suite, `npm run test:ahk-tray-rows-read-as-text`, every live check including
      `quit-over-a-log-flush`, the JS, macOS and Linux suites, and a Windows field report with a driver.
- [ ] <!-- field-point: feed_only_update_install --> **[RELEASE] Feed-only update install:** once
      `public_key_spki_base64` is provisioned, step 4 of [update-signing](docs/tooling/update-signing.md): the Versions
      window's feed-only list installs the channel's newest release, the log says the signature verified, an older row
      is refused; then set enforcement to `required` (TODO-tests-linux.md has the Linux half).
- [ ] <!-- field-point: real_scene_clips --> **Re-record the film's Real scene clips (maintainer decision, 2026-12-20)**
      after any visible change of the Notepad tooltip, the prediction or the hotstring expansion: `npm run
      capture:screen` in `apps/video` with the installed driver; a release film otherwise keeps the older UI
      (`apps/video/catalog/common/real/`).
- [ ] <!-- field-point: studio_speed_bounds --> **Studio speed bounds on a quiet PC:** with no other agent running,
      run `node tools/test/test-layout-analysis-engine.cjs` and `node tools/test/test-analyser-scores.cjs` three times
      each; if the lowest `MEASURED (bound input):` ratio of either exceeds half its bound (`SPEED_WALKS_BOUND` 65,
      `SCORES_WALKS_BOUND` 2570, set on 2026-12-13 at twice the highest ratio while this PC stayed above 40 % load), set
      the bound to twice it and record the figure beside it.

Account and tester actions (maintainer, from the PC):

- [ ] <!-- field-point: signpath_application --> SignPath application ([answers](docs/tooling/signpath-foundation-application.md)), then its variables and
      secrets (132): after acceptance, the secrets `SIGNPATH_API_TOKEN` and `WINDOWS_SIGNER_SUBJECT` and the variables
      `SIGNPATH_ORGANIZATION_ID`, `SIGNPATH_PROJECT_SLUG` and `SIGNPATH_SIGNING_POLICY_SLUG`; approve the first stable
      request, then delete `.github/ci/stable_windows_signing_exception.json` alone in a commit. The relay exe and the
      vendor binaries stay unsigned (a second SignPath request).
- [ ] <!-- field-point: update_signing_key --> Update-signing key ([five steps](docs/tooling/update-signing.md)), one release with `off`, then `required`
      (PAR-30, fe5a1c2340): the key pair, the `UPDATE_SIGNING_KEY` secret and the public key are in place
      (2026-11-24); cut one `off` release, check both `.sig` files, then set `enforcement` to `required` alone in a
      commit.
- [ ] <!-- field-point: layout_dll_signing --> **[RELEASE] Sign the generated layout DLLs** once SignPath or the
      release PFX is on: the four DLLs, the uninstaller, `<dll>-setup.exe` and the editor's generic installer
      (`ergopti-layout-setup.exe`, `_generated/kbd_setup_stub.js`), SHA-256 with an RFC 3161 timestamp
      (`layout-windows-dll.md` « Signing »); `tools/kbd-dll.cjs` reports `signed: false` until then, and the job wiring
      becomes a TODO.md code item once the signer exists.
- [ ] <!-- field-point: msvc_native_rebuild --> **Rebuild the native binaries in the official MSVC environment**
      ([2026-10-28 audit](docs/audits/windows-2026-10-28/README.md), finding 5): the native binaries and manifests,
      rebuilt by the maintainer (the PAC source fingerprint covers the builder scripts).
- [ ] <!-- field-point: provider_flags_live_key --> **Provider flags with a live key:** SambaNova's
      `enable_thinking: false` (off is its default, its docs show only `true`) and the Chutes Qwen `enable_thinking`
      field are inferred; with a key, a request with each flag is accepted (a refusal is dropped and remembered either
      way, so only the log tells).
- [ ] <!-- field-point: plain_language_ja_zh --> **Japanese and Chinese plain language, a native speaker's read:** the
      Studio catalogue is measured in units calibrated on the English (`npm run test:studio-plain-language`,
      [eighteenth pass](docs/audits/accessibility/README.md#eighteenth-pass-japanese-and-chinese-plain-language-2026-12-07-paris-time));
      a native speaker reads the Japanese and Chinese catalogue as a whole and says whether it reads naturally.
- [ ] <!-- field-point: virustotal_submissions --> VirusTotal lookup, Microsoft Defender and vendor submissions
      ([pack](apps/ergoptia/docs/tooling/windows-exe-false-positive-submission-pack.md)).
- [ ] <!-- field-point: tester_followups --> Testers: Netskope tester's download retry, T1-T4 ([matrix](apps/ergoptia/docs/tooling/windows-exe-flagged-by-proxy.md));
      number-row, key-combination (c89d74eb) and priority-100 (cf29c35e5f) testers with their exact setup.
- [ ] <!-- field-point: appimage_retest --> `/retest` on AppImage/appimage.github.io#10422 from PowerShell, then read the bot's screenshot (98d41e630b).
- [ ] <!-- field-point: screen_reader_previews_switch --> Screen-reader switch of the previews (2026-11-21): with Narrator and NVDA on, Hotstrings > Preview bubbles >
      « Read previews to the screen reader » ticked by default: a preview and a finished AI prediction are said;
      uncheck it: both still draw and nothing is said; check it again: said again, without a restart.
- [ ] <!-- field-point: optimot_download --> **Optimot, a layout the app only downloads:** « Autres… » grays Optimot and says to install it first; the
      layout manager shows its author and license, then downloads it; « Utiliser » then types it, its dead keys and its
      locked modes included.

### Seen by the mutation campaign (2026-12-30)

- [ ] <!-- field-point: mutation_pages --> **Import and typing charts:** import a hotstring file whose category is in Cyrillic beside an existing Cyrillic category: two categories stand. Open a day with an hour under 50 % accuracy: its point is inside the chart. In the error window, press Copy then Report: the status line shows a success, and a failure when the action fails. In the analyzer, compare two layouts and tick the shortcuts: the page still answers. In the layout editor, compare with a version that had one more dead key: it is named.
- [ ] <!-- field-point: mutation_push_gates --> **The gates of a push on this system:** with Git 2.39 or later, run `node tools/test/verify-change.cjs` twice on one change: the second run takes up the green units; Ctrl+C during a run leaves no process.
- [ ] <!-- field-point: mutation_home_row_lock --> **Home row over a lock or a sleep:** hold a home row modifier, lock
      the session or put the computer to sleep, let go, then type the password: no modifier stays held.
- [ ] <!-- field-point: mutation_damaged_file --> **Damaged personal hotstring file:** break one line of the personal
      file, then of an additional file: the notice names the line left out, at the start and at a reload, and the
      other lines still expand. An additional file with a section `[[Équipe d'été]]` loads. With a NUL inside one line of the personal file, the hotstrings after it still expand, one notice names the line, and the editor refuses to save over it.
- [ ] <!-- field-point: mutation_refused_api_key --> **An API key the provider refuses:** enter a false key: it shows
      neither in the message nor in the log.
- [ ] <!-- field-point: mutation_start_pause --> **Pause in the second after a start:** pause at once after a start:
      the start still finishes ([page](docs/plans/mutation-lots/entry-points.md)).
- [ ] <!-- field-point: mutation_uninstall_question --> **Uninstall and take-over questions asked again:** make the
      uninstall question fail, then click « Uninstall » again: it comes back. Make the take-over question fail during
      a boot: the next boot asks again. Run `test_bundle_workspace_sweep.ahk` with each of the four linked-folder
      changes of `bundle.ahk` its page lists: it turns red (Wine never reports a link).
- [ ] <!-- field-point: mutation_native_answers --> **What Windows answers and Wine does not:** a text in an old code
      page (`native_text.ahk`, `lpDefaultChar`); the answers of `GetFileInformationByHandleEx` and `GetMenuStringW`;
      the page background before Windows build 19041; `test_notice_banner_window.ahk` and `test_choice_question.ahk`
      on a screen at 125 % ([page](docs/plans/mutation-lots/core-windows-ui.md)).
- [ ] <!-- field-point: mutation_diagnostic_tools --> **Two diagnostic tools:** `notepad-callers.ps1 -Interactive` on
      the real Notepad, and `ahk-line-sampler.ahk` in front of a running test suite.
- [ ] <!-- field-point: mutation_restore_settings --> **Settings put back with an older version:** install another
      version from the Versions window, change a setting, restore: the former settings return and the replaced ones
      are in a `pre-restore` backup. Again with `config.toml` held open by another program: the restore says it failed
      and names the folder of the replaced settings ([page](docs/plans/mutation-lots/updater-windows-b.md)).
- [ ] <!-- field-point: mutation_menu_look --> **The Windows menu:** grayed rows, their reasons and the ticks in both
      themes; submenus that fill while the menu is open; the touchpad row on a precision touchpad (a click configures
      it, a refusal shows its dialog); every row of a published tray opens, the languages complete after the start, a
      toggle made during a pause shows at once ([page](docs/plans/mutation-lots/menu-windows-engine.md)).
- [ ] <!-- field-point: mutation_go_helpers --> **Go helpers built for Windows:** run
      `tools/mutation/modules/go.mutation.json` there: the mutants of `run_windows`, `sspi_windows` and
      `network_bootstrap_unsupported` cannot be judged on Linux.
- [ ] <!-- field-point: mutation_metrics_reader --> **Statistics over unusual folders:** an empty volume mounted as
      the `by_device` folder (empty store, no error); a network folder lost while its ledgers are listed (refused, the
      last good dashboard stays); two dashboards opened at once over a store larger than 32 MiB without a saved image
      (the second waits, then shows it).
- [ ] <!-- field-point: mutation_metrics_rest --> **Statistics, the checks of the lot page:** the 15 checks of the
      [page](docs/plans/mutation-lots/metrics-windows-rest.md).
- [ ] <!-- field-point: mutation_metrics_sessions --> **Statistics over a lock, a sleep and a pause:** lock then unlock,
      sleep then wake, and read the times in the statistics; type at the very moment an idle session closes: no error in
      the log; pause Ergopti while the session is locked, unlock, resume: no locked time is counted
      ([page](docs/plans/mutation-lots/metrics-windows-system.md)).
- [ ] <!-- field-point: mutation_request_in_pause --> **A request allowed during a pause:** start a download the pause
      allows (`SetAllowWhileSuspended`), pause: it goes to its end.
- [ ] <!-- field-point: mutation_root_temp_file --> **A temporary file at the root of a drive:**
      `_TOML_ReapStaleTemps("name.toml", 0)` leaves an abandoned `\name.toml.4294967295-1.tmp` at the root of the
      drive.
- [ ] <!-- field-point: mutation_actions --> **Actions on a real computer:** battery, processor and memory figures on a laptop and on a desktop; move the mouse and click from the keyboard with a second monitor placed left of or above the main one (its place then has negative coordinates), and while Windows refuses the pointer's place, on the lock screen for instance; « New workflow… », then close the editor without saving; a user command whose output holds accents.
- [ ] <!-- field-point: mutation_test_runners --> **The test runners on this system:** run `node tools/test/ahk-parallel.cjs`, then the same with `--rerun-failures`; `npm run test:ci-readers`; `node tools/test/fetch-real-ollama.cjs` then the proxy relay's « real daemon » case; the screen reader walk with NVDA; `node tools/maintainer/windows-live-checks.cjs`.
- [ ] <!-- field-point: mutation_ollama_network --> **Local AI and its network on an older Windows:** local AI on: its server starts and a small model downloads; the same behind an automatic proxy script, then behind a proxy that asks for the Windows login.
- [ ] <!-- field-point: mutation_updates_paused --> **Updates during a pause:** pause Ergopti, then install an update from the menu row, the check window, the Versions window and the prompt: each installs, the new version comes back paused, and the chord resumes it; a manual check answers; a pause in the middle of a download does not stop it; an install that fails says so ([page](docs/plans/mutation-lots/updater-windows.md)).
- [ ] <!-- field-point: mutation_start_layout --> **Start with a large configuration, then change the layout:** press the pause shortcut in the second after keys answer at start: the tray menu appears, paused, and the driver resumes; capture the number row with no layout installed; hold Space, Alt or AltGr while the layout changes: the driver waits for the release ([page](docs/plans/mutation-lots/entry-points.md)).
- [ ] <!-- field-point: mutation_diagnostic_worker --> **The diagnostic, the crash report and the screen recorder:** a diagnostic ends on « native_uia: PASS »; change its `progress.json` during the guided step: it ends on « Foreign diagnostic output refused. »; with the WMI service stopped, a crash report names `os` and `cpu` in `enrichment_errors`; a brightness step moves a laptop screen and is said unsupported on a desktop one; `npm run capture:screen -- -Only hotstrings` replaces its clip in `clips.json` ([page](docs/plans/mutation-lots/outside_lots_powershell_system.md)).
- [ ] <!-- field-point: mutation_native_hook --> **The native keyboard hook:** keys still answer after another program sends text, after an elevation request, a lock and Ctrl+Alt+Del, and after a switch of virtual desktop; an Alt or Win shortcut opens no menu; typing over a window that runs as administrator does nothing wrong; the automatic proxy script of a company is followed ([page](docs/plans/mutation-lots/outside_lots_c.md)).
- [ ] <!-- field-point: mutation_former_folder --> **A former settings folder that cannot be removed:** keep a file of the former folder open while its settings move: `paths.toml` names the new folder.
- [ ] <!-- field-point: mutation_keyboard_library --> **The rebuilt keyboard library:** quit and start Ergopti ten times in a row, then restart it from the menu: keys answer each time, the tray icon comes back once, and no key stays held. Close Windows Explorer from the task manager and let it come back: the icon returns ([page](docs/plans/mutation-lots/outside_lots_c.md)).
- [ ] <!-- field-point: mutation_encryptor_old --> **A file sealed by a former Encryptor:** open it with a wrong password sixteen times: each is refused and nothing is written ([page](docs/plans/mutation-lots/actions-workflows-windows.md)).
- [ ] <!-- field-point: mutation_metrics_walker --> **Statistics pages, layouts and linked folders:** open two statistics pages one after the other: both fill; change the layout: the labels of the keys follow; run the tests of the linked folders; share the history between two computers and damage a purge row on one: the other loses nothing.
- [ ] <!-- field-point: mutation_diagnostics --> **The diagnostic with a linked logs folder:** make the logs folder a symbolic link, then send a diagnostic: it holds the logs; as an ordinary user it says that it is not elevated.
- [ ] <!-- field-point: mutation_menu_twins --> **Two menu rows with one caption:** give two personal hotstring files the same name: each row ticks and opens its own ([page](docs/plans/mutation-lots/menu-windows-engine.md)).
- [ ] <!-- field-point: mutation_ai_pages --> **The AI pages of the menu:** with the AI off, gray rows give their reason; close the model browser, then the prompt editor, while they load: nothing stays open; two API entries whose names differ only by case stay two; accept a suggestion with the keyboard: its text is typed once.
- [ ] <!-- field-point: mutation_powershell_repairs --> **An update and a download with exceptions to the proxy:** update from this version to the next: it installs; with `HTTPS_PROXY` set and `NO_PROXY=[::1]`, a download still ends; the step « Test the routing scripts under PowerShell 5.1 » of the CI is green.

## Layout matrix: features still to add (code work)

The Windows layout matrix (`windows/tests/unit/layout_matrix/`, maintainer decision of
2026-12-14) covers AltGr tap-holds, the Left-Ctrl tap-hold, a layer hold, the navigation layer, TextPressKey
modifiers, accented-key shortcuts, CapsWord, text sending, dead keys, hotstrings (plain, dead-key and AltGr-typed
triggers) and the magic repeat key on every class. Still to add, each blocked by a module the suite does not load:

- Built-in layout emulation on/off: `layouts/engine/layout.ahk` (`RemapKey`, `_RemapHeldEmit`) is not included in
  `run_all.ahk`; the registry emulation (`_KLE_Emit`) could run per class once its `Features`/gate setup is shared.
- One-shot Shift: `keyboard/engine/one_shot_shift.ahk` is stubbed in the suite; needs the child-script pattern of
  `test_one_shot_rearm_admission.ahk` with an activated layout.
- key_combination_taps: `KeyCombinationFire` with real `run_tap` ports per class (setup of `_KCT_With`).
- The real physical press: AutoHotkey treats injected input as artificial, so the hotkeys themselves (the `~*$SC01D`
  Left-Ctrl hotkey, the AltGr hotkeys) only run on a real keyboard; field check per class.
