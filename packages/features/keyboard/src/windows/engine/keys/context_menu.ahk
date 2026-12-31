; keyboard/engine/keys/context_menu.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Menu (AppsKey)
; DESCRIPTION:
; Menu key tap-hold: any action from GESTURE_ACTIONS on tap (default: the key
; itself, the context menu), any hold modifier or nav layer on hold. Scancode
; SC15D, the extended scan code of the Menu key (AppsKey), the key a keyboard
; without a Copilot key has at that place, next to Right Ctrl.
;
; Modifier or layer ownership begins synchronously on physical key-down. The
; owner is balanced on release before a quick isolated press emits the tap.
; The variants carry no * wildcard: under a held modifier the key stays itself
; (Shift+Menu is the application's own context menu), as Delete does.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 16/ MENU =======
; ========================
; ========================

; Helper predicates -------------------------------------------------------

_ContextMenuHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "context_menu"), "context_menu")
}







; ===========================================
; ===========================================
; ======= 16.1) Hold-modifier variant =======
; ===========================================
; ===========================================

_ContextMenuOnHoldModifierVariant(ThisHotkey) {
	Result := TapHoldOwnHoldModifier("context_menu", "AppsKey",
		_ContextMenuHoldModKey(), TapHoldDuration(TapHold, "context_menu"), _ContextMenuDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("context_menu"))
		_ContextMenuDispatch()
}







; ========================================
; ========================================
; ======= 16.2) Hold-layer variant =======
; ========================================
; ========================================

_ContextMenuOnHoldLayerVariant(ThisHotkey) {
	Result := TapHoldOwnHoldLayer("context_menu", "AppsKey", TapHoldDuration(TapHold, "context_menu"), _ContextMenuDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("context_menu"))
		_ContextMenuDispatch()
}







; =====================================
; =====================================
; ======= 16.3) Own auto-repeat =======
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
_ContextMenuOnOwnAutoRepeat(ThisHotkey) {
	return
}







; ==================================
; ==================================
; ======= 16.5) Tap dispatch =======
; ==================================
; ==================================

_ContextMenuDispatch() {
	local action := TapHoldTapAction(TapHold, "context_menu")
	; No tap configured: the key itself, the context menu.
	if (action == "") {
		TapHoldDispatchTap("context_menu", TapHoldEmitKeyTap.Bind("AppsKey"))
		return
	}
	_TapHoldFireAction("context_menu")
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
ContextMenuHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "context_menu") != "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC15D", _ContextMenuOnHoldModifierVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldLayer(TapHold, "context_menu") != "" and TapHoldHoldModifier(TapHold, "context_menu") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC15D", _ContextMenuOnHoldLayerVariant)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("context_menu"))
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC15D", "SC15D", "^SC15D", "!SC15D", "^!SC15D", "+SC15D", "^+SC15D", "!+SC15D", "^!+SC15D", "#SC15D",
		"^#SC15D", "!#SC15D", "^!#SC15D", "+#SC15D", "^+#SC15D", "!+#SC15D", "^!+#SC15D"
	]
		Keys.Create(Name, _ContextMenuOnOwnAutoRepeat)
	; $ prevents re-entry. Fire immediately on key-down — no KeyWait or A_PriorKey
	; guard needed since there is no hold behavior. No ~ needed: the action replaces
	; the native key entirely; ~ would send both the Menu key and the action.
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "context_menu") != "" and TapHoldHoldModifier(TapHold, "context_menu") == "" and TapHoldHoldLayer(TapHold, "context_menu") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC15D", (ThisHotkey) => _ContextMenuDispatch())
}
