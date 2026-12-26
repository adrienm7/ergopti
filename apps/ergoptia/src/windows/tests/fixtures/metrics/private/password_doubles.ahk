; tests/fixtures/metrics/private/password_doubles.ahk

; ==============================================================================
; MODULE: Password Field Doubles
; DESCRIPTION:
; Loads the password detector of the metrics with a focus, a worker and a system
; that are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/engine/capture/password.ahk

class Keystats {
	static scalar_fragment := true
	static scalar_epoch := 5
}

HotPath_NoteWinEvent() => Called("event")
WIGetFocusedControlToken() => Child.answers.Get("control", 81)
WIGetForegroundHwnd() => Child.answers.Get("front", 80)
KS_GetPhysicalInputEpoch() => 33
WinGetProcessName(Title) => Called("process", Title)
WinGetClass(Title) => Called("class", Title)
WinGetStyle(Title) => Called("style", Title)
UIASW_RequestPassword(Context, Terminal) => Called("request", Context["Control"])
UIASW_Start() => Called("warm")
UIASW_ContextMatches(Expected, Observed, Live) => Called("match", Expected["Name"], Observed["Name"], Live["Name"])

Refuse(*) {
	throw Error("it broke")
}

Reset() {
	C := KLPasswordCache
	C.last_hwnd := 0, C.last_at := 0, C.last_val := false, C.last_focus_generation := 0, C.last_element_id := ""
	C.generation := 10, C.pending_hwnd := 0, C.pending_focus_generation := 0, C.focus_generation := 7
	C.current_element_id := "", C.focus_hook := 0, C.focus_callback := 0, C.focus_tracking_active := false
	Keystats.scalar_fragment := true, Keystats.scalar_epoch := 5
}

; The published verdict: "window verdict focus element, current element, epoch".
Verdict() {
	C := KLPasswordCache
	return C.last_hwnd . " " . C.last_val . " " . C.last_focus_generation . " " . C.last_element_id . ", " . C.current_element_id
		. ", " . C.generation
}

; The confirmation that is awaited: "window focus".
Awaited() => KLPasswordCache.pending_hwnd . " " . KLPasswordCache.pending_focus_generation
