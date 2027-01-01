<!-- TODO-tests-macos.md -->

# ErgoptiPlus checks on a real Mac

The macOS checks only a real Mac can answer; code work stays in [TODO.md](TODO.md).

## To confirm on the Mac

Every open line carries a `field-point` id; one `bash tools/dev/field-report/collect-macos-field-report.sh --installed --push` run
answers each of them in `docs/field-reports/mac-<stamp>/todo_summary.md` (guided steps prompt the gestures in the
terminal): coverage table, verdicts and what no run can test in
[docs/tooling/macos-field-report-coverage.md](docs/tooling/macos-field-report-coverage.md). A container or CI run
closes a point when it covers the whole of it; a run that covers a part only shortens its text
([decision](docs/memory/maintainer-decisions.md), 2026-12-24).

- [ ] <!-- field-point: new_catalogue_actions --> **New actions of the catalogue (2026-12-23):** bind each from the action picker. (1) Scroll up, down, left and right, then the three clicks and the double click, from a Ctrl shortcut and from a three-finger swipe: the page scrolls each time, never zooms, in the named direction with natural scrolling on and off. (2) The halves, quarters and « center » on two screens, « minimize », « to the left screen » and back. (3) Sleep; log out, restart and shut down with an unsaved TextEdit document: each asks first, and TextEdit can still hold the session. (4) Wi-Fi off, then on, without a password prompt on a standard account. (5) « Read the selection aloud » reads it with the system voice and stops on the second press; « Show hidden files » in the Finder and in a save dialog, on a French layout too.
- [ ] <!-- field-point: remap_install_no_loop --> **Remap engine install without a loop (field report 2026-12-18, v1.2.1-dev.2: « it installs, then the app restarts, then it asks me to install again »):** on a Mac without the owned runtime (or with the stale 1.2.0 one): (1) the app no longer reloads by itself every ~40 s: the error log shows one startup block, not one every 40 s. (2) Accept the install: exactly one administrator prompt; the window's dark area lists « ✓ Téléchargement… », « ▶ En attente du mot de passe administrateur… (n s) », then « Copie des fichiers du moteur », « Démarrage des services du moteur » with their durations, and « Étape N sur 5 » follows it; the menu bar tooltip names the current action. (3) After the success dialog the app does not restart: the tap-holds work (or the window asks for the driver approval); `/Library/Application Support/Ergoptia/Runtime/bin/ergoptia_remap_cli` exists. (4) Quit during the install, relaunch: instead of the plain offer, a dialog says the previous attempt (attempt 1) was interrupted, names the log file and offers « Réessayer ». (5) After three failed attempts the launch only shows a notice and the Tap-Holds row still offers the install. (6) Make a step fail (cancel nothing, but e.g. disconnect during the download): the failing line is red with a French reason and the log path. (7) The bundle may still be named `ErgoptiPlus.app`: the same steps work. (8) No « Cannot iterate directory …/RemapRuntime/… » ERROR before the first download, and no « BootProfile Over budget » after a slow Accessibility grant.
- [ ] <!-- field-point: start_at_login_after_update --> **Start at login after an in-place update (field report 2026-12-18: « native settings query refused »):** on the updated app (bundle `ErgoptiPlus.app` or `Ergoptia.app`): `"/Applications/ErgoptiPlus.app/Contents/MacOS/Ergoptia" --login-startup status; echo $?` prints `disabled` (not `unavailable`) and `0`; tick « Démarrer à l'ouverture de session »: the app appears in System Settings › Login Items and the tick stays after a reload; the log has no « native settings query refused ».
- [ ] <!-- field-point: managed_http_stage_named --> **Update check names its slow stage (field report 2026-12-18: « worker exited 75 with no terminal frame »):** « Rechercher les mises à jour » on the dev channel: it succeeds, or its error names a stage (a `deadline` refusal with `native_http_route` / `native_http_proxy_fallback` tokens), never « exited 75 with no terminal frame »; send that log line: the stage it names is then fixed in code (proxy auto-discovery is the likeliest, unconfirmed).
- [ ] <!-- field-point: offline_update_check --> **Offline update check is a calm notice (maintainer report 2026-12-18):** (1) Turn Wi-Fi off, then About › « Rechercher les mises à jour »: the window shows « Pas de connexion Internet » and its sentence, with neither « Signaler » nor « Ouvrir le journal du jour ». (2) The day's errors log gains no line; the main log has an INFO « Manual update check on channel … offline, GitHub unreachable ». (3) Leave Wi-Fi off past a background check: no notification, no dialog. (4) Reconnect and check again: the normal answer.
- [ ] <!-- field-point: install_without_reprompt --> **No « Install on quit » prompt after Install (maintainer report 2026-12-18):** with an update offered, click « Mettre à jour » in the update window, or the About row that names the release: the download runs at once, with no « Installer / Plus tard » offer, then the installing window shows and Ergoptia quits, installs and relaunches on the new version, with no « Installer et relancer » / « Installer à la fermeture » prompt; the launcher log has « update staged: installing and relaunching as the user chose ». It also has « installs as chosen in the menu, with no second prompt ». Then run `open "ergoptiplus://updater/check"` in a terminal while an update is offered: Sparkle must show its own offer, since that command carries no consent token.
- [ ] <!-- field-point: remap_runtime_12_restart_and_repair --> **Remap runtime .12: typing, restart, repair (issue 122):** on a Mac where the tap-holds worked with .11, with a build that pins `16.3.0-ergoptia.12`: (1) Start the app and accept the engine update: one administrator prompt, then « installé ». (2) Type a paragraph, then use a tap-hold both ways (one tap, one hold): both work and no letter is lost or doubled. (3) Restart the Mac, log in and touch nothing in the menu: within a minute the same tap-hold works, and the Tap-Holds menu does not say that the service is stopped. With .11 it said so after every restart. (4) Stop the service on purpose in Terminal: `sudo launchctl bootout system/fr.ergopti.ergoptia.runtime.core`, then reload the app: the Tap-Holds menu says that the service does not run and offers « Réparer le service… ». (5) Click it and give the password: « Le service du moteur de remappage tourne à nouveau », the app restarts and the tap-hold works. (6) Restart the Mac once more: the tap-hold still works without another repair. If a step fails, stop there and send the log of the day with the number of the step. A published runtime cannot be replaced: a defect found here needs a .13, so do this before the stable release.
- [ ] <!-- field-point: owned_runtime_reinstall_upgrade --> **Runtime reinstall over a complete install (field log 2026-12-16, 1.2.0):** on a Mac whose owned runtime is installed and whose Tap-Holds menu offers the reinstall (identity refusal): (1) the error log line « Physical capture not started » now ends with « (failed proof: <name>) »; note the name (`runtime` is a stale runtime, which the reinstall replaces; `app_signature`, `embedded_signature`, `module_signature` or `process_signature` is the app bundle, which it never replaces: then run `codesign --verify --deep --strict -v` on the installed app bundle and look for a `__pycache__` folder inside it). (2) Accept the reinstall and the administrator prompt: the install ends `files-published-services-observed-staging-retired`, never `install_cleanup_pending`; `launchctl print system/<vhid label>` shows one job. (3) If it still stops half-way, the driver log names the step after « trail » (for example `vhid-provision-failed-destination`) and the dialog shows a French sentence with no English inside. (4) Retry from the Tap-Holds menu: the next attempt completes.
- [ ] <!-- field-point: rename_ergoptia_upgrade --> **Upgrade from 1.1.x to the renamed Ergoptia 1.2.0 (maintainer decision, 2026-12-14):** on a Mac running 1.1.x with its owned runtime installed and its grants given: (1) « Rechercher les mises à jour » installs 1.2.0; the app restarts as `/Applications/Ergoptia.app` and the former bundle is gone; the launcher log shows `former bundle rename succeeded`. (2) A notification says macOS asks again for the permissions; it never shows again after a reload. (3) Accessibility and Input Monitoring are asked for Ergoptia (and Screen Recording when a screen feature is used); the old entries can be removed. (4) The runtime install asks once for the administrator password; afterwards the former runtime folder and its two former LaunchDaemons are gone, `launchctl print system/fr.ergopti.ergoptia.runtime.core` runs from `/Library/Application Support/Ergoptia/Runtime`, `~/Library/Application Support/Ergoptia/karabiner/` holds the remap configuration, and typing works. (5) The update channel and the menu choices of 1.1.x are kept. (6) A Homebrew install of the former cask: `brew upgrade` installs the `ergoptia` cask and `Ergoptia.app`. (7) The Versions window of 1.1.x refuses 1.2.0 at its signature check (the identifier changed): use the automatic update instead. (8) Between the update and the grants (the path every 1.1.x and 1.2.0 user takes to 1.3): the notification of (2) comes first, then the assistant opens on Accessibilité alone, and the next missing permission follows by itself once that switch is on. Until then the menu-bar icon (paused logo) says « Autorisation manquante : Accessibilité », and its rows open the settings pane, show the steps, check for updates, report a bug and quit. Close the assistant, wait more than ten minutes: the app is still there. Turn the switch on: the app starts by itself, with one icon and its full menu.
- [ ] <!-- field-point: permissions_assistant_rename_flow --> **Sparkle update to the new app name, then the permissions assistant (field report 2026-12-18, v1.2.1-dev.2: the bundle kept its former name, the heading named it, rows stuck on « Vérification… », no icon to drag, « On n'y comprend rien »):** on a Mac running the app under its former bundle name, ideally with an older copy already under the new name in /Applications: (1) « Rechercher les mises à jour » installs the build; the app restarts under the new bundle name, the former bundle is gone, the older copy is in the Trash, and the launcher log shows `former bundle rename succeeded` (or `a newer copy holds … starting it`). If the rename cannot happen (for example /Applications not writable by this account), one notification names the reason and how to finish it. (2) Menu › assistant des autorisations: the heading names the app's display name; within about a second every row leaves « Vérification… » for « Pas encore autorisé » or « Autorisé »; a row reading « Vérification impossible pour l'instant » reads again with « Réessayer ». (3) « Autoriser… » on Surveillance de l'entrée: macOS shows its own prompt and adds the app to the list before System Settings opens on it; the row says to turn on the switch next to the app's name (not karabiner_grabber/observer). (4) The row holds the app icon beside « Glissez cette icône dans la liste »: drag it into the list (it adds the app when the prompt did not); move the assistant window: the icon follows its row. (5) Flip the switch: within about a second the row shows a green check mark and « Autorisé » in green (light and dark mode); the next missing grant is guided by itself; once all are given the window closes or offers the restart. (6) Repeat (3) to (5) for Accessibilité and Enregistrement de l'écran. If the rename did not happen, send the launcher log's `former bundle rename` lines: the cause on that Mac is not proven (before this fix a copy already under the new name blocked the rename for good).
- [ ] <!-- field-point: remap_install_progress --> **Remap engine install progress (field report 2026-12-16, « aucune information de l'état d'avancement »):** on a Mac without the owned runtime (or after removing it): (1) at the first start a window « Installation du moteur de remappage » shows « Étape 1 sur 5 : Téléchargement… » with a filling bar, then « Étape 2 sur 5 : Vérification… », and the menu bar shows `⚙︎ 1/5`, then `2/5`, its tooltip naming the step; the Tap-Holds title has the orange dot. (2) Confirm the install offer: the window shows « Étape 3 sur 5 : Mot de passe administrateur, puis installation », then « Étape 4 sur 5 : Activation du pilote de clavier »; the final dialog appears and Ergopti reloads. (3) After the reload, if macOS waits for the driver, the window shows « Étape 5 sur 5 : Autorisez le pilote Karabiner… » with System Settings open; allowing it closes the window and reloads; the menu bar shows no `⚙︎` afterwards. (4) Offline at the first start: the window turns red at step 1 and a dialog offers « Réessayer » and names the log file; reconnect and click it: the download starts again. (5) Cancel the administrator prompt: no error dialog, the window closes. (6) The log has paired `Remap engine install (…) shown to the user` / `finished` lines for each part.
- [ ] <!-- field-point: game_chat_vision --> **Chat detection on screen (game chat phase 2, 2026-12-07):** a windowed game (Minecraft) listed with chat keys « T, Enter ». (1) Its submenu › « Détecter son chat à l'écran… », open its chat, draw around the input box: `game_chat/<bundle>.png` exists and `[layout.game_chat_vision]` holds fractions matching the box (check on a Retina screen). (2) Open the chat with the mouse: the badge and your source come back within about two looks; close it with the mouse: game mode. (3) Revoke Screen Recording for the runtime: the looks stop and the submenu shows the reason grayed; grant it, switch away and back: the looks resume. (4) Fullscreen Space: note whether the looks run; the chat key still switches alone. (5) The debug log shows each look's time (two worker runs) and any back-off to 400–2000 ms; the vision cache never holds more than 16 captures. (6) Removing the reference deletes the PNG and stops the looks.
- [ ] <!-- field-point: game_chat_mode --> **Game mode and chat mode (maintainer decision, 2026-12-07):** French (or the installed Ergopti keylayout) and ABC enabled; list a QWERTY-only game (Minecraft) under « Touches de jeu », chat keys « T, Enter ». (1) In the game ABC is selected: WASD moves, a binding records the QWERTY key, a tap-hold key acts natively with no hold delay and `karabiner.json` shows `frontmost_application_unless` on the tap-hold rules only. (2) T: the chat opens, the « Chat : Ergopti » badge shows and your source is back; type « déjà ça », a hotstring and ★. (3) Enter: sent, badge gone, ABC back, WASD moves. (4) Enter then Escape: canceled, game mode. (5) Open the chat, Cmd-Tab to Safari: Ergopti types on your source; back: game mode. (6) Close the chat with the mouse, right Option + `: game mode, the chord never reaches the game. (7) Pause in the game: your source comes back, ABC again on resume. (8) Disable ABC and US: the menu shows the no-QWERTY reason. (9) Terminal in « Applications sans hotstrings »: nothing expands there, the emulation still types.
- [ ] <!-- field-point: user_workflows --> **User workflows (maintainer, 2026-11-25):** Shortcuts › « Workflows personnalisés… » opens the workflow window; create a workflow (type text, wait 500 ms, send Ctrl+A, notification), test-run it (each step is highlighted in turn), assign it to a shortcut slot, a gesture and a tap-hold key, and to a hotstring « ;wf1 » (the trigger is erased, the workflow runs) and a hotstring « ;wf2 » with « Effacer le déclencheur » unticked (« ;wf2 » and its end character stay, then the workflow runs); Escape stops a running « wait 10 s »; pressing the shortcut twice runs it once; add a shell step: it runs with no prompt; export it, delete it, import the file: its shell step is refused with a notice until « Approve » in the editor (or an edit of the step); a step that fails (open a missing file) stops with a notice naming it. With the Accessibility permission granted, and the screen-recording permission for the screen steps. Run once a workflow with one step of every kind that does not read the screen (`send_keys`, `type_text`, `wait`, `open` of an app, a URL and a file, `focus_app`, `clipboard_get`, `clipboard_set`, `mouse_move`, `mouse_click`, `run_action`, `notify`, `shell`, `set_variable`, `if` on « app_front » and on « matches », `repeat`): each takes effect in order, and a `{{copied}}` set by `clipboard_get` is typed by `type_text`.
- [ ] <!-- field-point: workflow_action_values --> **Workflow steps with a value (2026-12-23):** in the workflow window
      add « Run an Ergopti action » steps: « Search the web », « Wrap with » and one AI action (« Choose the value… » opens the
      same prompt as a shortcut's), « Run a program » (`/usr/bin/say`, argument `bonjour`) and « Run a custom workflow ». Run it: each step acts, the
      nested workflow ends before the next step, and Escape stops both. « Shut down » asks first. Export it, import it
      again: the program waits for « Approve ». « Apple shortcut » offers the library, and its step runs one.
- [ ] <!-- field-point: menu_row_entries --> **Menu rows named by their entry (2026-12-23):** in the action picker choose
      « Run a menu command » and bind: a section of a hotstring category (« off »), « open the file » of a category, a
      wrap symbol and an AI prompt profile. Each one does what its menu row does. Rename the section in its file, or
      delete the custom symbol: the shortcut now says that the entry is no longer in the menu.
- [ ] <!-- field-point: user_workflow_screen_steps --> **User workflow screen steps (maintainer, 2026-11-25):** on a window showing a button captured in the editor and the word « Envoyer »: `wait_for` the image and the text each end as soon as they show, and stop the run after `timeout_ms` with the « not found » notice naming the step when absent; `click_target` clicks the button by image and by text (left, right and middle) and the pointer lands on it; `capture` full, window and region (drawn by hand; Escape in the selection stops the run) stores a PNG path that a `notify` « {{shot}} » shows and that opens; `ocr` full, window and region puts the text read in its variable (type it into an editor); an `if` « visible » runs its « then » when the target shows and its « else » when not. With the Screen Recording grant, on a Retina and a 1x screen; without the grant a screen step stops with the permission notice naming it.
- [ ] <!-- field-point: keep_awake_library_add --> **Anti-sleep library « Ajouter » (maintainer, 2026-12-01; fixed 2026-12-07):** « Anti-veille › Bibliothèque… », select « Simple » (its lists start empty): type `Allow once | Autoriser une fois` in the text field and press « Ajouter »: the text row appears at once with the status « Saved »; press « Ajouter un bouton… », draw a region around a button: its thumbnail row appears with « Button added »; close and reopen the window: both are still there and `~/.config/ergoptia/auto_click/presets.json` holds `"images":[{…}]` and `"texts":[{…}]`. Without the Screen Recording grant, « Ajouter un bouton… » shows « The button could not be added. Not saved: capture_permission_missing. », never nothing. Cause: the host sent an empty list as `{}` and the page's redraw failed on it.
- [ ] <!-- field-point: keep_awake_screencapturekit --> **Anti-sleep capture through ScreenCaptureKit (macOS 14+):** the launcher's worker captures with `SCScreenshotManager` from macOS 14 (`ScreenVisionCaptureKit.swift`, weak-linked) and with CoreGraphics below; it compiles and its matcher XCTest passes in the hosted macOS 15 and 26 cells (run 47759100333). On macOS 14 or later, with the Screen Recording grant: « Anti-veille › Bibliothèque… » › « Ajouter un bouton… » on a Retina screen, then on a 1x external screen, then on a window dragged across both: each thumbnail is the drawn region, sharp and uncut (`sourceRect`), and its pixel size is twice the points on the Retina screen and equal on the 1x one; the log line `Library image … (capture scale 2)` then `(capture scale 1)`. Ctrl+M on « Anti-veille dans VS Code » clicks that button. On macOS 13 or older (if a Mac is at hand) the same steps work through CoreGraphics. Without the grant: « The button could not be added. Not saved: capture_permission_missing. ».
- [ ] <!-- field-point: keep_awake_library_window --> **Anti-sleep library window:** « Anti-veille › Bibliothèque… »: create, duplicate, rename, delete and make active a preset (each change shows « Saved. » and survives a close and reopen); an imported JPEG, GIF (first frame only) and HEIC become library PNGs under `~/.config/ergoptia/auto_click/images/`; export a preset with an image, import the file on Windows and Linux: the preset and its image are there, and a preset exported on Windows or Linux imports here the same way.
- [ ] <!-- field-point: keep_awake_ocr_capture --> **Ctrl+O « Capture → texte »:** draw a two-line region: the clipboard holds both lines and a notice gives the line count; Escape and an empty drag change nothing and show nothing; a blank region keeps the clipboard with « aucun texte reconnu ». Without the Screen Recording grant the refusal notice shows. On a Retina and a 1x screen.
- [ ] <!-- field-point: keep_awake_auto_click --> **Anti-sleep auto-click on a real Copilot prompt (no click was ever sent before 2026-12-08: the click's mouse events lacked their phase and were refused):** in VS Code with a Copilot « Autoriser une fois » / « Allow once » prompt on screen, choose « Anti-veille dans VS Code » and press Ctrl+M: the prompt is clicked once by its caption (light, dark and red themes), the pointer returns where it was, the menu's click counter rises by one; a captured image target is clicked the same way; the same prompt in another app, a system « Allow » dialog, a locked screen and a paused Ergopti are never clicked; the first physical key or pointer move ends the mode. The log shows `Auto-click on <target>: reason=click.` for each click and never `An automatic click could not be prepared` nor `An automatic click at (…) was not sent`. On a Retina and a 1x screen, and with VS Code on a second screen.
- [ ] <!-- field-point: keep_awake_empty_apps --> **Anti-sleep auto-click with an empty app list (maintainer, 2026-12-09: « Acceptation auto + anti-veille (VS Code) » with its list emptied did 0 clicks):** « Anti-veille › Bibliothèque… », select that preset, empty its app list, click elsewhere so the field saves (« Saved. »), close and reopen: the list is still empty and `~/.config/ergoptia/auto_click/presets.json` holds `"macos":[]`. Press Ctrl+M with an « Allow once » prompt in VS Code, then the same prompt in another app (Cursor, a browser): both are clicked once. A locked screen, a paused Ergopti and a focused password field are still never clicked. The hint under the list reads « Laissez la liste vide pour cliquer dans toutes les applications. ».
- [ ] <!-- field-point: keep_awake_start_notice --> **Keep-awake start notice names no key (maintainer, 2026-12-10: it read « ☕ Keep-awake actif — Ctrl+M pour désactiver » though the action can be moved or unbound):** press Ctrl+M: the centred banner reads « ☕ Anti-veille actif » (English « ☕ Keep-awake active »), with no shortcut and no « pour désactiver », and VoiceOver says the same. Bind the action to another shortcut or a gesture instead: started from it, the banner is the same. A key press without Cmd, Option or Ctrl, a click, a scroll or a pointer move ends the mode with « ☕ Anti-veille terminé ». The metrics window's keep-awake tips, the « Anti-veille › Bibliothèque… » subtitle and its « Utiliser pour l’anti-veille » button name no key either.
- [ ] <!-- field-point: screenshot_escape_silent --> **Escape during a screenshot selection (maintainer, 2026-12-09: Ctrl+H then Escape showed « Screenshot capture failed: screencapture exited with code 0 but produced no image (interactive=true, stderr=empty) »):** Ctrl+H, then Escape: no window, no notification, the clipboard is unchanged, the log shows `Interactive screenshot canceled`. The same with the save-to-file screenshot shortcut and a screenshot gesture: nothing shown, an info `canceled` line. A completed selection still copies or saves with its notice.
- [ ] <!-- field-point: address_bar_inline_completion --> **Address bar inline completion (maintainer, 2026-12-09: « abc★ » → « salut {clipboard} {title} » left « ab » before the output):** in Safari's, Chrome's and Firefox's address bar, a personal « abc★ » expands with nothing of « abc » left, and a plain hotstring and a template entry there too; in TextEdit nothing changes. If the typed window title looks cut, send the title, the app and a DEBUG log; if the address bar still loses its start, the typed buffer should be kept across a title change within the same field (`invalidate_window_context`, c9e93ffb36).
- [ ] <!-- field-point: address_bar_word_start --> **No word-start hotstring mid-word in a browser's address bar (maintainer, 2026-12-09: typing « abc » in the address bar offered « c → c’est »):** in Safari and in Chrome, click the address bar and type « abc » then ★: nothing is offered and nothing expands, « abc★ » stays as typed (the ★ repeats or stays per its rules); type « abc », a space, « c » then ★: « c’est ». The same in a text field of a page that retitles itself while you type. Switching to another window then typing « c★ » still gives « c’est ». Cause: a title, focused-element or TTL change of the same window reset the buffer at a known word start; only another window or application starts a word now (`focus_moved_since`).
- [ ] <!-- field-point: address_bar_retitle_keeps_word --> **A title change keeps the word being typed (maintainer, 2026-12-09: « ab » of « abc★ » was lost in an address bar):** add a personal hotstring « abc★ » → « alphabet ». In Safari, Chrome and Firefox, click the address bar and type « abc★ » while the bar retitles the window (its suggestion list opens): « alphabet », nothing of « abc » left. The same in a page's search field that retitles its tab while you type. Then type « ab », Tab, « c★ »: « c’est » (Tab starts a word); the same with Shift+Tab, Enter and a click in another field, and after switching to another window. Cause: a title change of the same window emptied the buffer; only a focused-element, window or application change does now (`field_changed_since`).
- [ ] <!-- field-point: raw_telemetry --> Raw telemetry: Metrics on, move, resize and full-screen a window, drag it to a second screen and open Zoom or OBS: `events_window_topo` and `events_av` hold the rows; turn Wi-Fi off then on and connect a VPN (WireGuard or the system IPsec client): `events_network` holds `internet_down`, `internet_up`, `vpn_connected` and `vpn_disconnected`, and an idle iCloud Private Relay utun records no VPN.

- [ ] <!-- field-point: pac_real --> PAC route lists with a real PAC (dead relay then DIRECT or a live relay): field report: `field_network` (`route_lookup`) and `field_pac_fallback` on a network with a PAC; the injected route-list cases of `ManagedProxyRouteWorkerTests` do not close application receiving with a real PAC.

- [ ] <!-- field-point: managed_ollama_proxy_relay --> Managed Ollama behind a Negotiate proxy (sign-in relay beside the Swift-owned daemon, [proxy-auth-relay.md « macOS managed daemon »](apps/ergoptia/docs/design/proxy-auth-relay.md#macos-managed-daemon)): on a network whose proxy answers 407 with Negotiate, with a Kerberos ticket (`klist` lists one), `launchctl setenv HTTPS_PROXY http://<proxy>:<port>` and restart Ergopti: the log shows `Managed Ollama proxy sign-in relay: required negotiate.` then `started.`, a model pull with Ergopti's own Ollama completes, and `ps -o ppid= -p $(pgrep -f 'ergopti-proxy-relay listen')` names the `--owned-suspended-image-guardian` process; quit Ergopti: no `ergopti-proxy-relay` remains. Then `kdestroy`, restart: the log shows `refused sign_in_unavailable`, the models on disk answer, the pull is refused with the sign-in message, and `~/Library/Caches/Ergoptia/proxy_relay_refusal` holds `sign_in_unavailable`. Undo with `launchctl unsetenv HTTPS_PROXY`.

- [ ] <!-- field-point: minimum_tap --> Minimum tap: with CapsLock set to Enter on tap and Ctrl on hold, a bounce of about 20 ms types nothing and leaves no Ctrl held, a 60 ms tap types Enter, and Space still types at once in fast typing (owned runtime `to_delayed_action` timing, generator `apply_tap_minimum`).
- [ ] <!-- field-point: lalt_one_shot --> Left Command's one-shot Shift (2026-11-12): with Left Command tapping the one-shot Shift and holding nothing, a tap then a letter types it capitalized, holding it shifts each key typed under it, and under a held Right Option, Caps Lock, Left Shift or Fn it fires nothing, as Windows' `lalt.ahk` 4.1 (generator `HELD_SHIFT_ONE_SHOT_TAPS`, model test `lalt-one-shot-held-shift`).
- [ ] <!-- field-point: pair_press_order --> Pair first key by press order (2026-11-12): with CapsLock then Tab and Left Shift then Tab on distinct taps, the key held first decides which pair Tab runs, in both orders (generator `apply_pair_press_order`, its `ke_before_*` variables set through a to-event's own condition; model test `pair-first-key-press-order`).
- [ ] <!-- field-point: clipboard_other_device --> **Copies made on another Apple device (Universal Clipboard, maintainer, 2026-12-30):** with an iOS device near the Mac, copy a text there, then a photo: each shows in the clipboard history with no application named, and typing never freezes while it arrives. Copy a password from the other device's password manager: the history does not list it. Copy something, then take the device out of range before it arrives: the Mac stays usable and the log says the copy did not come.
- [ ] <!-- field-point: emoji_combination --> **Ctrl+Cmd+Space opens our emoji picker (maintainer, 2026-12-30):** on a fresh install the combination opens the picker, in a browser too, whose Edit menu has the same one. The action « open the system's emoji panel », put on another shortcut, opens the Character Viewer and not our picker, and Ctrl+Cmd+Space opens our picker again just after. Delete the row in the shortcuts menu: the combination opens the Character Viewer again, also after a restart.
- [ ] <!-- field-point: clipboard_manager_hint --> Pasted text kept out of clipboard managers (2026-11-24): with Maccy, Raycast or Alfred's clipboard history on, expand a hotstring that pastes, run an LLM paste and a text action (uppercase a selection): the history does not list the payload (`org.nspasteboard.TransientType` and `ConcealedType`), while a Cmd+C the user makes afterwards still shows and the paste itself lands.
- [ ] <!-- field-point: mrt004_service_repair --> **MRT-004 « Réparer le service »:** after the runtime rebuild that ships the repair role, unload the owned Core job (`sudo launchctl bootout system/com.ergoptiplus.runtime.core`), reload: the Tap-Holds menu says the service is stopped and offers « Réparer le service… »; confirm, enter the administrator password, and the answer is `service-repaired-observed`, the Core runs again from the adopted plist and the tap-holds work after the reload. Repeat with the VirtualHIDDevice job unloaded.
- [ ] <!-- field-point: hotstrings_taps_down_dot --> **Hotstrings red dot for a stopped keyboard capture (2026-11-25):** while Ergopti runs, withdraw its Input Monitoring (or Accessibility) permission in System Settings: within a few seconds the menu-bar « Hotstrings » title ends with 🔴 and its submenu leads with the grayed « Hotstrings à l’arrêt » reason; the log holds one failed restart line, not one per second. Allow it again and reload: the dot and the row are gone.
- [ ] <!-- field-point: hotstrings_unread_focus_window_mode --> **Hotstrings where the focused field is unread (maintainer, 2026-11-25: « Oui, comme Linux »; no dot since 2026-12-14):** in an application whose focused field macOS Accessibility does not read (an Electron or a Java application), a hotstring expands; after about five seconds there the menu-bar « Hotstrings » title carries no dot (no 🔴) and its submenu shows the grayed « Hotstrings sans contrôle des champs de mot de passe » row; no AI prediction appears there. In a private browser window and in a password manager nothing expands; back in an ordinary field the dot and the row go within a second.
- [ ] <!-- field-point: tap_holds_title_red_dot --> **Tap-Holds red dot (maintainer, 2026-11-24):** with the owned runtime not installed, or after a refused install (`install_cleanup_pending`), the menu-bar « Tap-Holds » title ends with 🔴, with its switch on and with it off; install the runtime and reload: the dot turns 🟢 within about a second of the rules applying, with no click in the menu.
- [ ] <!-- field-point: menu_header_pill_centred --> **Menu header pill centered (maintainer, 2026-11-24):** open the menu-bar menu: the « Ergoptia » pill at the top sits in the middle of the menu, the same gap on its left and right (within a few points), in light and dark mode and paused; if it is still off, measure both gaps on a screenshot and adjust `MENU_COLUMNS` in `menu/ui/builder/canvas_badge.lua`.
- [ ] <!-- field-point: log_export_zip --> **« Exporter les logs (zip) » (maintainer, 2026-11-25):** to send logs, use only Débogage › « Exporter les logs (zip) »: it writes one `Ergopti-logs_<date>_<time>.zip` to ~/Downloads (the Desktop without one), selects it in Finder, puts its path on the clipboard and says so in a notification; `unzip -l` lists the day logs and errors files of the last three days, `launcher.log`, the boot journal, `hammerspoon-fatal.txt`, `reload_breadcrumb.txt` and `crash_reports/*.json` when they exist and nothing else, and no expanded hotstring text appears in it (`unzip -p <zip> | grep -c "Auto-expand: '"` is 0). The old `ErgoptiPlus_<topic>.log` files are gone from ~/Library/Logs/Ergoptia after the first start.
- [ ] <!-- field-point: tray_suspend_row --> **« Suspendre » row (maintainer, 2026-11-24):** the menu-bar menu shows « ⏸︎ Suspendre » right above « Recharger »; click it: the row is checked, the pill reads paused and a hotstring no longer expands; click it again, or the « Ergopti+ » pill: Ergopti resumes and the row is unchecked.
- [ ] <!-- field-point: tray_shortcut_hint --> **Tray shortcut hints (maintainer, 2026-11-24; right-aligned 2026-12-21, 51d27a80, 9a7260ad):** every hint ends on one right-aligned column, like the Windows tray, never a few spaces after its label; with the preset chords, the menu-bar menu reads « ⏸︎ Suspendre    Opt droit + Entrée », « ↺ Recharger    Opt droit + ⌫ » and « ✕ Quitter    Opt droit + Échap », each chord in the gray of a secondary label and the caption in the menu's own font and color, in light and dark mode; paused, « Suspendre » keeps its check beside the hint. Set « Opt droit + ⌫ » to « Aucun » in Shortcuts > « Raccourcis de gestion du script »: « Recharger » loses its hint; set « Opt droit + Entrée » to Recharger: « Recharger » reads « Opt droit + Entrée »; uncheck the chords' switch: no row shows a hint.
- [ ] <!-- field-point: tray_reading_font --> **Tray menu in the reading font (maintainer, 2026-11-24):** in Configuration › Accessibilité pick « OpenDyslexic »: within a second the whole menu-bar menu, submenus included, is drawn in OpenDyslexic at the usual menu size, the row reads « Police des fenêtres et menus : OpenDyslexic (dyslexie) »; the grayed rows (section titles, disabled commands) stay gray and every row stays readable when highlighted, in light and dark mode; check marks, submenu arrows, the 🔴/🟡/🟢 dots and the « Ergoptia » pill are unchanged, the pill still centered, and the shortcut hints beside « Suspendre », « Recharger » and « Quitter » take the font and stay gray. Pick « Atkinson Hyperlegible », then « Par défaut »: the menu follows, the system font back. `launcher.log` names « 2 of 2 menu reading font(s) registered for the session » at launch and « 2 menu reading font(s) unregistered » at Quit.
- [ ] <!-- field-point: configuration_titles --> **Configuration titles (maintainer, 2026-11-24):** the Configuration submenu reads « — Réinitialisation — » over the restore and clear rows, « — Fichiers et assistant — » over « Nettoyer config.toml », the paths and the wizard, « — Réseau — » over the download proxy and « — Accessibilité — » over the window font and spacing, each title grayed and each group set apart by one separator.
- [ ] <!-- field-point: debug_logs_rows --> **Débogage logs rows (maintainer, 2026-11-24):** Débogage reads « Console Hammerspoon »; its Logs section opens with « Afficher une fenêtre à chaque erreur », then a separator; « Journal détaillé » stands where the log-level selector was, unchecked at INFO: check it and `script.log_level` reads DEBUG in config.toml, uncheck it and it reads INFO. With it unchecked, « Signaler un bug » ends its warnings with « Detailed log: off — turn on Debug › Detailed log and reproduce for more detail ».
- [ ] <!-- field-point: developer_app_login_item --> **Start at login from the developer app (SAD-1, 2026-11-12):** in the
      developer app (ad hoc signed), tick About > Start at login: the row is checked, or « Allow Ergopti in the system
      startup settings » opens Login Items and the row is checked once allowed; log out and in: Ergopti starts from
      `build/macos/ErgoptiPlus.app`; uncheck it afterwards. A refusal of the ad hoc bundle by `SMAppService` is a
      failure to report (then the row grays on that build with a reason).
- [ ] <!-- field-point: update_windows --> **Updates window (UPD-03 to UPD-06, UPD-11, UPD-13, 2026-11-21):** with
      VoiceOver on, About > Check for updates: VoiceOver reads « Checking for updates… » then the answer without a
      focus move, and Escape closes the window. With Wi-Fi off, check again: the window names the offline cause, not
      « Could not reach GitHub »; behind a proxy that asks for authentication, it names the proxy (UPD-13); an
      exhausted rate limit is named (UPD-06); a working network still offers or confirms the release. Install an
      offered update and close its download panel: the download goes on and the install prompt comes back (UPD-05). In the Versions window, install a release with the network down: the failure names the
      cause and no `.ergopti-release-install-` folder stays beside the app (UPD-11).
- [ ] <!-- field-point: pickers_prompts --> **Pickers and prompts (PCK-01, PCK-02, PCK-05, PCK-10, PCK-14,
      2026-11-21):** AI > API > ➕ a provider: the Token step shows dots, never the key, and a key pasted with a
      trailing space works as on Windows (it is kept). The Hugging Face token window shows dots too and closes on
      Escape. Temperature accepts « 0,8 » and refuses « 1e-1 » with « Enter a number from 0 to 1.3. ». In the prompt
      editor, a prompt that ends with blank lines saves and reopens with them. The model selector and the physical
      shortcuts window close on Escape (PCK-19); in Hebrew, the action picker lays out right to left (PCK-22).
- [ ] <!-- field-point: layout_tool_pages --> **Layout manager and Ergopti Studio (LTP-02, LTP-06, LTP-07,
      2026-11-21):** with VoiceOver on and the interface in English, open Layout > « Install or remove layouts… »:
      VoiceOver reads the window in English, not with a French voice, and so does Ergopti Studio. Tab to « Use » or
      « Update » on a layout already installed and press Space: after the answer the focus is still on that row (its
      button, or its name while the operation runs), never back at the top of the window. Escape closes the layout
      manager. Do not install or remove a layout you need.

Check out `dev` (or the branch to test), set Debug > Log level > DEBUG, then run
`bash tools/dev/field-report/collect-macos-field-report.sh --push`: it creates `field/mac-<today>-<branch>`, runs the field
checks in the developer app, writes the report under `docs/field-reports/`, commits and pushes (without `--push`
the report is only saved locally). Needs Go, the Xcode Command
Line Tools and python3 3.11.4 or newer; `swift test` needs full Xcode.app (install once from the App Store). Read a
red step with its `proves` line in `apps/ergoptia/src/macos/diagnostics/data/field_run.json` and
[project-macos-field-run-step-details](apps/ergoptia/docs/memory/macos-hammerspoon.md). Report each line as pass, fail or not run.

Field run, no person needed (read the next report):

- [ ] <!-- field-point: metrics_views --> **Metrics dashboards (MET-06, MET-07, MET-11 to MET-13, MET-16, MET-19,
      2026-11-21):** with VoiceOver on and the interface in English, open Metrics > typing dashboard and change the
      dates: VoiceOver reads « Reading the selected period… » without a focus move and the table loader says the same
      (no French text); numbers read `12,345` and `1.2M` (in French `12 345` and `1,2 M`), in the apps dashboard too.
      A read that fails or takes over 2 min says so above the table, which keeps the previous period (MET-06). With
      `db.sqlite` moved aside, both dashboards say the history is incomplete and the next open, with the store back,
      shows it in full (MET-11). Hovering a card definition reads it in English (MET-12). A past range with no typing
      reads « No data » on every card (MET-13); Tab reaches the activity calendar's « Chart values » and VoiceOver
      reads each day and its count (MET-16); a failed Reset says so in the status line (MET-19).
- [ ] <!-- field-point: small_native_units --> **Keep-awake and Karabiner dialogs (SNU-04 to SNU-06,
      2026-11-21):** start keep-awake, pause Ergopti after 1 min, resume: the log holds « Keep-awake stopped by the
      driver's pause or shutdown. » and the typing dashboard counts that minute of keep-awake time. With the network
      down, accept the Karabiner driver update offer: the result reads « The driver could not be downloaded or did
      not pass its checks… try again from the menu », with no `vhid_update_…` code. If the old-rules cleanup fails,
      its message ends « The log has the details. » with no technical reason in it.
- [ ] <!-- field-point: rerun_2026_11_02 --> Rerun of the 2026-11-02 report, without touching the Mac: no keystats rotation warning around midnight, no
      `event_taps` run-loop lateness with the main thread held over 1 s, `menu.rebuild` and its
      `menu_item.shortcuts` / `menu_keyboard_layout.sources` phases, `diagnostics` phase A under 5 ms, `idle_cost`
      below 8 %, and `granite4:350m-h` pulled with no `digest_mismatch`. A remaining one is a code entry with its
      report lines.
- [ ] <!-- field-point: two_copies_accessibility --> Two copies and one Accessibility switch: field report: `field_login_items` (each copy and whose it is) and `field_permissions` (`accessibility`, bundle identity), run once with a `build/macos` copy registered beside the `/Applications` prerelease: no `tccutil reset`, the dialog names `…/build/macos/ErgoptiPlus.app`, the boot resumes once that copy is trashed and the switch on.
- [ ] <!-- field-point: owned_install_launcher --> Owned runtime install through the launcher (after the next runtime rebuild): field report: `field_owned_install` then `owned_install_reload` (`files-published-services-observed-staging-retired`, no `helper_signature` or report refusal); the administrator prompt is its one human step (the
  --installed run removes the leftovers of an unfinished install itself). The next report must show `installed=pass`, or else the `install_cause`
  step (`...-errno-24-fds-<open>-of-<limit>` tells a leak from a
  low limit) and a launcher.log trail starting `fd-limit-256-to-10240`. With Karabiner-Elements running, check
  that the trail has no `vhid-bootstrap-<n>` and that `field_owned_start` passes.
- [ ] <!-- field-point: owned_install_stale_journal --> Owned runtime install after an interrupted one (field report 2026-11-24, `refused-cleanupPending` at `OwnedRuntimeInstallJournal.swift:94`): on the Mac that still has `/Library/Application Support/ErgoptiPlus/.runtime-install-journal` (`sudo ls -la '/Library/Application Support/ErgoptiPlus'`), with the next dev prerelease click « Installer le moteur de remappage d’Ergopti » in the Tap-Holds menu: `launcher.log` has no `failed with status 75 at step helper`, the journal, `.runtime-service-journal` and every `.runtime-install-<UUID>` folder are gone, and the answer is `files-published-services-observed-staging-retired` (or a later step's own refusal, never `cleanupPending` at line 94). The helper that also retires a header-only journal itself (a failure between its `create()` and the stage's first record) ships with the next owned runtime build.
- [ ] <!-- field-point: engine_dialog_icon --> Engine dialog icon (dev.178 still drew the hammer in the install result dialog, an `NSAlert` that takes the engine bundle's icon): the field run's `field_engine_icon` passes `engine_icon_file`, `engine_icon_name` and `engine_icns`, and the result dialog of « Installer le moteur de remappage d’Ergopti » shows Ergopti's icon. If the three steps pass and the hammer stays, run `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/ErgoptiPlus.app/Contents/Frameworks/Hammerspoon.app`, restart Ergopti and look again; if that clears it, the launcher should re-register the engine after each update.
- [ ] <!-- field-point: managed_ollama_0406 --> Managed Ollama 0.40.6 (rebuild with `tools/build/build-macos-managed-ollama.py` first): field report: `field_ai_local` behind a PAC-only or explicit proxy with no direct route, and `field_network_hosts` (the registry).
- [ ] <!-- field-point: physical_shortcut_delivery --> Physical shortcut delivery: field report: with a physical
      slot bound in « Raccourcis physiques », the source key is suppressed once, no other owner (tap-hold, layer,
      hotstring, magic key) acts on it, and the action's output reaches the focused app under Karabiner and the keymap
      tap; the editor captures and saves the slot.
- [ ] <!-- field-point: taphold_word_reset --> Tap-hold word reset: with « Un tap ou un hold sur une touche tap-hold commence un nouveau mot » on and « Un raccourci clavier commence un nouveau mot » off, a tap-hold copy (Cmd+C tap) between two words makes the next word-start hotstring fire, the user's own Cmd+C does not, and no F20 reaches TextEdit or a Finder rename; switching the option off keeps the word. Karabiner-Elements must deliver the tagged F20 before the chord. Then with Caps Lock (or another tap-hold key) held as Ctrl or Cmd: a shortcut struck under it follows the same option, the user's own Cmd+C afterwards follows « Un raccourci clavier commence un nouveau mot », Ctrl held by hand before the key still reaches the tap (Ctrl+Enter), and no context-menu key reaches TextEdit or a Finder rename (Karabiner-Elements must deliver the untagged `application` key before the hold's modifier).
- [ ] <!-- field-point: ai_inline_autotype --> AI inline auto-type: the engine (typed without Tab, a correction with deletions stays in the bubble) is `test_prediction_inline_autotype`; the typing into a real editor with a model is field report: `prediction_tooltip` with « Inline auto-type » on.
- [ ] <!-- field-point: api_entries_backup --> Backup of the API entries: the backup and the restore are unit-tested (`test_config_backup_api_entries`, `test_changelog_release_install`). Decided by the maintainer on 2026-11-11: deleting an entry keeps deleting its Keychain item (`ai/engine/init.lua` `delete_entry_ids` → `retry_pending_api_token_deletes`), so an entry restored from a backup taken before that deletion needs its key re-entered. Field report: restore such a backup; the model selector page grays the entry with « Clé manquante : cette entrée est revenue d’une sauvegarde sans sa clé… » and its « Clé API… » action takes a new key, after which the entry answers (unit-tested by `test_api_token_absent_read`: the launcher's `itemNotFound` exit 69, the resolver's mark, the page row). An entry whose key survived still works unchanged.
- [ ] <!-- field-point: onboarding_number_row --> Onboarding number-row order: the offer, the grayed reason with a system layout and the live apply before the reload are `test_onboarding_number_row` and `test_number_row_live`; the symbols typed after the reload are field report: `field_layout_rows` (a layout build read back) plus one person typing the row.
- [ ] <!-- field-point: owned_ollama_pulls --> Owned Ollama starts and pulls: field report: `field_ai_local` (ready daemon) and `ollama_model` (a done pull) (6170813ea9, 6335790e5a, 894585a213, b71b4a67db, 4545f672d1, 721074f21d).
- [ ] <!-- field-point: mlx_http_stack --> MLX runtime on transformers 5.25 (httpx2, huggingface-hub 2.8, uv 0.13.17, Python 3.11.18; 2026-12-23), on an Apple silicon Mac. Automatic: `mlx_runtime` installs it and `mlx_model` downloads a model. By hand: (1) update an app that already has the MLX runtime: the runtime is installed again by itself and a prediction answers; (2) install it on a Mac without it, then get one MLX and one MTPLX prediction; (3) download a model directly, behind a system proxy or PAC, and behind a company relay that inspects HTTPS (its certificate in the keychain): each finishes with a moving percentage; (4) cancel a download half-way and start it again: it starts from zero (huggingface-hub 2 no longer resumes a file), the percentage does not jump, and `find ~/.cache/huggingface -name '*.incomplete'` is empty afterwards; (5) offline, an installed model still predicts and a download names the missing connection; (6) a model that needs a Hugging Face account downloads with the saved token.
- [ ] <!-- field-point: test_models --> Test models: field report: `ollama_model` and `mlx_model` (one complete download each) on a connection that does not count (e8ff7479e1). If `mlx_model` fails `download_launcher_failed` again, read the `step=`, `cause=` and quoted lines of its « MLX download launcher failed » line and fix that step (a `gatekeeper` or `import_failed` cause goes to the MLX repair, `network_admission_refused` to the managed network receiver).
- [ ] <!-- field-point: timed_reload --> Timed reload: field report: `driver_reload` passes with its `reload_ms` under 4000 ms (b12a654d79, 02c58f8a94, c366dd1c5b, c0ba1d98bb, 8121349ee7, e6426e2ec5).
- [ ] <!-- field-point: remap_guardian --> Remap guardian: `field_login_items` `developer_adhoc_reregistered` on a
      Mac that holds an earlier build's Background Items record, no `ErgoptiPlus` codesigning kill in
      `field_app_health`, `guardian_state` ready with `guardian_wait` under 10 s, and the same on an Intel Mac
      (2be257c9f5).
- [ ] <!-- field-point: main_thread_holds --> Main-thread holds (ledger L16, L17, L18, L23; 0b679b0b0d, b5c0c0de37, c17aa3e5d7, 71a8b87f65, 236ea82e52,
      933707a1ae, 016ef6adc5, 58f82e9fdc, 6c30779ec3): menu rebuild (`field_menu_build` `menu_layout_slowest`,
      `slow_hold_phase`), preferences save (`slow_preferences_save_stage`, `_forks`), keystats append and ledger read
      (`slow_ingest_*`, `worst_hold_site`), healthcheck and ignored-window probe (`slow_diagnostics_collector`,
      `slow_ignored_window_*`), one-off holds (`worst_hold_site`), `keystats_start_ms` under 100 ms. Each names the
      stage to bound next.
- [ ] <!-- field-point: l24_key_events --> L24 key events: field report: `field_lease` (`key_event_health` totals) once the holds are gone (82c220c089); key-ups lost without a hold point at the Karabiner virtual HID path.
- [ ] <!-- field-point: l32_memory --> L32 memory: field report: `field_app_health` (`memory_footprint_mb`, `memory_region_1..5`, `lua_heap_mb`) (cce99afbc7, 58961fd2b2, f7faaa0558).
- [ ] <!-- field-point: l42_off_company_network --> L42 off the company network: field report: `field_network` with `pac_download info:unreachable_direct`, `pac_script skip:not_fetched`, `route_lookup pass:selected:direct` (5d93e78e90, 1dfaec8298, ec15345d22, 8fedb505dd).
- [ ] <!-- field-point: l43_karabiner_signature --> L43: field report: `field_toolchain` `karabiner_signature` reads `info strict_only:finder_detritus` (cc172a504d, 58fd867081).
- [ ] <!-- field-point: item_116_toolchain --> 116: field report: `field_toolchain` (timer, Shortcuts, Homebrew, Karabiner signature, Gatekeeper).
- [ ] <!-- field-point: composer_l52 --> Composer (L52): field report: `field_composer` passes after a single re-read.
- [ ] <!-- field-point: keystats_cache --> Keystats cache: field report: `field_storage` `keystats_cache_place` is `caches`.
- [ ] <!-- field-point: lease_117_140 --> Karabiner lease 117/140: field report: `field_lease` `lease_failure_kinds` and `memory_free_percent` (25411ee080, 380ad99aa8); a low free percentage next to PONG/READY kinds confirms starvation.
- [ ] <!-- field-point: lease_deploy_write --> Lease deploy write: field report: `field_lease` `deploy_write_verdict` is `keep`; `shrink` means code to write (make the 743 KB file smaller).
- [ ] <!-- field-point: owned_karabiner_runtime --> Owned Karabiner runtime: field report: `field_owned_runtime`, then on an owned boot `field_owned_start` and `field_owned_pause`; the next run's `field_owned_start` proves close-on-resume. **Reload takeover (field report 2026-12-09, v1.1.3: every reload of a session refused the capture owner):** after installing the build, quit ErgoptiPlus once (the native module of the running process is the old one), reopen it, then reload five times from the menu (and once with `hs -c "hs.reload()"`): each boot logs `Physical capture session started.` and Karabiner is admitted (no `Regenerate skipped`, no error window); a boot may log `The native capture owner is not free yet: the capture of an earlier reload of this process is still ending` and then `acquired after N attempts` with N ≤ 3, never `refused`. `grep -cE "native owner refused|Physical capture not started|capture session was refused" ~/Library/Logs/Ergoptia/Ergoptia_errors_$(date +%F).log` stays 0, and `pgrep -fl -- --installed-physical-source` lists exactly one bridge after the last reload. **App language lists (2026-12-09):** in « Hotstrings › Langues tapées par application », give Safari « English » only, reload: `grep -rn "com.apple.Safari" --include=config.toml ~/.config/ergoptia` shows one quoted key (`"com.apple.Safari" = ["en"]`), the error log has no `typed_languages_apps` outdated line, and removing Safari again removes the key.
- [ ] <!-- field-point: layout_rows --> Layout rows: field report: `field_layout_rows` answers M4 to M6 (91725b18f7, fc5d3a11df, aaf3518af7); a failed `rows_build` or `rows_replace` means the live path needs the design note's in-bundle route.
- [ ] <!-- field-point: apple_shortcuts --> Apple Shortcuts (106) and the actions `run_command`, `open_path`, `run_apple_shortcut`: field report: `field_apple_shortcuts` `field_test_run` (create once a no-op shortcut named `<app display name> Field Test` in Shortcuts).
- [ ] <!-- field-point: pac_unusable --> PAC unusable on a network whose PAC is unreachable: field report: `field_pac_fallback` `direct_worked` for an Ollama pull and the MLX install.
- [ ] <!-- field-point: ollama_real_pac --> Ollama behind a real PAC: field report: `field_ollama_blob_host` and `field_network` (the Debug > Test network chain).
- [ ] <!-- field-point: log_only_20261030 --> Log-only checks of the 2026-10-30 report: field report: `field_slow_lines` `log_shortcuts_still_unregistered` after a rebind retry (else rebinding needs the `hs.keycodes.map` notification), `log_keystats_database_locked` (8084562373), `log_lease_bound_failures` and `log_layout_change_before_baseline` (item 38).

Hands needed:

- [ ] <!-- field-point: bundle_remove --> Remove the Ergopti bundle (LCP-02, 2026-11-19): with the bundle installed in the user scope and one of its layouts selected, Keyboard layout > « 🗑️ Retirer Ergopti (utilisateur) »: its layouts leave the input sources (macOS selects another), `~/Library/Keyboard Layouts` holds no `Ergopti_v*.bundle` nor `.ergopti-remove.*` folder, the success notice shows, and « Installer » puts it back. A system copy is left untouched.
- [ ] <!-- field-point: layout_extension_live --> **Layout extension install and removal without a reload (2026-12-12):** with a layout whose extension brings hotstrings (one not shipped with the app), open the layout manager and install it: the window stays open, Hammerspoon does not reload (no new boot in the log; the log shows `Extension generation applied` and `applied without a reload`), and Hotstrings lists the new extension at once, off; turn one of its groups on and type one of its triggers: it expands at once; a bundled category it binds (if any) types the extension's rules. Uninstall the layout: still no reload, its triggers stop expanding at once, the bundled rules it replaced come back, and the menu no longer lists the extension. Installing an Ergopti layout (pack shipped with the app) changes nothing in the menu. If the log shows `could not be applied live; reloading`, send the log.
- [ ] <!-- field-point: layout_emulation --> Layout emulation (2026-11-06): with French (or ABC) selected as the input source, choose Keyboard layout >
      Layout to emulate > Ergopti➕ and type in TextEdit: letters, Shift, CapsLock, Option levels and the
      circumflex dead key (`^` then `e` gives ê) follow Ergopti➕; Cmd+Z undoes where Ergopti has z; a row switched
      off types French; a hotstring fires on emulated text. Check that a key the French layout makes dead (`^`)
      types its emulated character, that the cleared Option flag does not break an Option chord in Terminal, and
      note the password-field limit (Secure Event Input: the system layout types). Then bind a Shortcuts-menu slot
      to Ctrl+Z: under the emulation it runs from the key that types « z » in Ergopti➕, not from the French Z key
      (the Carbon `hs.hotkey` slot sees the rewritten key code; Linux ILX-001, input/layout follow-up report).
      With Neo 2 emulated (2026-11-20), right Option holds Mod4, also with a user tap-hold or remap on right Option.
      With Neo 2 emulated, the Karabiner integration on and Caps Lock's tap and hold set to none (2026-12-09,
      `caps_lock_level_rule`): Caps Lock held types the Mod3 level in TextEdit (`!` on Neo's y, `?` on its h,
      Mod3+Mod4 with right Option too), and neither the Caps Lock lock nor its light changes on a tap or a hold;
      the deployed `karabiner.json` carries the « Caps Lock holds its custom modifier » rule and EventViewer shows
      keypad = for Caps Lock while no application receives a `=`. A tap or hold assigned to Caps Lock wins (the
      rule is gone and the tap-hold works as before), and Tap-Holds switched off brings the level back. CapsWord:
      right Option + Caps Lock still turns it on (light on), Caps Lock ends it, and Caps Lock then holds Mod3
      again. Choosing another layout, a listed game in front, a pause, or turning the integration off gives
      Caps Lock back to macOS's lock (`platform_reason.caps_lock_level_needs_karabiner_on_macos`).
      « Disposition des raccourcis » (2026-12-24), on AZERTY then on QWERTY, Ergopti emulated: Cmd+C,
      V, X, Z and Ctrl+A are on the keys of that keyboard, Cmd+Shift+4 is unchanged; the keys type Ergopti;
      « Cette disposition » gives its own shortcuts back.
- [ ] <!-- field-point: hotstrings_asa --> Hotstrings (asa): the carrier types the whole `ASA` while the trigger's `a` is held (`test_text_carrier_avoids_held_key`); on the Mac: field report: `field_log_signals` `log_held_key_moves` after a person types `asa` + Space fast twenty times, also holding `a`, and `hotstring_roundtrip`; ordinary hotstrings in Edge, VS Code and a terminal stay hands.
- [ ] <!-- field-point: omlx_8181 --> oMLX on port 8181: field report: `field_local_servers` names it in API mode (`server_<id>` `up:...`), with no `ps` deadlock.
- [ ] <!-- field-point: l46_gestures --> L46 with no explicit `[gestures.sensitivities]` swipe_3 value (6d3aa65273): field report: `field_gesture_frames`, and `field_log_signals` `log_capture_stamp_errors` (no `has no capture timestamp` ERROR after a reload) and `log_three_finger_rejections` (`<n>:<gate>`). The swipes themselves (minutes of two-finger scrolls switch no tab; deliberate vertical three-finger swipes — slow, flick, staggered, after a scroll, finger resting, ten half a second apart — each switch exactly one tab, past 29 units two) stay hands.
- [ ] <!-- field-point: ctrl_capslock --> Ctrl+Caps Lock: field report: `field_capslock_chord` (`never_delivered` drops the slot's macOS recommendation with a reason, ea02cf7000), after a person types it once during the session.
- [ ] <!-- field-point: dropped_letters --> Dropped letters: field report: `field_lease` `swallowed_keys` and `key_accounting` after a day of typing in Safari, TextEdit, Terminal, VS Code and an Electron app; Debug > Report a bug right when a letter disappears. One byte too many in both typed steps is still unexplained (`key_accounting` `seen_12_of_4` and `mismatch_5_chars`, `hotstring_roundtrip` `mismatch_14_bytes`, with the user's own Karabiner-Elements running): read `key_down_classes` (`self_12_4` means each selftest key was delivered three times; `owned_<n>` means the driver's own output was counted) and `field_text_shape` / `hotstring_text_shape` (`prefix_1:suffix_12` means a leftover trigger byte; `suffix_0` means a doubled terminator), then fix the mechanism they name.
- [ ] <!-- field-point: production_profile --> Production profile: field report: `field_boot_cost`, `field_idle_cost` and `field_slow_lines` after a working day, plus three cold starts and one after a login (`Boot complete in`, `Boot CPU`). `field_idle_cost` under 3 %: the ignored-window refresh (`utils.lua` `schedule_ignored_win_refresh`) gone or rare from its timers, `idle_window_probes` near the TTL's 6 per 30 s and `idle_window_wakers` without `title` (`retitle:N` counts the title changes answered without a probe); a share still over 3 % names its owner in `idle_window_wakers` or `idle_other_cpu_ms`.
- [ ] <!-- field-point: refused_taps_rollbacks --> Event taps refused, personal hotstring reload rolled back, MLX POST routes 404 after a repair, screenshot without an image: field report: `field_event_taps`, `field_permissions` (`accessibility`) and `field_log_signals` `log_start_rollbacks` on the next occurrence.
- [ ] <!-- field-point: window_toggles --> Ten window-toggle actions bound to shortcuts: open, raise when covered and close when focused are `test_window_toggle` (all ten pages); on the Mac: field report: `field_log_signals` `log_window_toggle_errors` after `open_model_browser` right after a reload and with the AI off, and a person checks restore when minimized.
- [ ] <!-- field-point: menus --> Menus: Clear and Restore per category and global; Shortcuts group restore and clear; tap delay row and « Use
      global delay (…) »; tap and hold pickers; « Combinaisons de touches »; row order unchanged (PAR-76 R18);
      « Retirer les anciennes règles » on an upgrade (43); Login Items show one Ergopti (24).
- [ ] <!-- field-point: typing_burst_widget --> Typing-speed widget bursts (TWD-2, 2026-11-16): with the widget on,
      type a sentence in TextEdit: it shows; an arrow, F5, Cmd+C, Ctrl alone, Cmd alone, a click, a one-pixel
      pointer move or a trackpad scroll hides it at once; Shift and both Option keys (alone, held, together),
      Backspace, Return and Tab keep it; an Option-level character counts as typed text.
- [ ] <!-- field-point: typing --> Typing: chained expansions, magic key on ISO and ANSI, undo by Backspace, password field, ignored app, no
      wrong erase count (PAR-76 R26); tap-hold rolls; Right Option + Return/Delete/Backspace/Escape; Backspace word
      start (Terminal, TextEdit, Safari Cmd+L); CapsWord canceled by the pointer (44).
- [ ] <!-- field-point: ai_real_model --> AI with a real local model: request floor, explicit shortcut never held, variants, replace in flight, debounce
      "never", live mode; AI off disarms keys and agent actions (PAR-65); tooltip near edges on two displays (111).
- [ ] <!-- field-point: network_updates --> Network and updates: Debug > Test network on the office network and at home, an `http://` company PAC
      (Issue #101 fixes); release notes pane in light and dark (PAR-52); a Sparkle update; Homebrew live upgrade;
      MLX behind a proxy (119/130/136, code 74).
- [ ] <!-- field-point: pages_light_dark --> Pages in light and dark (PAR-81); onboarding wizard (7); App Cloner errors (4550befb08); trackpad gestures
      (126), Diagnostics focus (122), shared export (123); reload menu clicks held and replayed; quit while busy ends
      both processes in 10 s.
- [ ] <!-- field-point: issue_100_99 --> Issue #100 (2353a72eed, 25411ee080, e57f4cce77): with Ollama.app and a PAC proxy, enabling the AI downloads
      the model; the menu held open causes no lease timeout. Issue #99: `memory_pressure` during lease errors, which
      login item starts a second Hammerspoon, declining the download opens no error window.
- [ ] <!-- field-point: installed_app --> Installed app: guardian registration and retirement on both architectures (13/35), VS Code bridge retirement
      (127), 120 provider menu, issue 94 (tap-hold refusal, symbol-wrap clipboard).
- [ ] <!-- field-point: app_cloner --> App Cloner (81b3cda6a8): on a Mac without the Command Line Tools, Apps > App Cloner offers the install and
      "Install" finishes with no Xcode prompt; clone one app and one PWA, both launch; the PWA launcher shows
      `exec "$CLONE_PYTHON"` on the versionless link; double-clicking App Cloner in Finder shows the localized refusal.
- [ ] <!-- field-point: vhid_offer --> VirtualHIDDevice offer (3ebab93a17): on a Mac whose active driver is older than 8.5.0, Tap-holds > update row,
      admin prompt, installer, forceActivate; the report names the new version and the remap reloads; canceling the
      prompt reports `cancelled` and changes nothing.
- [ ] <!-- field-point: predictions_stop --> Predictions stop on activity: the cancellations (pointer, scroll, gestures, a key the tooltip did not consume) and Tab, Shift+Tab, arrows and digits acting on it are `test_mouse_tap_pointer_activity`, `test_prediction_cancelled_by_user_activity` and `test_llm_tooltip_chords_consumed`; on the Mac: field report: `field_log_signals` `log_prediction_activity_cancels` (one `User activity (mouseMoved)` per cancellation, at DEBUG). A person still checks Cmd+Tab, a click in another app, F5 and that mouseMoved in the keymap mouse tap adds no visible pointer lag.
- [ ] <!-- field-point: config_nfd_paths --> Configuration paths in NFD and NFC: put `config.toml` and a personal
      hotstring file in a folder named `Données` once typed composed (NFC) and once created by Finder (decomposed,
      NFD), point `paths.toml` at it: the driver reads, saves and reloads both, the menu names the folder as typed, and
      no « file not found » or duplicate backup appears.
- [ ] <!-- field-point: native_ui_receiving --> Runtime, editor and diagnostics receiving
      ([native UI audit](docs/audits/platform-parity/2026-11-05-native-ui/report.md)): in Ergopti Studio and the
      diagnostics page, make a save fail (read-only `config.toml`), reload the driver while a window is open, and close
      a window during a save: each refusal is told once, nothing is half written, no timer or window outlives its owner
      (log lines name the cleanup).
- [ ] <!-- field-point: input_policies --> Input policies: native one-shot Shift (modifier-map, dead-key and IME
      handling of the captured key) and CapsWord key/control payload receiving.
- [ ] <!-- field-point: reading_windows --> Reading font and spacing (field report of 2026-11-24): leave the typing
      dashboard open and choose Configuration > « Police des fenêtres » OpenDyslexic: the open dashboard turns to
      it at once, its title reads as a word (no « M é t r i q u e s ») and its toolbar keeps its rows;
      « Espacement du texte des fenêtres » « Aéré » spreads lines, letters and words at once; « Par défaut » for
      both gives the dashboard back. Configuration > setup wizard: its first screen offers both lists above the
      languages, a choice there restyles the wizard at once and ticks the same menu row. The menu itself keeps the
      system font (native menus cannot take a bundled font).
- [ ] <!-- field-point: pause_ends_capsword --> A pause ends CapsWord (worker P, 2026-11-14): switch CapsWord on, then pause Ergopti: CapsLock goes off at once and stays off through the pause (`watchers.end_capsword_for_pause`, `test_pause_ends_capsword`); a CapsLock set by hand before the pause stays on.
- [ ] <!-- field-point: local_server_rows_paused --> Local server rows while paused (EDD-1, `edd1-local-server-rows`):
      with LM Studio or oMLX running and listed in the model selector page, pause Ergoptia: the server's models stay
      listed; choose one, then set its address and its key in their dialogs: each is saved at once (the API backend is
      selected), and nothing that predicts runs until the resume. « Search for local servers again » shows the paused
      notification once and probes nothing: no « probed » log line while paused, « Local server discovery paused » at
      the pause. Resume: the log says « Local server discovery resumed », the servers are searched again and the choice
      is served.
- [ ] <!-- field-point: layout_editor_window --> Ergopti Studio window: « Create or edit a layout… », the layout
      manager's « Layout editor » and the top-level « 🎨 Ergopti Studio… » row (right after « Keyboard layout ») open
      one window titled exactly « Ergopti Studio »; a second request brings it to the front with its unsaved work;
      « Close » closes it. Tabs: « Comparer » shows the layout ranking for a built-in corpus within a second, an
      imported layout is still listed after closing and reopening the window, and « Analyse my typing » then selects
      « My typing ». Autosave: in « Éditer », « + » opens a second layout in its own tab; edit both, kill the driver
      (or close the window), reopen the Studio: both tabs and their unsaved edits are back, from
      `layout_sources/studio_workspace.json`; « Export all » writes `ergopti-studio-layouts.zip` to the Downloads
      folder and « Import » of that file reopens every layout. Formats: « Open » shows the native open panel
      (`source_pick`), lists .json, .klc and .kbe files, opens a KLAnext JSON (packages/layout/layouts/catalog/platforms/web/kla_iso) and a UTF-16
      .klc, and refuses a KbdEdit .kbe with the « KbdEdit encrypts » message. Downloads: the XKB and KLC (built by the
      host's Lua), DLL, macOS bundle, « KLA / KLAnext JSON » and « Kalamine TOML » downloads land in the Downloads
      folder, a second download of the same file is named « name (2).ext », and the XKB archive installs with the user
      layout installer. Navigation layer: the Tap-Holds menu's « Edit the navigation layer… » row and a gesture bound
      to « Navigation layer » open the Studio on its « nav » layer, holding the current layer key, with the user's
      layers.toml bindings; « Apply the navigation layer » then changes the layer live, and layers.toml starts with
      « # source: » and « # body-fnv1a32: ».
      Optimizer: the « Optimiser » tab opens the optimizer; after « Analyse my typing », « My typing » is its chosen
      corpus; « Optimize » with 10 s runs to « Done » with a score, the window staying usable while it runs on the page;
      « Open in the editor » opens the result in a new tab of « Éditer » and « Compare with other layouts » adds it in «
      Comparer »; its choices are back after closing and reopening the window. « Ma frappe » at once (2026-11-21):
      open the Studio once and wait for « Ma frappe » (`studio_ngrams.json` appears beside `db.sqlite` in the
      keystats cache folder), reload Hammerspoon, type a few words, reopen the Studio: « Ma frappe » is the chosen
      corpus within a second (the saved read), then its counts change a little when the fresh read lands, without
      changing a corpus picked meanwhile; note how long the menu bar stays busy on a large store. After the
      dashboard's « Purge » or cache reset, the next Studio open shows no saved read. Measure (moved from TODO.md,
      2026-12-09): the first open after a restart still reads the whole store on the main thread, after the saved
      read is shown (the same SQL took 0.75 s warm and 4.5 s with a cold page cache on a 1.1 GB Windows image); time
      that freeze on the largest store at hand, warm and after a reboot. Past about one second, open an issue to
      move the read off the main thread (`hs.task` over the shared Lua projection).
      « Partir de » (2026-12-25): save two layouts, choose « Nouvelle »: both are first in the list, « Ouvrir cette
      disposition » opens one under its own name and saving updates that file, not a copy.
- [ ] <!-- field-point: one_shot_modifiers --> One-shot modifiers (worker A, 2026-11-13): the sticky delay row accepts 0 and shows « no time limit », the
      one-shot Shift and a gesture-armed `sticky_*` then never auto-cancel; a Karabiner tap-hold key set to tap
      `sticky_altgr` and hold Option types one Option-level character after a tap.
- [ ] <!-- field-point: shortcut_key_carriage --> Native carriage of `shortcut_key`: the exported .keylayout
      carries the shortcut key on its Command and Control levels, and with the layout installed, Command plus that key
      sends the shortcut key.
- [ ] <!-- field-point: issue_106_runtime_admission --> Issue #106, owned Karabiner runtime not admitted
      (f71d6eb884, 84090226ab): rules stay fail-closed on an affected Mac (Clem, dev.166, macOS 27.3; the maintainer's
      Mac too); the helper leaf is not the cause. On v1.0.10-dev.175 or later (latest runtime ergopti.6), collect the
      `remap.runtime_owner` lines (« unavailable: <reason> ») and `launcher.log` « owned runtime install: refused (…) »;
      the installer helper refusal names its cause (`helper_signature_invalid`, `helper_signature`,
      `helper_code_hashes`).
- [ ] <!-- field-point: recovery_scenarios --> Recovery audit scenarios on an isolated Mac
      ([recovery audit](docs/audits/platform-parity/2026-11-04-recovery/report.md)): Darwin migration, permission and
      rename contracts, selected-profile restart adoption and Versions ARMED/refused-exit reconciliation.
- [ ] <!-- field-point: flow_scenarios --> Flow receiving scenarios on an isolated Mac
      ([flow review](docs/audits/platform-parity/2026-11-04-flows/report.md)): every macOS receiving scenario the flow
      report names (native focus, selection, keyring, application and device qualification).
- [ ] <!-- field-point: deep_device_scenarios --> Native acceptance, device and provider scenarios
      ([18-scope review](docs/audits/platform-parity/2026-11-04-deep/report.md)): the unexecuted Mac device and
      provider scenarios of each module coverage register.
- [ ] <!-- field-point: karabiner_layout_actions --> Karabiner layout actions, which half is slow
      (`test_actions_not_rebuilt_per_layout`): in the next field report, the phase lines
      `karabiner.layout_actions.keyboard_form` (the registry snapshot) and `karabiner.layout_actions.key_codes` (the
      548 `hs.keycodes.map` lookups) and the slow-callback attributions name the half of the 230 ms cold phase to
      reduce.
- [ ] <!-- field-point: one_folder_name --> App-named folders (1.2.1, maintainer decision 2026-12-16)
      ([rules](apps/ergoptia/src/common/core/fs/data/paths/app_dirs.toml)): after the first launch of 1.2.1,
      `~/Library/Application Support/Ergoptia/` holds `paths.toml` and `RemapRuntime/`, `~/Library/Logs/Ergoptia/` the
      logs, `~/.config/ergoptia/` the configuration (or the custom `ConfigDirPath`, untouched), and the `Ergopti`,
      `ErgoptiPlus` and `ergopti_plus` folders of Application Support, Logs, Caches and `~/.config` are gone (a clash
      is under `Ergoptia/before-folder-migration/`); a custom `LogsDirPath` ending in `Ergopti` is used as it is. With
      an old folder locked (`chflags uchg` on one entry), the start stops with a dialog naming both folders; undo it
      and launch again.
- [ ] <!-- field-point: accessibility_voiceover --> **Accessibility with VoiceOver** ([audit](docs/audits/accessibility/README.md)): CI now covers the web windows (VoiceOver in `accessibility.yml`) and the update panel's tree and Full Keyboard Access walk (`UpdatePromptAccessibilityTests.swift`); this check keeps the menu-bar item and the running driver's announcements. 1. The menu-bar item
      (VO+M then the extras): VO says « Ergoptia », and « Ergoptia (en pause) » once paused (its tooltip, set
      since the third pass); the first menu row (the canvas pill) is read by its text, « Ergoptia » or
      « Ergopti+ ⏸ » (its tooltip); every row runs from the keyboard. 2. Studio, metrics, hotstring settings, onboarding and the
      update panel: VO reads the window title, the focus starts in the page, Tab and VO keys walk every control;
      VO announces each new step of the update panel (its names, buttons and Full Keyboard Access walk are
      the XCTest's). The web windows' live regions are this check's alone: CI's VoiceOver walk hears VoiceOver's
      last phrase, which never holds a live-region announcement, so it reports them as not measured. VO says,
      with no focus move, the download window's progress and failure, the configuration cleanup's result, the
      metrics banners (« Rebuilding statistics… », « Update failed… ») and the hotstring editor's « 1 selected ». 3. With VoiceOver on and VoiceOver Utility > General > « Allow VoiceOver to be controlled with
      AppleScript » checked: a hotstring preview and an AI prediction are spoken once each in VO's voice (the
      struck-through alternatives are not), nothing is spoken with VoiceOver off, and with the box unchecked a
      single warning reaches the log. 4. Same VoiceOver set-up: the mouse spotlight shortcut (and a screen
      teleport) says « Pointeur de la souris mis en évidence » once per press; toggling keep-awake says its on
      and off banners once each; with the WPM widget on, a typing burst says its last speed (« 72 MPM ») once
      when the widget hides, nothing while typing; with VoiceOver off none of them speaks. 5. System Settings > Accessibility > Display: with Increase contrast or Reduce transparency on, the
      hotstring and AI previews are opaque within a second; note what else should follow Reduce motion.
- [ ] <!-- field-point: owned_runtime_wp9 --> Owned Karabiner runtime, the WP9 pass
      ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md),
      [acceptance pass](apps/ergoptia/docs/tooling/owned-karabiner-runtime.md)): its checklist on a physical Mac, on the CI-signed dev
      build (never the ad hoc developer app), once a signed dev build is authorized; the shared-mode deletion follows
      it.
- [ ] <!-- field-point: migrations_registry_parse --> Boot cost of `migrations.toml`
      ([report](docs/audits/performance/linux/2026_11_11/report.md)): with the typed registry cache
      (`settings/engine/registry_cache.lua`, 2026-11-21), the log's « Registry parse cache miss » line on the
      first boot after an update and « hit, validated in N ms » on the next; the hit, native hashing included,
      against the miss (10.9 KB, 2.3-2.5 ms of decode and validation under lua5.4 on WSL).
- [ ] <!-- field-point: hotstrings_boot_publication --> Hotstrings category boot publication and
      obsolete-leaf setters on an installed driver (no hosted row types into them).
- [ ] <!-- field-point: autocorrection_sections --> Common autocorrection sections and dynamic hotstrings: with
      one common section chosen at a time (`[hotstrings.groups]`, `[hotstrings.modules.autocorrection]`), typing
      `chatgpt adn adaboost` gives only ChatGPT with names, only ADN with abbreviations and only AdaBoost with
      technical terms, as the Linux daemon E2E (`AUTOCORRECT_SCENARIOS`) does; and the dynamic hotstrings on a real
      machine.
- [ ] <!-- field-point: delimiter_transactions --> Native delimiter transactions: typing into an installed
      driver.
- [ ] <!-- field-point: agent_composed_menu --> AI Agent submenu: an installed driver shows its composed menu,
      with the provider published before model loading.
- [ ] <!-- field-point: backspace_restore --> Backspace restore after an expansion (hotstrings.backspace_restore_enabled,
      hotstrings.backspace_restore_window_ms, default on and 500 ms), in TextEdit and a browser field: 1. `td★` then
      Backspace at once gives `td`, not `td★`; `po★` (→ `poo`) then Backspace gives `po`. 2. `adn` then Space (→
      `ADN `) then Backspace at once gives `adn ` with its Space, the caret after it; the same with `,` and Enter.
      3. Backspace within 500 ms undoes; wait about one second and Backspace deletes the last character only; with
      the 2000 ms preset a one-second wait still undoes. 4. Another key between the expansion and the Backspace: a
      plain Backspace. 5. Option off in the Hotstrings parameters menu: Backspace never undoes; the free entry
      refuses 10 ms with an alert naming 50 to 10000.
- [ ] <!-- field-point: magic_key_space --> Space after ★ (hotstrings.magic_key_space_enabled, off by default,
      Hotstrings > Parameters), in TextEdit, a browser field and a chat: 1. `fb★` gives `Facebook` and a space; a comma
      right after gives `Facebook,`; Space right after adds none. 2. Backspace right after removes the space alone, a
      second one at once gives `fb` back. 3. Return right after sends or ends the line without the space, once.
      4. `po★` gives `poo` with no space; nothing in Terminal. 5. Off: `Facebook`, no space.
- [ ] <!-- field-point: typed_sums --> Result after « = » (hotstrings.typed_sums, offered by default,
      Hotstrings > Parameters), in TextEdit, a browser field and a chat: 1. After `12 + 30 =` the bubble shows `42` and
      VoiceOver says it; Tab gives `12 + 30 = 42`; `10/4=` shows `2,5` (typography French) or `2.5` (English),
      `Prix : 19,99 × 3 =` shows `59,97`, `sqrt(16)=` shows `4`. 2. Backspace right after gives `12 + 30 =` back.
      3. Any other key lets it go, and Tab is then an ordinary Tab. 4. `1.2.3 + 1 =` and `f(2)+3 =` show nothing;
      nothing in a password field. 5. « Write it by itself »: the result comes without Tab. 6. Off: nothing.
- [ ] <!-- field-point: quick_units --> Unit conversion after « = » (hotstrings.quick_units, offered by default,
      Hotstrings > Parameters > Quick answers), typography French, in TextEdit and a browser field: after
      `10 km en miles =` the bubble shows `6,21371 mi`, VoiceOver says it and Tab writes it; `en miles, 10 km ça fait =`
      gives the same; `1 gallon en litres =` shows `3,78541 L (US)` and Tab writes it without `(US)`; Backspace right
      after takes the answer back; `je pars dans 10 km =` shows nothing; nothing in a password field. The sums off and
      this row on: `12 + 30 =` shows nothing, the conversion still answers. « Write it by itself »: the answer comes
      without Tab. Off: nothing. The setting is kept after a restart.
- [ ] <!-- field-point: quick_currencies --> Currency conversion after « = » (hotstrings.quick_currencies, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in TextEdit and a browser field:
      after `25 USD en EUR =` the bubble shows an amount with two decimals and « (USD, ECB » with the day of the rates,
      VoiceOver says it and Tab writes the amount and `EUR` alone; `en euros, 25 $ ça fait =` gives the same; `10k yens en
      euros =` counts ten thousand yens; `100 € de courses =` shows nothing; nothing in a password field. With the network
      off the answer is the same. Off: nothing, and the units still answer. The setting is kept after a restart.
- [ ] <!-- field-point: quick_rates_daily --> Exchange rates of the day (hotstrings.quick_rates_daily, off at first). In the Hotstrings parameters,
      turn on the daily update of the rates, wait two minutes with a network, then type `25 USD en EUR =`: the day shown
      must be the last working day of the European Central Bank, and stay the same after a restart without a network. The
      log must hold one question in the day, and none once the switch is off.
- [ ] <!-- field-point: quick_times --> Time elsewhere after « = » (hotstrings.quick_times, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in TextEdit and a browser field:
      after `heure New York =` the bubble shows the hour there and « New York, États-Unis », VoiceOver says it and Tab writes
      the hour alone; it is the one a world clock shows. `15 h Paris à New York =` gives `09:00`, `23:30 Paris Tokyo =`
      an hour with « (demain) », `15 h à New York =` the hour here; `rendez-vous à 15 h =` shows nothing; nothing in a
      password field. Off: nothing, and the units still answer. The setting is kept after a restart.
- [ ] <!-- field-point: quick_dates --> Dates after « = » (hotstrings.quick_dates, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in TextEdit and a browser field:
      after `dans 3 semaines =` the bubble shows the day in full, VoiceOver says it and Tab writes it; it is the one a
      calendar shows. `25/12 - aujourd'hui =` gives the days left and « today → 25 décembre » with their years,
      `lundi prochain =` the next Monday, `numéro de semaine =` the week of a calendar; `rendez-vous dans 3 semaines =`
      and `réunion lundi =` show nothing; nothing in a password field. Off: nothing, and the sums still answer. The
      setting is kept after a restart.
- [ ] <!-- field-point: quick_numbers --> Numbers after « = » (hotstrings.quick_numbers, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in TextEdit and a browser field:
      after `255 en hexa =` the bubble shows « 0xFF », VoiceOver says it and Tab writes it. `100 HT en TTC =` gives 120
      with « 20 %, France », `84 € pour 3 personnes =` « 28 € » with « 84 / 3 », `2d6 =` another sum when it is
      asked again; `3 personnes =` and `TVA 20 % =` show nothing; nothing in a password field. Off: nothing, and
      the sums still answer. The setting is kept after a restart.
- [ ] <!-- field-point: tray_icon_missing --> Missing menu-bar logo (TRAY-05, 2026-11-21): in a copy of the app, move
      `img/logo/logo_simple_disabled.png` away and start it: running, the usual logo; pause: the item shows « ⚠︎ »
      instead of the logo, VoiceOver reads « Ergoptia (paused, icon file missing, reinstall Ergoptia) » in the
      configured language, and the log holds one error naming the file, not one per pause; resume: the logo comes
      back. Put the file back.
- [ ] <!-- field-point: preview_announcements --> Screen-reader switch of the previews (2026-11-21): with
      VoiceOver on, Hotstrings > Preview bubbles > « Read previews to the screen reader » ticked by default: a
      preview and a finished AI prediction are said; uncheck it: both still draw and nothing is said; check it again:
      said again, without a restart.
- [ ] <!-- field-point: app_metadata --> Finder metadata (2026-11-24): select a release ErgoptiPlus.app in Finder
      and press Space, then Get Info (Cmd+I): both show « Copyright © 2024–<year of the build> Adrien MOYAUX. MIT
      License. » under the version; in /Applications, View > Use Groups > Application Category files it under
      Utilities. `plutil -p
      ErgoptiPlus.app/Contents/Frameworks/Hammerspoon.app/Contents/Info.plist | grep Copyright` names the same
      notice followed by Hammerspoon's own. `codesign --verify --deep --strict ErgoptiPlus.app` still passes.
- [ ] <!-- field-point: bug_report_link --> **Report a bug and Suggest a feature (2026-11-24):** the diagnostics
      window's « Report a bug » opens the bug form with Driver « macOS » chosen in its dropdown, above Operating
      system, and a Diagnostics field in readable English lines (Warnings and errors first, then the checks, the
      permissions and, last, the « Settings that differ from the defaults », no table and no `healthcheck.` key);
      Cmd+V into the required Full report field pastes the complete report. Debug > Suggest a feature: the form reads
      the running version, not `unknown`, and Driver « macOS »; only the title and « Your proposal » are required.
      Whether GitHub selects a dropdown option from the link was not checked live: if Driver stays empty, report it.
- [ ] <!-- field-point: field_report_window --> **Field report progress window (2026-11-24):** Debug > « Lancer le
      field report (tous les tests) » opens the « Field report » window at once: each step reads waiting, then
      running, then its verdict (VoiceOver says each change without moving the focus), the steps not run here read
      « not run here » with their reason. At the end: the verdict, the counts and « Saved in: » the results folder;
      « Show in Finder » opens that folder, « Copy report » puts the complete report on the clipboard, « Create a
      GitHub issue » opens the bug form with the version, Driver « macOS » and the `check=field_report` line, and
      Cmd+V into Full report pastes the complete report. Run it again and click « Stop the run »: the log says
      « cancelled by the person » and the report is interrupted. Every step, and every step not run here, reads as
      a sentence (« Mesurer le temps de démarrage »…), never an id such as `field_boot_cost`, and the states read
      « réussi », « échoué », « ignoré », « non lancé ici ». The window follows the Configuration menu's reading font
      and light or dark appearance.
- [ ] <!-- field-point: field_report_window_stays --> **Field report window stays visible (2026-12-09):** start the
      field report, then click another application's window during the run: the field report window comes back in
      front at the next step (except while « Ergopti field report : test de frappe automatique » types). During the
      run click « Fermer »: a dialog asks whether to stop the field report, « Continuer » is the default (Return)
      and keeps the run and the window; answer « Arrêter le field report »: the run ends interrupted. Run it again,
      close the window with its close box, answer « Continuer »: the window opens again with the past steps and
      the run goes on. The typing steps' small window says what Ergopti types, counts « Se ferme toute seule dans
      N s au plus » down and « Passer ce test » ends the step as skipped. If `hotstring_roundtrip` fails, its
      report names `selftest_gate` (why the keymap refused the test keys, or « acceptées ») and `field_empty` when
      the field stayed empty: send that step's lines.
- [ ] <!-- field-point: field_report_interrupted_notice --> **Interrupted field report told at the next start
      (2026-12-09):** start the field report and, during a step, quit Ergopti from the menu (or Hammerspoon's
      « Reload Config »). At the next start a « Field report interrompu » window names the step it stopped at
      (« test N sur M »), the cause (rechargé, quitté, or « plantage ou arrêt forcé ») and the folder of the partial
      report; « Afficher dans le Finder » opens it (`~/Library/Application Support/Ergoptia/field-run/results/app-…`).
      Restart once more: the window does not come back.
- [ ] <!-- field-point: capture_owner_two_reloads --> **Karabiner admitted after two reloads (b387d80db6, 2026-12-08):**
      with the owned runtime installed, reload Hammerspoon twice in a row from the menu: after each reload the «
      Tap-Holds » title turns 🟢 within 30 s, a tap-hold key acts, and the day's log holds no « the native owner refused
      to be acquired » and no `clock_start_refused`; field report: an `--installed` run's `owned_install_reload` then
      `field_owned_start`.
- [ ] <!-- field-point: keystats_single_start --> **Keystats started once (85cad81077, 2026-12-08):** with Metrics ON,
      have a save refused (an invalid value in a settings prompt), then reload and toggle Metrics OFF at once: the day's
      log holds no « M.start() called while already running », and with Metrics OFF no keystats start follows the
      reload.
- [ ] <!-- field-point: dictionary_switches_save --> **« Dictionnaire » switches saved (1ce7538f19, 2026-12-08):** in
      the « Dictionnaire » tray group choose the typed correction, then tick the completion switch: each stays chosen
      after a reload, `config.toml` holds `dictionary.correct = "auto"` and `dictionary.completion = true` as dotted
      lines beside `dictionary.languages` under `[hotstrings]`, and no save is refused with « ambiguous TOML keys ».
- [ ] <!-- field-point: thumb_one_shot_shift --> **Thumb one-shot Shift after a pause (afc00662af, 2026-12-07):** with
      the thumb key set to the one-shot Shift, tap it, wait 1 s, type « ab » in TextEdit: « Ab » (the Fn flag of
      Karabiner's F20 no longer hides the tag); field report: `guided_lalt_one_shot` taps the same one-shot through Left
      Command.
- [ ] <!-- field-point: encryptor_libressl --> **Encryptor on the system LibreSSL (7038d09b44, 2026-12-07; its
      compiled script comes from the build since 2026-12-24):** encrypt a file with the Encryptor, decrypt it with the right password: the
      destination matches the source; decrypt with a wrong password: the refusal names the password and the destination
      stays byte for byte; a file of the former format decrypts but never replaces an existing file.
- [ ] <!-- field-point: mtplx_install --> **MTPLX runtime (cf6cedf9cc, 2026-12-07):** on an Apple silicon Mac with macOS
      14+, the AI model page shows the MTPLX group; « Install MTPLX » installs it into its own venv, a download pulls an
      MTP pack into Ergopti's folder, and selecting a row starts the server on a port of 3470-3479 and predictions come
      from it; choosing another model, reloading or quitting stops it.
- [ ] <!-- field-point: ai_runtime_benchmark --> **AI runtimes benchmark (9c8a1aeb5d, 2026-12-07):** Debug › Tests › «
      Benchmark the AI runtimes »: the consent dialog lists each pair this Mac runs and why the others cannot, the
      banner shows the progress, a click stops it after the request in flight, and the end dialog opens `report.md`
      under `<logs>/ai-benchmark/` with the MTPLX verdict.
- [ ] <!-- field-point: words_before_sending --> **The last word corrected before it is sent (words-computers-menus,
      2026-12-30):** Hotstrings › Dictionary: correction « automatic », « before sending » on, the words of the
      language downloaded. (1) In Notes, Word, Safari and a chat (Messages or Discord), type `je sius` then Enter: the
      line sent or left reads « je suis », once, with no letter lost. (2) The same with Tab in a form and with
      Cmd+Return in the chat. (3) After Enter in a text editor, Backspace at once: `sius` is back, and Enter is not
      typed again. (4) In a password field, in Terminal and in a code editor: Enter leaves the text as typed. (5) «
      Before sending » off: Enter corrects nothing. (6) Type fast for a minute with Enter often: no wait is felt
      before the line breaks. (7) « Learn my words » off: a new word typed three times is not offered. (8) A new configuration, on a published
      version, touching no setting: the menu says the words are coming, then `je sius ` is corrected alone in the
      languages of the system settings, which « Languages of this computer » names; MacVim is left alone. With the network
      off at first, nothing is said and the words come once it is back.
- [ ] <!-- field-point: typography_while_typing --> **Typography while typing (2026-12-22):** (1) Hotstrings ›
      « Typographie »: switch it on. In TextEdit (its own smart quotes off), Pages and Safari, type `L'important,
      c'est le "détail"... Non ?`: it reads « L’important, c’est le « détail »… Non ? », with no-break spaces (the
      line never breaks before the ? or after the «). (2) Type `l'` then Backspace at once: `l'` comes back straight
      and `eau` after it stays straight. (3) Type fast for a minute: no letter is lost or swapped around a converted
      sign. (4) `12:30`, `https://example.org`, ` :)` and a password field keep what is typed. (5) In Terminal, VS
      Code and a screen sharing window: nothing converts. (6) Wait five seconds inside an open quotation, then close
      it: it closes with ` »`.
- [ ] <!-- field-point: dictionary_layer --> **Dictionary correction and completion (4a27909e2e, 2026-12-07):** with
      both « Dictionnaire » switches on, a misspelt French word is corrected at Space and one Backspace undoes it;
      nothing is corrected after an apostrophe, Enter or Tab, in a password field, a terminal, a code editor or an
      application of the off list; a completion is offered with no hotstring preview or AI prediction shown and Tab
      accepts it, the AI off.
- [ ] <!-- field-point: engine_menu_bar_hammer --> **No hammer in the menu bar (b3c3708a80, 2026-11-23):** after a start
      and a reload, the menu bar shows only ErgoptiPlus' icon, never Hammerspoon's hammer, and the Dock shows no
      Hammerspoon icon.
- [ ] <!-- field-point: app_icon_quick_look --> **Rounded app icon (b4fe070880, 2026-11-23):** in Finder and Quick Look
      on macOS 26, ErgoptiPlus.app shows its icon in macOS's own rounded shape, not shrunk onto a white rounded plate;
      on macOS 11-15 it renders the same.
- [ ] <!-- field-point: boot_without_accessibility --> **The app without the Accessibility permission (2026-12-23):** (1)
      withdraw the permission and start Ergoptia: the full menu is there, its first row offers the steps, Hotstrings,
      Shortcuts, Gestures and Metrics carry the yellow dot and say they wait; keep-awake, a tap-hold, the AI model page and
      the windows work; a Ctrl tap-hold opens no context menu and the navigation layer types nothing in a text field. (2)
      Grant it: within two seconds hotstrings, shortcuts and gestures work, with no restart. (3) Remove it while typing:
      the keyboard and the mouse never freeze, a notice names the permission, the rows wait again; grant it again. (4) The
      same from v1.2.0 updated in place, whose grant macOS drops: every switch keeps its saved value.
- [ ] <!-- field-point: accessibility_guidance_app --> **Accessibility guidance names ErgoptiPlus.app (aa02ca84ba,
      2026-11-23):** with Accessibility withdrawn, start Ergopti: the wait shows the steps (open the pane, +,
      Cmd+Shift+G to the path of ErgoptiPlus.app, Open, the switch on), says the driver starts by itself, and once the
      switch is on the waiting features start with no reload.
- [ ] <!-- field-point: tap_holds_greyed_without_runtime --> **Tap-Holds greyed behind the runtime fix (0a8d589985,
      2026-11-23):** with the owned runtime not installed, its service stopped or its driver incompatible, open
      Tap-Holds: only the explanation and the fix row (install, service repair, driver update) are live, every other row
      is greyed, unticked and without its submenu, and the parent row has no tick.
- [ ] <!-- field-point: altgr_emulated --> **AltGr and Shift+AltGr under the emulation:** with French (or ABC) as the
      input source and Ergopti➕ emulated, Option (AltGr) and Shift+Option type Ergopti➕'s third and fourth levels in
      TextEdit, not the French ones; field report: `guided_layout_emulation`.
- [ ] <!-- field-point: log_recovery_and_placeholders --> **No aggregate recovery failure or `%s` in the log
      (ef01246922, 7707225910, 2026-11-23):** after a start with Metrics ON on a large keystats store, the day's log
      holds no « Aggregate cache recovery failed » and no message with a bare `%s` (the owned runtime install, the
      service repair, App Cloner's Python offer, the VirtualHIDDevice update).
- [ ] <!-- field-point: physical_heatmap --> **Physical heatmap (9552c0ad99, 2026-12-03):** with left Command sent as
      Backspace, Metrics › physical key use lights Command, not Backspace; with the physical capture refused it says
      there is no physical press instead of drawing a keyboard.
- [ ] <!-- field-point: swipe_tabs_one_per_gesture --> **One tab per three-finger swipe (2b43624678, 2026-12-03):** if a
      dev build migrated the tab slots, press « Restaurer » in Gestes once; then in Safari a small and a long
      three-finger horizontal swipe each switch exactly one tab; field report: `guided_swipe_tabs` counts one dispatch
      per swipe.
- [ ] <!-- field-point: embedded_runtime_rename_regrant --> **Embedded runtime renamed after the app (maintainer decision, 2026-12-21):** once the build that renames the embedded Hammerspoon.app ships, update a Mac whose grants were given: Activity Monitor and the Accessibility, Input Monitoring and Screen Recording lists name the app, never Hammerspoon; the app asks for the re-grant once (or carries it over), typing and the tap-holds work after it, and the old entries can be removed.
- [ ] <!-- field-point: diagnostics_without_window --> **Diagnostics without their window (silent-failure audit, 2026-11-25; `test_windowless_delivery`):** whenever the diagnostics window cannot open (hs.webview refuses it), Débogage's diagnostics click still answers: the approved report opens in the browser as a self-contained HTML file from the logs' diagnostics folder, or, if that fails too, a native alert names the log and offers « Report a bug ». Seen once in a field log, say so with the log lines.
- [ ] <!-- field-point: tcc_allow_attribution --> **Allow's request lands under the app (field report 2026-12-18):** the request runs in a launcher child of the embedded runtime (`--privacy-access request`), so macOS files it under the runtime, whose bundle name is the app's. If after « Autoriser… » the app is still missing from the Input Monitoring list, say so: the request then moves into the running launcher itself (`project-macos-accessibility-grant-names-the-app`), with its own regression test.
- [ ] <!-- field-point: runtime_custody_line --> **Why the runtime left by 1.2.0 fails the identity proof (`failed proof: runtime`):** admission passes, so the tree under `/Library/Application Support/Ergoptia/Runtime` is stale or partial. On the first « runtime » refusal of a launch the driver logs every node that breaks the custody rules (owner, group or other write, ACL, link, hard links; `keyboard/adapters/runtime/custody_diagnostic.lua`) and the field report's `runtime_custody` step says `clean` or `broken_<n>`: send that log line; the cause it names is then fixed in code.
- [ ] <!-- field-point: karabiner_ledger_network_share --> **Key ledger on a network share (46968a7770, 2026-12-16):** with the configuration folder on an SMB or NFS share, type for a while: the Keycodes tab and the heatmap still count physical keys, so FSEvents reports this Mac's own appends to `karabiner_kc.log` (no poll drains it any more). If they stay empty, say so: the ledger then needs a local path written by the generated rules.
- [ ] <!-- field-point: recording_field_karabiner --> **Recording fields raw under a Karabiner layout ([decision](docs/memory/maintainer-decisions.md), « Ergopti's own fields type like any other »):** the recording claim withholds the keymap tap (hotstrings, magic key, tap emulation); with a Karabiner-driven layout active, type in the hotstring editor's trigger field: its keys are not remapped either.
- [ ] <!-- field-point: config_folder_dot_config --> **Config folder `~/.config/ergoptia` (`kMacOSConfigHomeRelativePath`) and its one-time migration:** compile the Swift launcher (it only gets the regenerated `kMacOSConfigHomeRelativePath`), boot a Mac with the old folder: the log names the move and `<support>/config-moved-to-dot-config.txt` exists; with a custom `ConfigDirPath` nothing moves.
- [ ] <!-- field-point: game_keys_letters --> **Game keys ([decision](docs/memory/maintainer-decisions.md#touches-de-jeu-held-keys-a-choice-per-game-2026-11-26)):** « letters » rewrites the key code a keyCode game (SDL) binds, down, repeat and up alike, over the emulation and over the installed Ergopti layout; « physical » leaves it; GameController games keep the physical place (the grayed note).
- [ ] <!-- field-point: repeat_magic_emulation --> **Repeat and magic keys of a real layout ([design](packages/layout/format/docs/magic-and-repeat-keys.md)):** with a layout that has a repeat and a magic key, each types its rule from the hotstring buffer (`CoreState.buffer`); a click or a navigation key resets the buffer, so the key types nothing until a character is typed.
- [ ] <!-- field-point: repeat_magic_text_bound --> **Repeat or magic rule text of 256 characters:** typed through the event tap, which macOS disables when a callback overruns its deadline: the whole text arrives and the tap stays on; if input drops, lower `types_max` in `analysis_model.json`.
- [ ] <!-- field-point: optimot_download --> **Optimot, a layout the app only downloads:** « Autres… » grays Optimot and says to install it first; the
      layout manager shows its author and license, then downloads it; emulated, then installed as an input source, it
      types the same text, its dead keys and its locked modes included.
- [ ] <!-- field-point: metrics_vault --> **Metrics vault from the 1.2 stable:** with statistics recorded by 1.2.0, update, type for two minutes, then
      check that a notification asks to note the recovery code, that `metrics/vault.key` exists, and that no typed text
      is readable in `data.sql` or `today.log` once the log says « Metrics ledger sealed ». Restart the Mac: the Keychain
      asks nothing, the totals are the same. Deny the Keychain once (delete the item's access in Keychain Access): the
      statistics go on, the menu says « not encrypted », no password question comes back by itself.

## Layout matrix plan (code work)

Maintainer decision of 2026-12-14: every feature is tested under every class of OS layout. The classes and their macOS
input source ids are in `common/tests/fixtures/os_layout_classes.json` (French, US,
ABC Extended, the Ergopti keylayout; BÉPO and the Kana build have no macOS class). The Windows matrix
(`windows/tests/unit/layout_matrix/`) is the model. On macOS AltGr is the right Option key, which
adds no Control, so the AZERTY fake-LCtrl class of bug has no macOS twin; the risks are the Option level each layout
types and dead keys. Still to build, none of it covered by the Lua suites yet:

- A Lua test that reads the class list and, for each macOS class, selects its input source through the TIS fake and
  runs the tap-hold owner with hold = right Option (AltGr): the AltGr sample of the class is typed and no modifier flag
  stays set afterwards.
- The same for accented-key shortcuts, all modifier-combination shortcuts, hotstrings with dead-key and Option-typed
  triggers, the magic/repeat key, the navigation layer, key-combination taps and CapsWord, each per class.
- On a hosted macOS runner, `TISSelectInputSource` on each class and real CGEvent input into a private text view,
  the Windows matrix's "real OS after the owner" boundary.
