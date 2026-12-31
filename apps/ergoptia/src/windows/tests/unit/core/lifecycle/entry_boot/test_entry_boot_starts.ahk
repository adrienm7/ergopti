; tests/unit/core/lifecycle/entry_boot/test_entry_boot_starts.ahk

; ==============================================================================
; MODULE: The Other Ways To Start
; DESCRIPTION:
; Boots the real entry file as a released executable after an update, as the copy
; that takes over when an update failed, on a first run, and for a user who turned
; off what the other boots have on.
; ==============================================================================

#Requires AutoHotkey v2.0

global ENTRY_BOOT_HEX := "0123456789abcdef0123456789abcdef"

_EB_Released(Files, Env) {
	Boot := _EB_Boot("released", Files, "", Env)
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	; The bundle keeps the layout of the repository: src, then the application, then its parent.
	SplitPath("<bundle>\" . StrReplace(RepoPaths.Ids["ergoptia.shared"], "/", "\"), , &Sources)
	SplitPath(Sources, , &Application)
	SplitPath(Application, , &Parent)
	_EB_Fact(Boot, "released_app", Sources)
	_EB_Fact(Boot, "released_static", Parent)
	_EB_Fact(Boot, "released_vendor", "<bundle>\vendor")
	_EB_Fact(Boot, "released_inherited", "[]")
	Assert(RegExMatch(Boot["facts"]["released_img"], "^<bundle>\\[^/]+\\img$"), "the images are the bundle's: "
		. Boot["facts"]["released_img"])
	return Boot
}

; The new version, started by the update: it knows the copy to clear, the event to
; signal and why an earlier update failed.
_EB_AfterUpdate() {
	Receipt := _EB_App() . "\updates\swap_update.ps1.log.terminal"
	Boot := _EB_Released(Map(Receipt, "SWAP_ERROR: the file was in use`n"), Map("ERGOPTI_STARTUP_SMOKE_DIR", "",
		"ENTRY_PROBE_EXE", "<data>\Current.exe",
		"ERGOPTI_UPDATER_RECOVERY_CLEANUP", "<data>\Current.exe." . ENTRY_BOOT_HEX . ".recovery.exe",
		"ERGOPTI_UPDATER_BOOT_READY", "Local\" . _EB_App() . ".Updater.BootReady." . ENTRY_BOOT_HEX,
		"ERGOPTI_UPDATER_SWAP_TERMINAL", "<data>\" . Receipt))
	for Name, Value in Map("only_waits", "0", "recovery", "0", "publish_target", "", "publish_stage", "", "claim", "",
			"cleanup", "<data>\Current.exe." . ENTRY_BOOT_HEX . ".recovery.exe",
			"boot_ready", "Local\" . _EB_App() . ".Updater.BootReady." . ENTRY_BOOT_HEX,
			"swap_path", "<data>\" . Receipt, "swap_failure", "SWAP_ERROR: the file was in use",
			"former", "former.exe,exited", "tray", "1")
		_EB_Fact(Boot, "released_" . Name, Value)
	_EB_Fact(Boot, "ownership", "asked")
}
Test("entry boot: an updated executable learns what its update left (entry-boot)", _EB_AfterUpdate)

; The copy that takes over from a version that did not start.
_EB_Recovery(Claimed) {
	Name := "Current.exe." . ENTRY_BOOT_HEX
	Files := Map(Name . ".recovery.exe", "driver", Name . ".republish.exe", "driver")
	Env := Map("ENTRY_PROBE_EXE", "<data>\" . Name . ".recovery.exe", "ERGOPTI_UPDATER_SWAP_TERMINAL", "<data>\elsewhere.txt")
	if !Claimed
		return _EB_Boot("released", Files, "", Env)
	Root := A_Temp . "\ergopti_entry_claim_" . ProcessExist() . "_" . A_TickCount
	for File in [".recovery.exe", ".republish.exe"]
		_EB_Write(Root . "\" . Name . File, "driver")
	_EB_Write(Root . "\" . Name . ".recovery.exe.claim", "")
	; The claim names full paths, so its folder is made before the boot.
	FileOpen(Root . "\" . Name . ".recovery.exe.claim", "w", "UTF-8-RAW").Write(Root . "\Current.exe`n"
		. Root . "\" . Name . ".republish.exe`n")
	Env["ENTRY_PROBE_EXE"] := Root . "\" . Name . ".recovery.exe"
	Boot := _EB_Released(Map(), Env)
	for Fact, Value in Boot["facts"]
		Boot["facts"][Fact] := StrReplace(Value, Root, "<claimed>")
	return Boot
}

_EB_RolledBack() {
	Name := "<claimed>\Current.exe." . ENTRY_BOOT_HEX
	Boot := _EB_Recovery(true)
	for Fact, Value in Map("only_waits", "1", "recovery", "1", "publish_target", "<claimed>\Current.exe",
			"publish_stage", Name . ".republish.exe", "claim", Name . ".recovery.exe.claim", "cleanup", "", "boot_ready", "",
			"swap_path", "", "swap_failure", "", "former", ",", "tray", "0")
		_EB_Fact(Boot, "released_" . Fact, Value)
	Assert(!Boot["facts"].Has("ownership"), "a smoke asks no running driver to leave")
}
Test("entry boot: the copy an update rolls back to knows what to put back (entry-boot)", _EB_RolledBack)

_EB_StaleRecovery() {
	Boot := _EB_Recovery(false)
	AssertEqual(0, Boot["code"], "a copy nobody claims any more leaves without an error")
	_EB_Fact(Boot, "exit_requested", "0")
	Assert(!Boot["facts"].Has("released_app"), "it leaves before it loads anything")
}
Test("entry boot: a left over recovery copy leaves at once (entry-boot)", _EB_StaleRecovery)

_EB_FirstRunWizard() {
	Boot := _EB_Boot("wizard", Map(), "", Map("ERGOPTI_STARTUP_SMOKE_DIR", ""))
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "inspected", "1")
	_EB_Fact(Boot, "ownership", "asked")
	_EB_Fact(Boot, "boot_reload", "0,0")
	_EB_Fact(Boot, "wizard_state", "starting,0,0")
	_EB_Fact(Boot, "click_shows", "menu")
	_EB_Fact(Boot, "click_ports", "0,0,TrayStartupOnboarding,0")
	Started := _EB_FactList(Boot, "started")
	; The second one names the driver in the language the wizard opens in.
	Assert(RegExMatch(Started[4], '^_InstallSafeBootstrapTray\(".+"\)$'), "the waiting row is named: " . Started[4])
	Started[4] := "named"
	_EB_SameList(['ReloadTakeOver("boot")', '_InstallSafeBootstrapTray()', 'ReloadTakeOver("no configuration yet")', "named",
		'ConfigSchemaPrepareSource("<data>\' . _EB_App() . '\config\autohotkey\config.toml")'], Started, "part")
}
Test("entry boot: a first run opens its wizard beside a named icon (entry-boot)", _EB_FirstRunWizard)

; The parts of the configured boot, but those the user turned off or that wait.
_EB_OtherParts() {
	Left := 'MF_StartFocusRefresh|BootProfile_Step|LoggerDebug|LLM_Menu_ActivateRuntime|MenuStartupCommands|KL_IngestStart|KLWV_WarmSchedule'
	Parts := []
	for List in [ENTRY_BOOT_PREPARED, ENTRY_BOOT_SERVED]
		for Part in List {
			if RegExMatch(Part, "^(" . Left . ")\b")
				continue
			; The magic key nobody chose, the layout of a start that is no smoke, and the AI.
			Parts.Push(StrReplace(StrReplace(Part, "§", ";"), "HTTP_ScheduleCurlCheck(0)", "HTTP_ScheduleCurlCheck(1)"))
			if Part == "MenuPopulation.Start()"
				Parts.Push("PauseLayoutSwitch_ApplyStartup(1)")
			if Part == "HotstringPrefixWatcherInit()"
				Parts.Push("KeyboardArbiterEnsureForLedger()")
			if Part == "_Updater_ArmInheritedSwapFailureNotice()"
				Parts.Push('LegacyRename_ArmAfterReady("", "")')
		}
	return Parts
}

; What the other boots have on is off, and the driver runs from a clone.
_EB_OtherChoices() {
	Files := _EB_HealthyFiles()
	Files["config\autohotkey\config.toml"] := '[script]`nlocale = "fr"`n'
		. '[hotstrings.distances_reduction.space_around_symbols]`nenabled = false`n[shortcuts]`nwrap_text_if_selected = false`n'
		. '[metrics]`nenabled = false`nwpm_widget_visible = true`nwpm_widget_graph = true`n[llm]`nenabled = true`n'
		. '[category_enabled]`nhotstrings = false`nshortcuts = true`n'
	Boot := _EB_Boot("other", Files)
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "inspected", "1")
	_EB_Fact(Boot, "booting_space", "[]")
	_EB_Fact(Boot, "revealed_as", _EB_App())
	_EB_SameList(_EB_OtherParts(), _EB_FactList(Boot, "started"), "part")
	_EB_SameList(['once BuildLanguageMenuDeferred()', 'again and again CheckKeyboardLayoutChange()',
		'once ConfigUnusedKeysOffer("<data>\config\autohotkey\config.toml")',
		'once OnboardingImportRequest_OpenPending(OpenPersonalEditorImport)', 'once SFD_StartFieldWatch(function) 0',
		'once ShellRunner_CheckWinPsAtStart()'], _EB_FactList(Boot, "later"), "later part")
	_EB_Logged(Boot["log"], "Boot stage 'metrics' done", ": metrics disabled.",
		"Developer source mode; the driver runs from ", "(clone root from the test).")
}
Test("entry boot: a boot leaves out what the user turned off (entry-boot)", _EB_OtherChoices)

; The new driver of a reload prepares while the former one still has the keys.
_EB_Prepared() {
	Boot := _EB_Boot("prepared", _EB_HealthyFiles())
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "write_asks", "1")
	_EB_Fact(Boot, "asked", "everything is prepared")
	_EB_Fact(Boot, "preparing_hotstrings", "1,0")
	_EB_Fact(Boot, "preparing_served", "0,0")
	_EB_Fact(Boot, "writes_open", "0")
}
Test("entry boot: a reload prepares, then asks once for the keys (entry-boot)", _EB_Prepared)

_EB_Held() {
	Boot := _EB_BootOnce("held", Map(), "")
	_EB_Fact(Boot, "paused_while_building", "1")
	; The smoke alone wants the menu there and then; the driver is ready without it.
	_EB_Fact(Boot, "uncaught_first", "the complete configured menu was not published before input readiness")
	Assert(InStr(Boot["log"], "Driver fully "), "the driver is ready while a pause holds its menu back")
	Assert(!Boot["facts"].Has("click_released"), "no click opens a menu that is not there")
	_EB_Fact(Boot, "held_population", "Integer")
}
Test("entry boot: a click waits for the menu a pause holds back (entry-boot)", _EB_Held)

; The widget without its graph, and a checkout without the accessibility library.
_EB_Compact() {
	Files := _EB_StartedFiles(), Config := "config\autohotkey\config.toml"
	Files[Config] := StrReplace(Files[Config], "wpm_widget_graph = true", "wpm_widget_graph = false")
	Boot := _EB_Boot("compact", Files)
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "inspected", "1")
	Expected := []
	for Part in ENTRY_BOOT_LATER
		if !InStr(Part, "WPMWidget_PrewarmGraph")
			Expected.Push(Part)
	_EB_SameList(Expected, _EB_FactList(Boot, "later"), "later part")
	Shown := false
	for Part in _EB_FactList(Boot, "started") {
		Assert(!InStr(Part, "A11ySystem_AnnounceUiaUse"), "Windows is told of no reader the driver has not got")
		Shown := Shown || Part == "ReloadTakeOver_Own(KLPF_InitializeCleanup)"
	}
	Assert(Shown, "the parts after it still start")
}
Test("entry boot: a widget without its graph and a missing library prepare nothing for them (entry-boot)", _EB_Compact)
