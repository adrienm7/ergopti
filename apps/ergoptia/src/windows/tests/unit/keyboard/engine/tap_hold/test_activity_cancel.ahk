; tests/unit/keyboard/engine/tap_hold/test_activity_cancel.ahk

; ============================================================================
; MODULE: Tap-Hold Activity-Cancellation Regression Tests
; DESCRIPTION:
; A tap-hold modifier must not emit its tap action after it was used with
; another input. In particular, Ctrl down -> wheel (browser zoom) -> Ctrl up
; must not fire the Ctrl tap action (historically paste). The same invariant
; applies to Ctrl+C/Ctrl+V and mouse-button activity.
; ============================================================================





; Starts a case from no tracked press and no recent wheel, and returns the
; state it replaced so the case can put it back: a press this file leaves
; cancelled would otherwise refuse the next test's tap of the same key.
_THAC_ResetState() {
	global _TH_TapHoldTrackState, _TH_LastTapHoldCancelReason
	Saved := {
		Track: _TH_TapHoldTrackState,
		Wheel: HookDispatcher._last_wheel_tick,
		Reason: _TH_LastTapHoldCancelReason
	}
	_TH_TapHoldTrackState := Map()
	HookDispatcher._last_wheel_tick := 0
	return Saved
}

; Puts back the state _THAC_ResetState replaced.
_THAC_RestoreState(Saved) {
	global _TH_TapHoldTrackState, _TH_LastTapHoldCancelReason
	_TH_TapHoldTrackState := Saved.Track
	HookDispatcher._last_wheel_tick := Saved.Wheel
	_TH_LastTapHoldCancelReason := Saved.Reason
}

_THAC_TrackWheelThroughDispatcher() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; LCtrl down
		HookDispatcher._OnWheelDown()             ; Ctrl+wheel zoom
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; repeated LCtrl key-down while held
		HookDispatcher._last_wheel_tick := 0      ; release is outside the recent-wheel window
		HookDispatcher._OnKeyUp(0, 0xA2, 0x01D)   ; LCtrl up

		AssertTrue(TapHoldShouldCancelTap("left_ctrl", 500) != "",
			"Ctrl+wheel must cancel the pending LCtrl tap before release dispatch")
	} finally _THAC_RestoreState(Saved)
}
Test("tap-hold: Ctrl+wheel cancels the tap action before Ctrl release (ctrl-wheel-no-paste)", _THAC_TrackWheelThroughDispatcher)

_THAC_RepeatedKeyDownPreservesCancellation() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; LCtrl down
		HookDispatcher._OnWheelDown()             ; cancellation boundary
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; InputHook repeat while held

		AssertTrue(_TH_TapHoldTrackState["left_ctrl"]["canceled_by_activity"],
			"a repeated modifier key-down must not clear wheel cancellation")
		HookDispatcher._OnKeyUp(0, 0xA2, 0x01D)
		AssertTrue(TapHoldShouldCancelTap("left_ctrl", 500) != "",
			"wheel cancellation must survive repeated modifier key-down notifications")
	} finally _THAC_RestoreState(Saved)
}
Test("tap-hold: repeated modifier key-downs preserve activity cancellation (ctrl-wheel-repeat-no-paste)", _THAC_RepeatedKeyDownPreservesCancellation)

_THAC_TrackOtherKeyThroughDispatcher() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; LCtrl down
		HookDispatcher._OnKeyDown(0, 0x56, 0x02F) ; V down (not a tap-hold key)
		AssertTrue(_TH_TapHoldTrackState["left_ctrl"]["canceled_by_activity"],
			"the non-tap key event must mark the held LCtrl as activity-canceled")
		HookDispatcher._OnKeyUp(0, 0xA2, 0x01D)   ; LCtrl up

		AssertTrue(TapHoldShouldCancelTap("left_ctrl", 500) != "",
			"another key used with Ctrl must cancel the pending LCtrl tap")
	} finally _THAC_RestoreState(Saved)
}
Test("tap-hold: another key cancels the modifier tap (ctrl-chord-no-paste)", _THAC_TrackOtherKeyThroughDispatcher)

