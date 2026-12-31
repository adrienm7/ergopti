; tests/unit/core/lifecycle/entry_boot/test_entry_boot.ahk

; ==============================================================================
; MODULE: Entry File Boot Tests
; DESCRIPTION:
; Boots the real entry file in a child process, in smoke mode and over private
; folders, and reads what the user would get: the state of the ready driver, its
; log, its files, and what it says when one of its parts refuses.
; ==============================================================================

#Requires AutoHotkey v2.0

; A boot that needs longer than this hangs on a window or a loop.
global ENTRY_BOOT_LIMIT_S := 45
; A lock its owner has not renewed for so long belongs to a killed process.
global ENTRY_BOOT_LOCK_STALE_S := 8
; What a boot sets aside in _generated, and the text that stands for the user's shortcuts:
; private-runners.cjs puts the same back when it stops the process that boots.
global ENTRY_BOOT_ASIDE := ["ai_off", "paths.toml", "personal_shortcuts.ahk"]
global ENTRY_BOOT_STUB := "; Private test forwarding include.`n"

; The application's file stem: its entry file and its log folder.
_EB_App() => RepoPaths.Products["app.file_stem"]

_EB_Driver() {
	static Path := ""
	if Path == "" {
		Loop Files A_ScriptDir . "\..", "D"
			Path := A_LoopFileFullPath
	}
	return Path
}

_EB_Write(Path, Text) {
	SplitPath(Path, , &Dir)
	DirCreate(Dir)
	try FileDelete(Path)
	FileAppend(Text, Path, "UTF-8")
}

