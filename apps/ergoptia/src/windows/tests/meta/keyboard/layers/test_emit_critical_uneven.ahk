; tests/meta/keyboard/layers/test_emit_critical_uneven.ahk

; ==============================================================================
; MODULE: Layout Emit Serialization Meta Test
; DESCRIPTION:
; Static source guard for finding "remap-emit-critical-uneven".
;
; SendMode is "Event" (globally interruptible). _RemapEmit wraps its SendEvent in
; Critical("On") so remapped letters cannot interleave in the single OS input
; queue, but the digit-row and shifted-symbol emitters were left NON-Critical.
; A digit handler firing between two remapped letters could start its SendEvent
; while a letter's SendEvent was still draining, re-introducing the exact
; out-of-order emission Critical was added to prevent - only with the digit as
; the unprotected boundary.
;
; The fix routes the digit-row down/up emits (_DigitRowDown / _DigitRowUp) and
; the shifted-symbol emit (_DigitShiftSend) through the SAME Critical("On")
; contract as _RemapEmit. That these emitters serialize is checked by running
; them (test_number_row_send_behaviour.ahk). What stays here is the wiring:
; layout.ahk registers top-level hotkeys and cannot be #Included by the headless
; runner, so this scans that each hotkey goes through a serialized emitter.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Emitter of each hotkey =======
; =========================================
; =========================================

_RECU_AssertNumberRowRoutesThroughHelpers() {
	; Move-resilient: scan the modules dir via the framework helper. _DigitRowDown(
	; and _DigitRowUp( are unique to layout.ahk within modules, so these present
	; checks are unambiguous.
	Src := _DriverDirsConcat("updater", "shortcuts", "metrics/engine", "layouts/engine", "hotstrings", "gestures/engine", "gestures/adapters", "diagnostics/engine/reports", "ai/engine")
	; The inline number-row hotkeys must delegate to the serialised helpers
	; rather than calling SendEvent("{1 Down}") directly (the old non-Critical
	; path). A regression that inlines a bare SendEvent again drops this token.
	Assert(InStr(Src, "_DigitRowDown(") > 0,
		"the number-row hotkeys must delegate to _DigitRowDown so the emit is Critical-serialised (remap-emit-critical-uneven)")
	Assert(InStr(Src, "_DigitRowUp(") > 0,
		"the number-row hotkeys must delegate to _DigitRowUp so the emit is Critical-serialised (remap-emit-critical-uneven)")
}
Test("layout: number-row hotkeys delegate to the serialised emit helpers (remap-emit-critical-uneven)", _RECU_AssertNumberRowRoutesThroughHelpers)


_RECU_AssertOuterSymbolsRouteViaShiftSend() {
	Src := _DriverSymbolFileSource("DeadKey")
	; SC029, SC00C and SC00D sit outside the SC002-SC00B digit run. Their only
	; number-row hotkeys reorder the three edge keys (number-row-edge-keys) and
	; delegate to _NumberRowEdgeSend, which must type through _DigitShiftSend
	; (which wraps Critical("On")) or the registry layout's own emit, never a
	; bare SendNewResult: that has no Critical and can interleave with a
	; neighbouring remap's SendEvent (remap-emit-critical-uneven).
	for SC in ["SC029", "SC00C", "SC00D"] {
		for Prefix in ["`n", "`n+"] {
			Idx := InStr(Src, Prefix . SC . "::")
			Assert(Idx > 0, SC . ":: hotkey must exist in layouts/engine/layout.ahk")
			LineEnd := InStr(Src, "`n", , Idx + 1)
			HotkeyLine := LineEnd ? SubStr(Src, Idx, LineEnd - Idx) : SubStr(Src, Idx, 120)
			Assert(InStr(HotkeyLine, "_NumberRowEdgeSend(") > 0,
				SC . ":: must delegate to _NumberRowEdgeSend, the serialised edge-key handler (remap-emit-critical-uneven)")
		}
	}
	Body := _StripFullLineComments(_DriverFuncBody("_NumberRowEdgeSend"))
	Assert(Body != "", "_NumberRowEdgeSend must exist")
	Assert(InStr(Body, "_DigitShiftSend(") > 0, "the edge keys type through _DigitShiftSend (remap-emit-critical-uneven)")
	Assert(!InStr(Body, "SendNewResult("), "the edge keys never call SendNewResult directly (remap-emit-critical-uneven)")
}
Test("layout: SC029/SC00C/SC00D route through the serialised edge-key handler (remap-emit-critical-uneven)",
	_RECU_AssertOuterSymbolsRouteViaShiftSend)