_THAC_MouseActivityCancelsThroughDispatcher() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA3, 0x11D) ; RCtrl down
		HookDispatcher._OnLDown()                ; mouse click while held
		HookDispatcher._OnKeyUp(0, 0xA3, 0x11D)  ; RCtrl up

		AssertTrue(TapHoldShouldCancelTap("right_ctrl", 500) != "",
			"mouse activity while Ctrl is held must cancel the pending RCtrl tap")
	} finally _THAC_RestoreState(Saved)
}
Test("tap-hold: mouse activity cancels the modifier tap (ctrl-mouse-no-paste)", _THAC_MouseActivityCancelsThroughDispatcher)

_THAC_SameKeyDownDoesNotCancelItsOwnTap() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; LCtrl down
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; repeated LCtrl event

		AssertEqual("", TapHoldShouldCancelTap("left_ctrl", 500),
			"the tap-hold key's own repeated key-down must not count as other activity")
	} finally _THAC_RestoreState(Saved)
}
Test("tap-hold: the modifier key itself does not cancel its tap (ctrl-own-keydown)", _THAC_SameKeyDownDoesNotCancelItsOwnTap)

global _THAC_TapActionHits := 0

_THAC_RecordTapAction() {
	global _THAC_TapActionHits
	_THAC_TapActionHits += 1
}

_THAC_WheelDoesNotFireConfiguredTapAction() {
	global _THAC_TapActionHits, GESTURE_ACTIONS, TapHold
	Saved := _THAC_ResetState()
	_THAC_TapActionHits := 0
	ActionId := "__test_ctrl_wheel_no_tap"
	HadAction := GESTURE_ACTIONS.Has(ActionId)
	PreviousAction := HadAction ? GESTURE_ACTIONS[ActionId] : 0
	PreviousTapHold := TapHold
	try {
		GESTURE_ACTIONS[ActionId] := {Fn: _THAC_RecordTapAction}
		TapHold := Map("keys", Map("left_ctrl", Map(
			"tap_action", ActionId,
			"time_activation_seconds", 0.2)), "layers", Map())

		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D)
		HookDispatcher._OnWheelDown()
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D) ; repeated key-down must not reset cancellation
		HookDispatcher._last_wheel_tick := 0
		HookDispatcher._OnKeyUp(0, 0xA2, 0x01D)
		_TapHoldFireAction("left_ctrl")

		AssertEqual(0, _THAC_TapActionHits,
			"Ctrl+wheel release must not invoke the configured tap action")
	} finally {
		TapHold := PreviousTapHold
		if HadAction
			GESTURE_ACTIONS[ActionId] := PreviousAction
		else
			GESTURE_ACTIONS.Delete(ActionId)
		_THAC_RestoreState(Saved)
	}
}
Test("tap-hold: Ctrl+wheel does not dispatch the configured tap action (ctrl-wheel-no-dispatch)", _THAC_WheelDoesNotFireConfiguredTapAction)

; An AltGr press on a standard AltGr layout reaches the left_ctrl tap-hold as
; its fake LCtrl first, then as the RAlt. The RAlt the hook passes through is
; activity during the LCtrl hold, so that press never taps
; (altgr-fake-lctrl-comments-2026-09-26).
_THAC_AltGrRAltCancelsTheFakeLCtrlTap() {
	Saved := _THAC_ResetState()
	try {
		HookDispatcher._OnKeyDown(0, 0xA2, 0x01D)
		HookDispatcher._OnKeyDown(0, 0xA5, 0x138)
		HookDispatcher._OnKeyUp(0, 0xA5, 0x138)
		HookDispatcher._OnKeyUp(0, 0xA2, 0x01D)
		AssertTrue(TapHoldShouldCancelTap("left_ctrl", 500) != "",
			"the RAlt of an AltGr press must cancel the tap of its fake LCtrl")
	} finally {
		_THAC_RestoreState(Saved)
	}
}
Test("tap-hold: an AltGr RAlt cancels the tap of its fake LCtrl (altgr-fake-lctrl-comments-2026-09-26)",
	_THAC_AltGrRAltCancelsTheFakeLCtrlTap)





