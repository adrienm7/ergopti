; keyboard/engine/keys/rctrl.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — RCtrl
; DESCRIPTION:
; RCtrl tap-hold: any action from GESTURE_ACTIONS on tap, any hold modifier or
; nav layer on hold.
;
; Preserved subtleties:
; - backspace tap: key-repeat loop + LShift→Delete guard + LAlt(=OneShotShift)
;   guard to avoid triggering Ctrl+Alt+Delete via Delete key.
; - tab tap: ~ prefix so RCtrl still reaches the OS during KeyWait; a modifier
;   held before RCtrl reaches the Tab it taps (Shift+Tab, Ctrl+Tab, Win+Tab).
; - Every variant carries the * wildcard: a modifier held before RCtrl must not
;   hand the key back to its native Ctrl, dropping the configured tap and hold.
; - one_shot_shift tap: pre-arms LShift for the hold phase.
; - Generic hold-modifier: pre-arms the configured modifier, releases on tap.
; - Generic hold-layer: activates nav layer on hold, tap action on release.
; - Generic tap-only (hold=none): fires action immediately on press.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 7/ RCTRL =======
; ========================
; ========================

; Helper predicates -------------------------------------------------------

; True when the tap action is handled by a dedicated block (special mechanics).
_RCtrlIsSpecialTap() {
	local action := TapHoldTapAction(TapHold, "right_ctrl")
	return action == "backspace"
		or action == "tab"
		or action == "one_shot_shift"
}

; Return the AHK key name for the configured hold modifier. "ctrl" maps to
; RCtrl (not the shared default LCtrl) so holding the physical Right Ctrl as
; its own hold modifier arms the right-side key.
_RCtrlHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "right_ctrl"), "right_ctrl")
}







; ===============================================
; ===============================================
; ======= 7.1) backspace tap (key-repeat) =======
; ===============================================
; ===============================================

_RctrlOnBackspaceTapKeyRepeat(ThisHotkey) {
	; Cleanup retires this callback even when the key remains held after resume.
	RepeatEpoch := _TH_SyntheticEpoch
	if KS_IsDown("LShift") { ; LShift physically held → Delete
		if A_IsSuspended || RepeatEpoch != _TH_SyntheticEpoch
			return
		TextPressKey("Delete", "")
	} else if TapHoldTapAction(TapHold, "left_alt") == "one_shot_shift" and KS_IsDown("SC038") { ; LAlt(=OneShotShift) physically held
		; Cannot simply send Delete — RCtrl+LAlt would be Ctrl+Alt+Delete
		if A_IsSuspended || RepeatEpoch != _TH_SyntheticEpoch
			return
		OneShotShiftFix()
		if A_IsSuspended || RepeatEpoch != _TH_SyntheticEpoch
			return
		TextPressKey("Right", "")
		if A_IsSuspended || RepeatEpoch != _TH_SyntheticEpoch
			return
		TextPressKey("BackSpace", "")
	} else {
		if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
			return
		TapHoldEmitKeyTap("BackSpace")
		Sleep(KEY_REPEAT_INITIAL_DELAY_MS)
		if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
			return
		while KS_IsDown("SC11D") { ; key-repeat loop while RCtrl physically held
			if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
				break
			TapHoldEmitKeyTap("BackSpace")
			Sleep(KEY_REPEAT_INTERVAL_MS)
			if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
				break
		}
	}
}







; ============================
; ============================
; ======= 7.2) tab tap =======
; ============================
; ============================

; ~ prefix: RCtrl passthrough so the OS still sees Ctrl during KeyWait. The Tab
; tap carries the modifiers held before RCtrl, so Shift+Tab, Ctrl+Tab and Win+Tab
; need no hotkey of their own.
_RctrlOnTabTap(ThisHotkey) {
	tap := KS_WaitReleased("RControl", TapHoldDuration(TapHold, "right_ctrl"))
	if (tap and TapHoldPriorKeyIsSelf("right_ctrl")) {
		if !TapHoldReleasePhysicalKey("RCtrl")
			return
		_RCtrlTabTap()
	}
}







