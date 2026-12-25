; keyboard/engine/keys/win.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Win (LWin)
; DESCRIPTION:
; LWin tap-hold: any action from GESTURE_ACTIONS on tap, any hold modifier or
; nav layer on hold. Scancodes SC15B (LWin) / SC15C (RWin).
;
; Caveat: LWin alone opens the Start menu on Windows. The ~ prefix passes the
; key through so OS shortcuts (Win+D, Win+L etc.) still work during hold.
; On tap the configured action fires AFTER key-up, so Win+nothing never
; reaches the OS on a short press — the Start menu is suppressed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 12/ WIN =======
; =======================
; =======================

; Helper predicates -------------------------------------------------------

_WinHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "win"), "win")
}







; ===========================================
; ===========================================
; ======= 12.1) Hold-modifier variant =======
; ===========================================
; ===========================================

; Held as Win, the key keeps its native Win on the physical edge, as Left Ctrl
; does (native-modifier-passthrough-race): Win+E, Win+arrows and Win+Shift+S
; reach the system with the key itself, never a synthetic Win a hotkey thread
; sends late. No closing #HotIf: 12.2 opens its own context next, which keeps
; this file within its binding-line ratchet.
#HotIf _WinHoldModKey() == "LWin" and not LayerEnabled
~*$SC15B:: _WinHandleHold(true)
#HotIf TapHoldHoldModifier(TapHold, "win") != "" and _WinHoldModKey() != "LWin" and not LayerEnabled
*$SC15B:: _WinHandleHold(false)

; Own one Win press held as a modifier, then dispatch its tap.
; @param PhysicalModifierPassthrough {Boolean} True: the press reached the
;        system (~) and is the whole hold, so the owner presses nothing.
_WinHandleHold(PhysicalModifierPassthrough) {
	; A lone Win released opens the Start menu, and the tap would land there.
	; The release is passed before any thread runs, so the mask goes out now,
	; while Win is still down.
	if PhysicalModifierPassthrough && !TextSendMenuMask()
		try LoggerError("TapHoldDispatch", "Menu mask for a lone Win could not be sent; its release may open the Start menu.")
	Result := TapHoldOwnImmediateModifier("win", "LWin",
		_WinHoldModKey(), TapHoldDuration(TapHold, "win"),
		,,,,,, PhysicalModifierPassthrough)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("win"))
		_WinDispatch()
}







; ========================================
; ========================================
; ======= 12.2) Hold-layer variant =======
; ========================================
; ========================================

#HotIf TapHoldHoldLayer(TapHold, "win") != "" and TapHoldHoldModifier(TapHold, "win") == "" and not LayerEnabled
*$SC15B:: {
	Result := TapHoldOwnImmediateLayer("win", "LWin", TapHoldDuration(TapHold, "win"))
	if (Result["tap"] and TapHoldPriorKeyIsSelf("win"))
		_WinDispatch()
}
#HotIf







; ==========================================================
; ==========================================================
; ======= 12.3) Tap-only (hold=none, tap action set) =======
; ==========================================================
; ==========================================================

; Fire immediately on key-down — no KeyWait or A_PriorKey guard needed since
; there is no hold behaviour. No ~ needed: Win tap action suppresses Start menu
; by intercepting the key entirely (no passthrough required).
#HotIf TapHoldTapAction(TapHold, "win") != "" and TapHoldHoldModifier(TapHold, "win") == "" and TapHoldHoldLayer(TapHold, "win") == "" and not LayerEnabled
*SC15B:: _WinDispatch()
#HotIf







; ==================================
; ==================================
; ======= 12.4) Tap dispatch =======
; ==================================
; ==================================

_WinDispatch() {
	_TapHoldFireAction("win")
}







; =====================================
; =====================================
; ======= 12.5) Own auto-repeat =======
; =====================================
; =====================================

; The key's own auto-repeat while an owner holds its suppressed press. Under
; a layer hold no variant above is eligible any more, and the navigation layer
; would map the repeat (CapsLock repeated its layer Backspace) or let it reach
; the system. Declared before ../layers/nav_layer.ahk, so this variant wins there
; (see TapHoldPressIsOwned).
#HotIf TapHoldPressIsOwned("win")
*SC15B:: return
#HotIf
