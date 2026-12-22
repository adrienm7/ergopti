; core/ui/ui/tooltip/caret_follow.ahk

; ==============================================================================
; MODULE: Tooltip Caret Follow
; DESCRIPTION:
; Consumes the caret the UIA worker pushes when the system announces that it
; moved: keeps the cached position current, releases a preview that waited for
; one, and moves the tooltip on screen.
;
; FEATURES & RATIONALE:
; 1. No wait: a probe needs 200 ms without typing and its answer ages after
;    600 ms, so the tooltip lagged behind fast typing. A pushed caret is current
;    until the next push, and neither bound applies to it.
; 2. Off the key path: a push arrives as a message on the driver's thread, never
;    inside a keyboard callback, and no key waits for one. The worker sends one
;    at a time, at most once per [tooltip] caret_follow_min_interval_ms.
; 3. No new pixels: following moves the two windows of the visible surface. It
;    creates no surface, restarts no expiry and announces nothing.
; ==============================================================================

#Requires AutoHotkey v2.0+

/**
 * Takes one pushed caret. A push of another window or field than the focused one
 * is dropped: that field's own event follows.
 * @param {Map} Push - { Hwnd, Control, Text }, as UIASW_FollowCaret hands it.
 * @param {Func} FocusFn - () => { Hwnd, Control } holding the focus now.
 * @returns {Boolean} Whether the tooltip on screen moved.
 */
_TooltipOnCaretPush(Push, FocusFn := _TooltipFocusNow) {
	global UIASW_CARET_PUSH_NONE
	Started := HotPath_Now()
	Focus := FocusFn.Call()
	if (Focus.Hwnd != Push["Hwnd"] || Focus.Control != Push["Control"])
		return false
	Rect := Push["Text"] == UIASW_CARET_PUSH_NONE ? 0
		: _TooltipParseUiaBounds("ok", Push)
	Anchor := IsObject(Rect) ? _TooltipAnchorFromUiaBounds(Rect) : 0
	if !IsObject(Anchor) || Anchor.Type != "caret" {
		_TooltipForgetFedPosition()
		return false
	}
	_TooltipCachePosition(Push["Hwnd"], Anchor, Map(
		"Control", Push["Control"],
		"Environment", _TooltipReadPositionReceipt(Push["Hwnd"]),
		"Feed", UIASW_CaretFeed(),
		"Origin", _TooltipWindowOrigin(Push["Hwnd"])))
	_TooltipReleaseWaitingPreview()
	Moved := _TooltipFollowTo(Anchor)
	HotPath_LogIfSlow("Tooltip.CaretFollow", Started, "")
	return Moved
}

_TooltipFocusNow() {
	return { Hwnd: WIGetForegroundHwnd(), Control: WIGetFocusedControlToken() }
}

; Drops the cached position the feed wrote: the field has no caret any more, and
; no later event would correct it. A sampled one keeps its own bound.
_TooltipForgetFedPosition() {
	global _TooltipPositionCache
	Cached := _TooltipPositionCache
	if IsObject(Cached) && Cached.Get("feed", "") != ""
		_TooltipPositionCache := false
}

; A first preview waits for the idle probe before it is drawn. The caret is known
; now, so it is drawn at once.
_TooltipReleaseWaitingPreview() {
	global _TooltipPositionRefinement
	Owner := _TooltipPositionRefinement
	if (Owner is TooltipPreviewPositionRequest) && !Owner.Stopped
		Owner.Cancel()
}

/**
 * Moves the visible surface, a preview or a prediction, to an anchor.
 * @param {Object} Anchor - { Type, X, Y, H }.
 * @param {Func} MoveFn - (Surface, Pos) => Boolean, the two window moves.
 * @returns {Boolean} Whether it moved.
 */
_TooltipFollowTo(Anchor, MoveFn := _TooltipMoveSurface) {
	global _TooltipActiveSurface
	Surface := _TooltipActiveSurface
	if !IsObject(Surface) || !(Surface.Rows is Array) || Surface.Rows.Length = 0
		return false
	Pos := _TooltipPlaceOnScreen(Anchor, Surface.Rows[1].W, Surface.Rows[1].H)
	Refused := false
	PreviousCritical := Critical("On")
	try {
		; Placing reads the monitors: a newer surface may own the screen by now.
		if !IsObject(_TooltipActiveSurface) || ObjPtr(_TooltipActiveSurface) != ObjPtr(Surface)
			return false
		Surface.Anchor := Anchor
		if IsObject(Surface.Pos) && Surface.Pos.X = Pos.X && Surface.Pos.Y = Pos.Y
			return false
		if MoveFn.Call(Surface, Pos)
			Surface.Pos := Pos
		else
			Refused := true
	} finally {
		Critical(PreviousCritical)
	}
	if !Refused
		return true
	; The two windows may now be apart: hide the surface rather than show it torn.
	try LoggerError("Tooltip", "The tooltip could not follow the caret (Win32 {1}).", A_LastError)
	TooltipHide("CaretFollowFail", true, Surface.Generation, Surface)
	return false
}

; Moves the content and border windows of a surface together.
; @returns {Boolean} Whether Windows applied both.
_TooltipMoveSurface(Surface, Pos) {
	static NOACTIVATE_NOZORDER_NOSIZE := 0x0015
	return TooltipRWindowPlace(Surface.Rows[1].Gui.Hwnd, Pos.X, Pos.Y, 0, 0, NOACTIVATE_NOZORDER_NOSIZE)
		&& (!IsObject(Surface.Border)
			|| TooltipRWindowPlace(Surface.Border.Hwnd, Pos.X, Pos.Y, 0, 0, NOACTIVATE_NOZORDER_NOSIZE))
}
