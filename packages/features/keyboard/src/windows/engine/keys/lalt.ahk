; keyboard/engine/keys/lalt.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — LAlt
; DESCRIPTION:
; LAlt tap-hold: any action from GESTURE_ACTIONS on tap, any hold modifier or
; nav layer on hold.
;
; Architecture: specific variants that need special hold mechanics are handled
; by dedicated #HotIf blocks (higher priority, matched first). A generic
; fallback block covers every other tap+hold combination so the dispatcher
; does not need to be updated when new actions are added to the picker.
;
; Preserved subtleties:
; - one_shot_shift tap: 4-key guard prevents firing mid-shortcut when another
;   modifier is already held (RCtrl, CapsLock, LShift, LCtrl).
; - tab+layer: layer activated immediately on press, Tab emitted only if tap.
;   The Tab tap carries the modifiers held before LAlt (Shift+Tab under LShift);
;   SC11D&SC038 keeps Shift+Tab when RCtrl is the one-shot Shift.
; - Every variant but one_shot_shift carries the * wildcard: a modifier held
;   before LAlt must not hand the key back to its native Alt, dropping the
;   configured tap and hold. one_shot_shift deliberately stays Alt under one.
; - backspace plain: key-repeat loop with KEY_REPEAT_INITIAL_DELAY_MS / INTERVAL.
;   BackSpaceLogic() handles Ctrl+BS, Shift+BS, RCtrl-as-Shift combinations.
; - backspace+layer: same BackSpaceLogic(), but gated by A_PriorKey==LAlt and
;   KS_IsUp(CapsLock) to prevent spurious fires on LAlt+CapsLock quick release.
; - alt_tab_monitor+alt: pre-arms LAlt Down so the OS sees Alt held during the
;   hold phase; released immediately on tap to let AltTabMonitor() fire clean.
; - Generic hold-modifier fallback: pre-arms the modifier, releases on tap.
; - Generic hold-layer fallback: same layer pattern as tab+layer.
; - Generic tap-only fallback (hold=none): fires action immediately on press.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 4/ LALT =======
; =======================
; =======================

; Helper predicates -------------------------------------------------------

_LAltIsPlainBackspace() {
	return TapHoldTapAction(TapHold, "left_alt") == "backspace"
		and TapHoldHoldLayer(TapHold, "left_alt") == ""
		and TapHoldHoldModifier(TapHold, "left_alt") == ""
}

_LAltIsBackspaceLayer() {
	return TapHoldTapAction(TapHold, "left_alt") == "backspace"
		and TapHoldHoldLayer(TapHold, "left_alt") == "nav"
}

; True when the tap action is handled by a dedicated block above (special mechanics).
; Everything else falls through to the generic block.
_LAltIsSpecialTap() {
	local action := TapHoldTapAction(TapHold, "left_alt")
	return action == "one_shot_shift"
		or (action == "tab" and TapHoldHoldLayer(TapHold, "left_alt") != "") ; Tab without a hold layer is a plain tap (generic tap-only branch)
		or action == "alt_tab_monitor"
		or action == "backspace"
}

; Return the AHK key name for the configured hold modifier.
_LAltHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "left_alt"), "left_alt")
}







; =======================================
; =======================================
; ======= 4.1) one_shot_shift tap =======
; =======================================
; =======================================

_LaltOnOneShotShiftTap(ThisHotkey) {
	Owner := TapHoldNewOwner()
	if (
		KS_IsDown("SC11D") ; RCtrl physically held
		or KS_IsDown("SC03A") ; CapsLock physically held
		or KS_IsDown("LShift") ; LShift physically held
		or KS_IsDown("LCtrl") ; LCtrl physically held
	) {
		; Another modifier already held — let the shortcut through without also firing OneShotShift
		return
	}

	if !TapHoldReleasePhysicalKey("LAlt")
		return
	if !TapHoldOwnerCurrent(Owner) || A_IsSuspended
		return
	OneShotShift()
	; Arm LShift for the hold, then release it in a finally so it can NEVER latch.
	; The wait is capped (U T<timeout>) so a lost SC038 key-up (focus stolen by a
	; UAC prompt, Suspend toggled mid-press) cannot block the release forever.
	if !TapHoldSyntheticKeyDown("LShift", Owner)
		return
	try {
		KS_WaitReleased("SC038", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
	} finally {
		TapHoldSyntheticKeyUp("LShift", Owner)
	}
}







; ==================================
; ==================================
; ======= 4.2) tab+layer tap =======
; ==================================
; ==================================

