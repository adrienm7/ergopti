; keyboard/engine/keys/tab.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — Tab
; DESCRIPTION:
; Tab tap-hold: any action from GESTURE_ACTIONS on tap, any hold modifier or
; nav layer on hold. Scancode SC00F to intercept the physical Tab key.
;
; Preserved subtleties:
; - SC00F::LAlt remap line: keeps Tab acting as LAlt for the OS hold phase when
;   alt_tab_monitor is the tap action (the hold = Alt pattern).
; - alt_tab_monitor tap: pre-arms LAlt Down so the OS sees Alt held; if LAlt
;   is also remapped to "tab" and physically held, sends Alt+Tab instead.
;   Explicit pass-throughs for ^/+/^+/#SC00F so Ctrl+Tab, Shift+Tab etc. work.
; - Generic hold-modifier: pre-arms the configured modifier, releases on tap.
; - Generic hold-layer: activates nav layer on hold, tap action on release.
; - Generic tap-only (hold=none): fires action immediately on press.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================
; ======================
; ======= 8/ TAB =======
; ======================
; ======================

; Helper predicates -------------------------------------------------------

; Whether the driver itself has a text on offer that Tab types.
_TabLocalOfferVisible() {
	return DictionaryLayer_CompletionVisible() || TypedSumOffer_Visible()
}

; The physical Tab key has one hotkey identity, its scan code: once any SC00F
; hotkey exists, AutoHotkey's hook resolves every physical Tab through SC00F and
; never looks up a hotkey named by the virtual key, so a `Tab::` hotkey never
; fires, even when no SC00F variant is eligible (hook.cpp: sc_takes_precedence).
; Acceptance therefore lives on SC00F: every tap-hold variant offers the press
; to it before any tap/hold resolution (llm-tab-taphold-accept), and so does the
; variant that owns the key when no tap-hold does (8.5,
; llm-tab-accepts-visible-prediction). The canonical policy only accepts while
; Tab is physically down, so the offer happens on the press.
; A dictionary completion (dictionary/engine/layer.ahk) and the result of a sum
; (hotstrings/engine/expander/typed_sum.ahk) are accepted the same way when no AI
; prediction is shown: they only appear without one.
; @returns {Boolean} True when the press accepted the prediction and is consumed.
_TabAcceptVisiblePrediction() {
	if LLM_Tooltip_GetText() == "" && _TabLocalOfferVisible() {
		if !(DictionaryLayer_CompletionTryAccept() || TypedSumOffer_TryAccept())
			return false
		_TapHoldClaimPress("tab")
		try KS_WaitReleased("SC00F", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
		finally _TapHoldEndPressClaim("tab")
		return true
	}
	; Cheap gate first: the policy probes focus, which every ordinary Tab press
	; must not pay for. A prediction on screen that offers no acceptable text is
	; traced, since the press then goes to the key's other owner.
	if LLM_Tooltip_GetText() == "" {
		LLM_Tooltip_ReportTabRefusal("the shown prediction offers no acceptable text")
		return false
	}
	if !LLM_Tooltip_TryAcceptTab(true, [])
		return false
	; Same as the bridge's Tab path: a stale debounce must not re-show a tooltip.
	LLM_Engine_CancelTimer()
	; Swallow auto-repeat until the release. The press stays claimed meanwhile:
	; once the tooltip hides, 8.5 is no longer eligible, and the repeat falls to
	; the owned-press swallower (8.6) instead of typing Tabs after the text.
	_TapHoldClaimPress("tab")
	try KS_WaitReleased("SC00F", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
	finally _TapHoldEndPressClaim("tab")
	return true
}

; Return the AHK key name for the configured hold modifier.
_TabHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "tab"), "tab")
}







; ========================================
; ========================================
; ======= 8.1) alt_tab_monitor tap =======
; ========================================
; ========================================