; ============================================================================
; ======= Full key × activity regression matrix ==============================
; ============================================================================

; Canonical physical event tuples for every tap-hold key exposed by the AHK
; driver. Keeping non-modifiers here (Space, Enter, Tab, Backspace, etc.) is
; intentional: activity cancellation is a tap-hold-engine invariant, not a
; Ctrl/modifier special case.
_THAC_AllKeyCases() {
	return [
		{Id: "escape",     Vk: 0x1B, Sc: 0x001},
		{Id: "tab",        Vk: 0x09, Sc: 0x00F},
		{Id: "caps_lock",  Vk: 0x14, Sc: 0x03A},
		{Id: "left_shift", Vk: 0xA0, Sc: 0x02A},
		{Id: "left_ctrl",  Vk: 0xA2, Sc: 0x01D},
		{Id: "win",        Vk: 0x5B, Sc: 0x15B},
		{Id: "left_alt",   Vk: 0xA4, Sc: 0x038},
		{Id: "space",      Vk: 0x20, Sc: 0x039},
		{Id: "alt_gr",     Vk: 0xA5, Sc: 0x138},
		{Id: "right_ctrl", Vk: 0xA3, Sc: 0x11D},
		{Id: "right_shift",Vk: 0xA1, Sc: 0x036},
		{Id: "enter",      Vk: 0x0D, Sc: 0x01C},
		{Id: "backspace",  Vk: 0x08, Sc: 0x00E},
		{Id: "delete",     Vk: 0x2E, Sc: 0x153},
		{Id: "copilot",    Vk: 0x86, Sc: 0x06E},
		{Id: "context_menu", Vk: 0x5D, Sc: 0x15D}
	]
}

_THAC_InterruptKinds() {
	return [
		"wheel_up", "wheel_down", "wheel_left", "wheel_right",
		"left_down", "left_up", "right_down", "right_up",
		"middle_down", "middle_up", "x1_down", "x1_up", "x2_down", "x2_up",
		"other_key_down", "other_key_up"
	]
}

_THAC_RunInterrupt(Kind) {
	switch Kind {
		case "wheel_up":       HookDispatcher._OnWheelUp()
		case "wheel_down":     HookDispatcher._OnWheelDown()
		case "wheel_left":     HookDispatcher._OnWheelLeft()
		case "wheel_right":    HookDispatcher._OnWheelRight()
		case "left_down":      HookDispatcher._OnLDown()
		case "left_up":        HookDispatcher._OnLUp()
		case "right_down":     HookDispatcher._OnRDown()
		case "right_up":       HookDispatcher._OnRUp()
		case "middle_down":    HookDispatcher._OnMDown()
		case "middle_up":      HookDispatcher._OnMUp()
		case "x1_down":        HookDispatcher._OnX1Down()
		case "x1_up":          HookDispatcher._OnX1Up()
		case "x2_down":        HookDispatcher._OnX2Down()
		case "x2_up":          HookDispatcher._OnX2Up()
		case "other_key_down": HookDispatcher._OnKeyDown(0, 0x56, 0x02F) ; V
		case "other_key_up":   HookDispatcher._OnKeyUp(0, 0x56, 0x02F)
		default: throw Error("Unknown tap-hold interrupt kind: " . Kind)
	}
}

_THAC_WithSingleKeyConfig(KeyCase, CallbackFn) {
	global TapHold
	PreviousTapHold := TapHold
	Saved := _THAC_ResetState()
	try {
		TapHold := Map("keys", Map(KeyCase.Id, Map(
			"tap_action", "__matrix_tap",
			"time_activation_seconds", 0.2)), "layers", Map())
		CallbackFn.Call()
	} finally {
		TapHold := PreviousTapHold
		_THAC_RestoreState(Saved)
	}
}