_LaltOnTabLayerTap(ThisHotkey) {
	UpdateLastSentCharacter("LAlt")

	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", TapHoldDuration(TapHold, "left_alt"))
	if (Result["tap"] and Result["elapsed_ms"] >= TapMinDurationMs()) { ; TapMinDurationMs floor suppresses spurious taps when LAlt is brushed mid-roll
		TapHoldDispatchTap("left_alt", TapHoldEmitKeyTap.Bind("Tab"))
	}
}

; RCtrl+LAlt emits Shift+Tab only when right_ctrl IS the one-shot-shift key. A
; runtime `if` around a `::` definition does NOT gate its registration in AHK v2
; (hotkeys are load-time constructs), so the old `if` here was dead and the combo
; fired for every config. The extra condition must live in the #HotIf, which is
; re-evaluated live on each press so a tray change takes effect without a reload.
_LaltOnTabLayerTap2(ThisHotkey) {
	OneShotShiftFix()
	TextPressKey("Tab", "Shift")
}







; ========================================
; ========================================
; ======= 4.3) alt_tab_monitor tap =======
; ========================================
; ========================================

_LaltOnAltTabMonitorTap(ThisHotkey) {
	Owner := TapHoldNewOwner()
	if !TapHoldSyntheticKeyDown("LAlt", Owner)
		return
	try {
		tap := KS_WaitReleased("SC038", TapHoldDuration(TapHold, "left_alt"))
		if tap {
			if !_TapHoldReleaseOwnedModifier("LAlt", Owner)
				return
			TapHoldDispatchTap("left_alt", () => (TapHoldOwnerCurrent(Owner) ? AltTabMonitor() : false))
		} else {
			KS_WaitReleased("SC038", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
		}
	} finally {
		_TapHoldReleaseOwnedModifier("LAlt", Owner)
	}
}







; ==========================================================
; ==========================================================
; ======= 4.4) backspace plain (key-repeat, no hold) =======
; ==========================================================
; ==========================================================

_LaltOnBackspacePlainKeyRepeatNoHold(ThisHotkey) {
	; Cleanup retires this callback even when the key remains held after resume.
	RepeatEpoch := _TH_SyntheticEpoch
	BackSpaceActionWithModifiers := BackSpaceLogic(RepeatEpoch)
	if not BackSpaceActionWithModifiers {
		if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
			return
		TapHoldEmitKeyTap("BackSpace") ; Event keeps hotstring engine in sync
		Sleep(KEY_REPEAT_INITIAL_DELAY_MS)
		if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
			return
		while KS_IsDown("SC038") { ; key-repeat loop while LAlt physically held
			if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
				break
			TapHoldEmitKeyTap("BackSpace")
			Sleep(KEY_REPEAT_INTERVAL_MS)
			if A_IsSuspended or RepeatEpoch != _TH_SyntheticEpoch
				break
		}
	}
}







; ========================================
; ========================================
; ======= 4.5) backspace+layer tap =======
; ========================================
; ========================================

_LaltOnBackspaceLayerTap(ThisHotkey) {
	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", TapHoldDuration(TapHold, "left_alt"))
	if (
		Result["tap"]
		and TapHoldPriorKeyIsSelf("left_alt") ; Prevents spurious BackSpace when layer key was actually used
		and KS_IsUp("SC03A") ; Prevents spurious BackSpace on quick LAlt+CapsLock release
	) {
		TapHoldDispatchTap("left_alt", _LAltBackspaceTap)
	}
}







; ==================================================
; ==================================================
; ======= 4.6) backspace tap + hold-modifier =======
; ==================================================
; ==================================================

