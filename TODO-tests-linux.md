<!-- TODO-tests-linux.md -->

# ErgoptiPlus checks on a real Linux desktop

The Linux checks only a real desktop can answer; code work stays in [TODO.md](TODO.md).

## Checklist manuelle pour un testeur (Arch/KDE)

À envoyer au testeur (Arch Linux, KDE Plasma 6 Wayland, AZERTY + Ergopti installés, `install.sh` depuis `dev`). Le
field report automatique lit déjà le menu de la barre système par D-Bus, l’état de la session et des périphériques
virtuels ; il ne reste ici que ce qu’une personne doit faire ou voir. Pour chaque étape, répondre « OK » ou « KO » avec
ce qui a été vu.

1. **Field report automatique (en premier).** Débogage › « Lancer le field report (tous les tests) ». Pendant environ
   deux minutes, ne pas toucher au clavier ni à la souris : le test clique lui-même « Suspendre » deux fois et change un
   instant la disposition à émuler avant de la remettre. Attendu : la fenêtre affiche chaque étape puis le résumé. À
   envoyer : le texte du bouton « Copier » et le dossier ouvert par « Ouvrir le dossier », copié avant toute
   déconnexion (il est effacé à la fermeture de session) :
   `cp -r "$XDG_RUNTIME_DIR/ergopti/field-run/results" ~/ergopti-field-report`.
2. **Frappe de base.** Dans Kate ou KWrite, taper une phrase avec é, è, à, ç, ù, « », des chiffres et ★ (touche
   magique). Attendu : aucune lettre doublée, perdue ou permutée (a/q, m/virgule), ★ tapé une fois. À envoyer : la
   phrase obtenue, copiée-collée.
3. **Hotstrings et presse-papiers.** Copier un mot (Ctrl+C), taper un hotstring habituel puis un hotstring qui produit
   un emoji ou un symbole hors du clavier, puis coller (Ctrl+V). Attendu : chaque hotstring s’étend une fois et le
   collage rend le mot copié au départ. À envoyer : le texte obtenu.
4. **Suspendre.** Cliquer « ⏸︎ Suspendre » dans la barre système, taper un hotstring : il ne s’étend pas ; recliquer
   « Suspendre » : il s’étend de nouveau. À envoyer : OK/KO.
5. **Pavé tactile.** Pendant qu’Ergopti tourne : déplacer le pointeur, toucher pour cliquer et défiler à deux doigts.
   Attendu : le pavé tactile reste actif, KDE n’annonce pas une souris branchée. Si l’étape `libinput_keyboard` du
   rapport est « ignorée », envoyer aussi `sudo libinput list-devices > ~/libinput.txt`.
6. **Changement de disposition KDE.** Avec deux dispositions dans Configuration du système › Clavier, passer de l’une à
   l’autre (Meta+Espace) et taper « aqzm, » dans l’éditeur après chaque changement. Attendu : les lettres suivent la
   disposition active sans redémarrer Ergopti. À envoyer : le texte tapé et la sortie de
   `gdbus call --session --dest org.kde.keyboard --object-path /Layouts --method org.kde.KeyboardLayouts.getLayout`.
7. **Journal détaillé.** Cocher Débogage › « Journal détaillé » : `grep log_level ~/.config/ergoptia/config.toml` affiche
   `DEBUG` ; le décocher : la ligne affiche `INFO` ou disparaît. À envoyer : les deux sorties.
8. **Raccourcis de la barre système.** Raccourcis › « Raccourcis de gestion du script » : mettre « AltGr + ⌫ » à
   « Aucun ». Attendu : « 🔄 Recharger » perd « (AltGr + ⌫) ». Remettre ensuite le réglage d’origine. À envoyer : OK/KO.
9. **Police des fenêtres.** Configuration › Accessibilité › « Police des fenêtres » : OpenDyslexic. Attendu : les
   fenêtres ouvertes (tableau de bord des métriques) changent de police aussitôt, le menu de la barre système garde
   celle du bureau. Remettre « Par défaut ». À envoyer : OK/KO.
10. **Fenêtre du field report.** Relancer le field report et cliquer « Arrêter » : la fenêtre dit « interrompu ». Au
    troisième lancement, attendre la fin puis « Créer une issue GitHub » : le formulaire s’ouvre dans le navigateur
    (ne pas l’envoyer). À envoyer : OK/KO.
11. **Journaux.** Débogage › « Exporter les logs (zip) ». Attendu : une notification dit que les logs sont dans
    `~/Téléchargements` (ou `~/Downloads`), le gestionnaire de fichiers montre le fichier `Ergopti-logs_<date>.zip` et
    son chemin est dans le presse-papiers. À joindre à la fin : ce seul fichier `.zip` (les logs des trois derniers
    jours, sans le texte tapé) et `journalctl --user -u ergoptia -b > ~/ergopti-journal.txt`.

## To confirm on Linux

Every open line carries a `field-point` id; one `bash tools/dev/field-report/collect-linux-field-report.sh` run (or Débogage ›
« Lancer le field report (tous les tests) », which runs the daemon's steps without the collector) answers each
of them in `docs/field-reports/linux-<stamp>/todo_summary.md` (probe steps read the session, guided steps prompt the
gestures in the terminal): coverage table, verdicts and what no run can test in
[docs/tooling/linux-field-report-coverage.md](docs/tooling/linux-field-report-coverage.md). No machine is available
yet; the first run also proves the field run without a click (53c1766514), the report marks, and `driver_reload`
(one daemon restart under a real user manager). A container or CI run
closes a point when it covers the whole of it; a run that covers a part only shortens its text
([decision](docs/memory/maintainer-decisions.md), 2026-12-24).

- [ ] <!-- field-point: new_catalogue_actions --> **New actions of the catalogue (2026-12-23):** on GNOME and KDE Plasma
      under X11, bind each from the action picker. (1) Scrolls and clicks from a Ctrl shortcut: the page scrolls, never
      zooms. (2) Halves, quarters and « center » with a GTK window (its shadow leaves no gap) and a Qt one, from a
      maximized window too. (3) Sleep; log out, restart and shut down with an unsaved document: each asks first, and the
      editor can still hold the session. (4) Wi-Fi and Bluetooth off, then on, without a password. (5) Under Wayland
      the X11 ones are grayed with their reason, and « to the left screen » works. (6) « Read the selection aloud » reads
      it and stops on the second press; « do not disturb » moves the desktop's own switch (Plasma: check both ways in its
      notification settings); « show hidden files » in Nautilus, Dolphin and Thunar; « stop » in a music player.
