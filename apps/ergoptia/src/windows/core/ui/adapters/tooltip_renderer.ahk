; core/ui/adapters/tooltip_renderer.ahk

; ==============================================================================
; MODULE: TooltipRenderer Adapter (AutoHotkey)
; DESCRIPTION:
; AHK v2 implementation of the TooltipRenderer port contract defined in
; apps/ergoptia/src/_shared/core/ports/TooltipRenderer.spec.js. Wraps the existing
; infra/tooltip.ahk subsystem behind the four canonical functions
; (TooltipRShow, TooltipRHide, TooltipRIsVisible, TooltipRUpdateElement) so
; domain modules can control tooltip display without coupling to the AHK-
; specific Gui / tooltip implementation.
;
; NAMING CONVENTION:
; Port method → AHK name mapping:
;   show(payload)          → TooltipRShow(Payload)
;   hide()                 → TooltipRHide()
;   isVisible()            → TooltipRIsVisible()
;   updateElement(drawCall) → TooltipRUpdateElement(DrawCall)
;
; The "R" suffix prevents collision with the infra/tooltip.ahk public symbols
; (TooltipShow, TooltipHide) which use the same root name.
;
; DELEGATION MODEL:
; This adapter is a thin facade over infra/tooltip.ahk. No rendering logic lives
; here — the adapter only translates port contract calls into existing function
; calls. TooltipRShow unpacks the payload's "items" array if present; otherwise
; it passes the payload directly to TooltipShow.
; ==============================================================================

; Visibility sentinel — updated by TooltipRShow / TooltipRHide.
global _TOOLTIP_R_VISIBLE := false




; =======================================================
; =======================================================
; ======= 1/ Adapter Methods ============================
; =======================================================
; =======================================================

; Renders or updates the tooltip.
; @param Payload {Map} { items?, duration_sec?, position? }
;   items        {Array}  Array of content items passed to TooltipShow.
;   duration_sec {Float}  Auto-dismiss delay (0 = keep until hide).
;   position     {Map}    { x, y } screen coordinates (ignored — tooltip
;                         positions itself via caret / UIA detection).
TooltipRShow(Payload) {
	global _TOOLTIP_R_VISIBLE
	if !(Payload is Map)
		return
	Items       := Payload.Has("items")        ? Payload["items"]        : []
	DurationSec := Payload.Has("duration_sec") ? Payload["duration_sec"] : 0
	try {
		TooltipShow(Items, DurationSec)
		_TOOLTIP_R_VISIBLE := true
	} catch as Err {
		; Route through the centralized Logger like every other adapter's catch
		; block in this zone (mouse_control.ahk, window_manager.ahk) — OutputDebug
		; is invisible outside an attached debugger and never reaches ErgoptiPlus.log.
		try LoggerWarn("TooltipRenderer", "TooltipRShow error: {1}.", Err.Message)
		TooltipRHide()
	}
}

; Removes the tooltip from the screen immediately.
TooltipRHide() {
	global _TOOLTIP_R_VISIBLE
	try {
		TooltipHide()
	} catch as Err {
		try LoggerWarn("TooltipRenderer", "TooltipRHide: TooltipHide() failed: {1}.", Err.Message)
	}
	_TOOLTIP_R_VISIBLE := false
}

; Returns true if the tooltip is currently visible.
; @return {Integer} 1 (true) or 0 (false).
TooltipRIsVisible() {
	global _TOOLTIP_R_VISIBLE
	return _TOOLTIP_R_VISIBLE
}

; Replaces a single draw call by its stable id.
; AHK tooltip rows are rebuilt on each TooltipShow call so there is no targeted
; element update API. This method falls back to a full re-render by calling
; TooltipRShow with a synthetic payload containing only the replacement content.
; @param DrawCall {Map} { id, text, … }
TooltipRUpdateElement(DrawCall) {
	if !(DrawCall is Map)
		return
	; Build a minimal payload so the existing subsystem can re-render.
	Payload := Map("items", [DrawCall], "duration_sec", 0)
	TooltipRShow(Payload)
}

; Windows-only preview seams; the shared port contract stays unchanged.
TooltipRHasNativeCaret() {
	CoordMode("Caret", "Screen")
	X := 0, Y := 0
	return CaretGetPos(&X, &Y) && (X != 0 || Y != 0)
}

TooltipRScheduleRefinement(Callback, DelayMs) {
	if DelayMs > 0
		SetTimer(Callback, -DelayMs)
	else
		SetTimer(Callback, 0)
}