_TabOnAltTabMonitorTap(ThisHotkey) {
	; A visible prediction takes the press before any tap-hold owner exists.
	if _TabAcceptVisiblePrediction()
		return
	global _TH_TabAltOwner
	Owner := TapHoldNewOwner()
	PreviousCritical := Critical("On")
	try {
		if !TapHoldOwnerCurrent(Owner) || A_IsSuspended
			return
		_TH_TabAltOwner := Owner
	} finally Critical(PreviousCritical)
	try {
		if !TapHoldSyntheticKeyDown("LAlt", Owner)
			return
		tap := KS_WaitReleased("SC00F", TapHoldDuration(TapHold, "tab"))
		if tap {
			if TapHoldTapAction(TapHold, "left_alt") == "tab" and KS_IsDown("SC038") {
				TapHoldDispatchTap("tab", () => (TapHoldOwnerCurrent(Owner) ? TextPressKey("Tab", "Alt") : false))
			} else if _TapHoldReleaseOwnedModifier("LAlt", Owner) {
				TapHoldDispatchTap("tab", () => (TapHoldOwnerCurrent(Owner) ? AltTabMonitor() : false))
			}
		} else {
			KS_WaitReleased("SC00F", STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
		}
	} finally {
		try _TapHoldReleaseOwnedModifier("LAlt", Owner)
		finally {
			PreviousCritical := Critical("On")
			try {
				if _TH_TabAltOwner == Owner
					_TH_TabAltOwner := 0
			} finally Critical(PreviousCritical)
		}
	}
}








; ===========================================================
; ===========================================================
; ======= 8.2) Generic — hold-modifier, any other tap =======
; ===========================================================
; ===========================================================

; The gate deliberately does NOT require a configured tap action. The tray
; picker offers the hold options independently of the tap, persists the choice
; and puts a checkmark next to it — so requiring a tap here made « Natif / Rien »
; + hold=<modifier> match no variant at all, and the hold the user just picked
; did nothing. _TabDispatch below emits the native Tab when no action is
; configured, so the tap keeps working too.
_TabOnGenericHoldModifierAnyOtherTap(ThisHotkey) {
	if _TabAcceptVisiblePrediction()
		return
	Result := TapHoldOwnHoldModifier("tab", "SC00F",
		_TabHoldModKey(), TapHoldDuration(TapHold, "tab"), _TabDispatch)
	if Result["tap"]
		_TabDispatch()
}







; ========================================================
; ========================================================
; ======= 8.3) Generic — hold-layer, any other tap =======
; ========================================================
; ========================================================

; No tap-action conjunct, for the reason given on block 8.2: a hold must arm on
; the hold alone or the picker offers a choice the driver silently ignores.
_TabOnGenericHoldLayerAnyOtherTap(ThisHotkey) {
	if _TabAcceptVisiblePrediction()
		return
	Result := TapHoldOwnHoldLayer("tab", "SC00F", TapHoldDuration(TapHold, "tab"), _TabDispatch)
	if (Result["tap"] and TapHoldPriorKeyIsSelf("tab"))
		_TabDispatch()
}







; ===================================================
; ===================================================
; ======= 8.4) Generic — tap-only (hold=none) =======
; ===================================================
; ===================================================

_TabOnGenericTapOnlyHoldNone(ThisHotkey) {
	if _TabAcceptVisiblePrediction()
		return
	_TabDispatch()
}

; With no tap-hold the key stays native, except for the press that completes a
; hotstring: the expansion must land before the key moves the focus. A visible
; prediction takes precedence over the expansion (HotstringEndKeyCompletes).
_TabOnGenericTapOnlyHoldNone2(ThisHotkey) {
	if _TabAcceptVisiblePrediction()
		return
	if HotstringCompleteEndKey("`t")
		return
	HotstringEndKeyPassed(0x09)
	TapHoldEmitKeyTap("Tab")
}







; ==================================================================
; ==================================================================
; ======= 8.5) Visible AI prediction, no tap-hold on the key =======
; ==================================================================
; ==================================================================

; The physical Tab accepts a visible prediction even when no tap-hold owns the
; key: the neutral configuration leaves the Tab tap-hold off, and the scan-code
; identity means no `Tab::` hotkey can take the press instead (see
; _TabAcceptVisiblePrediction). AutoHotkey fires the earliest-created eligible
; variant, so this one is declared after 8.1 to 8.4: a configured tap-hold keeps
; the press and offers it to acceptance itself. A refused acceptance keeps the
; key's native Tab, like a tap-hold with no tap action
; (llm-tab-accepts-visible-prediction). A dictionary completion on screen
; (dictionary/engine/layer.ahk) owns the press through this same variant, so
; the key keeps one no-tap-hold acceptance owner: _TabAcceptVisiblePrediction
; picks the completion when no AI prediction is shown.
_TabOnVisibleAIPredictionNoTapHoldOnTheKey(ThisHotkey) {
	if _TabAcceptVisiblePrediction()
		return
	TapHoldEmitKeyTap("Tab")
}







; ====================================
; ====================================
; ======= 8.6) Own auto-repeat =======
; ====================================
; ====================================

