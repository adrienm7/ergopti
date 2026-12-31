; tests/unit/diagnostics/ui/test_debug_windows_calls.ahk

; ==============================================================================
; MODULE: Debug Windows Call Tests (Windows)
; DESCRIPTION:
; What the Debug menu's small owners ask Windows for: the two console views, the
; log rows, the bug report chord and the control adapter's native calls.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

; fixtures/platform_child_debug_windows.ahk
global _DWC_FIXTURE := "debug_windows.ahk"
global _DWC_REQUESTED := "info ReportShortcut Bug report requested by the shortcut of the application's own windows."





; ================================
; ================================
; ======= 1/ Windows Calls =======
; ================================
; ================================

_DWC_Console() {
	global _DWC_FIXTURE
	View := ["read shared\ui\apps.manifest.json UTF-8", "", "title " . Identifiers.App.DISPLAY_NAME . " ahk_id <own>",
		"frame ahk_id <own>", "screen 2", "move 350 250 500 400 ahk_id <own>", "activate ahk_id <own>", "1"]
	Lines := []
	for Name in ["vars", "history"] {
		View[2] := Name
		Lines.Push(View*)
	}
	PlatformChildExpect(_DWC_FIXTURE, "console", Lines*)
}
Test("console: each view is opened, named, centered and shown (console-calls)", _DWC_Console)

_DWC_Openers() {
	global _DWC_FIXTURE
	Told := "info LogOpeners No errors file for today at '<out>-errors.txt'; the user is told instead."
	Notice := "notice [menu.debug.no_errors_today] info"
	PlatformChildExpect(_DWC_FIXTURE, "openers", 'run [explorer.exe] "<out>-logs"', "1", "ports Integer",
		'run [notepad.exe] "<out>-today.txt"', "1", "ports Integer", Told, Notice, "1", "ports Integer", Told, Notice,
		"error LogOpeners The no-errors-today notification was not delivered.", "0", "ports Integer",
		'run [notepad.exe] "<out>-errors.txt"', "1",
		"error LogOpeners Logs folder '<out>-errors.txt\below' could not be created: (183) File already exists..", "0")
}
Test("log openers: each row starts its program or says why not (log-openers-calls)", _DWC_Openers)

_DWC_Shortcut() {
	global _DWC_FIXTURE
	PlatformChildExpect(_DWC_FIXTURE, "shortcut", "criterion <own process>", "hotkey ^+r ReportShortcut_Press",
		"criterion", "debug ReportShortcut Ctrl+Shift+R reports a bug from the application's own windows.")
}
Test("report shortcut: the chord is registered under our own process (report-shortcut-calls)", _DWC_Shortcut)
Test("report shortcut: the first press after the computer started reports, its repetition does not (report-shortcut-first)",
	() => PlatformChildExpect(_DWC_FIXTURE, "first_press", _DWC_REQUESTED, "report", "1", "0", _DWC_REQUESTED, "report", "1"))

_DWC_Refused() {
	global _DWC_FIXTURE
	PlatformChildExpect(_DWC_FIXTURE, "refused", "dll User32\RegisterWindowMessageW",
		"OSError what=HealthCheck_ControlMessage extra=The diagnostics control message could not be registered.",
		"dll Kernel32\GetCurrentProcess", "dll Kernel32\GetProcessTimes", "OSError what=HealthCheck_ControlCreationTime "
		. "extra=The diagnostics control process lifetime could not be read.")
}
Test("diagnostics control: the creation time is asked beside the three others (diagnostics-control-times)",
	() => PlatformChildExpect(_DWC_FIXTURE, "times", "dll Kernel32\GetCurrentProcess", "dll Kernel32\GetProcessTimes",
		"times 32 bytes, places 8 16 24, first 0", "77"))
