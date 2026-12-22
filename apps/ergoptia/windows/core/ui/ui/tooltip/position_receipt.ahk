; core/ui/ui/tooltip/position_receipt.ahk

#Requires AutoHotkey v2.0+

; A cached screen coordinate is only reusable while the foreground window is
; still attached to the same monitor environment. HWND alone is insufficient:
; Windows keeps it stable while a window crosses monitors, the taskbar changes
; a work area, or per-monitor DPI changes.

_TooltipNativeMonitorFromWindow(Hwnd) {
	try return DllCall("User32\MonitorFromWindow", "Ptr", Hwnd, "UInt", 2, "Ptr")
	return 0
}

_TooltipNativeMonitorWorkArea(MonitorHandle) {
	Info := Buffer(40, 0)
	NumPut("UInt", 40, Info, 0)
	Ok := false
	try Ok := DllCall("User32\GetMonitorInfoW", "Ptr", MonitorHandle,
		"Ptr", Info.Ptr, "Int")
	if !Ok
		return 0
	return Map(
		"left", NumGet(Info, 20, "Int"),
		"top", NumGet(Info, 24, "Int"),
		"right", NumGet(Info, 28, "Int"),
		"bottom", NumGet(Info, 32, "Int")
	)
}

_TooltipNativeWindowDpi(Hwnd) {
	try return DllCall("User32\GetDpiForWindow", "Ptr", Hwnd, "UInt")
	return 0
}

_TooltipReadPositionReceipt(Hwnd, MonitorFn?, WorkAreaFn?, DpiFn?) {
	if !Hwnd
		return 0
	if !IsSet(MonitorFn)
		MonitorFn := _TooltipNativeMonitorFromWindow
	if !IsSet(WorkAreaFn)
		WorkAreaFn := _TooltipNativeMonitorWorkArea
	if !IsSet(DpiFn)
		DpiFn := _TooltipNativeWindowDpi

	MonitorHandle := 0
	try MonitorHandle := MonitorFn.Call(Hwnd)
	if !MonitorHandle
		return 0
	WorkArea := 0
	try WorkArea := WorkAreaFn.Call(MonitorHandle)
	Required := ["left", "top", "right", "bottom"]
	if !IsObject(WorkArea)
		return 0
	for , Key in Required {
		if !WorkArea.Has(Key)
			return 0
	}
	Dpi := 0
	try Dpi := DpiFn.Call(Hwnd)
	if !(Dpi is Integer) or Dpi <= 0
		return 0

	return Map(
		"monitor", MonitorHandle,
		"work_left", WorkArea["left"],
		"work_top", WorkArea["top"],
		"work_right", WorkArea["right"],
		"work_bottom", WorkArea["bottom"],
		"dpi", Dpi
	)
}

; Each monitor's rectangle in physical pixels and in this process's units. The
; process is system DPI aware (AutoHotkey's manifest), so on a monitor of another
; scale than the primary one Windows gives it scaled coordinates, while the caret
; sources answer physical pixels. The physical half is read under a per-monitor
; thread context held for these calls only.
; @returns {Array} { Physical, Driver }; empty on a Windows before 10 1607, or
;   when the monitors changed between the two reads: one space is then assumed.
_TooltipMonitorSpaces() {
	static DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE := -3
	PreviousCritical := Critical("On")
	try {
		Driver := _TooltipMonitorRects()
		PreviousContext := 0
		try PreviousContext := DllCall("User32\SetThreadDpiAwarenessContext",
			"Ptr", DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE, "Ptr")
		if !PreviousContext
			return []
		try Physical := _TooltipMonitorRects()
		finally DllCall("User32\SetThreadDpiAwarenessContext", "Ptr", PreviousContext, "Ptr")
	} finally {
		Critical(PreviousCritical)
	}
	if (Physical.Length != Driver.Length)
		return []
	Spaces := []
	for Index, Rect in Physical
		Spaces.Push({ Physical: Rect, Driver: Driver[Index] })
	return Spaces
}

_TooltipMonitorRects() {
	Rects := []
	Loop MonitorGetCount() {
		MonitorGet(A_Index, &L, &Top, &R, &B)
		Rects.Push({ X: L, Y: Top, W: R - L, H: B - Top })
	}
	return Rects
}

; How long a cached position may be reused. One the caret feed wrote has no age:
; while the same feed is live and the window has not moved, the caret did not
; move either, or its event would have replaced the entry. Any other entry is a
; sample, and keeps the caller's bound.
; @param Cache {Map|Integer} The cached position.
; @param Hwnd {Integer} The foreground window.
; @param SampleMs {Integer} The bound of a sampled position.
_TooltipPositionLifetime(Cache, Hwnd, SampleMs) {
	static EVENT_FED_MS := 0x7FFFFFFF
	if !IsObject(Cache) || Cache.Get("feed", "") == "" || Cache["feed"] !== UIASW_CaretFeed()
			|| Cache["origin"] == "" || Cache["origin"] !== _TooltipWindowOrigin(Hwnd)
		return SampleMs
	return EVENT_FED_MS
}

; The place and size of a window as one comparable text, "" when unreadable: a
; window that moves takes its caret along without a caret event.
_TooltipWindowOrigin(Hwnd) {
	try {
		WinGetPos(&X, &Y, &W, &H, "ahk_id " . Hwnd)
		return X . "," . Y . "," . W . "," . H
	}
	return ""
}

_TooltipPositionReceiptsEqual(Left, Right) {
	if !IsObject(Left) or !IsObject(Right)
		return false
	for , Key in ["monitor", "work_left", "work_top", "work_right",
			"work_bottom", "dpi"] {
		if !Left.Has(Key) or !Right.Has(Key) or Left[Key] != Right[Key]
			return false
	}
	return true
}

_TooltipPositionCacheCanReuse(Cache, Hwnd, CurrentEnvironment, NowTick,
		MaxAgeMs, CurrentControl) {
	if !IsObject(Cache)
		return false
	for , Key in ["hwnd", "tick", "environment"] {
		if !Cache.Has(Key)
			return false
	}
	return (Cache["hwnd"] == Hwnd
		and CurrentControl != 0 && Cache.Get("control", 0) == CurrentControl
		and TickElapsed64(Cache["tick"], NowTick) <= MaxAgeMs
		and _TooltipPositionReceiptsEqual(Cache["environment"], CurrentEnvironment))
}