_LaltOnBackspaceTapHoldModifier(ThisHotkey) {
	Result := TapHoldOwnImmediateModifier("left_alt", "SC038",
		_LAltHoldModKey(), TapHoldDuration(TapHold, "left_alt"))
	if Result["tap"]
		TapHoldDispatchTap("left_alt", _LAltBackspaceTap)
}







; ===========================================================
; ===========================================================
; ======= 4.7) Generic — hold-modifier, any other tap =======
; ===========================================================
; ===========================================================

; The gate deliberately does NOT require a configured tap action. The tray
; picker offers the hold options independently of the tap, persists the choice
; and puts a checkmark next to it — so requiring a tap here made « Natif / Rien »
; + hold=<modifier> match no variant at all, and the hold the user just picked
; did nothing. Holding on the hold alone is what the eight keys that never had
; the conjunct (CapsLock, Space, Escape, Enter, Backspace, Delete, Win) already
; do. The tap branch below is safe with no action configured:
; _TapHoldInvokeConfiguredAction logs a native pass-through and returns.
_LaltOnGenericHoldModifierAnyOtherTap(ThisHotkey) {
	Result := TapHoldOwnImmediateModifier("left_alt", "SC038",
		_LAltHoldModKey(), TapHoldDuration(TapHold, "left_alt"))
	if Result["tap"]
		_LAltDispatch()
}

; Own one Left Alt press held as its native Alt, then dispatch its tap.
; @param PhysicalModifierPassthrough {Boolean} True: the press reached the
;        system (~) and is the whole hold, so the owner presses nothing.
_LAltHandleHold(PhysicalModifierPassthrough) {
	; The release is passed before any thread runs: a lone Alt would put the
	; focused window's menu bar in menu mode and the tap would land there. The
	; mask goes out now, while Alt is still down, as for a lone right Alt.
	if PhysicalModifierPassthrough && !TextSendMenuMask()
		try LoggerError("TapHoldDispatch", "Menu mask for a lone left Alt could not be sent; its release may open the window menu.")
	Result := TapHoldOwnImmediateModifier("left_alt", "SC038",
		_LAltHoldModKey(), TapHoldDuration(TapHold, "left_alt"),
		,,,,,, PhysicalModifierPassthrough)
	if !Result["tap"]
		return
	if (TapHoldTapAction(TapHold, "left_alt") == "backspace")
		TapHoldDispatchTap("left_alt", _LAltBackspaceTap)
	else
		_LAltDispatch()
}







; ========================================================
; ========================================================
; ======= 4.8) Generic — hold-layer, any other tap =======
; ========================================================
; ========================================================

; No tap-action conjunct, for the reason given on block 4.7: a hold must arm on
; the hold alone or the picker offers a choice the driver silently ignores.
_LaltOnGenericHoldLayerAnyOtherTap(ThisHotkey) {
	UpdateLastSentCharacter("LAlt")

	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", TapHoldDuration(TapHold, "left_alt"))
	if (Result["tap"] and Result["elapsed_ms"] >= TapMinDurationMs() and TapHoldPriorKeyIsSelf("left_alt")) { ; TapMinDurationMs floor suppresses spurious taps when LAlt is brushed mid-roll
		_LAltDispatch()
	}
}







; ===================================================
; ===================================================
; ======= 4.10) Tap dispatch + BackSpaceLogic =======
; ===================================================
; ===================================================

_LAltDispatch() {
	_TapHoldFireAction("left_alt")
}

