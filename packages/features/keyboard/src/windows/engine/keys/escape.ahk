; keyboard/engine/keys/escape.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Escape
; DESCRIPTION:
; Escape tap-hold: any action from GESTURE_ACTIONS on tap (default: escape),
; any hold modifier or nav layer on hold. Scancode SC001.
;
; Modifier or layer ownership begins synchronously on physical key-down. The
; owner is balanced on release before a quick isolated press emits the tap.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 11/ ESCAPE =======
; ==========================
; ==========================

; Helper predicates -------------------------------------------------------

_EscapeHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "escape"), "escape")
}







; ===========================================
; ===========================================
; ======= 11.1) Hold-modifier variant =======
; ===========================================
; ===========================================

_EscapeOnHoldModifierVariant(ThisHotkey) {
	Result := TapHoldOwnHoldModifier("escape", "Escape",
		_EscapeHoldModKey(), TapHoldDuration(TapHold, "escape"), _EscapeDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("escape"))
		_EscapeDispatch()
}







; ========================================
; ========================================
; ======= 11.2) Hold-layer variant =======
; ========================================
; ========================================

_EscapeOnHoldLayerVariant(ThisHotkey) {
	Result := TapHoldOwnHoldLayer("escape", "Escape", TapHoldDuration(TapHold, "escape"), _EscapeDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("escape"))
		_EscapeDispatch()
}







; =====================================
; =====================================
; ======= 11.3) Own auto-repeat =======
; =====================================
; =====================================

; The hold variants fire only with no modifier held, so the key stays itself
; under a held modifier, as on every driver. Its own auto-repeat arrives under
; the modifier or layer the hold owns and matches none of them: swallow it for
; as long as the owner resolves the press (see TapHoldPressIsOwned).
; An exact chord beats the wildcard: Space held as Shift repeated the layout
; emulation's Shift+Space hotkey. The bare key and every chord of Ctrl, Alt,
; Shift and Win are therefore declared too; a static variant is created before
; every Hotkey() one, and the first eligible variant of an identity fires.
_EscapeOnOwnAutoRepeat(ThisHotkey) {
	return
}







; ==================================
; ==================================
; ======= 11.5) Tap dispatch =======
; ==================================
; ==================================

_EscapeDispatch() {
	local action := TapHoldTapAction(TapHold, "escape")
	; No tap configured or tap = escape itself → native key behavior.
	if (action == "" or action == "escape") {
		TapHoldDispatchTap("escape", TapHoldEmitKeyTap.Bind("Escape"))
		return
	}
	_TapHoldFireAction("escape")
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
EscapeHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "escape") != "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC001", _EscapeOnHoldModifierVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldLayer(TapHold, "escape") != "" and TapHoldHoldModifier(TapHold, "escape") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC001", _EscapeOnHoldLayerVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("escape"))
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC001", "SC001", "^SC001", "!SC001", "^!SC001", "+SC001", "^+SC001", "!+SC001", "^!+SC001", "#SC001",
		"^#SC001", "!#SC001", "^!#SC001", "+#SC001", "^+#SC001", "!+#SC001", "^!+#SC001"
	]
		Keys.Create(Name, _EscapeOnOwnAutoRepeat)
	; $ prevents re-entry. Fire immediately on key-down — no KeyWait or A_PriorKey
	; guard needed since there is no hold behavior. No ~ needed: the action replaces
	; the native key entirely; ~ would send both Escape and the action.
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "escape") != "" and TapHoldTapAction(TapHold, "escape") != "escape" and TapHoldHoldModifier(TapHold, "escape") == "" and TapHoldHoldLayer(TapHold, "escape") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC001", (ThisHotkey) => _EscapeDispatch())
}