; =======================================
; =======================================
; ======= 7.3) one_shot_shift tap =======
; =======================================
; =======================================

_RctrlOnOneShotShiftTap(ThisHotkey) {
	Owner := TapHoldNewOwner()
	tap := KS_WaitReleased("SC11D", TapHoldDuration(TapHold, "right_ctrl"))
	if tap {
		TapHoldDispatchTap("right_ctrl", () => (TapHoldOwnerCurrent(Owner) ? OneShotShift() : false))
		return
	}
	; Long press — arm Shift until key-up, releasing it in a finally so it can
	; NEVER latch. The wait is capped (U T<timeout>) so a lost SC11D key-up
	; (focus stolen by a UAC prompt, Suspend toggled mid-press) cannot block the
	; release forever and leave Shift stuck Down.
	if !TapHoldSyntheticKeyDown("LShift", Owner)
		return
	try {
		KS_WaitReleased("SC11D", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
	} finally {
		TapHoldSyntheticKeyUp("LShift", Owner)
	}
}







; ===========================================================
; ===========================================================
; ======= 7.4) Generic — hold-modifier, any other tap =======
; ===========================================================
; ===========================================================

; Own one RCtrl press held as a modifier, then dispatch its tap.
; @param PhysicalModifierPassthrough {Boolean} True when the press reached the
;        system (~) and is the whole hold: the owner presses nothing itself.
_RCtrlHandleHold(PhysicalModifierPassthrough) {
	Result := TapHoldOwnImmediateModifier("right_ctrl", "SC11D",
		_RCtrlHoldModKey(), TapHoldDuration(TapHold, "right_ctrl"),
		,,,,,, PhysicalModifierPassthrough)
	if Result["tap"]
		_RCtrlDispatchOwnedTap()
}







; ========================================================
; ========================================================
; ======= 7.5) Generic — hold-layer, any other tap =======
; ========================================================
; ========================================================

; No tap-action conjunct, for the reason given on block 7.4: a hold must arm on
; the hold alone or the picker offers a choice the driver silently ignores.
_RctrlOnGenericHoldLayerAnyOtherTap(ThisHotkey) {
	Result := TapHoldOwnImmediateLayer("right_ctrl", "SC11D", TapHoldDuration(TapHold, "right_ctrl"))
	if (Result["tap"] and TapHoldPriorKeyIsSelf("right_ctrl"))
		_RCtrlDispatchOwnedTap()
}







; =================================
; =================================
; ======= 7.7) Tap dispatch =======
; =================================
; =================================

_RCtrlDispatch() {
	_TapHoldFireAction("right_ctrl")
}

_RCtrlDispatchOwnedTap() {
	action := TapHoldTapAction(TapHold, "right_ctrl")
	if (action == "tab") {
		_RCtrlTabTap()
	} else if (action == "one_shot_shift") {
		TapHoldDispatchTap("right_ctrl", OneShotShift)
	} else if (action == "backspace") {
		TapHoldDispatchTap("right_ctrl", _RCtrlBackspaceTap)
	} else {
		_RCtrlDispatch()
	}
}

_RCtrlTabTap() {
	TapHoldDispatchTap("right_ctrl", TapHoldEmitKeyTap.Bind("Tab"))
}