- [ ] <!-- field-point: offline_update_check --> **Offline update check is a calm notice (maintainer report 2026-12-18):** (1) Disconnect the network (`nmcli networking off`), then About › « Rechercher les mises à jour »: the window shows « Pas de connexion Internet » and its sentence, with neither « Signaler » nor « Ouvrir le journal du jour », and no error dialog opens. (2) The day's errors log gains no line (no « HTTP request failed » ERROR); the main log has an INFO « Check failed: offline, GitHub unreachable ». (3) Leave the network off past a background check and open the Versions window: no error dialog. (4) Reconnect and check again: the normal answer.
- [ ] <!-- field-point: address_bar_retitle_keeps_word --> **A title change keeps the word being typed (maintainer, 2026-12-09: « ab » of « abc★ » was lost in an address bar):** add a personal hotstring « abc★ » → « alphabet ». In Firefox and Chromium, on X11 and on Wayland, click the address bar and type « abc★ » while the bar retitles the window (its suggestion list opens): « alphabet », nothing of « abc » left. The same in a page's search field that retitles its tab while you type. Then type « ab », Tab, « c★ »: « c’est » (Tab starts a word); the same with Shift+Tab, Enter and a click in another field, and after switching to another window. Cause: a retitle reset the engine and re-primed the field guard; an admitted, unprotected field keeps both now (`word_reset.focus_change_effect`).
- [ ] <!-- field-point: keep_awake_wayland_region --> **Wayland region through the desktop's portal:** on GNOME 46+ Wayland and Plasma 6 Wayland with neither grim, slurp, gnome-screenshot nor spectacle installed: Ctrl+O and « Anti-veille › Bibliothèque… » › « Ajouter un bouton… » open the desktop's own region selector (the portal); draw a region: the text reaches the clipboard, the button's thumbnail appears, and no copy is left in `~/Pictures`. Escape in the selector ends it with nothing shown and no second selector. The log names each step: `Region capture: Wayland session, 4 tool(s) to try.`, then `Region captured with portal.` or `Region selection cancelled in portal.`. Uninstall `gdbus` (libglib2.0-bin) on a test VM: the next tool is tried and logged; with no tool at all the window shows « Not saved: capture_tool_missing. » and Ctrl+O its failure notice. On X11: maim, GNOME's or KDE's tool draws the region.
- [ ] <!-- field-point: keep_awake_component_status --> **Red tray rows for the anti-sleep's missing parts:** on X11 without `tesseract`: Ctrl+O, or Ctrl+M on a preset with a text target, adds the red tray row « Aucune reconnaissance de texte n’est disponible… »; install `tesseract-ocr`: the row leaves at the next menu open, with no restart. Without libxcb (`libxcb1` removed on a test VM, or a session started with it missing) Ctrl+M on « Anti-veille dans VS Code » adds the red row « L’écran ne peut pas être lu ici »; install it back: the row leaves at the next menu open. Neither row appears before a feature asks for the part, and a run refused for a missing `xdotool` still shows them.
- [ ] <!-- field-point: keep_awake_library_window --> **Anti-sleep library window:** « Anti-veille › Bibliothèque… »: create, duplicate, rename, delete and make active a preset (each change shows « Saved. » and survives a close and reopen); « Ajouter » with a caption on « Simple »: the text row appears at once; an imported JPEG, GIF (first frame only) and HEIC become library PNGs (needs ImageMagick, HEIC also libheif); export a preset with an image, import the file on Windows and macOS: the preset and its image are there, and the other way round.
- [ ] <!-- field-point: keep_awake_ocr_capture --> **Ctrl+O « Capture → texte »:** draw a two-line region: the clipboard holds both lines; Escape and an empty drag change nothing; a blank region keeps the clipboard with « aucun texte reconnu ». On GNOME Wayland (portal, then grim and slurp when installed) and X11 (maim).
- [ ] <!-- field-point: keep_awake_auto_click --> **Anti-sleep auto-click on a real Copilot prompt:** on X11, and on Wayland with VS Code under XWayland, choose « Anti-veille dans VS Code » and press Ctrl+M with a Copilot « Autoriser une fois » / « Allow once » prompt on screen: it is clicked once by its caption (light, dark and red themes), the pointer returns, the counter rises by one; a captured image target is clicked the same way; the same prompt in another app, a locked screen and a paused Ergopti are never clicked; the first physical input ends the mode.
- [ ] <!-- field-point: keep_awake_start_notice --> **Keep-awake start notice names no key (maintainer, 2026-12-10: it read « relancez cette action pour désactiver »):** press Ctrl+M on « Anti-veille simple »: the desktop notification reads « ☕ Anti-veille actif » (English « ☕ Keep-awake active »), with no shortcut and no instruction. Bind the action to another shortcut or a gesture instead: started from it, the notice is the same; running it again ends the mode with « ☕ Anti-veille terminé » (the logind inhibitor moves nothing, so typing does not end it). The metrics window's keep-awake tips, the « Anti-veille › Bibliothèque… » subtitle and its « Utiliser pour l’anti-veille » button name no key either.
- [ ] <!-- field-point: game_chat_vision --> **Chat detection on screen (game chat phase 2, 2026-12-07):** (1) X11, an X11 game listed with chat key T: its submenu › « Détecter son chat à l'écran… », open its chat, draw around the input box: `game_chat/<class>.png` and `[layout.game_chat_vision.<class>]` are written; open the chat with the mouse: chat mode within about two looks; close it with the mouse: game mode, WASD moves; T then Enter: no flicker during the grace. (2) Wayland (KDE or GNOME) with an XWayland game (Proton or Wine): the same; a native Wayland game shows the grayed refusal and the chat key still works. (3) With the debug log: the look times, the interval doubling up to 2000 ms on a large region and coming back; a pause stops the looks, a resume restarts them. (4) « Ne plus détecter son chat à l'écran » removes the reference and the looks stop.
- [ ] <!-- field-point: words_before_sending --> **The last word corrected before it is sent (words-computers-menus,
      2026-12-30):** Hotstrings › Dictionary: correction « automatic », « before sending » on, the words of the
      language downloaded. (1) In Kate, LibreOffice Writer, Firefox and a chat, type `je sius` then Enter: the line
      sent or left reads « je suis », once, with no letter lost. (2) The same with Tab in a form and with Ctrl+Enter
      in the chat. (3) After Enter in a text editor, Backspace at once: `sius` is back, and Enter is not typed again.
      (4) In a password field, in Konsole and in a code editor: Enter leaves the text as typed. (5) « Before sending »
      off: Enter corrects nothing. (6) Type fast for a minute with Enter often: no wait is felt before the line
      breaks. (7) « Learn my words » off: a new word typed three times is not offered. (8) A new configuration, on a published
      version, touching no setting: the menu says the words are coming, then `je sius ` is corrected alone in the
      languages of the session, which « Languages of this computer » names; gVim is left alone. With the network
      off at first, nothing is said and the words come once it is back.
