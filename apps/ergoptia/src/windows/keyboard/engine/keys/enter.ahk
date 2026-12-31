; keyboard/engine/keys/enter.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Enter
; DESCRIPTION:
; Enter tap-hold: any action from GESTURE_ACTIONS on tap (default: enter),
; any hold modifier or nav layer on hold. Scancode SC01C.
;
; Modifier and layer ownership begin on physical Enter down. On release the
; hold is balanced first; only a quick, otherwise isolated press dispatches
; the configured tap action.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 9/ ENTER =======
; ========================
; ========================

; Helper predicates -------------------------------------------------------

_EnterHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "enter"), "enter")
}

; Whether the text before this press of Enter must change before the key goes out.
; Enter alone reads its tap-hold first, as the hook asks on every press: a key
; with a role of its own is dispatched by the variants above.
; @param HotkeyName {String} The hotkey the hook is asking about.
; @returns {Boolean}
_EnterWaitsForText(HotkeyName) {
	if InStr(HotkeyName, "^") or InStr(HotkeyName, "+")
		return HotstringSendChordClaim()
	Tap := TapHoldTapAction(TapHold, "enter")
	return (Tap == "" or Tap == "enter") and TapHoldHoldModifier(TapHold, "enter") == ""
		and TapHoldHoldLayer(TapHold, "enter") == "" and HotstringEndKeyClaim(0x0D, "`n")
}







; ==========================================
; ==========================================
; ======= 9.1) Hold-modifier variant =======
; ==========================================
; ==========================================

_EnterOnHoldModifierVariant(ThisHotkey) {
	Result := TapHoldOwnHoldModifier("enter", "Enter",
		_EnterHoldModKey(), TapHoldDuration(TapHold, "enter"), _EnterDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("enter"))
		_EnterDispatch()
}







; =======================================
; =======================================
; ======= 9.2) Hold-layer variant =======
; =======================================
; =======================================

_EnterOnHoldLayerVariant(ThisHotkey) {
	Result := TapHoldOwnHoldLayer("enter", "Enter", TapHoldDuration(TapHold, "enter"), _EnterDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("enter"))
		_EnterDispatch()
}







; ====================================
; ====================================
; ======= 9.3) Own auto-repeat =======
; ====================================
; ====================================

; The hold variants fire only with no modifier held, so the key stays itself
; under a held modifier, as on every driver. Its own auto-repeat arrives under
; the modifier or layer the hold owns and matches none of them: swallow it for
; as long as the owner resolves the press (see TapHoldPressIsOwned).
; An exact chord beats the wildcard: Space held as Shift repeated the layout
; emulation's Shift+Space hotkey. The bare key and every chord of Ctrl, Alt,
; Shift and Win are therefore declared too; a static variant is created before
; every Hotkey() one, and the first eligible variant of an identity fires.
_EnterOnOwnAutoRepeat(ThisHotkey) {
	return
}







; =========================================================
; =========================================================
; ======= 9.4) Tap-only (hold=none, tap action set) =======
; =========================================================
; =========================================================

; With no tap-hold on the key Enter stays native, except for the press that
; completes a hotstring: the expansion must land before the key submits the line.
; The shortcuts that send, or that start a new line where Enter sends, wait too:
; the last word is corrected before one reaches the application.
_EnterOnTextThatWaits(ThisHotkey) {
	if HotstringCompleteEndKey("`n")
		return
	HotstringEndKeyPassed(0x0D)
	TapHoldEmitKeyTap("Enter")
}







; =================================
; =================================
; ======= 9.5) Tap dispatch =======
; =================================
; =================================

_EnterDispatch() {
	local action := TapHoldTapAction(TapHold, "enter")
	; No tap configured or tap = enter itself → native key behavior.
	if (action == "" or action == "enter") {
		TapHoldDispatchTap("enter", TapHoldEmitKeyTap.Bind("Enter"))
		return
	}
	_TapHoldFireAction("enter")
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
EnterHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "enter") != "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC01C", _EnterOnHoldModifierVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldLayer(TapHold, "enter") != "" and TapHoldHoldModifier(TapHold, "enter") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC01C", _EnterOnHoldLayerVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("enter"))
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC01C", "SC01C", "^SC01C", "!SC01C", "^!SC01C", "+SC01C", "^+SC01C", "!+SC01C", "^!+SC01C", "#SC01C",
		"^#SC01C", "!#SC01C", "^!#SC01C", "+#SC01C", "^+#SC01C", "!+#SC01C", "^!+#SC01C"
	]
		Keys.Create(Name, _EnterOnOwnAutoRepeat)
	; $ prevents re-entry. Fire immediately on key-down — no KeyWait needed since
	; there is no hold behavior. No ~ so the native Enter is not also sent.
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "enter") != "" and TapHoldTapAction(TapHold, "enter") != "enter" and TapHoldHoldModifier(TapHold, "enter") == "" and TapHoldHoldLayer(TapHold, "enter") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC01C", (ThisHotkey) => _EnterDispatch())
	Keys := CreatedHotkeys((ThisHotkey) => not LayerEnabled and not TapHoldKanaAltGrHeld() and _EnterWaitsForText(ThisHotkey))
	Keys.Create("$SC01C", _EnterOnTextThatWaits)
	Keys.Create("$^SC01C", (ThisHotkey) => HotstringSendAfterCorrection("Ctrl"))
	Keys.Create("$+SC01C", (ThisHotkey) => HotstringSendAfterCorrection("Shift"))
}