_RCtrlBackspaceTap() {
	Epoch := _TH_SyntheticEpoch
	if KS_IsDown("LShift") {
		if A_IsSuspended || Epoch != _TH_SyntheticEpoch
			return
		TextPressKey("Delete", "")
	} else if TapHoldTapAction(TapHold, "left_alt") == "one_shot_shift" and KS_IsDown("SC038") {
		if A_IsSuspended || Epoch != _TH_SyntheticEpoch
			return
		OneShotShiftFix()
		if A_IsSuspended || Epoch != _TH_SyntheticEpoch
			return
		TextPressKey("Right", "")
		if A_IsSuspended || Epoch != _TH_SyntheticEpoch
			return
		TextPressKey("BackSpace", "")
	} else {
		if A_IsSuspended || Epoch != _TH_SyntheticEpoch
			return
		TapHoldEmitKeyTap("BackSpace")
	}
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
RctrlHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "right_ctrl") == "backspace" and TapHoldHoldModifier(TapHold, "right_ctrl") == "" and TapHoldHoldLayer(TapHold, "right_ctrl") == "" and not LayerEnabled)
	Keys.Create("*SC11D", _RctrlOnBackspaceTapKeyRepeat)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "right_ctrl") == "tab" and TapHoldHoldModifier(TapHold, "right_ctrl") == "" and TapHoldHoldLayer(TapHold, "right_ctrl") == "" and not LayerEnabled)
	Keys.Create("~*SC11D", _RctrlOnTabTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "right_ctrl") == "one_shot_shift" and TapHoldHoldModifier(TapHold, "right_ctrl") == "" and TapHoldHoldLayer(TapHold, "right_ctrl") == "" and not LayerEnabled)
	Keys.Create("*SC11D", _RctrlOnOneShotShiftTap)
	; The gate deliberately does NOT require a configured tap action. The tray
	; picker offers the hold options independently of the tap, persists the choice
	; and puts a checkmark next to it — so requiring a tap here made « Natif / Rien »
	; + hold=<modifier> match no variant at all, and the hold the user just picked
	; did nothing. A hold must arm on the hold alone, as CapsLock, Space, Escape,
	; Enter, Backspace, Delete and Win already do.
	;
	; Held as Ctrl, Right Ctrl keeps its native Ctrl on the physical edge, as Left
	; Ctrl and both Shifts do. A suppressed press replaced by a synthetic RCtrl
	; leaves Ctrl to a hotkey thread: an arrow admitted before that thread sends
	; its Down, or a switch bounce that ends the owner mid-hold while the next
	; press finds the thread still busy, reaches the system without Ctrl. RCtrl
	; held + arrows then moved by character, where LCtrl moved by word.
	;
	; No closing #HotIf: a function is not bound by a #HotIf context and block 7.5
	; opens its own next, which keeps this file within its binding-line ratchet.
	Keys := CreatedHotkeys((ThisHotkey) => _RCtrlHoldModKey() == "RCtrl" and not LayerEnabled)
	Keys.Create("~*$SC11D", (ThisHotkey) => _RCtrlHandleHold(true))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "right_ctrl") != "" and _RCtrlHoldModKey() != "RCtrl" and not LayerEnabled)
	Keys.Create("*$SC11D", (ThisHotkey) => _RCtrlHandleHold(false))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldLayer(TapHold, "right_ctrl") != "" and TapHoldHoldModifier(TapHold, "right_ctrl") == "" and not LayerEnabled)
	Keys.Create("*$SC11D", _RctrlOnGenericHoldLayerAnyOtherTap)
	Keys := CreatedHotkeys((ThisHotkey) => not _RCtrlIsSpecialTap() and TapHoldHoldModifier(TapHold, "right_ctrl") == "" and TapHoldHoldLayer(TapHold, "right_ctrl") == "" and TapHoldTapAction(TapHold, "right_ctrl") != "" and not LayerEnabled)
	Keys.Create("*SC11D", (ThisHotkey) => _RCtrlDispatch())
	; The key's own auto-repeat while an owner holds its suppressed press. Under
	; a layer hold no variant above is eligible any more, and the navigation layer
	; would map the repeat (CapsLock repeated its layer Backspace) or let it reach
	; the system. Declared before ../layers/nav_layer.ahk, so this variant wins there
	; (see TapHoldPressIsOwned).
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("right_ctrl"))
	Keys.Create("*SC11D", (ThisHotkey) => 0)
}
