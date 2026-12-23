; keyboard/engine/keys/copilot/copilot.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Copilot Key
; DESCRIPTION:
; Copilot key tap-hold: any action from GESTURE_ACTIONS on tap, any hold
; modifier or the nav layer on hold. The key has no scan code of its own: it
; arrives as Left Win, Left Shift, then F23 (SC06E), and its hotkeys are bound
; on F23 while Win and Shift are physically down (copilot_chord.ahk holds the
; chord's logic and the research behind it).
;
; Every variant swallows the chord's Win and Shift before it runs, so neither
; stays down under the tap or the hold and Start never opens. Each carries the
; * wildcard: the chord itself is a modifier state. The hold is read from F23's
; release; a keyboard that releases the key at once only taps, and says so in
; the log (CopilotReportRelease).
;
; A Win tap-hold with a tap and no hold fires that tap on Win's press, before
; F23 arrives: its tap also runs on a Copilot press.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 15/ COPILOT =======
; ===========================
; ===========================

; Helper predicates -------------------------------------------------------

_CopilotHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "copilot"), "copilot")
}







; ===========================================
; ===========================================
; ======= 15.1) Hold-modifier variant =======
; ===========================================
; ===========================================

#HotIf TapHoldHoldModifier(TapHold, "copilot") != "" and not LayerEnabled and CopilotChordIsHeld()
*SC06E:: {
	if !CopilotSwallowChord()
		return
	Result := TapHoldOwnHoldModifier("copilot", "F23",
		_CopilotHoldModKey(), TapHoldDuration(TapHold, "copilot"), _CopilotDispatch)
	CopilotReportRelease(Result)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("copilot"))
		_CopilotDispatch()
}
#HotIf







; ========================================
; ========================================
; ======= 15.2) Hold-layer variant =======
; ========================================
; ========================================

#HotIf TapHoldHoldLayer(TapHold, "copilot") != "" and TapHoldHoldModifier(TapHold, "copilot") == "" and not LayerEnabled and CopilotChordIsHeld()
*SC06E:: {
	if !CopilotSwallowChord()
		return
	Result := TapHoldOwnHoldLayer("copilot", "F23", TapHoldDuration(TapHold, "copilot"), _CopilotDispatch)
	CopilotReportRelease(Result)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("copilot"))
		_CopilotDispatch()
}
#HotIf







; ==========================================================
; ==========================================================
; ======= 15.3) Tap-only (hold=none, tap action set) =======
; ==========================================================
; ==========================================================

; Fire on key-down, as every tap-only key does: there is no hold to wait for.
#HotIf TapHoldTapAction(TapHold, "copilot") != "" and TapHoldHoldModifier(TapHold, "copilot") == "" and TapHoldHoldLayer(TapHold, "copilot") == "" and not LayerEnabled and CopilotChordIsHeld()
*SC06E:: {
	if CopilotSwallowChord()
		_CopilotDispatch()
}
#HotIf







; ==================================
; ==================================
; ======= 15.4) Tap dispatch =======
; ==================================
; ==================================

; No tap action set (a hold only): the tap is the key itself, the chord sent
; again, so it still opens what Windows binds to the key.
_CopilotDispatch() {
	if (TapHoldTapAction(TapHold, "copilot") == "") {
		TapHoldDispatchTap("copilot", CopilotReplayChord)
		return
	}
	_TapHoldFireAction("copilot")
}







; =====================================
; =====================================
; ======= 15.5) Own auto-repeat =======
; =====================================
; =====================================

; The key's own auto-repeat while an owner holds its press: F23 repeats under
; a hold the owner resolves and must reach neither the layer nor the system
; (see TapHoldPressIsOwned).
#HotIf TapHoldPressIsOwned("copilot")
*SC06E:: return
#HotIf
