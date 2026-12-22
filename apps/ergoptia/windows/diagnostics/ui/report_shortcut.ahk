; diagnostics/ui/report_shortcut.ahk

; ==============================================================================
; MODULE: Bug Report Shortcut (Windows)
; DESCRIPTION:
; Ctrl+Shift+R in one of the application's own windows opens « Signaler un bug »,
; the Debug menu's row. The macOS and Linux twin is
; _shared/diagnostics/engine/report_shortcut.lua.
;
; FEATURES & RATIONALE:
; 1. Only our own windows. The same chord reloads a page without its cache in
;    every browser: the hotkey lives under a criterion on this process, so
;    another application's key is never taken.
; 2. Two ways in. A key the layout emulation types reaches the window as this
;    driver's own Send, which triggers no hotkey: the emulation asks
;    ReportShortcut_Claims before it sends a chord.
; 3. One report per press: a held key repeats, and every report opens a form.
; ==============================================================================

#Requires AutoHotkey v2.0

; The chord, as the hotkey and the layout emulation (_RemapEmit) spell it.
global REPORT_SHORTCUT_CHORD := "^+r"
; The tick of the last report the shortcut started, 0 for none.
global _ReportShortcutLast := 0

; Registers the hotkey, live only while one of this process's windows is active.
; @param HotkeyFn {Func} Test seam.
; @param CriterionFn {Func} Test seam.
ReportShortcut_Init(HotkeyFn := Hotkey, CriterionFn := HotIfWinActive) {
	global REPORT_SHORTCUT_CHORD
	CriterionFn.Call("ahk_pid " . PLC_CurrentProcessIdStrict())
	try HotkeyFn.Call(REPORT_SHORTCUT_CHORD, ReportShortcut_Press)
	finally CriterionFn.Call()
	LoggerDebug("ReportShortcut", "Ctrl+Shift+R reports a bug from the application's own windows.")
}

; Whether a chord the layout emulation is about to send is ours; it is then run
; instead of sent.
; @param SendStr {String} The chord, in Send's notation.
; @param ActiveFn {Func} Whether one of this process's windows is active.
; @param RunFn {Func} Starts the report.
; @returns {Boolean}
ReportShortcut_Claims(SendStr, ActiveFn := _ReportShortcut_OwnWindowActive, RunFn := ReportShortcut_Press) {
	global REPORT_SHORTCUT_CHORD
	if !(SendStr = REPORT_SHORTCUT_CHORD) || !ActiveFn.Call()
		return false
	RunFn.Call()
	return true
}

_ReportShortcut_OwnWindowActive() {
	return WinActive("ahk_pid " . PLC_CurrentProcessIdStrict()) != 0
}

; One press. The report runs on its own thread, never on the key's.
; @returns {Boolean} False for a repetition.
ReportShortcut_Press(*) {
	return _ReportShortcut_Start(A_TickCount, TimingsGet("ui", "bug_report_shortcut_repeat_ms"),
		() => TimerArmOneShotMs(_ReportShortcut_Report, 1))
}

_ReportShortcut_Start(Now, RepeatMs, StartFn) {
	global _ReportShortcutLast
	if _ReportShortcutLast && Now - _ReportShortcutLast < RepeatMs
		return false
	_ReportShortcutLast := Now
	LoggerInfo("ReportShortcut", "Bug report requested by the shortcut of the application's own windows.")
	StartFn.Call()
	return true
}

_ReportShortcut_Report(*) {
	HealthCheck_ReportBug()
}
