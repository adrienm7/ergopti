; tests/unit/gestures/engine/test_gesture_boot.ahk

; ==============================================================================
; MODULE: Gesture Module Boot
; DESCRIPTION:
; What loading the gestures module does with the saved settings, and what its
; start does with the window hook. Each case boots the module in its own
; AutoHotkey process, over a prepared configuration and doubles of the owners it
; calls, so nothing reaches the registry or the suite's own hotkeys. The process
; loads the module's own file and constants beside empty stand-ins for the action
; files, whose dependencies are the whole driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Booted Process =======
; =================================
; =================================

; Lays the module out in a folder: its real boot file, empty stand-ins beside it.
_GBOOT_Stage(Directory) {
	Engine := Directory . "\gestures\engine"
	for _, Folder in [Engine, Directory . "\gestures\adapters", Directory . "\platform\system"]
		DirCreate(Folder)
	for _, Name in ["init.ahk", "constants.ahk"]
		FileCopy(A_ScriptDir . "\..\gestures\engine\" . Name, Engine . "\" . Name)
	for _, Name in ["actions", "system_actions", "window_placement", "power_actions", "radio_actions",
			"speech_actions", "direction", "incremental", "incremental_tracker"]
		FileAppend("", Engine . "\" . Name . ".ahk")
	for _, Name in ["gestures\adapters\touchpad_hid", "gestures\adapters\raw_touchpad",
			"platform\system\raw_input", "platform\system\raw_input_hub"]
		FileAppend("", Directory . "\" . Name . ".ahk")
	return Engine . "\init.ahk"
}

; Boots the module in a child process and returns what it noted.
; @param Saved {String} AHK literal of the saved [gestures] map.
; @param Steps {Array} Script lines run once the module is loaded.
_GBOOT_Run(Saved, Steps) {
	Directory := A_Temp . "\gesture-boot-" . A_TickCount . "-" . Random(10000, 99999)
	DirCreate(Directory)
	try {
		Module := _GBOOT_Stage(Directory)
		Script := Directory . "\boot.ahk", Report := Directory . "\report.txt"
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
			; A failing load ends the process with its message, never waits on a dialog.
			. 'OnError((Err, *) => (FileAppend("ERROR " . Err.Message, A_Args[1]), ExitApp(3)))' . "`n"
			. 'global ConfigurationFile := "C:\boot\config.toml", Owned := 0' . "`n"
			. 'global _IniCache := Map("gestures", ' . Saved . ")`n"
			. 'global Features := Map("gestures", Map("enabled", false))' . "`n"
			. '#Include "' . A_ScriptDir . '\..\_generated\touchpad_registry.ahk"' . "`n"
			. '#Include "' . Module . '"' . "`n"
		for _, Line in Steps
			Source .= Line . "`n"
		Source .= "ExitApp(0)`n"
		for _, Line in _GBOOT_Doubles()
			Source .= Line . "`n"
		FileAppend(Source, Script, "UTF-8")
		Quote := Chr(34)
		Code := RunWait(Quote . A_AhkPath . Quote . " /ErrorStdOut=UTF-8 " . Quote . Script . Quote
			. " " . Quote . Report . Quote, Directory, "Hide")
		Noted := FileExist(Report) ? StrReplace(FileRead(Report, "UTF-8"), "`r") : ""
		AssertEqual(0, Code, "the booted module must run to its end: " . Noted)
		AssertTrue(Noted != "", "the booted module noted nothing")
		return Noted
	} finally DirDelete(Directory, true)
}

; The owners the module calls, each noting what reached it.
_GBOOT_Doubles() {
	return [
		'Note(Text) => FileAppend(Text . "``n", A_Args[1], "UTF-8")',
		't(Key, *) => Key',
		'GesturesReadConfig() => Note("read the saved assignments")',
		'IniCacheGet(Cache, Section, Key) {',
		'	return Cache.Has(Section) && Cache[Section].Has(Key) ? Cache[Section][Key] : "_"',
		'}',
		'GestureConsumeAutoConfigureFlag(Path) => Note("auto-configure from " . Path)',
		'ReloadTakeOver_Own(StartFn) {',
		'	global Owned := StartFn',
		'	Note("start handed over")',
		'}',
		'RawTouchpadStart() {',
		'	Note("raw touchpad started")',
		'	return true',
		'}',
		'_GestureOnForeground(Hook, Event, Window, *) {',
		'	global Watched',
		'	if IsSet(Watched) && Window = Watched.Hwnd',
		'		Note("foreground event=" . Event . " inline=" . (A_IsCritical != 0))',
		'}',
		'LoggerStart(Tag, Text, *) => Note("start: " . Text)',
		'LoggerSuccess(Tag, Text, Args*) => Note("success: " . Format(Text, Args*))',
		'LoggerError(Tag, Text, *) => Note("error: " . Text)']
}





; =================================
; =================================
; ======= 2/ Saved Settings =======
; =================================
; =================================

_GBOOT_Asked() {
	Report := _GBOOT_Run('Map("auto_configure_on_next_start", 1)', ['Note("loaded " . Owned.Name)'])
	AssertEqual("read the saved assignments`nauto-configure from C:\boot\config.toml`n"
		. "start handed over`nloaded _GestureStartWatching`n", Report,
		"a load reads the assignments, honors the wizard's request and hands its start over unrun")
}
Test("gesture boot: the wizard's auto-configure request is consumed", _GBOOT_Asked)

_GBOOT_NotAsked() {
	for _, Saved in ['Map("auto_configure_on_next_start", 0)', "Map()"] {
		AssertEqual("read the saved assignments`nstart handed over`n", _GBOOT_Run(Saved, []),
			"no auto-configuration without a request: " . Saved)
	}
}
Test("gesture boot: without a request nothing is auto-configured", _GBOOT_NotAsked)





; ===============================
; ===============================
; ======= 3/ Window Hook ========
; ===============================
; ===============================

_GBOOT_Watching() {
	; The event is raised from a timer thread: during the load itself, a new
	; thread would copy the loading thread's settings and look like the same one.
	Report := _GBOOT_Run("Map()", [
		'SetTimer(Watch, -1)',
		'return',
		'Watch() {',
		'global Watched := Gui("+AlwaysOnTop", "Ergopti gesture boot")',
		'Watched.Show("w300 h200")',
		'Owned.Call()',
		'Critical("On")',
		'DllCall("User32\NotifyWinEvent", "UInt", 0x0003, "Ptr", Watched.Hwnd, "Int", 0, "Int", 0)',
		'Started := A_TickCount',
		'while A_TickCount - Started < ' . TEST_NATIVE_SETTLE_TIMEOUT_MS . ' {',
		'	if InStr(FileRead(A_Args[1], "UTF-8"), "foreground event=")',
		'		break',
		'	Sleep(10) `; host-bound: the event is delivered on the message queue',
		'}',
		'Note("done")',
		'ExitApp(0)',
		'}'])
	AssertContains(Report, "success: Gestures module initialised — ready (window hook: active")
	AssertContains(Report, "foreground event=3 inline=1`n",
		"the module's own process is followed too, on the thread that receives the event")
	AssertFalse(InStr(Report, "error:"), Report)
}
Test("gesture boot: the started module follows foreground changes", _GBOOT_Watching)

_GBOOT_Refused() {
	Report := _GBOOT_Run("Map()", [
		'CallbackCreate.DefineProp("Call", {Call: (*) => 0})',
		'Owned.Call()'])
	AssertContains(Report, "error: SetWinEventHook failed — window-order tracking disabled",
		"a refused hook is reported")
	AssertContains(Report, "window hook: unavailable, raw touchpad: unavailable")
}
Test("gesture boot: a refused window hook is reported, not claimed", _GBOOT_Refused)

; The system keeps the flags of a hook to itself, and not every host honors
; them: the request is read where the module hands it over.
_GBOOT_Request() {
	Report := _GBOOT_Run("Map()", [
		'Ask(Self, Procedure, Args*) {',
		'	Note("window hook events=" . Args[2] . "-" . Args[4] . " module=" . Args[6]',
		'		. " process=" . Args[10] . " thread=" . Args[12] . " flags=" . Args[14])',
		'	return 1234',
		'}',
		'DllCall.DefineProp("Call", {Call: Ask})',
		'Owned.Call()'])
	AssertContains(Report, "window hook events=3-3 module=0 process=0 thread=0 flags=0`n",
		"the foreground event alone, out of context and so without a module, with no thread or process left out")
}
Test("gesture boot: the window hook leaves out no window of the driver", _GBOOT_Request)