; The hold variants fire only with no modifier held, so the key stays itself
; under a held modifier, as on every driver; the Kana layout's AltGr, which
; AutoHotkey does not count as a modifier, is excluded by their criteria
; (TapHoldKanaAltGrHeld). Its own auto-repeat arrives under
; the modifier or layer the hold owns and matches none of them: swallow it for
; as long as the owner resolves the press (see TapHoldPressIsOwned).
; An exact chord beats the wildcard: Space held as Shift repeated the layout
; emulation's Shift+Space hotkey. The bare key and every chord of Ctrl, Alt,
; Shift and Win are therefore declared too; a static variant is created before
; every Hotkey() one, and the first eligible variant of an identity fires.
_TabOnOwnAutoRepeat(ThisHotkey) {
	return
}







; =================================
; =================================
; ======= 8.7) Tap dispatch =======
; =================================
; =================================

_TabDispatch() {
	local action := TapHoldTapAction(TapHold, "tab")
	; No tap configured → native key behaviour, exactly as Escape, Enter,
	; Backspace, Delete and Space do. Blocks 8.2/8.3 now arm on the hold alone,
	; so without this branch « Natif / Rien » + hold=<modifier> would replace
	; SC00F with a hotkey that swallows the Tab keystroke entirely instead of
	; passing it through.
	if (action == "") {
		TapHoldDispatchTap("tab", TapHoldEmitKeyTap.Bind("Tab"))
		return
	}
	_TapHoldFireAction("tab")
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
TabHotkeys() {
	; SC00F::LAlt remap so the OS hold phase sees Alt (enables Alt+Tab switching).
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "tab") == "alt_tab_monitor" and TapHoldHoldModifier(TapHold, "tab") == "" and TapHoldHoldLayer(TapHold, "tab") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("*SC00F", (ThisHotkey) => (SetKeyDelay(-1), Send("{Blind}{LAlt DownR}"))) ; system-api: AutoHotkey's Send syntax
	Keys.Create("*SC00F up", (ThisHotkey) => (SetKeyDelay(-1), Send("{Blind}{LAlt Up}"))) ; system-api: AutoHotkey's Send syntax
	Keys.Create("SC00F", _TabOnAltTabMonitorTap)
	; Keep this explicit override: the generated remap Up is not this gesture's owner.
	Keys.Create("SC00F Up", (ThisHotkey) => _TapHoldReleaseTabAltOwner())
	Keys.Create("^SC00F", (ThisHotkey) => TextPressKey("Tab", "Ctrl"))
	Keys.Create("^+SC00F", (ThisHotkey) => TextPressKey("Tab", "Ctrl Shift"))
	Keys.Create("+SC00F", (ThisHotkey) => TextPressKey("Tab", "Shift"))
	Keys.Create("#SC00F", (ThisHotkey) => TextPressKey("Tab", "Win"))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "tab") != "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC00F", _TabOnGenericHoldModifierAnyOtherTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldLayer(TapHold, "tab") != "" and TapHoldHoldModifier(TapHold, "tab") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("$SC00F", _TabOnGenericHoldLayerAnyOtherTap)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "tab") != "alt_tab_monitor" and TapHoldHoldModifier(TapHold, "tab") == "" and TapHoldHoldLayer(TapHold, "tab") == "" and TapHoldTapAction(TapHold, "tab") != "" and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("SC00F", _TabOnGenericTapOnlyHoldNone)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "tab") == "" and TapHoldHoldModifier(TapHold, "tab") == "" and TapHoldHoldLayer(TapHold, "tab") == "" and not LayerEnabled and not TapHoldKanaAltGrHeld() and HotstringEndKeyClaim(0x09, "`t"))
	Keys.Create("SC00F", _TabOnGenericTapOnlyHoldNone2)
	Keys := CreatedHotkeys((ThisHotkey) => (LLM_Tooltip_GetText() != "" or _TabLocalOfferVisible()) and not LayerEnabled and not TapHoldKanaAltGrHeld())
	Keys.Create("SC00F", _TabOnVisibleAIPredictionNoTapHoldOnTheKey)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("tab"))
	for Name in [ ; system-api: AutoHotkey's own names of its hotkeys
		"*SC00F", "SC00F", "^SC00F", "!SC00F", "^!SC00F", "+SC00F", "^+SC00F", "!+SC00F", "^!+SC00F", "#SC00F",
		"^#SC00F", "!#SC00F", "^!#SC00F", "+#SC00F", "^+#SC00F", "!+#SC00F", "^!+#SC00F"
	]
		Keys.Create(Name, _TabOnOwnAutoRepeat)
}