- [ ] <!-- field-point: typography_while_typing --> **Typography while typing (2026-12-22):** (1) Hotstrings › « Typographie »: switch it on. In Kate, LibreOffice Writer and Firefox, on X11 and on Wayland, type `L'important, c'est le "détail"... Non ?`: it reads « L’important, c’est le « détail »… Non ? », with no-break spaces (the line never breaks before the ? or after the «). (2) Type `l'` then Backspace at once: `l'` comes back straight and `eau` after it stays straight. (3) Type fast for a minute: no letter is lost or swapped around a converted sign. (4) `12:30`, `https://example.org`, ` :)` and a password field keep what is typed. (5) In Konsole, VS Code and a remote desktop client: nothing converts. (6) Wait five seconds inside an open quotation, then close it: it closes with ` »`.
- [ ] <!-- field-point: game_chat_mode --> **Game mode and chat mode (maintainer decision, 2026-12-07):** Arch KDE Plasma Wayland, the emulation over `fr`, `us` added to the layouts; list a QWERTY-only SDL game in « Touches de jeu », chat keys « T, Enter ». (1) Focus it: the session switches to `us`, WASD moves, digits are native, no hotstring fires, its tap-holds are skipped. (2) T: the chat opens with nothing typed, the « Chat : Ergopti » notification shows, the layout goes back to `fr`; type « é è ê ç » and a hotstring ending on Enter. (3) Enter: sent, game mode, `us`, WASD moves. (4) Enter then Escape: cancelled, WASD moves. (5) Open the chat, AltGr+`: game mode, the ` never reaches the game. (6) Open the chat, Alt+Tab away: that application types Ergopti on `fr`; back: game mode on `us`. (7) « physical » with the Ergopti XKB layout installed: chat mode switches to it and back. (8) No QWERTY layout listed: the submenu shows the no-QWERTY reason and nothing switches. (9) An application in « Applications sans hotstrings » expands nothing, the dictionary and AI still work there.
- [ ] <!-- field-point: log_export_zip --> **« Exporter les logs (zip) » (maintainer, 2026-11-25):** Débogage › « Exporter les logs (zip) » writes one `Ergopti-logs_<date>_<time>.zip` to the Downloads folder (the Desktop without one), shows it in the file manager, puts its path on the clipboard and says so in a notification; `unzip -l` lists the day logs and errors files of the last three days, `bootstrap.log` and `crash_reports/*.json` when they exist and nothing else, and no expanded hotstring text appears in it (`unzip -p <zip> | grep -c "Auto-expand: '"` is 0). The old `ErgoptiPlus_<topic>.log` files are gone from `~/.local/state/ergoptia/logs` after the first start.
- [ ] <!-- field-point: user_workflows --> **User workflows (maintainer, 2026-11-25):** Shortcuts › « Workflows personnalisés… » opens the workflow window; create a workflow (type text, wait 500 ms, send Ctrl+A, notification), test-run it (each step is highlighted in turn), assign it to a shortcut slot, a gesture and a tap-hold key, and to a hotstring « ;wf1 » (the trigger is erased, the workflow runs) and a hotstring « ;wf2 » with « Effacer le déclencheur » unticked (« ;wf2 » and its end character stay, then the workflow runs); Escape stops a running « wait 10 s »; pressing the shortcut twice runs it once; add a shell step: it runs with no prompt; export it, delete it, import the file: its shell step is refused with a notice until « Approve » in the editor (or an edit of the step); a step that fails (open a missing file) stops with a notice naming it. On GNOME, KDE and COSMIC (X11 and Wayland). Run once a workflow with one step of every kind that does not read the screen (`send_keys`, `type_text`, `wait`, `open` of an app, a URL and a file, `focus_app`, `clipboard_get`, `clipboard_set`, `mouse_move`, `mouse_click`, `run_action`, `notify`, `shell`, `set_variable`, `if` on « app_front » and on « matches », `repeat`): each takes effect in order, and a `{{copied}}` set by `clipboard_get` is typed by `type_text`.
- [ ] <!-- field-point: workflow_action_values --> **Workflow steps with a value (2026-12-23):** in the workflow window
      add « Run an Ergopti action » steps: « Search the web », « Wrap with » and one AI action (« Choose the value… » opens the
      same prompt as a shortcut's), « Run a program » (any installed one, by its full path) and « Run a custom workflow ». Run it: each step acts, the
      nested workflow ends before the next step, and Escape stops both. « Shut down » asks first. Export it, import it
      again: the program waits for « Approve ».
- [ ] <!-- field-point: menu_row_entries --> **Menu rows named by their entry (2026-12-23):** in the action picker choose
      « Run a menu command » and bind: a section of a hotstring category (« off »), « open the file » of a category, a
      wrap symbol and an AI prompt profile. Each one does what its menu row does. Rename the section in its file, or
      delete the custom symbol: the shortcut now says that the entry is no longer in the menu.
- [ ] <!-- field-point: user_workflow_screen_steps --> **User workflow screen steps (maintainer, 2026-11-25):** on a window showing a button captured in the editor and the word « Envoyer »: `wait_for` the image and the text each end as soon as they show, and stop the run after `timeout_ms` with the « not found » notice naming the step when absent; `click_target` clicks the button by image and by text (left, right and middle) and the pointer lands on it; `capture` full, window and region (drawn by hand; Escape in the selection stops the run) stores a PNG path that a `notify` « {{shot}} » shows and that opens; `ocr` full, window and region puts the text read in its variable (type it into an editor); an `if` « visible » runs its « then » when the target shows and its « else » when not. On X11 and on GNOME and KDE Wayland; without `tesseract` an `ocr` step stops with the OCR notice naming it.
- [ ] <!-- field-point: tray_suspend_row --> **« Suspendre » row (maintainer, 2026-11-24):** the tray menu shows « ⏸︎ Suspendre » right above « Recharger »; click it: the row is ticked, the header reads paused and a hotstring no longer expands; click it again, or the paused header row: the daemon resumes and the row is unticked.
- [ ] <!-- field-point: configuration_titles --> **Configuration titles (maintainer, 2026-11-24):** the Configuration submenu reads « — Réinitialisation — » over the restore and clear rows, « — Fichiers et assistant — » over « Nettoyer config.toml », the paths and the wizard, « — Réseau — » over the download proxy and « — Accessibilité — » over the window font and spacing, each title greyed and each group set apart by one separator.
- [ ] <!-- field-point: debug_logs_rows --> **Débogage logs rows (maintainer, 2026-11-24):** Débogage has no console row; its Logs section opens with « Afficher une fenêtre à chaque erreur », then a separator; « Journal détaillé » stands where the log-level selector was, unticked at INFO: tick it and `script.log_level` reads DEBUG in config.toml, untick it and it reads INFO. With it unticked, « Signaler un bug » ends its warnings with « Detailed log: off — turn on Debug › Detailed log and reproduce for more detail ».
- [ ] <!-- field-point: tray_shortcut_hint --> **Tray shortcut hints (maintainer, 2026-11-24):** with the preset chords, the tray menu reads « ⏸︎ Suspendre (AltGr + Entrée) », « 🔄 Recharger (AltGr + ⌫) » and « ⏹ Quitter (AltGr + Échap) » (the label text: the tray exports no dbusmenu shortcut); paused, « Suspendre » keeps its tick. Set « AltGr + ⌫ » to « Aucun » in Shortcuts > « Raccourcis de gestion du script »: « Recharger » loses its hint; set « AltGr + Entrée » to Recharger: « Recharger » reads « AltGr + Entrée »; untick the chords' switch: no row shows a hint. Note how GNOME, KDE and COSMIC draw the longer rows.
- [ ] <!-- field-point: tray_row_icons --> **Tray row images (maintainer, 2026-12-12):** on KDE Plasma 6 (Wayland and X11), GNOME with the AppIndicator extension and COSMIC: « 🌐 Langue » shows each language's flag on the left of its row, the active one still ticked (radio or check as before), and « Applications » shows the App Cloner and Encryptor icons, as on Windows and macOS; switch the language: the flags stay. Note how each panel draws an image beside a tick, and whether it stays sharp at 200 % scaling. Rename `common/menu/data/row_icons/flags/de.png` in an installed tree and restart: the « Deutsch (de) » row is shown without a flag and the log has one « Menu row image … cannot be shown » line, not one per menu rebuild. On an XEmbed tray (stalonetray), the rows show without images.
- [ ] <!-- field-point: address_bar_inline_completion --> **Address bar inline completion (2026-12-12):** add a personal hotstring « gith » → « GitHub » with `auto_expand`, a personal « abc★ » → « salut » and a template entry « tpl★ » → « salut {date:YYYY} », then visit github.com and abcdef.com once. In Firefox's and Chromium's (or Chrome's) address bar, on GNOME Wayland and KDE Plasma (Wayland and X11), type « gith » (the bar completes « gith|ub.com » with the end selected): « GitHub » with nothing of « gith » before it (before the fix: « gGitHub »); « abc★ » and « tpl★ » leave nothing of « abc » or « tpl » either. In a text editor (gedit, Kate) the same hotstrings erase exactly their trigger. With Débogage › « Journal détaillé » the log shows « An inline completion of 6 character(s) is selected » for the address bar only. If Chromium does not expose its address bar to AT-SPI, note it: the expansion then keeps the exact count.
- [ ] <!-- field-point: tray_reading_font --> **Reading font and the tray (maintainer, 2026-11-24):** Configuration › Accessibilité reads « Police des fenêtres (les menus suivent le thème du bureau) : Par défaut »; pick « OpenDyslexic »: the open windows switch to it, the tray menu stays in the desktop theme's font (dbusmenu carries no font), on GNOME, KDE and COSMIC.
- [ ] <!-- field-point: raw_telemetry --> Raw telemetry: under X11, move, resize and maximise a window and change
      monitor: `events_window_topo` holds the rows from the libxcb and RandR reads; unplug the network and bring a
      WireGuard tunnel up then down: `events_network` holds the four Internet and VPN kinds.
- [ ] <!-- field-point: wayland_focus --> Wayland focus on GNOME, KDE and COSMIC: after `install.sh` (and a new login
      on GNOME), the excluded-applications rules and the metrics' per-app attribution follow the focused window under
      GNOME Shell 45+ and Plasma 6 (and 5): the log says « Listening for GNOME Shell/KWin focus reports », a title
      change in a browser updates the title, and turning the GNOME extension off makes the identity unknown. On
      COSMIC the log says « Listening for cosmic-comp focus reports on zcosmic_toplevel_info_v1 version 2 » on a
      current cosmic-comp (1 on an older one) and the focused application follows the window. GNOME layout switch:
      Layout > « Input sources » switches the layout through the Ergopti extension and the `sources` setting keeps
      its order; with the extension turned off the menu names it. GNOME extension state (2026-11-25): turn the
      extension off (`gnome-extensions disable focus@ergopti.fr`) and restart the daemon: the tray leads at once with
      the red row « L’extension GNOME Shell d’Ergopti ne signale pas le focus », whose click says to enable it, and the
      log has one « sends no focus report (inactive, state inactive) » line; turn it back on: the row leaves at the
      next menu open and the log says « reports focus again (after inactive) ». On a GNOME newer than the extension's
      `shell-version` list the row says to update Ergoptia (out_of_date); right after a first install, before a new
      login, it says to log out and back in (absent). Note what a GNOME Shell that lists the extension active but
      sends nothing does: the row should appear 10 s after start (silent).
- [ ] <!-- field-point: physical_acceptance --> Physical acceptance: evdev/uinput grabs, polkit, autostart, Wayland
      and X11; the wizard (7) on Wayland; the magic key grab, injection and hotplug (30); sway or Xorg reading the
      daemon's real virtual keyboard on real evdev nodes (93); touchpad hotplug: with gestures on, unplug a USB or
      Bluetooth touchpad (the log says « lost … looking for a touchpad every 2000 ms » once and the gesture switch
      still commits), plug it back (« A touchpad is back » once) and a bound swipe fires.
- [ ] <!-- field-point: item50_cascade --> Item 50 cascade on a physical keyboard (`fb` + Space, Enter and ★ at 1, 2
      and 3 arrows, consumed and not, as `cascade.cases.json` `fb_*`), and the composed layout typed on it.
- [ ] <!-- field-point: reading_windows --> Reading font and spacing (field report of 2026-11-24): leave the typing
      dashboard open and choose Configuration > « Police des fenêtres » OpenDyslexic: the open dashboard turns to
      it at once, its title reads as a word (no « M é t r i q u e s ») and its toolbar keeps its rows;
      « Espacement du texte des fenêtres » « Aéré » spreads lines, letters and words at once; « Par défaut » for
      both gives the dashboard back. Configuration > setup wizard: its first screen offers both lists above the
      languages, a choice there restyles the wizard at once and ticks the same menu row. The menu itself keeps the
      system font (native menus cannot take a bundled font).
- [ ] <!-- field-point: layout_emulation_w1_w4 --> Layout emulation W1 to W4 of
      `packages/layout/editor/docs/layout-option-emulation.md` on real GNOME and KDE sessions, including mutter and KWin reloading a
      `~/.config/xkb` layout (107); KDE is not proved even in a container
      ([receipts](docs/audits/linux-container-proofs/2026-11-10-layouts/README.md)). With Neo 2 emulated
      (2026-11-20), Caps Lock holds Mod3 and AltGr Mod4, also with a user tap-hold or remap on either key: the
      tap-hold engine runs before the hook's `onHeldModifierKey`.
      « Disposition des raccourcis » (2026-12-24), on AZERTY then on QWERTY, Ergopti emulated: Ctrl+C,
      V, X, Z are on the keys of that keyboard in a GTK and a Qt window, Super+L locks on its L; the keys type Ergopti;
      « Cette disposition » gives its own shortcuts back.
- [ ] <!-- field-point: owned_gtk_host --> Owned GTK host: tap delay row and every tray dialog (ca680655d7), group
      restore and clear, open target, Backspace word start.
- [ ] <!-- field-point: physical_shortcut_delivery --> Physical shortcut delivery (LIN-004): on a real keyboard under
      the evdev grab, a bound key is suppressed exactly once, no other owner (tap-hold, layer, hotstring, magic key)
      acts on it, and the action's output reaches the focused window.
- [ ] <!-- field-point: predictions_stop --> Predictions stop on activity: with a slow model, during the spinner move
      the mouse, turn the wheel, touch the touchpad (absolute pad and relative pad), switch window (the 250 ms poll),
      press F5: each cancels and hides. The validation digits and the navigation chords keep a shown prediction.
- [ ] <!-- field-point: local_server_rows_paused --> Local server rows while paused (EDD-1, `edd1-local-server-rows`):
      with LM Studio or oMLX running and listed in the model selector page's API group, pause Ergoptia: the server's
      models stay listed and live; choose one, then set an address (« Local server at another address ») and a key: each
      is saved at once and the page shows the choice, its rows without actions until the resume. « Search for local
      servers again » shows the paused notification once and probes nothing: no « probed » log line while paused, «
      Local server discovery paused » at the pause. Resume: the servers are searched again and the rows act.
- [ ] <!-- field-point: managed_ollama_cold_start --> Managed Ollama cold start on a quiet desktop (OLL-06,
      2026-11-20): after a new login, with nothing else running, turn the AI on and time the start of Ergopti's own
      Ollama to its readiness (the AI menu turning ready; the log lines of the service start and of the version
      probe that answered), once with the runtime already installed and once right after its first install. Linux
      probes every 3 s up to what is left of the 30 min install budget, macOS waits at most 30 s: the two figures
      decide one bound for the three.
- [ ] <!-- field-point: ollama_archive_first_install --> Owned Ollama archive download on the PC (2026-11-24): time a
      first real install of the managed Ollama runtime (about 1.4 GB) from the AI menu, from the download's start to its
      install. The loopback bench (`tests/hardware/run_archive_download_throughput.lua`, 64 MiB) ran at 17.7 to 21.1
      MB/s on the shared WSL before the ancestry reuse and 82 MB/s after it in the cloud container, with 0.7 install
      ancestor walks per chunk instead of 14.2; a download far below the line rate points at the per-chunk fences
      again.
- [ ] <!-- field-point: gnome_paste_wait --> **A pasted character releases the keyboard at once on GNOME's Wayland (2026-12-24):**
      with a layout that lacks « é » (us), make the hotstring « e'★ » → « é » and type « re'★sume'★ » fast in Text
      Editor (GTK 4), Firefox, Chromium and LibreOffice Writer: « résumé », no letter lost or moved, and no visible
      pause after each « é ». The driver sees the paste from the caret of the field instead of waiting 120 ms; in a
      field without accessibility (a terminal, a game) the pause stays and the text is still right. A Ctrl+V right
      after gives what was copied before.
- [ ] <!-- field-point: clipboard_other_device --> **Copies made on another device (KDE Connect, maintainer, 2026-12-30):**
      with KDE Connect (or GSConnect) sharing the clipboard, copy a text on the phone: it shows in the clipboard history
      with the application then in front. Copy a password from the phone's password manager: note whether it arrives with
      a secret mark; without one it is kept like any copy.
- [ ] <!-- field-point: emoji_combination --> **Super+. opens our emoji picker (maintainer, 2026-12-30):** on KDE Plasma
      (whose own selector has the same combination), then on GNOME, with a US keyboard then a French one (where the
      period needs Shift): on a fresh install the combination opens the picker. Delete the row in the shortcuts menu:
      on KDE its own selector opens again, also after a restart.
- [ ] <!-- field-point: clipboard_manager_hint --> Pasted text kept out of clipboard managers (2026-11-24): on KDE
      Plasma with Klipper (X11, then Wayland) and on GNOME X11 with GPaste or CopyQ, expand a hotstring that pastes
      (a long one or one with emoji) and run an LLM paste: the manager's history does not list the payload, while a
      Ctrl+C the user makes afterwards still shows. On GNOME Wayland the log says once « No multi-format clipboard
      owner on this session ».
- [ ] <!-- field-point: tray_host_missing --> No tray host (TRAY-03, fixed 2026-11-21): on GNOME (Wayland, then X11)
      without the AppIndicator extension, start the daemon with `--tray`: about 15 s after « Tray icon created » a
      window « Ergoptia has no tray icon on this desktop » and a notification say it in the configured language and
      name `gnome-shell-extension-appindicator`, and the log holds « No tray host (watcher false, host nil, XEmbed tray
      false) ». Then enable the extension, log in again: nothing is said and the log holds « Tray host present ». On
      KDE Plasma and on an X11 panel with only an XEmbed tray (i3bar, an old XFCE panel), nothing is said either. On
      GNOME and KDE, left-click and right-click the icon (both open the menu?) and let Orca read it: « Ergoptia », then
      « Ergoptia (paused) » after a pause.
- [ ] <!-- field-point: update_windows --> Updates and download windows (UPD-02 to UPD-09, 2026-11-21), on a
      standalone install offered a newer release, Orca on: About > Check for updates; Orca reads « Checking for
      updates… » then the answer without a focus move, and Escape closes the window. Click Update: the bar moves with
      the download (UPD-07); Cancel reads « Update download cancelled », never « Ollama download cancelled », and the
      menu still offers « Update now » (UPD-08). Click Update again and close the download window while it
      downloads: the release installs once downloaded and the daemon restarts on it, the notice saying so only once
      the restart is armed (UPD-05, UPD-09). With the network down, the failed check names its cause when curl proves
      one (UPD-06).
- [ ] <!-- field-point: layout_tool_pages --> Layout manager and Ergopti Studio (LTP-02, LTP-06, LTP-07,
      2026-11-21), Orca on, interface in English: Layout > « Install or remove layouts… » and Ergopti Studio are read
      in English, not with a French voice. Tab to « Use » or « Update » on a layout already installed and press
      Space: after the answer the focus is still on that row (its button, or its name while the operation runs).
      Escape closes the layout manager. Do not install or remove a layout you need.
- [ ] <!-- field-point: metrics_views --> Metrics dashboards (MET-04 to MET-07, MET-09, MET-10, MET-12, MET-13,
      MET-16, MET-19, 2026-11-21), Orca on, interface in English: in the typing dashboard change the dates: Orca
      reads « Reading the selected period… » and the loader says the same; with `db.sqlite` made unreadable
      (`chmod 000`, then put it back) a new date range says at once that it could not be read instead of spinning
      for 2 min (MET-05, MET-06). Numbers read `12,345` and `1.2M` (MET-07). In the apps dashboard, a notice of an
      incomplete read clears on the next complete answer without closing the window (MET-04). With an AZERTY
      keymap, then with the Ergopti emulation on, the heatmap names the keys as they type (A on the Q key), also
      after a date change (MET-09). Type in another window with the dashboard open: the character, bigram and word
      tables follow within a few seconds, and typing does not stutter at each refresh (MET-10). Hovering a card
      definition reads it in English (MET-12). A past range with no typing reads « No data » on every card
      (MET-13); Tab reaches the activity calendar's « Chart values » and Orca reads each day and its count
      (MET-16); Reset pressed while a flush is still being written says in the status line that it failed
      (MET-19).
- [ ] <!-- field-point: small_native_units --> Daily note (SNU-08, SNU-09, 2026-11-21): make
      `~/.local/share/ergoptia/notes` read-only (`chmod 500`, then put it back) and take a note: the notification says
      it failed and the log holds « Daily note refused: today's note could not be created as a regular file. ». With
      no text/plain handler on a launcher that fails (`xdg-mime default broken.desktop text/plain`, then restore it),
      the log holds « the desktop text editor could not be launched ». The configuration file's
      `shortcuts.take_note` folder and dated rows show the reason that says where the Linux note goes.
- [ ] <!-- field-point: tray_icon_missing --> Missing tray logo (TRAY-05, 2026-11-21): on a desktop with a tray host,
      in a copy of the install, move `common/tray/data/ergopti_tray_paused.png` away and start the daemon with
      `--tray`: running, the usual logo; pause: the panel draws the themed warning sign, not the running logo, Orca
      reads « Ergoptia (paused, icon file missing, reinstall Ergoptia) » in the configured language, and the log
      holds one error naming the file, not one per pause; resume: the logo comes back. Put the file back.
- [ ] <!-- field-point: pickers_prompts --> Pickers and prompts (PCK-03, PCK-04, PCK-06, PCK-09, 2026-11-21), Orca
      on: AI > Generation > Context length > Other value…, type « 250,5 » then Save: the window stays open and Orca
      reads « Enter a whole number of characters from 80 to 4000. »; type « 1800 »: it saves and closes. Temperature
      accepts « 0,7 ». Then open a shortcut's action picker and close it with the title bar's close button: reopening
      it shows the new binding's title (PCK-06). Finally bind open_app and choose a `.desktop` file on the Desktop:
      an error dialog says no binding was saved, instead of closing silently (PCK-09). The model selector closes on
      Escape (PCK-19); in Arabic, the action picker lays out right to left and Orca reads it in Arabic (PCK-22).
- [ ] <!-- field-point: input_policies --> Input policies: with the Bépo registry layout installed, monnaie then
      cédille types ₢ at once in a GTK and a Qt application (desktop Compose, DKS-001); Tap-holds > sticky delay row
      changes the one-shot wait; a CapsWord menu change applies to the running session; native one-shot Shift
      real-device output; CapsWord absolute reader and desktop keyboard grouping. GTK 3 Compose through IBus: on a
      KDE or Xfce session with IBus installed and no input method, after installing a Compose layout from the layout
      manager and logging in again, a GTK 3 application (mousepad, gedit) types a multi-character Compose output,
      Layout shows « every sequence, through IBus », and the layout stays the system's; with fcitx5 running the row
      names the input method and `~/.config/environment.d/90-ergopti-ibus.conf` is absent.
- [ ] <!-- field-point: layout_editor_window --> Ergopti Studio window: « Create or edit a layout… », the layout
      manager's « Layout editor » and the top-level « 🎨 Ergopti Studio… » row (right after « Keyboard layout ») open
      one WebKitGTK window titled exactly « Ergopti Studio »; a second request brings it to the front with its unsaved
      work; « Close » closes it. Tabs: « Comparer » shows the layout ranking for a built-in corpus within a second, an
      imported layout is still listed after closing and reopening the window, and « Analyse my typing » then selects
      « My typing ». Autosave: in « Éditer », « + » opens a second layout in its own tab; edit both, kill the driver
      (or close the window), reopen the Studio: both tabs and their unsaved edits are back, from
      `layout_sources/studio_workspace.json`; « Export all » writes `ergopti-studio-layouts.zip` to the Downloads
      folder and « Import » of that file reopens every layout. Formats: « Open » in WebKitGTK's file chooser lists
      .json, .klc and .kbe files, opens a KLAnext JSON (packages/layout/layouts/catalog/platforms/web/kla_iso) and a UTF-16 .klc, and refuses a
      KbdEdit .kbe with the « KbdEdit encrypts » message. Downloads: the XKB (`<id>_xkb.zip`, built by the host's Lua),
      KLC, DLL, macOS bundle, « KLA / KLAnext JSON » and « Kalamine TOML » downloads land in the Downloads folder, a
      second download of the same file is named « name (2).ext », and the XKB archive installs with the user layout
      installer. Navigation layer: the Tap-Holds menu's « Edit the navigation layer… » row and a gesture bound to
      « Navigation layer » open the Studio on its « nav » layer, holding the current layer key, with the user's
      layers.toml bindings; « Apply the navigation layer » then changes the layer live, and layers.toml starts with
      « # source: » and « # body-fnv1a32: ».
      Optimizer: the « Optimiser » tab opens the optimizer; after « Analyse my typing », « My typing » is its chosen
      corpus; « Optimize » with 10 s runs to « Done » with a score, the window staying usable while it runs on the page;
      « Open in the editor » opens the result in a new tab of « Éditer » and « Compare with other layouts » adds it in «
      Comparer »; its choices are back after closing and reopening the window. « Ma frappe » at once (2026-11-21):
      open the Studio once and wait for « Ma frappe » (`studio_ngrams.json` appears beside `metrics.sqlite`, mode
      0600), restart the driver, type a few words, reopen the Studio: « Ma frappe » is the chosen corpus within a
      second (the saved read), then its counts change a little when the fresh read lands, without changing a corpus
      picked meanwhile. After the dashboard's « Purge » or cache reset, the next Studio open shows no saved read.
      Measure (moved from TODO.md, 2026-12-09): the first open after a restart still reads the whole store on the
      driver's main loop, after the saved read is shown (0.75 s warm and 4.5 s with a cold page cache on a 1.1 GB
      Windows image); time how long typing stalls then on the largest store at hand, warm and after
      `echo 3 > /proc/sys/vm/drop_caches`. Past about one second, open an issue to move the read off the main loop.
      « Partir de » (2026-12-25): save two layouts, choose « Nouvelle »: both are first in the list, « Ouvrir cette
      disposition » opens one under its own name and saving updates that file, not a copy.
- [ ] <!-- field-point: direct_xkb_levels --> Direct XKB compiler: the XKB export of
      `common/tests/corpus/layouts/source/direct_levels.toml` installed with the user layout installer types a, α
      (Right Ctrl, XKB's fifth level), æ (AltGr) and β (Right Ctrl) on a real GNOME or KDE session.
- [ ] <!-- field-point: one_shot_modifiers --> One-shot modifiers: Tap-holds > sticky delay row accepts 0 and shows
      « no time limit », and a one-shot Shift then waits indefinitely; a gesture or key bound to `sticky_ctrl_shift`,
      `sticky_cmd_ctrl` (Super+Ctrl) and `sticky_altgr` wraps the next key in those modifiers once, in a GTK and a Qt
      application; a tap-hold key set to tap `sticky_altgr` and hold AltGr types one AltGr character after a tap.
- [ ] <!-- field-point: shortcut_key_carriage --> Native carriage of `shortcut_key`: the XKB export states what XKB
      cannot carry of `shortcut_key`, and on a real desktop the shortcut sends the shortcut key, through the installed
      layout's Control/Alt/Super level and through Ergopti+ emulation.
- [ ] <!-- field-point: incremental_swipes --> Incremental touchpad swipes (`test_gesture_incremental.lua`): on a real
      touchpad, an incremental slot's action fires while the fingers move (`gestures/engine/incremental_tracker.lua`),
      with the step rule and reversal shared with macOS; the travel is in millimeters from the touchpad's own
      resolution (EVIOCGABS), so the steps set in `[gestures.sensitivities]` and in each swipe slot's submenu match
      the distance swiped; a pad that reports no resolution fires once, as x1, said in the log.
- [ ] <!-- field-point: typing_burst_widget --> Typing-speed widget bursts (TWD-2, 2026-11-16): with the widget on,
      type a sentence: it shows; an arrow, F5, Ctrl+C, Ctrl alone, Alt alone, Super alone, a click, a one-pixel
      pointer move or a touchpad scroll hides it at once; Shift and AltGr (alone, held, together), Backspace, Enter
      and Tab keep it. Then add the XKB option `lv5:rctrl_switch`: Right Ctrl tapped alone keeps the widget (a level
      key there, `twd2-keymap-role`); with `ctrl:nocaps`, CapsLock tapped alone hides it.
- [ ] <!-- field-point: eject_removable_disk --> Eject a real removable disk: with a USB stick the session mounted
      (from the file manager), a gesture bound to `eject_all_disks` unmounts each of its mounted partitions and powers
      the drive off through udisks and polkit, with no root prompt: the stick leaves `lsblk` and the file manager,
      and the system's own disks stay mounted. The hosted CI runner has no removable or hot-plugged disk, and a loop
      device is neither, so the action rightly skips it there.
- [ ] <!-- field-point: x11_layout_install --> Layouts on an X11 session (LCP-01, 2026-11-19): in « Installer ou
      retirer des dispositions… » install Ergo-L, then « Utiliser »: the next typed letters follow Ergo-L with no
      sudo, `xkbcomp -xkb $DISPLAY -` names `ergol`, plugging a keyboard keeps it (GNOME and Plasma under X11), and
      « Désinstaller » takes it out of `~/.config/xkb`. In Studio, « Installer » a source does the same. After a new
      login the daemon loads the layout last selected again (LCP-08, `session_selection.txt` in the layouts folder):
      `xkbcomp` names `ergol` once the daemon has started, and after « Désinstaller » a new login keeps the
      desktop's own layouts. With Ergopti emulated, Ctrl+è sends the letter chosen under « Raccourcis sur les lettres
      accentuées » (LCP-07). On Hyprland (LCP-09) the same « Utiliser » puts `ergol` first in
      `hyprctl getoption input:kb_layout`, the next letters follow it, a number-row choice applies live, a save of
      `hyprland.conf` (or `hyprctl reload`) puts it back first within a second, a new login selects it again once the
      daemon has started, and « Désinstaller » takes it out of `kb_layout`; on Sway the
      page says the compositor's own file selects the layout.
- [ ] <!-- field-point: kde_input_sources_live --> Live layout switch on KDE Plasma: with two layouts in System
      Settings > Keyboard, Layout > « Input sources » switches the active layout at once through the Plasma keyboard
      daemon (`org.kde.keyboard /Layouts setLayout`), on Wayland and on X11; the daemon's `getLayout` answers the
      chosen index, the next typed letter follows it, and kxkbrc's LayoutList keeps its order. GNOME is proved in CI
      by `run_input_sources_live.sh gnome`; no hosted runner starts a Plasma session with kded.
- [ ] <!-- field-point: agent_desktop_connectors --> AI agent desktop connectors: an accepted calendar event and an
      accepted reminder open the default calendar application (GNOME Calendar, KOrganizer or Thunderbird) on the
      `.ics` import with the agent's title, date and time, and the private temporary file is gone after the daemon
      stops; an accepted mail opens a draft in the default mail client through xdg-email (or the mailto: link when
      xdg-email is missing) with its subject, body and recipients, and nothing is sent. The runner has no
      calendar or mail client, so the unit lane checks only the argument vectors.
- [ ] <!-- field-point: one_folder_name --> App-named folders (1.2.1, maintainer decision 2026-12-16)
      ([rules](apps/ergoptia/src/common/core/fs/data/paths/app_dirs.toml)): with 1.2.0 data in `~/.config/ergopti`,
      `~/.local/state/ergopti` and `~/.local/share/ergopti` (and an old `ergopti_plus` folder if any), start 1.2.1:
      the data is in the `ergoptia` folders, the `ergopti` and `ergopti_plus` folders are gone, a name both held keeps
      the `ergopti` copy (the other is under `ergoptia/before-folder-migration/`), the daemon log lists each move, and
      a custom logs folder (Settings › logs folder) is used as it is. With an old folder made unmovable
      (`sudo chattr +i` on one entry), the start stops with a dialog naming both folders; undo it and start again.
- [ ] <!-- field-point: accessibility_orca --> **Accessibility with Orca** ([audit](docs/audits/accessibility/README.md)): CI now covers the web windows (Orca in `accessibility.yml`) and the GTK dialogs' keyboard walk; this check keeps the AppIndicator menu and the running driver's announcements. 1. The AppIndicator icon and
      menu from the keyboard (GNOME with its extension, KDE): Orca reads « Ergopti+ », and « Ergopti+ (en pause) »
      once paused (the icon's description, set since the third pass); every item runs. 2. The GTK dialogs (text
      entry, entry with choices, list): Orca reads each field with its caption, and a dialog opened without a
      title is « Ergoptia » in Alt+Tab. 3. Studio and the other WebKit windows: title read, focus inside the page
      on open, Tab walks every control. 4. With the screen reader on (Super+Alt+S, so
      `org.gnome.desktop.a11y.applications screen-reader-enabled` is true): a hotstring preview and an AI
      prediction are spoken when they appear (the window is an AT-SPI notification named by its rows; check
      Accerciser if Orca stays silent), within five seconds of turning it on; off, nothing is spoken. With the
      screen reader on, the spotlight shortcut makes Orca say « Pointeur de la souris mis en évidence » once per
      press (the ring window is a notification; the crosses on other monitors say nothing), and Accerciser shows
      the WPM widget's window named by its speed (« 72 MPM »), renamed when the speed changes, with nothing
      spoken; off, both stay unnamed. 5. GNOME high contrast
      (`org.gnome.desktop.a11y.interface high-contrast`): the previews turn opaque within five seconds; note what
      should follow « Reduce animation ». 6. « Large text » (`gsettings set org.gnome.desktop.interface
      text-scaling-factor 1.5`, X11 and Wayland): within five seconds the hotstring and AI previews draw their
      text 1.5 times larger and the panel grows with it; the GTK dialogs (text entry, list) follow at once
      through GTK itself; check whether the Studio and the other WebKit windows follow too (not handled by the
      driver); the WPM pill keeps its size, as on Windows.
- [ ] <!-- field-point: backspace_restore --> **Backspace restore** (`hotstrings.backspace_restore_enabled`,
      `hotstrings.backspace_restore_window_ms`, menu Hotstrings > Parameters), in a GTK editor and a terminal:
      1. `td★` expands, then Backspace at once leaves `td` (no ★). 2. `po★` gives `poo`, Backspace leaves `po`.
      3. `adn` then Space expands, Backspace at once leaves `adn ` (lowercase, the Space kept), and a word-start
      hotstring typed next fires; same with a comma and with Enter. 4. Window 500 ms: a Backspace within half a
      second undoes, one after a full second only deletes the last character (`ADN`); with the window at 2000 ms
      a Backspace after one second still undoes. 5. Any key (Escape, a letter) between the expansion and the
      Backspace: plain Backspace. 6. Option off: Backspace deletes the last character every time; on again, the
      undo returns without a restart. A custom window (e.g. 750) typed in the free entry is kept after a restart.
- [ ] <!-- field-point: magic_key_space --> **Space after ★** (`hotstrings.magic_key_space_enabled`, off by default,
      menu Hotstrings > Parameters), in a GTK editor, a browser field and a chat, X11 and Wayland: `fb★` gives `Facebook`
      and a space; a comma right after gives `Facebook,`; Space right after adds none; Backspace removes the space alone,
      a second one at once gives `fb` back; Enter right after sends without the space, once; nothing in a terminal; off,
      no space.
- [ ] <!-- field-point: typed_sums --> **Result after « = »** (`hotstrings.typed_sums`, offered by default,
      menu Hotstrings > Parameters), in a GTK editor, a browser field and a chat, X11 and Wayland: after `12 + 30 =`
      the bubble shows `42` and Orca says it; Tab gives `12 + 30 = 42`, Backspace right after gives `12 + 30 =` back;
      any other key lets it go and Tab is then an ordinary Tab. `10/4=` shows `2,5` (typography French) or `2.5`
      (English), `Prix : 19,99 × 3 =` shows `59,97`, `sqrt(16)=` shows `4`; `1.2.3 + 1 =` and `f(2)+3 =` show nothing;
      nothing in a password field. « Write it by itself »: the result comes without Tab. Off: nothing.
- [ ] <!-- field-point: quick_units --> **Unit conversion after « = »** (`hotstrings.quick_units`, offered by default,
      menu Hotstrings > Parameters > Quick answers), typography French, in a GTK editor and a browser field: after
      `10 km en miles =` the bubble shows `6,21371 mi`, Orca says it and Tab writes it; `en miles, 10 km ça fait =`
      gives the same; `1 gallon en litres =` shows `3,78541 L (US)` and Tab writes it without `(US)`; Backspace right
      after takes the answer back; `je pars dans 10 km =` shows nothing; nothing in a password field. The sums off and
      this row on: `12 + 30 =` shows nothing, the conversion still answers. « Write it by itself »: the answer comes
      without Tab. Off: nothing. The setting is kept after a restart.
- [ ] <!-- field-point: quick_currencies --> **Currency conversion after « = »** (`hotstrings.quick_currencies`, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in a GTK editor and a browser field:
      after `25 USD en EUR =` the bubble shows an amount with two decimals and « (USD, ECB » with the day of the rates,
      Orca says it and Tab writes the amount and `EUR` alone; `en euros, 25 $ ça fait =` gives the same; `10k yens en
      euros =` counts ten thousand yens; `100 € de courses =` shows nothing; nothing in a password field. With the network
      off the answer is the same. Off: nothing, and the units still answer. The setting is kept after a restart.
- [ ] <!-- field-point: quick_rates_daily --> **Exchange rates of the day** (`hotstrings.quick_rates_daily`, off at first). In the Hotstrings parameters,
      turn on the daily update of the rates, wait two minutes with a network, then type `25 USD en EUR =`: the day shown
      must be the last working day of the European Central Bank, and stay the same after a restart without a network. The
      log must hold one question in the day, and none once the switch is off.
- [ ] <!-- field-point: quick_times --> **Time elsewhere after « = »** (`hotstrings.quick_times`, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in a GTK editor and a browser field:
      after `heure New York =` the bubble shows the hour there and « New York, États-Unis », Orca says it and Tab writes
      the hour alone; it is the one a world clock shows. `15 h Paris à New York =` gives `09:00`, `23:30 Paris Tokyo =`
      an hour with « (demain) », `15 h à New York =` the hour here; `rendez-vous à 15 h =` shows nothing; nothing in a
      password field. Off: nothing, and the units still answer. The setting is kept after a restart.
- [ ] <!-- field-point: quick_dates --> **Dates after « = »** (`hotstrings.quick_dates`, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in a GTK editor and a browser field:
      after `dans 3 semaines =` the bubble shows the day in full, Orca says it and Tab writes it; it is the one a
      calendar shows. `25/12 - aujourd'hui =` gives the days left and « today → 25 décembre » with their years,
      `lundi prochain =` the next Monday, `numéro de semaine =` the week of a calendar; `rendez-vous dans 3 semaines =`
      and `réunion lundi =` show nothing; nothing in a password field. Off: nothing, and the sums still answer. The
      setting is kept after a restart.
- [ ] <!-- field-point: quick_numbers --> **Numbers after « = »** (`hotstrings.quick_numbers`, offered by
      default, Hotstrings > Parameters > Quick answers), typography French, in a GTK editor and a browser field:
      after `255 en hexa =` the bubble shows « 0xFF », Orca says it and Tab writes it. `100 HT en TTC =` gives 120
      with « 20 %, France », `84 € pour 3 personnes =` « 28 € » with « 84 / 3 », `2d6 =` another sum when it is
      asked again; `3 personnes =` and `TVA 20 % =` show nothing; nothing in a password field. Off: nothing, and
      the sums still answer. The setting is kept after a restart.
- [ ] <!-- field-point: preview_announcements --> Screen-reader switch of the previews (2026-11-21): with Orca
      on, Hotstrings > Preview bubbles > « Read previews to the screen reader » ticked by default: a preview and a
      finished AI prediction are said; uncheck it: both still draw and nothing is said; check it again: said again,
      without a restart.
- [ ] <!-- field-point: app_metadata --> Package metadata (2026-11-24): install the release `.deb`, then open it
      in GNOME Software or KDE Discover: the page shows the summary « Hotstrings and shortcuts to type faster and
      more ergonomically », the MIT license, Adrien MOYAUX as developer and the website and issue-tracker links;
      `apt show ergopti` names the maintainer, `Homepage: https://ergopti.fr` and `Bugs:`; `/usr/share/doc/ergopti/copyright`
      reads « Copyright: 2024–<year of the build> Adrien MOYAUX »; the Flatpak's `flatpak info --show-metadata` and
      `appstreamcli validate /app/share/metainfo/org.ergopti.Ergopti.metainfo.xml` (inside it) pass without error,
      and the menus list « Ergopti » under Utilities with the same comment in every package.
- [ ] <!-- field-point: bug_report_link --> **Report a bug and Suggest a feature (2026-11-24):** the diagnostics
      window's « Report a bug » opens the bug form with Driver « Linux » chosen in its dropdown, above Operating
      system, and a Diagnostics field in readable English lines (Warnings and errors first, then the checks, the
      permissions and, last, the « Settings that differ from the defaults », no table and no `healthcheck.` key);
      Ctrl+V into the required Full report field pastes the complete report. Debug > Suggest a feature: the form reads
      the running version, not `unknown`, and Driver « Linux »; only the title and « Your proposal » are required.
      Whether GitHub selects a dropdown option from the link was not checked live: if Driver stays empty, report it.
- [ ] <!-- field-point: field_report_window --> **Field report progress window (2026-11-24):** Debug > « Lancer le
      field report (tous les tests) » opens the « Field report » window at once: each step reads waiting, then
      running, then its verdict (Orca says each change without moving the focus), the steps not run here read « not
      run here » with their reason. At the end: the verdict, the counts and « Saved in: » the results folder; « Show
      in the file manager » opens that folder, « Copy report » puts the complete report on the clipboard, « Create a
      GitHub issue » opens the bug form with the version, Driver « Linux » and the `check=field_report` line, and
      Ctrl+V into Full report pastes the complete report. Run it again and click « Stop the run », and once more and
      close the window with its close box during the run: the log says « cancelled by the person » and the report
      is interrupted. The window follows the Configuration menu's reading font and light or dark appearance.
- [ ] <!-- field-point: gnome_50_focus_extension --> GNOME 50 and 51 focus extension (fixed 2026-11-25): on Fedora 44
      or Ubuntu 26.04 (GNOME 50) under Wayland, install, log out and in: `gnome-extensions info focus@ergopti.fr` says
      ACTIVE, never OUT OF DATE. Focus a terminal, then a browser: the log names each window's WM class (per-app
      rules apply), and switching to the Ergopti layout from the tray changes GNOME's input source at once. Proved
      only in headless Fedora 44 (50.6) and rawhide (51.1) shells, where no window took focus.
- [ ] <!-- field-point: gnome_wayland_clipboard --> Clipboard on GNOME Wayland (2026-11-25): GNOME offers no
      data-control protocol, so wl-copy and wl-paste need a surface of their own; in a headless GNOME 50 session
      both timed out. On a real GNOME 50 Wayland desktop, focus a text field and expand a hotstring that pastes
      (one with an emoji or a character the layout cannot type): the text arrives, the clipboard holds what it held
      before, no window flashes, and the log shows no « clipboard » error or emergency stop. Repeat with the focus on
      the desktop (no window) and on a fullscreen video.
- [ ] <!-- field-point: wm_session_startup --> Startup without graphical-session.target (fixed 2026-11-25): on Xfce,
      Cinnamon, Openbox and i3 (X11) and on sway without uwsm, run `install.sh` from the session: it prints that the
      session never starts graphical-session.target, leaves `~/.config/autostart/ergoptia-standalone.desktop` and no
      enabled unit (`systemctl --user is-enabled ergoptia` says disabled). Log out and in: the tray icon
      appears on Xfce, Cinnamon and Openbox; on i3 and sway it appears once `exec ~/.local/bin/ergoptia`
      is in their configuration. `systemctl --user show-environment` lists the session's DISPLAY (and
      WAYLAND_DISPLAY on sway only), and a later GNOME login on the same account starts one daemon, not two.
- [ ] <!-- field-point: unit_start_limit --> Bounded restarts (fixed 2026-11-25): with the .deb installed, unload
      uinput and block it (`sudo modprobe -r uinput`, then a `blacklist uinput` file) and log in: the notification
      naming /dev/uinput appears at most five times in two minutes, then `systemctl --user status
      ergoptia` shows the unit failed with « start request repeated too quickly ». Clicking Quit in a
      healthy session brings no icon back.
- [ ] <!-- field-point: opensuse_rpm --> The .rpm on openSUSE (fixed 2026-11-25): on Tumbleweed and on Leap 15.6
      (GNOME), `sudo zypper install ./ErgoptiPlus-linux-x86_64.rpm` resolves without a missing-package problem and
      installs pkexec, secret-tool, libxkbcommon-tools and typelib-1_0-WebKit2-4_1. The windows open, and a remote AI
      key is saved through secret-tool. GNOME there packages no AppIndicator extension: the tray message points to
      extensions.gnome.org/extension/615, and once that extension is installed and enabled the icon shows.
- [ ] <!-- field-point: tray_kde_hover_radio --> Tray ticks on KDE Plasma 6 (fixed 2026-11-25): hovering Hotstrings
      or Shortcuts keeps their tick, « Layout to emulate » draws radios with exactly one ticked, and a click on another
      choice changes the running emulation at once (« None » stops it).
- [ ] <!-- field-point: tray_problem_rows --> Problem rows (2026-11-25): each problem a Linux part reports (lgi or
      WebKitGTK missing, an unresolved layout, the KWin focus script, the text automation causes, a failed layout
      install) shows one red row at the top of the tray, and none once it is fixed.
- [ ] <!-- field-point: virtual_devices_touchpad --> Touchpad kept (fixed 2026-11-25): while the daemon runs, udev and
      libinput read « Ergopti Virtual Keyboard » as a keyboard only (no ID_INPUT_MOUSE), the « Ergopti Virtual Pointer »
      appears only while a wheel binding is held, no touchpad is grabbed, and KDE keeps the touchpad enabled.
- [ ] <!-- field-point: session_health --> Session health (2026-11-25): Reload has a restart launcher for the
      installation's origin, the keyboard hook neither restarts nor stops in an emergency while typing accented text
      and ★ through the emulation, no clipboard restore is lost, lgi matches the daemon's Lua, the text automation mode
      and reason are named, a dispatch latency sample is logged and the notification server keeps a persistent notice.
- [ ] <!-- field-point: arch_kde_core_inactive --> **Arch Linux, KDE Plasma 6 Wayland: « rien ne marche à part le tray » (Discord report, 2026-11-25):** user system Arch, Plasma 6.8.3, Frameworks 6.32, Qt 6.12, kernel 7.3.5, ThinkPad X270 (HD 520), AppImage and the GitHub install, stable v1.0.9. Fixed since: the AppImage carries its own LuaJIT lgi (their `lua-lgi` is a Lua 5.4 build); a tray launch runs `install/launch.sh`, which asks once (pkexec) to create the `input` and `uinput` groups, install the uinput udev rule and load the module; each missing part stays as a 🔴 row at the top of the tray and as a notice that stays up. Ask the user to rerun on the next dev prerelease, in this order. (a) Download the new AppImage, make it executable, quit any running instance and launch it from the file manager; accept the one administrator prompt. (b) If the tray shows « Accès au clavier indisponible », log out and back in, then relaunch. (c) `adn ` typed in a text editor gives `ADN`, Réglages and Statistiques open and the tray has no 🔴 row; if one remains, click it and copy its text. (d) Send the logs folder `~/.local/state/ergoptia/logs/` as a zip (each `[diagnosis] code=` line names a problem), the output of `id`, `ls -l /dev/uinput`, `lsmod | grep uinput` and `ls /etc/udev/rules.d/`, and the field report (Débogage › « Lancer le field report (tous les tests) », then « Copier »; its files are in `$XDG_RUNTIME_DIR/ergopti/field-run/`, which logout clears: copy them first). (e) For the GitHub install, `pacman -Q lua51-lgi webkit2gtk-4.1 libayatana-appindicator` lists all three. Unproved here: the pkexec prompt under KDE's polkit agent, `sg` acquiring the new groups in the same session, and KWin Wayland's layout read (a failure shows « Disposition clavier non lue »).
- [ ] <!-- field-point: paste_until_taken --> **A pasted character no longer holds the keyboard (2026-12-24):** on a layout without « é » (US), French accents switched on, copy a word, then type « the  » followed at once by other letters, in Firefox, LibreOffice Writer, Kate and a terminal, on KDE Plasma Wayland with Klipper running and on an X11 session: each « thé » comes before the letters typed after it, none is lost, and Ctrl+V right after an expansion pastes the copied word. Proved on GTK and Chromium under Xvfb and on GTK under sway.
- [ ] <!-- field-point: focus_keys_no_wait --> **Keys never wait for the accessibility focus (maintainer decision, 2026-11-25; re-landed 2026-12-21):** Arch, KDE Plasma Wayland: type a paragraph in Brave and in Discord: the log has no `Slow input.char` nor `Slow input.dispatch` line of about 20 ms. Then Tab into a password field and type a hotstring trigger there: it does not expand; press the page's « show password » button, hide it again, wait a second and type the trigger once more: still no expansion, and the typing metrics count none of those keys. A field that becomes a password field on the same object, with or without an event, is proved on GTK by `tests/hardware/core/run_secure_focus_watch.py`.
- [ ] <!-- field-point: layout_manager_stays_open --> **A layout install keeps the layout manager open (maintainer decision, 2026-11-25):** Arch, KDE Plasma Wayland: install then uninstall Ergopti from the layout manager: the window stays open with the result line, the tray follows, Ergopti's hotstrings still expand and the log has neither « Restarting the daemon » nor « WebKit process for 'layout_manager' terminated » (`layouts/ui/layout_manager/change.lua`).
- [ ] <!-- field-point: appimage_self_update --> **AppImage self-update** on a real AppImage and a real release: FUSE, `$APPIMAGE`, the new daemon reports its pid, rollback to `<file>.old` and `<file>.failed-<pid>`. Also the display scale read (`GDK_SCALE`, `Xft.dpi`; GNOME text scaling moves `Xft.dpi`): a wrong read means a screen template that never matches, with no fallback after a miss; say whether one is needed.
- [ ] <!-- field-point: feed_only_update_install --> **[RELEASE] Feed-only update install:** once `public_key_spki_base64` is provisioned, step 4 of [update-signing](docs/tooling/update-signing.md): the Versions window's feed-only list installs the channel's newest release, the log says the signature verified, an older row is refused (TODO-tests-windows.md has the Windows half).
- [ ] <!-- field-point: game_keys_held --> **Game keys held (Arch, KDE Plasma Wayland; [decision](docs/memory/maintainer-decisions.md#touches-de-jeu-held-keys-a-choice-per-game-2026-11-26)):** with the emulation over us or fr, a held key in Unciv or an SDL game moves until release with no runaway repeat, a repeat stops with the key; an application listed « physical » with the Ergopti XKB layout installed switches to it while focused and back after, and its tap-holds are skipped while it has the focus. The row is grayed without the installed layout.
- [ ] <!-- field-point: repeat_magic_emulation --> **Repeat and magic keys of a real layout ([design](packages/layout/format/docs/magic-and-repeat-keys.md)):** with a layout that has a repeat and a magic key, each types its rule from the hotstring buffer (`engine:current_buffer()`); a click or a navigation key resets the buffer, so the key types nothing until a character is typed.
- [ ] <!-- field-point: repeat_magic_text_bound --> **Repeat or magic rule text of 256 characters:** typed through the uinput burst: the whole text arrives; if input drops, lower `types_max` in `analysis_model.json`.
- [ ] <!-- field-point: optimot_download --> **Optimot, a layout the app only downloads:** « Autres… » grays Optimot and says to install it first; the
      layout manager shows its author and license, then downloads it; « Utiliser » then types it, its dead keys included.
      A dead key pressed twice (its locked mode) works for one character only through XKB: say whether the emulation keeps it on.
- [ ] <!-- field-point: metrics_vault --> **Metrics vault on GNOME Keyring, KWallet and without a store:** with statistics recorded by 1.2.0, update and
      type for two minutes: a notification asks to note the recovery code, `metrics/vault.key` exists, and no typed text is
      readable in `data.sql` once the log says that the vault pass is finished. With the store locked, then without
      `secret-tool`: no password question opens, the menu says « not encrypted », the statistics go on; unlock it: the
      line leaves within two minutes. Then the same without a store after an update from
      1.2.0 with its encryption on: the menu says « former encryption », and no typed text is readable in `data.sql`.

## Layout matrix plan (code work)

Maintainer decision of 2026-12-14: every feature is tested under every class of OS layout. The classes and their XKB
names are in `common/tests/fixtures/os_layout_classes.json` (fr, us, us intl, de,
fr bepo, ergopti; ISO_Level3_Shift on right Alt except on us, where it is Alt_R). The evdev engine reads key codes
below XKB and holds alt_gr as KEY_RIGHTALT, so no fake LCtrl exists; the layout class decides what the output keysyms
type. Done: `tests/unit/keyboard/tap_hold/test_engine_layout_matrix.lua` reads the class list and, per Linux class,
runs the tap-hold engine with the class's key text: LAlt held as AltGr (right Alt only, never Ctrl), LAlt tapped as
one Backspace, a Left-Ctrl tap-hold with an AltGr hold, and the navigation layer hold, each ending with no key down.
Still to build:

- A Lua test that, for each Linux class, compiles its keymap (xkbcommon in the CI container) and checks the right
  Alt keysym and the AltGr sample the class records.
- Per class, through the uinput fake: the AltGr level actually selected, accented-key shortcuts, modifier
  combinations, hotstrings with dead-key and AltGr-typed triggers, the magic/repeat key, key-combination taps and
  CapsWord.
- In the Wayland container session (`tests/hardware/container_session.py`), switch the session keymap to each class
  and type through the real driver into a probe window, as `run_layout_typing_live.sh` does for one layout.