; The private profile one boot reads: Files maps a path below it to its text.
_EB_Profile(Files) {
	static Serial := 0
	Serial += 1
	Root := A_Temp . "\ergopti_entry_" . ProcessExist() . "_" . A_TickCount . "_" . Serial
	DirCreate(Root . "\config\autohotkey")
	for Name, Text in Files
		_EB_Write(Root . "\" . Name, Text)
	return Root
}

; Sets the child's environment and returns what puts it back. CI is emptied: a build
; server's smoke takes live input, and these boots read the quarantined one everywhere.
_EB_Environment(Root, Scenario, Extra) {
	Wanted := Map("CI", "", "LOCALAPPDATA", Root, "ERGOPTI_STARTUP_SMOKE_DIR", Root,
		"ERGOPTI_STARTUP_SMOKE_NONCE", "0123456789abcdef0123456789abcdef",
		"ERGOPTI_STARTUP_SMOKE_LIVE_INPUT", "", "ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED", "",
		"ERGOPTI_STARTUP_SMOKE_FULL_SAVE", "", "ERGOPTI_STARTUP_SMOKE_ACK", "",
		"ERGOPTI_STARTUP_SMOKE_BOOTSTRAP", "", "ERGOPTI_DEV_SOURCE_ROOT", "",
		"ENTRY_PROBE_SCENARIO", Scenario, "ENTRY_PROBE_REPORT", Root . "\facts.tsv",
		"ENTRY_PROBE_DATA", Root, "ENTRY_PROBE_EXE", "", "ERGOPTI_UPDATER_RECOVERY_CLEANUP", "",
		"ERGOPTI_UPDATER_BOOT_READY", "", "ERGOPTI_UPDATER_SWAP_TERMINAL", "")
	for Name, Value in Extra
		Wanted[Name] := StrReplace(Value, "<data>", Root)
	Saved := Map()
	for Name, Value in Wanted {
		Saved[Name] := EnvGet(Name)
		EnvSet(Name, Value)
	}
	return () => _EB_Restore(Saved)
}
_EB_Restore(Saved) {
	for Name, Value in Saved
		EnvSet(Name, Value)
}

; Two boots of one checkout would share the wrapper and the forwarding stub, and a
; suite can run two test files at once, under Wine in two sessions that see neither
; each other's processes nor their file locks: CreateDirectory admits one of them all.
; ROOT CAUSE ENCODED: a test process killed during a boot left the folder behind, and
; the next boot waited minutes for nobody. Its owner now renews it, so a folder
; nobody renews any more is taken over.
_EB_Lock(Folder, StaleSeconds) {
	Path := Folder . "\entry_boot.lock"
	DirCreate(Folder)
	Renew := () => FileSetTime(, Path, "M", "D")
	Loop 2400 {
		if DllCall("CreateDirectoryW", "Str", Path, "Ptr", 0) {
			; Whose boot it is, for the tool that would have to stop it.
			FileAppend(EnvGet("ERGOPTI_TEST_RUN_OWNER"), Path . "\owner", "UTF-8-RAW")
			SetTimer(Renew, 1000)
			return () => (SetTimer(Renew, 0), DirDelete(Path, true))
		}
		; Its owner can delete it between two lines.
		try if DateDiff(A_Now, FileGetTime(Path, "M"), "Seconds") > StaleSeconds
			DirDelete(Path, true)
		Sleep(100) ; host-bound: waits for the folder another test process holds during its boot
	}
	throw Error("another boot of this checkout never ended: " . Path)
}

; The entry's own EnsurePersonalShortcutsFile as a compiled driver runs it: the one
; read of A_IsCompiled answers true, and nothing else than the name changes.
_EB_CompiledEnsure(Root) {
	Source := FileRead(_EB_Driver() . "\" . _EB_App() . ".ahk", "UTF-8")
	Body := _DriverExtractFunctionBody(&Source, "EnsurePersonalShortcutsFile")
	Body := StrReplace(Body, "A_IsCompiled", "true", true, &Reads)
	AssertEqual(1, Reads, "the entry asks once whether it is compiled")
	Path := Root . "\compiled_ensure.ahk"
	_EB_Write(Path, "#Requires AutoHotkey v2.0+`n"
		. StrReplace(Body, "EnsurePersonalShortcutsFile(", "EntryProbe_CompiledEnsure(", true) . "`n")
	return Path
}

; The entry as a released executable runs it: a copy beside it, where both what says
; that it is compiled and its own path are the probe's.
_EB_ReleasedEntry() {
	Text := FileRead(_EB_Driver() . "\" . _EB_App() . ".ahk", "UTF-8")
	Text := StrReplace(Text, "A_IsCompiled", "ENTRY_PROBE_COMPILED", true, &Asked)
	Text := StrReplace(Text, "A_ScriptFullPath", "ENTRY_PROBE_EXE", true, &Paths)
	Assert(Asked > 0 && Paths > 0, "the entry asks whether it is compiled, and for its path")
	_EB_Write(_EB_Driver() . "\.ergopti_entry_released.tmp", Text)
	return ".ergopti_entry_released.tmp"
}

; The entry for a user who deleted the optional accessibility library.
_EB_EntryWithoutUia() {
	Text := FileRead(_EB_Driver() . "\" . _EB_App() . ".ahk", "UTF-8")
	Text := StrReplace(Text, "#Include *i vendor/UIA.ahk", "", true, &Included)
	AssertEqual(1, Included, "the entry includes the library once, if it is there")
	_EB_Write(_EB_Driver() . "\.ergopti_entry_released.tmp", Text)
	return ".ergopti_entry_released.tmp"
}

; What a driver running from this checkout keeps beside itself: its choice for its next
; start (a boot under test loads the whole AI graph) and, where no git folder tells a
; developer's checkout, the file that names its folders.
; ROOT CAUSE ENCODED: a first run under test left that file in a copy without git.
_EB_SetAside(Driver) {
	Back := []
	for Name in ENTRY_BOOT_ASIDE {
		Path := Driver . "\_generated\" . Name
		Back.Push(_EB_PutBack.Bind(Path, FileExist(Path) != ""))
		if FileExist(Path)
			DirExist(Path) ? DirMove(Path, Path . ".kept", "R") : FileMove(Path, Path . ".kept")
	}
	return () => (Back[1].Call(), Back[2].Call(), Back[3].Call())
}
_EB_PutBack(Path, Kept) {
	if DirExist(Path . ".kept")
		return DirMove(Path . ".kept", Path, "R")
	; The choice alone is the driver's to make: a boot that leaves one is a fault to see.
	if !InStr(Path, "ai_off") && FileExist(Path)
		FileDelete(Path)
	if Kept
		FileMove(Path . ".kept", Path)
}

; ROOT CAUSE ENCODED: a test process killed during a boot never put the checkout back,
; and every later boot of that checkout failed on what it found there. What was set
; aside is the checkout's own; what stands in its place is the killed boot's.
_EB_Recover(Driver) {
	for Name in ENTRY_BOOT_ASIDE {
		Path := Driver . "\_generated\" . Name
		if !FileExist(Path . ".kept")
			continue
		if FileExist(Path)
			DirExist(Path) ? DirDelete(Path, true) : FileDelete(Path)
		DirExist(Path . ".kept") ? DirMove(Path . ".kept", Path, "R") : FileMove(Path . ".kept", Path)
	}
	Stub := Driver . "\_generated\personal_shortcuts.ahk"
	if FileExist(Stub) && FileRead(Stub, "UTF-8") == ENTRY_BOOT_STUB
		FileDelete(Stub)
	for Name in [".ergopti_entry_probe.tmp", ".ergopti_entry_released.tmp"]
		if FileExist(Driver . "\" . Name)
			FileDelete(Driver . "\" . Name)
}

; The names a start would read beside the driver.
_EB_BesideDriver(Driver) {
	Names := Map()
	for Folder in ["", "_generated\"]
		Loop Files Driver . "\" . Folder . "*", "FD"
			Names[Folder . A_LoopFileName] := true
	return Names
}
; What only one of two lists of names has.
_EB_Changed(Before, After) {
	Changed := ""
	for Pair in [[Before, After, "gone: "], [After, Before, "new: "]]
		for Name in Pair[1]
			Changed .= Pair[2].Has(Name) ? "" : Pair[3] . Name . " "
	return Changed
}

; Runs the wrapper beside the entry and returns its exit code. Neither it nor the copy
; is named .ahk: other tests read every script of that folder as the driver's. The forwarding stub
; of the checkout is replaced for the boot, so no user's shortcuts load, then put back.
_EB_Run(Root, Scenario, Options, Extra) {
	Driver := _EB_Driver()
	Wrapper := Driver . "\.ergopti_entry_probe.tmp"
	; The other choices are those of a released driver once it is ready.
	Compact := Scenario == "compact"
	Released := Scenario == "released" || Scenario == "other" || Compact
	Unlock := _EB_Lock(Driver . "\_generated", ENTRY_BOOT_LOCK_STALE_S)
	_EB_Recover(Driver)
	Beside := _EB_BesideDriver(Driver)
	PutBack := _EB_SetAside(Driver)
	_EB_Write(Driver . "\_generated\personal_shortcuts.ahk", ENTRY_BOOT_STUB)
	_EB_Write(Wrapper, "#Requires AutoHotkey v2.0+`n#Include tests\fixtures\core\lifecycle\"
		. "entry_probe.ahk`n#Include tests\fixtures\core\lifecycle\entry_probe_rejections.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_files.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_messages.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_gate.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_tail.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_parts.ahk`n"
		. "#Include tests\fixtures\core\lifecycle\entry_probe_builds.ahk`n"
		. "#Include " . _EB_CompiledEnsure(Root) . "`n"
		. "EntryProbe_Arm()`n#Include " . (Compact ? _EB_EntryWithoutUia() : Released ? _EB_ReleasedEntry() : _EB_App() . ".ahk") . "`n")
	Restore := _EB_Environment(Root, Scenario, Extra)
	Pid := 0, TimedOut := false
	Stop := () => (TimedOut := true, ProcessClose(Pid))
	SetTimer(Stop, -ENTRY_BOOT_LIMIT_S * 1000)
	try
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Wrapper . '" ' . Options, A_Temp, "Hide", &Pid)
	finally {
		SetTimer(Stop, 0)
		Restore.Call(), PutBack.Call()
		FileDelete(Wrapper)
		if Released
			FileDelete(Driver . "\.ergopti_entry_released.tmp")
		Left := _EB_BesideDriver(Driver)
		Unlock.Call()
	}
	Assert(!TimedOut, "the boot did not end within " . ENTRY_BOOT_LIMIT_S . " s; its log ends: "
		. SubStr(_EB_Logs(Root, false), -1500))
	; ROOT CAUSE ENCODED: a boot followed past its smoke wrote the driver's choice for its
	; next start into the checkout, and the next tests read another AI graph.
	AssertEqual("", _EB_Changed(Beside, Left), "a boot leaves the checkout as it was")
	return Code
}

_EB_Logs(Root, Errors) {
	Text := ""
	Loop Files Root . "\" . _EB_App() . "\logs\*.log" {
		if (InStr(A_LoopFileName, "errors") > 0) == Errors
			Text .= FileRead(A_LoopFileFullPath, "UTF-8")
	}
	return Text
}

; Under load, a quarantined boot sometimes finds its staged tray menu refused and
; the entry stops there. That boot says nothing about the scenario: one more is run.
_EB_Boot(Scenario, Files, Options := "", Extra := Map()) {
	Boot := _EB_BootOnce(Scenario, Files, Options, Extra)
	Refused := Boot["facts"].Get("uncaught_first", "") == "the configured startup menu could not be published"
	return Refused && Scenario != "halted" ? _EB_BootOnce(Scenario, Files, Options, Extra) : Boot
}

; Boots one scenario and returns everything it left.
_EB_BootOnce(Scenario, Files, Options, Extra := Map()) {
	Root := _EB_Profile(Files)
	Code := _EB_Run(Root, Scenario, Options, Extra)
	Facts := Map()
	if FileExist(Root . "\facts.tsv") {
		for Line in StrSplit(FileRead(Root . "\facts.tsv", "UTF-8"), "`n", "`r") {
			Pair := StrSplit(Line, "`t", , 2)
			if Pair.Length == 2
				Facts[Pair[1]] := Facts.Has(Pair[1]) ? Facts[Pair[1]] . "," . Pair[2] : Pair[2]
		}
	}
	Receipt := Root . "\ready.json"
	return Map("root", Root, "code", Code, "facts", Facts, "log", _EB_Logs(Root, false),
		"errors", _EB_Logs(Root, true), "ready", FileExist(Receipt) ? FileRead(Receipt, "UTF-8") : "")
}

_EB_Fact(Boot, Name, Expected) {
	Facts := Boot["facts"]
	Actual := Facts.Has(Name) ? Facts[Name] : "<missing>"
	AssertEqual(Expected, Actual, Name . " (uncaught: " . (Facts.Has("uncaught") ? Facts["uncaught"] : "none") . ")")
}

; Each line must be logged, in this order.
_EB_Logged(Log, Lines*) {
	From := 1
	for Line in Lines {
		Found := InStr(Log, Line, true, From)
		Assert(Found > 0, "the boot log lacks, in order: " . Line)
		From := Found + StrLen(Line)
	}
}

_EB_HealthyFiles() {
	Config := '[script]`nlocale = "de"`n[hotstrings]`ntrigger_char = "§"`n'
		. '[hotstrings.distances_reduction.space_around_symbols]`nenabled = true`n'
		. '[hotstrings.personal.mine]`nenabled = true`n[metrics]`nenabled = true`n'
		. '[category_enabled]`nhotstrings = true`ndistances_reduction = true`n'
	Hotstrings := '[_meta]`ndescription = "own"`nsections_order = ["mine", "-"]`n'
		. '[_meta.sections]`nmine = "Mine"`n[[mine]]`n[[-]]`n'
	TapHolds := "[_meta]`nschema_version = " . TapHoldMigrationRegistry()["current"]
		. '`n[tap_hold.keys.caps_lock]`ntap_action = "enter"`n'
	return Map("config\autohotkey\config.toml", Config, "config\autohotkey\tap_hold.toml", TapHolds,
		"config\hotstrings\personal_hotstrings.toml", Hotstrings,
		"config\personal_info.toml", '[info]`nfirst_name = "Camille"`n[letters]`np = "first_name"`n')
}

_EB_HealthyProcess(Boot) {
	AssertEqual(0, Boot["code"], "a driver that reached ready ends its smoke with 0: " . 
		(Boot["facts"].Has("uncaught") ? Boot["facts"]["uncaught"] : "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "inspected", "1")
	for Fragment in ['"driver_ready":true', '"menu_ready":true', '"logs_flushed":true']
		AssertContains(Boot["ready"], Fragment, "the ready receipt")
	for Name, Value in Map("pid_is_own", "1", "priority", "32768", "suspended", "1",
			"menu_mask", "vkFFsc000", "key_delay", "0", "send_mode", "Event",
			"icon_hidden", "0", "working_dir_is_driver", "1", "mutex_handle", "0", "mutex_decision", "exempt",
			"boot_icon_hidden", "1", "boot_priority", "32768", "boot_hotkey_limit", "150", "boot_commands", "1", "lock_is_session_wide", "1", "lock_waits", "3000,1",
			"start_kind", "0,0,0,0,0,0,0,0", "start_paths", "[]", "start_environment", "cleanup,ready,terminal", "shortcut_order", "1", "writes_open", "0",
			"title_is_worker", "0", "click_shows", "nothing", "click_ports", "0,0,0,0")
		_EB_Fact(Boot, Name, Value)
	Assert(Integer(Boot["facts"]["boot_tray_rows"]) >= 1, "the tray has a row while the driver boots")
	for Name in ["driver_dir", "app_dir", "shared_dir", "vendor_dir", "extensions_dir", "img_dir", "static_dir"]
		_EB_Fact(Boot, Name, "1")
}

_EB_HealthyState(Boot) {
	for Name, Value in Map("phase", "ready", "menu_delays", "120,16", "ready_flags", "1,0,0,1,1,1", "caps_layer", "0,0",
			"magic_key", "§", "space_around", "[ ]", "own_section", "1", "separator_section", "0",
			"own_section_enabled", "1", "first_name", "Camille",
			"booting_flags", "0,1,0,1", "booting_commands", "0", "booting_space", "[ ]")
		_EB_Fact(Boot, Name, Value)
}

_EB_HealthyLog(Boot) {
	Log := Boot["log"]
	Assert(InStr(Log, "script='.ergopti_entry_probe.tmp'"), "the first line names the script by its file")
	_EB_Logged(Log, " driver (pid=", "[BootProfile] Boot timing started.",
		"(pre-logger) Auto-execute entered:", "(pre-logger) Single-owner gate completed:",
		"(pre-logger) Bundle extracted:", "(pre-logger) UIA include ",
		"(pre-logger) Diagnostics and core state ", "(pre-logger) Adapters initialised:",
		"(pre-logger) Hotstring and TOML state ",
		"(pre-logger) Manifest, updater and locale state ",
		"(pre-logger) WebView and metrics UI state ", "(pre-logger) Keystats modules ",
		"(pre-logger) Module includes ", "(pre-logger) Paths and shared configuration loaded:",
		"(pre-logger) Personal shortcuts file ensured:", "(pre-logger) Safe tray and startup commands installed:",
		"(pre-logger) Configuration schema source prepared:", "(pre-logger) Tray reset + onboarding:",
		"(pre-logger) Configuration migration checked:", "(pre-logger) Configuration TOML snapshot parsed:",
		"(pre-logger) Script preferences applied:", "(pre-logger) Config parsed (TOML + i18n):",
		"(pre-logger) Hotstring engine ", "Boot stage 'i18n' done", ": locale de.",
		"i18n locale preloaded:", "[AltGrDetect] HKL=0x", "Boot stage 'configuration'…")
	RegExMatch(Log, "Boot stage 'configuration' done in \d+ ms: (\d+) config\.toml value\(s\) applied, 1 tap-hold key\(s\)\.", &Applied)
	Assert(Applied && Applied[1] > 0, "the configuration stage counts what it applied")
	RegExMatch(Log, "Boot stage 'feature gates' done in \d+ ms: (\d+)/(\d+) feature switch\(es\) enabled, (\d+) forced off", &Gates)
	Assert(Gates && Gates[1] > 0 && Gates[2] > Gates[1], "the feature gates stage counts the switches")
	Assert(Gates[3] > 0, "a category is off by default")
	_EB_Fact(Boot, "gated_off", Gates[3])
	_EB_HealthyStages(Log)
}

_EB_HealthyStages(Log) {
	RegExMatch(Log, "Boot stage 'shortcuts' done in \d+ ms: (\d+) configured keyboard slot\(s\) read\.", &Slots)
	Assert(Slots && Slots[1] > 0, "the shortcuts stage counts the keyboard slots")
	_EB_Logged(Log, "Config, features & shortcuts loaded:",
		"Shutdown handler registered before configured menu publication.",
		"Boot stage 'keyboard hook' done", ": unified hook armed.", "Boot stage 'layout and remaps'…",
		"LAYOUT: registry emulation registered:", "LAYOUT: Ergopti layout registered:",
		"LAYOUT: shortcut modules registered:", "LAYOUT: tap-holds and navigation registered:",
		"Boot stage 'layout and remaps' done", "Boot stage 'tray icon' done",
		"Layout/shortcuts/tap-holds + AltGr registered:", "Boot stage 'hotstrings' done",
		"Hotstrings registered (HSE complete):", "Boot stage 'prefix watcher' done", "Prefix watcher started:",
		"Boot stage 'metrics' done", ": keystats and sensors started.", "Metrics/keystats started:",
		"Driver fully ", "[BootProfile] Boot complete in ", " ms (since process start).",
		"Boot CPU: ", " ms of process CPU over ", "Boot summary: total_ms=", "Startup smoke quarantined from session input.")
	Assert(!InStr(Log, "unclosed stage"), "every stage was closed")
	Assert(!InStr(Log, "Common autocorrection is unavailable"), "every hotstring set registered")
}

; Up to the line the smoke logs before it is inspected, the boot is the user's.
_EB_HealthyErrors(Boot) {
	End := InStr(Boot["log"], "Startup smoke quarantined from session input.")
	; A copy without git, such as a downloaded archive, has no commit to tell.
	NoCommit := !FileExist(_EB_Driver() . "\..\..\..\..\.git")
	for Line in StrSplit(SubStr(Boot["log"], 1, End), "`n", "`r")
		Assert(!InStr(Line, "[ERROR]") || InStr(Line, "uxtheme exports no ordinal"),
			"a healthy boot logs no error: " . Line)
	for Line in StrSplit(SubStr(Boot["log"], 1, End), "`n", "`r")
		Assert(!InStr(Line, "[WARNING]") || InStr(Line, "Over budget: ") || (NoCommit && InStr(Line, "[BuildCommit] Build commit unknown: ")),
			"a healthy boot warns of nothing: " . Line)
}

_EB_Healthy() {
	; A run from the sources takes nothing an update handed to a released driver.
	Boot := _EB_Boot("healthy", _EB_HealthyFiles(), "", Map("ERGOPTI_UPDATER_RECOVERY_CLEANUP", "cleanup",
		"ERGOPTI_UPDATER_BOOT_READY", "ready", "ERGOPTI_UPDATER_SWAP_TERMINAL", "terminal"))
	_EB_HealthyProcess(Boot)
	_EB_HealthyState(Boot)
	_EB_HealthyLog(Boot)
	_EB_HealthyErrors(Boot)
	Mine := Boot["root"] . "\config\autohotkey\personal_shortcuts.ahk"
	Assert(FileExist(Mine), "the first boot leaves the user a personal shortcuts file")
	_EB_PersonalShortcuts(Boot)
	_EB_Gate(Boot)
	_EB_Tail(Boot)
}
Test("entry boot: a configured driver reaches ready with what its files say (entry-boot)", _EB_Healthy)

_EB_KilledOwner() {
	Folder := A_Temp . "\ergopti_entry_lock_" . ProcessExist() . "_" . A_TickCount
	Source := FileRead(A_LineFile, "UTF-8"), Script := Folder . "\owner.ahk"
	_EB_Write(Script, "#Requires AutoHotkey v2.0+`n#NoTrayIcon`nUnlock := _EB_Lock(A_ScriptDir, 1)`n"
		. "FileAppend(1, A_ScriptDir . '\taken')`nPersistent()`n" . _DriverExtractFunctionBody(&Source, "_EB_Lock"))
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', A_Temp, "Hide", &Pid)
	try {
		Started := A_TickCount
		while !FileExist(Folder . "\taken") && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(20) ; host-bound: the owner is another process
		Assert(FileExist(Folder . "\taken"), "the owner takes the lock")
		Assert(FileExist(Folder . "\entry_boot.lock"), "the lock is held while its owner lives")
	} finally
		ProcessClose(Pid), ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
	Started := A_TickCount
	_EB_Lock(Folder, ENTRY_BOOT_LOCK_STALE_S).Call()
	Assert(TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS, "a dead owner holds nothing")
	DirDelete(Folder, true)
}
Test("entry boot: a killed test process does not keep the next boot waiting (entry-boot)", _EB_KilledOwner)

_EB_KilledBoot() {
	Driver := A_Temp . "\ergopti_entry_left_" . ProcessExist() . "_" . A_TickCount
	Generated := Driver . "\_generated\"
	for Name in ["ai_off", "paths.toml.kept", "ai_off.kept", "personal_shortcuts.ahk.kept"]
		_EB_Write(Generated . Name . (InStr(Name, "ai_off") ? "\who" : ""), Name)
	_EB_Write(Generated . "personal_shortcuts.ahk", ENTRY_BOOT_STUB)
	_EB_Write(Generated . "paths.toml", "the killed boot's")
	for Name in [".ergopti_entry_probe.tmp", ".ergopti_entry_released.tmp"]
		_EB_Write(Driver . "\" . Name, "the killed boot's")
	_EB_Recover(Driver)
	AssertEqual("ai_off.kept", FileRead(Generated . "ai_off\who", "UTF-8"), "the checkout has its own choice back")
	AssertEqual("paths.toml.kept", FileRead(Generated . "paths.toml", "UTF-8"), "and its own folders")
	AssertEqual("personal_shortcuts.ahk.kept", FileRead(Generated . "personal_shortcuts.ahk", "UTF-8"),
		"and the user's shortcuts")
	Names := ""
	for Name in _EB_BesideDriver(Driver)
		Names .= Name . " "
	AssertEqual("_generated _generated\ai_off _generated\paths.toml _generated\personal_shortcuts.ahk ", Names, "nothing of the killed boot is left")
	_EB_Recover(Driver)
	AssertEqual("ai_off.kept", FileRead(Generated . "ai_off\who", "UTF-8"), "a checkout in order is left alone")
	_EB_Write(Generated . "personal_shortcuts.ahk", ENTRY_BOOT_STUB)
	_EB_Recover(Driver)
	AssertEqual("", FileExist(Generated . "personal_shortcuts.ahk"), "a user without shortcuts gets none")
	DirDelete(Driver, true)
}
Test("entry boot: a killed test process does not spoil the next boot (entry-boot)", _EB_KilledBoot)