TooltipRSetPositionWarm(Enabled) {
	global TOOLTIP_POSITION_WARM_PERIOD_MS
	if Enabled
		SetTimer(_TooltipPositionWarmPump, TOOLTIP_POSITION_WARM_PERIOD_MS, -1)
	else
		SetTimer(_TooltipPositionWarmPump, 0)
}

; Win32 window primitives of the in-place preview redraw, kept here so the
; tooltip's UI code owns no direct binding.
; @param Hwnd {Integer} The window.
; @returns {Boolean} Whether the window is visible.
TooltipRWindowIsVisible(Hwnd) {
	return DllCall("User32\IsWindowVisible", "Ptr", Hwnd, "Int") != 0
}

; Suspends (false) or resumes (true) the window's painting (WM_SETREDRAW).
; Resuming also shows a hidden window, so only a visible one is switched.
; @param Hwnd {Integer} The window.
; @param Enabled {Boolean} Whether painting resumes.
TooltipRWindowSetRedraw(Hwnd, Enabled) {
	static WM_SETREDRAW := 0x000B
	DllCall("User32\SendMessageW", "Ptr", Hwnd, "UInt", WM_SETREDRAW, "Ptr", Enabled ? true : false, "Ptr", 0)
}

; The place and size of a window as one comparable text, "" when unreadable: a
; window that moves takes its caret along without a caret event.
TooltipRWindowOrigin(Hwnd) {
	try {
		WinGetPos(&X, &Y, &W, &H, "ahk_id " . Hwnd)
		return X . "," . Y . "," . W . "," . H
	}
	return ""
}

; Runs one read under a per-monitor DPI thread context, held for it only, so it
; answers physical pixels in this system DPI aware process.
; @param ReadFn {Func} The read.
; @returns {Any} What it answers, or 0 on a Windows before 10 1607.
TooltipRReadPhysical(ReadFn) {
	static DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE := -3
	PreviousContext := 0
	try PreviousContext := DllCall("User32\SetThreadDpiAwarenessContext",
		"Ptr", DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE, "Ptr")
	if !PreviousContext
		return 0
	try return ReadFn.Call()
	finally DllCall("User32\SetThreadDpiAwarenessContext", "Ptr", PreviousContext, "Ptr")
}

; Moves and resizes a window without activating it or changing its z-order.
; @param Hwnd {Integer} The window.
; @param X {Integer} Physical screen X.
; @param Y {Integer} Physical screen Y.
; @param W {Integer} Physical width (ignored with SWP_NOSIZE).
; @param H {Integer} Physical height (ignored with SWP_NOSIZE).
; @param Flags {Integer} The SetWindowPos flags.
; @returns {Boolean} Whether Windows applied the placement (A_LastError otherwise).
TooltipRWindowPlace(Hwnd, X, Y, W, H, Flags) {
	return DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", 0, "Int", X, "Int", Y,
		"Int", W, "Int", H, "UInt", Flags, "Int") != 0
}

; Moves a visible window to the top of the always-on-top band in one call,
; without activating or resizing it.
; @param Hwnd {Integer} The window.
; @param X {Integer} Physical screen X.
; @param Y {Integer} Physical screen Y.
; @returns {Boolean} Whether Windows applied the placement (A_LastError otherwise).
TooltipRWindowMoveOnTop(Hwnd, X, Y) {
	static HWND_TOPMOST := -1
	; SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW, as the reveal places a window.
	static MOVE_ON_TOP := 0x0001 | 0x0010 | 0x0040
	return DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", HWND_TOPMOST, "Int", X, "Int", Y,
		"Int", 0, "Int", 0, "UInt", MOVE_ON_TOP, "Int") != 0
}

; Invalidates, erases and repaints the window and its children now.
; @param Hwnd {Integer} The window.
TooltipRWindowRedrawNow(Hwnd) {
	; RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_UPDATENOW | RDW_ERASENOW
	static REDRAW_ALL_NOW := 0x0385
	DllCall("User32\RedrawWindow", "Ptr", Hwnd, "Ptr", 0, "Ptr", 0, "UInt", REDRAW_ALL_NOW, "Int")
}

; Port dispatch map (ADAPTER_TOOLTIP_RENDERER) — the single-source-of-truth
; contract surface, verified against _shared/core/ports/contracts.json by
; tools/test/test-port-compliance.cjs.
global ADAPTER_TOOLTIP_RENDERER := Map(
    "hide", TooltipRHide,
    "isVisible", TooltipRIsVisible,
    "show", TooltipRShow,
    "updateElement", TooltipRUpdateElement
)