Test("diagnostics control: a native call that fails is named (diagnostics-control-refused)", _DWC_Refused)





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_DWC_Messages() {
	AssertEqual("Diagnostics control requires cancellation or a one-shot period.",
		_LXO_Message(HealthCheck_ControlTimer.Bind(() => 0, 1)))
	AssertEqual("Native system information requires a 48-byte buffer.",
		_LXO_Message(HealthCheck_NativeSystemInfo.Bind(Buffer(47, 0))))
}
Test("diagnostics control: a refused argument is named (diagnostics-control-messages)", _DWC_Messages)

; Opens the console with one native step answering false, and returns the log.
_DWC_ConsoleSaid(Kind, Step := "") {
	_ConsoleTestNative.Reset()
	Original := Step = "" ? 0 : _ConsoleTestNative.GetOwnPropDesc(Step)
	try {
		if Step != ""
			_ConsoleTestNative.DefineProp(Step, { Call: (*) => false })
		AssertEqual(false, ConsoleWindow_Open(Kind, _ConsoleTestNative))
	} finally if Step != ""
		_ConsoleTestNative.DefineProp(Step, Original)
	return _ENR_Logged()
}
_DWC_ConsoleRefusals() {
	for Step, Reason in Map("Open", "Console opening was refused.", "Title", "Console titling was refused.",
			"Move", "Console placement was refused.", "Activate", "Console activation was refused.")
		AssertContains(_DWC_ConsoleSaid("list_vars", Step),
			"[ConsoleWindow] Could not open debug view 'list_vars': " . Reason . ".")
	AssertContains(_DWC_ConsoleSaid("foreign"), "Could not open debug view 'foreign': Unknown console view 'foreign'..")
}
Test("console: the log names the step that was refused (console-refusals)", _LEX_Isolated.Bind(_DWC_ConsoleRefusals))

_DWC_Ratio(Width, Height) {
	global _SharedDir
	Saved := _SharedDir, Root := _LEX_Folder("ratios")
	try {
		DirCreate(Root . "ui")
		FileAppend('{"native_windows": {"console": {"width_ratio": ' . Width . ', "height_ratio": ' . Height . '}}}',
			Root . "ui\apps.manifest.json", "UTF-8-RAW")
		_SharedDir := RTrim(Root, "\")
		return ConsoleWindow_ReadRatios()
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}
_DWC_Ratios() {
	Ratios := _DWC_Ratio("1", "0.5")
	AssertEqual(1, Ratios["width_ratio"], "the whole screen is the most")
	AssertEqual(0.5, Ratios["height_ratio"])
	for Bad in ["0", "-0.5", "1.01", '"0.5"'] {
		AssertEqual("Invalid console width_ratio.", _LXO_Message(_DWC_Ratio.Bind(Bad, "0.5")), Bad)
		AssertEqual("Invalid console height_ratio.", _LXO_Message(_DWC_Ratio.Bind("0.5", Bad)), Bad)
	}
}
Test("console: a ratio outside the screen is refused by its name (console-ratios)", _DWC_Ratios)

_DWC_ShortcutRun() {
	; A test before this one may have started a report at a tick still to come.
	Armed := [], NeverRepeated := -(2 ** 40)
	_LXO_With(TimerArmOneShotMs, (Self, Fn, Delay) => Armed.Push([Fn, Delay]), () => _LXO_With(TimingsGet,
		(Self, Names*) => (Armed.Push(Names), NeverRepeated), ReportShortcut_Press))
	AssertEqual("ui", Armed[1][1])
	AssertEqual("bug_report_shortcut_repeat_ms", Armed[1][2])
	AssertEqual(1, Armed[2][2], "the report starts on its own thread")
	Reported := []
	_LXO_With(HealthCheck_ReportBug, (*) => Reported.Push(1), Armed[2][1])
	AssertEqual(1, Reported.Length)
	AssertContains(_ENR_Logged(), "[ReportShortcut] Bug report requested by the shortcut of the application's own windows.")
	AssertEqual(false, _LXO_With(WinActive, (*) => 0, _ReportShortcut_OwnWindowActive))
}
Test("report shortcut: a press asks for one report off the key's thread (report-shortcut-run)",
	_LEX_Isolated.Bind(_DWC_ShortcutRun))