global _THAC_MatrixTapHits := 0

_THAC_RecordMatrixTap() {
	global _THAC_MatrixTapHits
	_THAC_MatrixTapHits += 1
}

_THAC_AllInterruptsCancelOneKey(KeyCase) {
	for Kind in _THAC_InterruptKinds() {
		_THAC_WithSingleKeyConfig(KeyCase, _THAC_RunMatrixCase.Bind(KeyCase, Kind))
	}
}

_THAC_RunMatrixCase(KeyCase, Kind) {
	global _THAC_MatrixTapHits
	_THAC_MatrixTapHits := 0
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	_THAC_RunInterrupt(Kind)
	; Hardware repeat after the interrupt belongs to the same physical press and
	; must never erase the cancellation decision.
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	TapHoldDispatchTap(KeyCase.Id, _THAC_RecordMatrixTap)
	AssertEqual(0, _THAC_MatrixTapHits,
		KeyCase.Id . " must suppress its tap after interrupt=" . Kind)
}

_THAC_IsolatedTapAndFreshPressRecover(KeyCase) {
	global _THAC_MatrixTapHits
	_THAC_WithSingleKeyConfig(KeyCase, _THAC_RunIsolatedAndRecovery.Bind(KeyCase))
}

_THAC_RunIsolatedAndRecovery(KeyCase) {
	global _THAC_MatrixTapHits
	_THAC_MatrixTapHits := 0

	; A wheel before the press is not an intervening event and must not suppress
	; the subsequent isolated tap.
	HookDispatcher._OnWheelDown()
	Sleep(2)
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	TapHoldDispatchTap(KeyCase.Id, _THAC_RecordMatrixTap)
	AssertEqual(1, _THAC_MatrixTapHits,
		KeyCase.Id . " isolated tap must still dispatch after earlier wheel activity")

	; A cancellation belongs only to one physical press. The next fresh key-down
	; must reset it and allow a true isolated tap.
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnWheelUp()
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	AssertTrue(TapHoldShouldCancelTap(KeyCase.Id, 500) != "",
		KeyCase.Id . " first press should be canceled")
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._last_wheel_tick := 0
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	TapHoldDispatchTap(KeyCase.Id, _THAC_RecordMatrixTap)
	AssertEqual(2, _THAC_MatrixTapHits,
		KeyCase.Id . " fresh press must clear the prior gesture's cancellation")
}

_THAC_KeyRegistryMatchesMatrix() {
	global _TH_TapHoldVkToKeyId
	Cases := _THAC_AllKeyCases()
	AssertEqual(_TH_TapHoldVkToKeyId.Count, Cases.Length,
		"the regression matrix must cover every AHK tap-hold key id")
	for KeyCase in Cases {
		AssertTrue(_TH_TapHoldVkToKeyId.Has(KeyCase.Vk),
			"tap-hold VK registry missing matrix key " . KeyCase.Id)
		AssertEqual(KeyCase.Id, _TH_TapHoldVkToKeyId[KeyCase.Vk],
			"tap-hold VK registry id mismatch for " . KeyCase.Id)
		AssertEqual(KeyCase.Id, TapHoldResolveKeyIdFromVkSc(KeyCase.Vk, KeyCase.Sc),
			"tap-hold VK/SC resolution mismatch for " . KeyCase.Id)
	}
}
Test("tap-hold: full activity matrix covers every registered key", _THAC_KeyRegistryMatchesMatrix)

_THAC_PausedDispatchForKey(KeyCase) {
	global _THAC_MatrixTapHits
	_THAC_ResetState()
	_THAC_MatrixTapHits := 0
	Suspend(false)
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	AssertTrue(TapHoldDispatchTap(KeyCase.Id, _THAC_RecordMatrixTap),
		KeyCase.Id . " active dispatch must reach its callback")
	AssertEqual(1, _THAC_MatrixTapHits, "the active control must emit exactly once")
	HookDispatcher._OnKeyDown(0, KeyCase.Vk, KeyCase.Sc)
	HookDispatcher._OnKeyUp(0, KeyCase.Vk, KeyCase.Sc)
	Suspend(true)
	AssertFalse(TapHoldDispatchTap(KeyCase.Id, _THAC_RecordMatrixTap),
		KeyCase.Id . " suspended dispatch must be refused")
	AssertEqual(1, _THAC_MatrixTapHits,
		KeyCase.Id . " suspended dispatch must not invoke the callback")
}