; Backspace has modifier-aware special handling, but is still a tap output and
; therefore runs inside TapHoldDispatchTap whenever LAlt has a hold behavior.
; The tap itself (_LAltBackspaceTap) and BackSpaceLogic live in constants.ahk,
; which the unit suite loads to replay the shared thumb Backspace vectors and
; the issue-109 AltGr hold.

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
LaltHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") == "one_shot_shift" and TapHoldHoldModifier(TapHold, "left_alt") == "" and TapHoldHoldLayer(TapHold, "left_alt") == "" and not LayerEnabled)
	Keys.Create("SC038", _LaltOnOneShotShiftTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") == "tab" and TapHoldHoldModifier(TapHold, "left_alt") == "" and TapHoldHoldLayer(TapHold, "left_alt") != "" and not LayerEnabled)
	Keys.Create("*SC038", _LaltOnTabLayerTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") == "tab" and TapHoldHoldModifier(TapHold, "left_alt") == "" and not LayerEnabled and TapHoldTapAction(TapHold, "right_ctrl") == "one_shot_shift")
	Keys.Create("SC11D & SC038", _LaltOnTabLayerTap2)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") == "alt_tab_monitor" and TapHoldHoldModifier(TapHold, "left_alt") == "" and TapHoldHoldLayer(TapHold, "left_alt") == "" and not LayerEnabled)
	Keys.Create("*SC038", _LaltOnAltTabMonitorTap)
	Keys := CreatedHotkeys((ThisHotkey) => _LAltIsPlainBackspace() and not LayerEnabled)
	Keys.Create("*SC038", _LaltOnBackspacePlainKeyRepeatNoHold)
	Keys := CreatedHotkeys((ThisHotkey) => _LAltIsBackspaceLayer() and not LayerEnabled)
	Keys.Create("*SC038", _LaltOnBackspaceLayerTap)
	; LAlt's default tap is "backspace", which _LAltIsSpecialTap() excludes from the
	; generic hold-modifier block (4.7). Without this dedicated block, choosing
	; tap=backspace with hold=<ctrl/shift/alt/alt_gr/win> matched NO #HotIf variant,
	; so the chosen hold modifier silently did nothing and only hold=none (4.4) and
	; hold=nav (4.5) worked — the « le hold ne peut être que la couche navigation »
	; symptom. This mirrors block 4.7 but fires the backspace tap via BackSpaceLogic()
	; instead of _LAltDispatch(), preserving the Ctrl+BS / Shift+Del tap semantics
	; while honoring the configured hold modifier (CapsLock/Win already work this way).
	;
	; Held as Alt, Left Alt keeps its native Alt on the physical edge, as Left Ctrl
	; does (native-modifier-passthrough-race): a synthetic Alt sent from the hotkey
	; thread can come up before a chord's key arrives. 4.6 and 4.7 own every other
	; hold. No closing #HotIf after 4.6: 4.7 opens its own context next, which
	; keeps this file within its binding-line ratchet.
	Keys := CreatedHotkeys((ThisHotkey) => _LAltHoldModKey() == "LAlt" and not LayerEnabled)
	Keys.Create("~*$SC038", (ThisHotkey) => _LAltHandleHold(true))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") == "backspace" and TapHoldHoldModifier(TapHold, "left_alt") != "" and _LAltHoldModKey() != "LAlt" and not LayerEnabled)
	Keys.Create("*$SC038", _LaltOnBackspaceTapHoldModifier)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") != "backspace" and TapHoldHoldModifier(TapHold, "left_alt") != "" and _LAltHoldModKey() != "LAlt" and not LayerEnabled)
	Keys.Create("*$SC038", _LaltOnGenericHoldModifierAnyOtherTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_alt") != "backspace" and TapHoldTapAction(TapHold, "left_alt") != "tab" and TapHoldHoldLayer(TapHold, "left_alt") != "" and TapHoldHoldModifier(TapHold, "left_alt") == "" and not LayerEnabled)
	Keys.Create("*$SC038", _LaltOnGenericHoldLayerAnyOtherTap)
	Keys := CreatedHotkeys((ThisHotkey) => not _LAltIsSpecialTap() and TapHoldHoldModifier(TapHold, "left_alt") == "" and TapHoldHoldLayer(TapHold, "left_alt") == "" and TapHoldTapAction(TapHold, "left_alt") != "" and not LayerEnabled)
	Keys.Create("*SC038", (ThisHotkey) => _LAltDispatch())
	; The key's own auto-repeat while an owner holds its suppressed press. Under
	; a layer hold no variant above is eligible any more, and the navigation layer
	; would map the repeat (CapsLock repeated its layer Backspace) or let it reach
	; the system. Declared before ../layers/nav_layer.ahk, so this variant wins there
	; (see TapHoldPressIsOwned).
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("left_alt"))
	Keys.Create("*SC038", (ThisHotkey) => 0)
}
