# equivalents_moved_places: what is left (31 December)

Branch `mutation/equivalents_moved_places`. Line numbers are those of integration-21; look again after
integration-23 and `repairs_updater` (`610b6281f483b95094f0eee3dc438874ab8e1a7f`). Nothing below was judged.

## Moved numbers: judge the right place under Wine, then correct the number (19)

- core-windows-fs-text: document.ahk « return false » `false` -> `true`: occurrence 20 -> 21 (line 1370; it names line 1364 today)
- core-windows-fs-text: document.ahk « return false » `false` -> `true`: occurrence 23 -> 24 (line 1743; it names line 1739 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 1 -> 2 (line 1206; it names line 535 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 2 -> 3 (line 1576; it names line 1206 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 3 -> 4 (line 1888; it names line 1576 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 4 -> 5 (line 2206; it names line 1888 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 5 -> 6 (line 2245; it names line 2206 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 6 -> 7 (line 2262; it names line 2245 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 7 -> 8 (line 2311; it names line 2262 today)
- metrics-windows: webview.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 8 -> 9 (line 2362; it names line 2311 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 23 -> 22 (line 1816; it names line 1838 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 24 -> 23 (line 1838; it names line 1862 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 25 -> 24 (line 1862; it names line 1882 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 26 -> 25 (line 1882; it names line 1899 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 31 -> 28 (line 2795; it names line 2876 today)
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 34 -> 31 (line 2876; it names line 3555 today)
- updater-windows: self_update.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 46 -> 45 (line 3367; it names line 3393 today)
- updater-windows: self_update.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 47 -> 46 (line 3393; it names line 3460 today)
- updater-windows: self_update.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`: occurrence 48 -> 47 (line 3460; it names line 3499 today)

## Number whose own line changed: read, then judge (7)

- metrics-windows: trigger_roi.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`, occurrence 3: place in its first commit not found
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`, occurrence 22: was line 1826, names line 1816 today
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`, occurrence 28: was line 2097, names line 2795 today
- updater-windows: core.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`, occurrence 29: was line 2135, names line 2821 today
- updater-windows: release_install.ahk « _ReleaseInstallTerminal := 0 » `_ReleaseInstallTerminal := 0` -> `(removed)`, occurrence 1: was line 110, names line 149 today
- updater-windows: release_install.ahk « _ReleaseInstallTerminal := 0 » `0` -> `1`, occurrence 1: was line 110, names line 149 today
- updater-windows: self_update.ahk « PreviousCritical := Critical("On") » `"On"` -> `""`, occurrence 45: was line 3327, names line 3367 today

## Entries that name nothing, or name one change twice (19)

- ai-macos-menu: names nothing: trigger_orchestrator.lua: spec.set_preference(old_preference) -> do end in « or function() spec.set_preference(old_preference) end »: no such change
- ai-windows-ui: named twice: local_server_panel.ahk: 0 -> 1 in « return this.LastSnapshot is Map ? this._Render(this.LastSnapshot, true »: without a number
- ai-windows-ui: named twice: profiles.ahk: !HasMethod(SelectFn, "Call") -> (false) in « if !HasMethod(SelectFn, "Call") »: without a number
- ai-windows-ui: named twice: init.ahk: !_LLM_MBW_StartupCurrent(SessionEpoch, g) -> (false) in « if !_LLM_MBW_StartupCurrent(SessionEpoch, g) »: without a number
- ai-windows-ui: named twice: init.ahk: !_PromptEdWeb_StartupCurrent(g) -> (false) in « if !_PromptEdWeb_StartupCurrent(g) »: without a number
- ai-windows-ui: named twice: actions.ahk: 0 -> 1 in « SaveResult := SaveFullConfig(0, 0, true, 0, 0, &RequestedGeneration) »: without a number
- core-windows-net-logger: names nothing: locale.ahk: "" -> "mutated" in « if (line == "") »: no such change
- core-windows-net-logger: names nothing: locale.ahk: (line == "") -> (false) in « if (line == "") »: no such change
- menu-windows: named twice: state_tip.ahk: 0 -> 1 in « TrayApplyStateIcon(Suspended, Path, ExistFn := 0, SetIconFn := 0, LogF »: without a number
- updater-windows: names nothing: self_update.ahk: G.WVC := 0 -> (removed) in « G.WVC := 0 »: no such change
- updater-windows: names nothing: self_update.ahk: 0 -> 1 in « G.WVC := 0 »: no such change
- web-packages: names nothing: build-apk.cjs: - -> (removed) in « write('drawable/icon_plain.xml', star(stars.slice(-1))); »: no such change
- web-packages: names nothing: make-assets.mjs: < -> <= in « if (from < 0 || to < 0) throw new Error('dictionary: its completions w »: no such change
- web-packages: names nothing: make-assets.mjs: 0 -> 1 in « if (from < 0 || to < 0) throw new Error('dictionary: its completions w »: no such change
- process-windows: names nothing: shell_runner.ahk: A_IsSuspended -> (false) in « } else if A_IsSuspended { »: no such change
- tools-diagnostics-python: names nothing: windows_update_proof.py: False -> True in « observed = {"offered": False, "asked": False, "replaced": False, "read »: 1 of 0
- metrics-windows-rest: names nothing: llm_journal.ahk: 0 -> 1 in « && Expected.Get("disabled_apps_ptr", 0) = ObjPtr(MetricsFilters.disabl »: no such change
- metrics-windows: names nothing: backup.ahk: 1 -> 2 in « Files := [[KL_VAULT_FilePath, Current, -1]] »: no such change
- metrics-windows: names nothing: transfer_files.ahk: 1 -> 2 in « throw OSError(A_LastError, -1, "'" . Destination . "' could not be rep »: no such change

## Then, in this order

- Merge integration-23, `repairs_updater`, and, once they are final, `repairs_lua_web_b` and `menu_windows_frame_b`.
- In hotstrings-macos keep this branch: `lua_equivalents_macos_d` still has the old numbers 7, 8, 9 of « return false » in ui/hotstring_editor/init.lua.
- BEFORE the first record, trace every numbered entry again: `trace_places.cjs` of this folder, copied outside the checkout and
  run from it (`OUT=trace.json node <path>/trace_places.cjs <configuration names>`; full history needed; not `go`, whose lister never
  ends on a lone file). A first `--write` takes the numbers as they stand.
- The reason of an entry wins over the trace: an entry can be written with a newer lister than its first commit holds. The trace
  of 31 December said core-windows-fs-text file_system.ahk « Closed := false » 4 -> 5; its reason shows that 4 is right.
- `node tools/mutation/equivalent_places.cjs --write` until it refuses nothing.
- Apply `equivalents_moved_places_gate.patch` of `waiting_patches/`: it turns the check on in `test-driver-mutation.cjs` and explains it in mutation-testing.md.
- `npm run record:check-scans`, then the push.