_THAC_PauseBlocksEveryRegisteredKey() {
	global _TH_TapHoldTrackState, _THAC_MatrixTapHits
	PreviousSuspended := A_IsSuspended
	PreviousState := _TH_TapHoldTrackState
	PreviousWheelTick := HookDispatcher._last_wheel_tick
	PreviousHits := _THAC_MatrixTapHits
	try {
		Cases := _THAC_AllKeyCases()
		AssertTrue(Cases.Length > 0, "pause coverage requires a nonempty key matrix")
		for KeyCase in Cases
			_THAC_WithSingleKeyConfig(KeyCase, _THAC_PausedDispatchForKey.Bind(KeyCase))
	} finally {
		Suspend(PreviousSuspended)
		_TH_TapHoldTrackState := PreviousState
		HookDispatcher._last_wheel_tick := PreviousWheelTick
		_THAC_MatrixTapHits := PreviousHits
	}
}
Test("tap-hold: suspension blocks actual dispatch for every registered key (tap-hold-pause-matrix)",
	_THAC_PauseBlocksEveryRegisteredKey)

for _THAC_RegisteredCase in _THAC_AllKeyCases() {
	Test("tap-hold: every pointer/key interrupt suppresses " . _THAC_RegisteredCase.Id,
		_THAC_AllInterruptsCancelOneKey.Bind(_THAC_RegisteredCase))
	Test("tap-hold: isolated and fresh presses still dispatch " . _THAC_RegisteredCase.Id,
		_THAC_IsolatedTapAndFreshPressRecover.Bind(_THAC_RegisteredCase))
}

; Immediate synthetic-modifier ownership (AHK8-02).
global _THMI_Events := []
global _THMI_WaitResults := []
global _THMI_KeyStates := []
global _THMI_Ticks := []
global _THMI_CancelReason := ""
global _THMI_DownVerdict := true
global _THMI_UpVerdict := true
global _THMI_SuspendChecks := 0

_THMI_Reset(WaitResults := [true], KeyStates := [], Ticks := [1000, 1050]) {
	global _THMI_Events := []
	global _THMI_WaitResults := WaitResults.Clone()
	global _THMI_KeyStates := KeyStates.Clone()
	global _THMI_Ticks := Ticks.Clone()
	global _THMI_CancelReason := ""
	global _THMI_DownVerdict := true
	global _THMI_UpVerdict := true
	global _THMI_SuspendChecks := 0
}

_THMI_Down(ModKey) {
	global _THMI_Events, _THMI_DownVerdict
	_THMI_Events.Push("down:" . ModKey)
	return _THMI_DownVerdict
}

_THMI_Up(ModKey) {
	global _THMI_Events, _THMI_UpVerdict
	_THMI_Events.Push("up:" . ModKey)
	return _THMI_UpVerdict
}

_THMI_Wait(KeyName, TimeoutSec) {
	global _THMI_Events, _THMI_WaitResults
	_THMI_Events.Push("wait:" . KeyName)
	return _THMI_WaitResults.RemoveAt(1)
}

_THMI_WaitThrows(KeyName, TimeoutSec) {
	global _THMI_Events
	_THMI_Events.Push("wait-throw:" . KeyName)
	throw Error("injected release-wait failure")
}

_THMI_KeyIsDown(KeyName) {
	global _THMI_Events, _THMI_KeyStates
	_THMI_Events.Push("state:" . KeyName)
	return _THMI_KeyStates.Length > 0 ? _THMI_KeyStates.RemoveAt(1) : false
}

_THMI_Tick() {
	global _THMI_Ticks
	return _THMI_Ticks.RemoveAt(1)
}

_THMI_Cancel(KeyId, GuardMs) {
	global _THMI_Events, _THMI_CancelReason
	_THMI_Events.Push("cancel:" . KeyId)
	return _THMI_CancelReason
}

_THMI_SuspendAfterFirstCheck() {
	global _THMI_SuspendChecks
	_THMI_SuspendChecks += 1
	return _THMI_SuspendChecks > 1
}

_THMI_CountEventPrefix(Prefix) {
	global _THMI_Events
	Count := 0
	for Event in _THMI_Events {
		if (SubStr(Event, 1, StrLen(Prefix)) == Prefix)
			Count += 1
	}
	return Count
}

_THMI_JoinedEvents() {
	global _THMI_Events
	Joined := ""
	for Event in _THMI_Events
		Joined .= (Joined == "" ? "" : "|") . Event
	return Joined
}

_THMI_ImmediateOwnerOrdersDownWaitUpThenTap() {
	global _THMI_Events
	_THMI_Reset()
	Result := TapHoldOwnImmediateModifier("backspace", "BackSpace", "LCtrl", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	AssertEqual(true, Result["activated"])
	AssertEqual(true, Result["released"])
	AssertEqual(true, Result["tap"])
	AssertEqual("down:LCtrl|wait:BackSpace|up:LCtrl|cancel:backspace",
		_THMI_JoinedEvents(),
		"the configured modifier must own the first interposed event and release before tap admission")
}
Test("tap-hold modifier: Down owns the first event and Up precedes tap (tap-hold-modifier-immediate)",
	_THMI_ImmediateOwnerOrdersDownWaitUpThenTap)

_THMI_NativeModifierPassthroughKeepsThePhysicalEdge() {
	global _THMI_Events
	_THMI_Reset()
	if (TapHoldOwnImmediateModifier.MaxParams < 11) {
		Assert(false,
			"the common owner must accept an explicit physical-pass-through mode (native-modifier-passthrough-race)")
		return
	}
	Owner := TapHoldOwnImmediateModifier
	Result := Owner.Call("left_shift", "SC02A", "LShift", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel, true)
	AssertEqual(true, Result["activated"])
	AssertEqual(true, Result["released"])
	AssertEqual(true, Result["tap"])
	AssertEqual("wait:SC02A|cancel:left_shift", _THMI_JoinedEvents(),
		"a pass-through native Shift must use the physical edge already delivered by the ~ hotkey; reinjecting Shift races a fast Shift+key hotkey (native-modifier-passthrough-race)")
}
Test("tap-hold modifier: native pass-through owns the first chord without reinjection (native-modifier-passthrough-race)",
	_THMI_NativeModifierPassthroughKeepsThePhysicalEdge)

_THMI_ActivityCancelsOnlyTapNotHold() {
	global _THMI_CancelReason
	_THMI_Reset()
	_THMI_CancelReason := "other input"
	Result := TapHoldOwnImmediateModifier("backspace", "BackSpace", "LCtrl", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	AssertEqual(true, Result["activated"], "activity must not suppress the hold")
	AssertEqual(false, Result["tap"], "activity cancels only the tap output")
	AssertEqual(1, _THMI_CountEventPrefix("down:"))
	AssertEqual(1, _THMI_CountEventPrefix("up:"))
}
Test("tap-hold modifier: activity confirms hold and cancels only tap (tap-hold-modifier-immediate)",
	_THMI_ActivityCancelsOnlyTapNotHold)

_THMI_BoundedWaitRearmsUntilPhysicalRelease() {
	_THMI_Reset([false, false, true], [true, true], [1000, 1400])
	Result := TapHoldOwnImmediateModifier("space", "SC039", "LShift", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	AssertEqual(true, Result["released"])
	AssertEqual(false, Result["tap"])
	AssertEqual(3, _THMI_CountEventPrefix("wait:"))
	AssertEqual(1, _THMI_CountEventPrefix("down:"))
	AssertEqual(1, _THMI_CountEventPrefix("up:"))
}
Test("tap-hold modifier: bounded release waits re-arm without duplicating ownership (tap-hold-modifier-immediate)",
	_THMI_BoundedWaitRearmsUntilPhysicalRelease)

; Windows never reported the key-up (a UAC prompt took the focus): the bounded wait
; ends, and a key that reads up is released rather than waited for again.
_THMI_MissedKeyUpReleasesTheModifier() {
	_THMI_Reset([false, false, false], [false], [1000, 6000])
	Checks := 0
	Result := TapHoldOwnImmediateModifier("space", "SC039", "LShift", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up,
		_THMI_Cancel, false, () => (Checks += 1) > 4)
	AssertEqual("down:LShift|wait:SC039|state:SC039|up:LShift|cancel:space", _THMI_JoinedEvents(),
		"one bounded wait, then the state, then the release: a second wait would hold Shift five seconds more")
	AssertTrue(Result["released"], "the modifier is up")
	AssertFalse(Result["tap"], "a press this long is no tap")
}
Test("tap-hold modifier: a key-up Windows never reported still releases the modifier (hold-modifier-unbounded-keywait)",
	_THMI_MissedKeyUpReleasesTheModifier)

_THMI_SuspendStopsAStuckPhysicalWait() {
	_THMI_Reset([false], [true], [1000, 6000])
	Result := TapHoldOwnImmediateModifier("space", "SC039", "LShift", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up,
		_THMI_Cancel, false, _THMI_SuspendAfterFirstCheck)
	AssertTrue(Result["released"],
		"Suspend must still release the synthetic modifier owner")
	AssertFalse(Result["tap"],
		"Suspend during a release wait must never publish the tap action")
	AssertEqual(1, _THMI_CountEventPrefix("wait:"),
		"a suspended owner must not re-arm another five-second wait")
	AssertEqual(0, _THMI_CountEventPrefix("state:"),
		"Suspend wins before a stale physical-down sample can re-arm the wait")
	AssertEqual(1, _THMI_CountEventPrefix("up:"),
		"the synthetic modifier must be released exactly once")
}
Test("tap-hold modifier: Suspend ends a stuck physical release wait "
	. "(tap-hold-suspend-stuck-wait)",
	_THMI_SuspendStopsAStuckPhysicalWait)

_THMI_ExceptionStillReleasesExactlyOnce() {
	_THMI_Reset()
	Threw := false
	try TapHoldOwnImmediateModifier("escape", "Escape", "LAlt", 0.2,
		_THMI_WaitThrows, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	catch
		Threw := true
	AssertEqual(true, Threw)
	AssertEqual(1, _THMI_CountEventPrefix("down:"))
	AssertEqual(1, _THMI_CountEventPrefix("up:"))
}
Test("tap-hold modifier: wait exceptions cannot latch the modifier (tap-hold-modifier-immediate)",
	_THMI_ExceptionStillReleasesExactlyOnce)

_THMI_RefusedEdgesFailClosed() {
	global _THMI_DownVerdict, _THMI_UpVerdict
	_THMI_Reset()
	_THMI_DownVerdict := false
	Result := TapHoldOwnImmediateModifier("delete", "Delete", "LWin", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	AssertEqual(false, Result["activated"])
	AssertEqual(0, _THMI_CountEventPrefix("wait:"))
	AssertEqual(0, _THMI_CountEventPrefix("up:"))

	_THMI_Reset()
	_THMI_UpVerdict := false
	Result := TapHoldOwnImmediateModifier("enter", "Enter", "LCtrl", 0.2,
		_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
	AssertEqual(false, Result["released"])
	AssertEqual(false, Result["tap"], "an unproved Up must block tap output")
}
Test("tap-hold modifier: refused Down/Up cannot leak a tap (tap-hold-modifier-immediate)",
	_THMI_RefusedEdgesFailClosed)

_THMI_AllPickerKeysShareTheImmediateOwner() {
	for KeyCase in _THAC_AllKeyCases() {
		_THMI_Reset()
		Result := TapHoldOwnImmediateModifier(KeyCase.Id, "SC" . Format("{:03X}", KeyCase.Sc), "LCtrl", 0.2,
			_THMI_Wait, _THMI_KeyIsDown, _THMI_Tick, _THMI_Down, _THMI_Up, _THMI_Cancel)
		AssertEqual(true, Result["tap"], KeyCase.Id . " must be accepted by the shared owner")
	}
}
Test("tap-hold modifier: shared owner accepts every picker identity (tap-hold-modifier-immediate)",
	_THMI_AllPickerKeysShareTheImmediateOwner)


_THAC_DispatchRevokedDuringLog(Revoke) {
	global TapHold, _TH_TapHoldTrackState, _TH_PressesTakenByCombination
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_MIN_SEVERITY
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime, _LOGGER_REPEAT_ENABLED
	_TSUH_Begin(Map(), Map())
	Track := _THAC_ResetState()
	Saved := {Config: TapHold, Pairs: _TH_PressesTakenByCombination, Paused: A_IsSuspended,
		Sink: _LOGGER_TEST_SINK, Debug: _LOGGER_DEBUG_ENABLED, Severity: _LOGGER_MIN_SEVERITY,
		Dedup: _LOGGER_DEDUP_KEY, DedupLevel: _LOGGER_DEDUP_LEVEL, DedupCount: _LOGGER_DEDUP_COUNT,
		LastTime: _LastErrTime, Repeat: _LOGGER_REPEAT_ENABLED}
	Seen := 0, Sent := [], Successor := Map("down", true, "cancel_reason", "successor")
	Observe(Line) {
		if !InStr(Line, "[TapHoldTrack] No tap cancel needed")
			return
		Seen += 1
		if !Revoke
			return
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
		_TH_TapHoldTrackState["caps_lock"] := Successor
	}
	try {
		Suspend(false)
		TapHold := Map("keys", Map("caps_lock", Map("tap_action", "caps_lock", "time_activation_seconds", 0.2)), "layers", Map())
		_TH_PressesTakenByCombination := Map()
		_LOGGER_DEBUG_ENABLED := true, _LOGGER_MIN_SEVERITY := 10
		_LOGGER_DEDUP_KEY := "", _LOGGER_REPEAT_ENABLED := false
		LoggerSetTestSink(Observe)
		Result := TapHoldDispatchTap("caps_lock", () => Sent.Push("tap"))
		AssertEqual(1, Seen, "The real cancellation logger must deliver the controlled interruption")
		AssertEqual(Revoke ? 0 : 1, Sent.Length, "A revoked dispatcher must stop before the actual tap callback")
		AssertEqual(!Revoke, Result)
		if Revoke
			AssertTrue(_TH_TapHoldTrackState.Has("caps_lock") && _TH_TapHoldTrackState["caps_lock"] == Successor,
				"The retired dispatch finalizer must preserve the resumed tracked press")
	} finally {
		_LOGGER_TEST_SINK := Saved.Sink, _LOGGER_DEBUG_ENABLED := Saved.Debug, _LOGGER_MIN_SEVERITY := Saved.Severity
		_LOGGER_DEDUP_KEY := Saved.Dedup, _LOGGER_DEDUP_LEVEL := Saved.DedupLevel, _LOGGER_DEDUP_COUNT := Saved.DedupCount
		_LastErrTime := Saved.LastTime, _LOGGER_REPEAT_ENABLED := Saved.Repeat
		TapHold := Saved.Config, _TH_PressesTakenByCombination := Saved.Pairs
		_THAC_RestoreState(Track)
		Suspend(Saved.Paused)
		_TSUH_End()
	}
}
Test("tap-hold: actual dispatch logger cannot emit or forget a resumed press (synthetic-owner-dispatch)", _THAC_DispatchRevokedDuringLog.Bind(true))
Test("tap-hold: actual dispatch logger keeps an admitted tap working (synthetic-owner-dispatch)", _THAC_DispatchRevokedDuringLog.Bind(false))
