; packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_helpers.ahk

; ==============================================================================
; MODULE: Navigation Layer Helpers Tests
; DESCRIPTION:
; Unit-tests for the five nav-layer state helpers extracted to
; keyboard/engine/layers/nav_layer_helpers.ahk: ActivateLayer, DisableLayer,
; SetNumberOfRepetitions, ResetNumberOfRepetitions, and ActionLayer.
; ==============================================================================





; =========================================
; =========================================
; ======= 1/ Layer state management =======
; =========================================
; =========================================

_NL_ActivateLayerSetsEnabled() {
	global LayerEnabled := false
	global NumberOfRepetitions := 5
	global CapsWordEnabled := false
	ResetStubRecorders()
	ActivateLayer()
	AssertTrue(LayerEnabled)
}
Test("ActivateLayer: sets LayerEnabled to true", _NL_ActivateLayerSetsEnabled)

_NL_ActivateLayerResetsRepetitions() {
	global LayerEnabled := false
	global NumberOfRepetitions := 7
	global CapsWordEnabled := false
	ResetStubRecorders()
	ActivateLayer()
	AssertEqual(1, NumberOfRepetitions)
}
Test("ActivateLayer: resets NumberOfRepetitions to 1", _NL_ActivateLayerResetsRepetitions)

_NL_DisableLayerSetsDisabled() {
	global LayerEnabled := true
	global CapsWordEnabled := false
	ResetStubRecorders()
	DisableLayer()
	AssertFalse(LayerEnabled)
}
Test("DisableLayer: sets LayerEnabled to false", _NL_DisableLayerSetsDisabled)




; ======================================================================
; ======================================================================
; ======= 2/ Immediate tap-hold layer ownership =======================
; ======================================================================
; ======================================================================

global _NL_ImmediateOrder := []
global _NL_ImmediateTicks := []
global _NL_ImmediateWaitResults := []
global _NL_ImmediateDownResults := []
global _NL_ImmediateSuspendChecks := 0

_NL_ImmediateReset(Ticks, WaitResults, DownResults := []) {
	global _NL_ImmediateOrder := []
	global _NL_ImmediateTicks := Ticks.Clone()
	global _NL_ImmediateWaitResults := WaitResults.Clone()
	global _NL_ImmediateDownResults := DownResults.Clone()
	global _NL_ImmediateSuspendChecks := 0
}

_NL_ImmediateActivate() {
	global _NL_ImmediateOrder, LayerEnabled
	_NL_ImmediateOrder.Push("activate")
	LayerEnabled := true
	return true
}

_NL_ImmediateDisable() {
	global _NL_ImmediateOrder, LayerEnabled
	_NL_ImmediateOrder.Push("disable")
	LayerEnabled := false
}

_NL_ImmediateWait(KeyName, TimeoutSec) {
	global _NL_ImmediateOrder, _NL_ImmediateWaitResults, LayerEnabled
	AssertTrue(LayerEnabled,
		"LayerEnabled must be visible before the owner yields to the physical-release wait")
	AssertEqual(STUCK_MODIFIER_RELEASE_TIMEOUT_SEC, TimeoutSec,
		"Every release wait must retain the stuck-key timeout")
	_NL_ImmediateOrder.Push("wait")
	return _NL_ImmediateWaitResults.RemoveAt(1)
}

_NL_ImmediateIsDown(KeyName) {
	global _NL_ImmediateDownResults
	return _NL_ImmediateDownResults.RemoveAt(1)
}

_NL_ImmediateNow() {
	global _NL_ImmediateTicks
	return _NL_ImmediateTicks.RemoveAt(1)
}

_NL_ImmediateThrowingWait(KeyName, TimeoutSec) {
	throw Error("release seam failed")
}

_NL_ImmediateSuspendAfterFirstCheck() {
	global _NL_ImmediateSuspendChecks
	_NL_ImmediateSuspendChecks += 1
	return _NL_ImmediateSuspendChecks > 1
}

_NL_ImmediateQuickTapDisablesBeforeTap() {
	global _NL_ImmediateOrder, LayerEnabled := false
	_NL_ImmediateReset([1000, 1050], [true])
	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
		_NL_ImmediateWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
		_NL_ImmediateActivate, _NL_ImmediateDisable)
	if Result["tap"]
		_NL_ImmediateOrder.Push("tap")
	AssertTrue(Result["activated"])
	AssertFalse(LayerEnabled)
	AssertEqual(4, _NL_ImmediateOrder.Length)
	AssertEqual("activate", _NL_ImmediateOrder[1])
	AssertEqual("wait", _NL_ImmediateOrder[2])
	AssertEqual("disable", _NL_ImmediateOrder[3])
	AssertEqual("tap", _NL_ImmediateOrder[4],
		"The tap must be emitted only after the layer owner has disabled the layer")
}
Test("tap-hold layer: key-down activates immediately and quick release taps after disable (tap-hold-layer-immediate)", _NL_ImmediateQuickTapDisablesBeforeTap)

_NL_ImmediateInterposedKeySeesLayer() {
	global LayerEnabled := false
	_NL_ImmediateReset([2000, 2300], [true])
	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
		_NL_ImmediateWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
		_NL_ImmediateActivate, _NL_ImmediateDisable)
	AssertFalse(Result["tap"], "A key held past the threshold must never emit its tap")
	AssertFalse(LayerEnabled)
}
Test("tap-hold layer: an interposed key before the threshold observes the active layer (tap-hold-layer-immediate)", _NL_ImmediateInterposedKeySeesLayer)

; A 20 ms brush of a key held as the layer typed its tap: AltGr, Win, right Ctrl
; and left Alt with Backspace asked only for the longest tap, while Linux and
; macOS refuse what is shorter than the shared minimum on every key.
_NL_ImmediateBounce(ElapsedMs, ExpectedTap) {
	global TAP_MIN_DURATION_MS, LayerEnabled := false
	SavedMin := TAP_MIN_DURATION_MS
	try {
		TAP_MIN_DURATION_MS := 50
		_NL_ImmediateReset([1000, 1000 + ElapsedMs], [true])
		Result := TapHoldOwnImmediateLayer("alt_gr", "SC138", 0.2,
			_NL_ImmediateWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
			_NL_ImmediateActivate, _NL_ImmediateDisable)
		AssertEqual(ExpectedTap, Result["tap"] ? true : false)
		AssertFalse(LayerEnabled, "the layer ends with the press, whatever its length")
	} finally TAP_MIN_DURATION_MS := SavedMin
}
Test("tap-hold layer: a release sooner than the shortest tap is a bounce (layer-hold-bounce)",
	_NL_ImmediateBounce.Bind(49, false))
Test("tap-hold layer: a release at the shortest tap is a tap (layer-hold-bounce)",
	_NL_ImmediateBounce.Bind(50, true))

_NL_ImmediateReleaseWaitRearmsWhileHeld() {
	global _NL_ImmediateOrder, LayerEnabled := false
	_NL_ImmediateReset([3000, 5400], [false, true], [true])
	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
		_NL_ImmediateWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
		_NL_ImmediateActivate, _NL_ImmediateDisable)
	AssertFalse(Result["tap"])
	AssertEqual(4, _NL_ImmediateOrder.Length,
		"The bounded release wait must re-arm while the physical key remains down")
	AssertEqual("wait", _NL_ImmediateOrder[2])
	AssertEqual("wait", _NL_ImmediateOrder[3])
	AssertFalse(LayerEnabled)
}
Test("tap-hold layer: bounded release waits re-arm while held (tap-hold-layer-immediate)", _NL_ImmediateReleaseWaitRearmsWhileHeld)

_NL_ImmediateSuspendStopsAStuckPhysicalWait() {
	global _NL_ImmediateOrder, LayerEnabled := false
	_NL_ImmediateReset([6000, 11000], [false], [true])
	Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
		_NL_ImmediateWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
		_NL_ImmediateActivate, _NL_ImmediateDisable,
		_NL_ImmediateSuspendAfterFirstCheck)
	AssertFalse(Result["tap"],
		"Suspend during the wait must never publish the layer tap")
	AssertFalse(LayerEnabled,
		"Suspend must retire the already-active navigation layer")
	AssertEqual(3, _NL_ImmediateOrder.Length,
		"the owner must activate, wait once, then disable without re-arming")
	AssertEqual("activate", _NL_ImmediateOrder[1])
	AssertEqual("wait", _NL_ImmediateOrder[2])
	AssertEqual("disable", _NL_ImmediateOrder[3])
}
Test("tap-hold layer: Suspend ends a stuck physical release wait "
	. "(tap-hold-suspend-stuck-wait)",
	_NL_ImmediateSuspendStopsAStuckPhysicalWait)

_NL_ImmediateExceptionAlwaysDisables() {
	global _NL_ImmediateOrder, LayerEnabled := false
	_NL_ImmediateReset([4000], [])
	AssertThrows(() => TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
		_NL_ImmediateThrowingWait, _NL_ImmediateIsDown, _NL_ImmediateNow,
		_NL_ImmediateActivate, _NL_ImmediateDisable),
		"A release seam exception must propagate after cleanup")
	AssertFalse(LayerEnabled)
	AssertEqual("disable", _NL_ImmediateOrder[_NL_ImmediateOrder.Length],
		"DisableLayer must remain in a finally")
}
Test("tap-hold layer: exceptions cannot leave the layer latched (tap-hold-layer-immediate)", _NL_ImmediateExceptionAlwaysDisables)





; =============================================
; =============================================
; ======= 3/ Repetition counter helpers =======
; =============================================
; =============================================

_NL_SetRepetitionsSetsCounter() {
	global NumberOfRepetitions := 1
	SetNumberOfRepetitions(4)
	AssertEqual(4, NumberOfRepetitions)
}
Test("SetNumberOfRepetitions: sets the global counter", _NL_SetRepetitionsSetsCounter)

_NL_SetRepetitionsAcceptsTen() {
	SetNumberOfRepetitions(10)
	AssertEqual(10, NumberOfRepetitions)
}
Test("SetNumberOfRepetitions: accepts value 10", _NL_SetRepetitionsAcceptsTen)

_NL_ResetRepetitionsResetsToOne() {
	global NumberOfRepetitions := 9
	ResetNumberOfRepetitions()
	AssertEqual(1, NumberOfRepetitions)
}
Test("ResetNumberOfRepetitions: resets counter to 1", _NL_ResetRepetitionsResetsToOne)

_NL_ResetRepetitionsIdempotent() {
	global NumberOfRepetitions := 1
	ResetNumberOfRepetitions()
	AssertEqual(1, NumberOfRepetitions)
}
Test("ResetNumberOfRepetitions: idempotent when already 1", _NL_ResetRepetitionsIdempotent)





; ===================================
; ===================================
; ======= 4/ ActionLayer stub =======
; ===================================
; ===================================

; ActionLayer calls SendInput then ResetNumberOfRepetitions.
; In the test runner SendInput is a real OS call — we only verify the
; side-effect that is safe to observe: NumberOfRepetitions is reset to 1.
_NL_ActionLayerResetsRepetitions() {
	global NumberOfRepetitions := 3
	; Send a no-op key sequence that produces no visible effect in CI
	ActionLayer("{LShift}")
	AssertEqual(1, NumberOfRepetitions)
}
Test("ActionLayer: resets NumberOfRepetitions after firing", _NL_ActionLayerResetsRepetitions)




; =====================================================================
; =====================================================================
; ======= 5/ MaxHotkeysPerInterval symmetry (layer-rate-limit) ========
; =====================================================================
; =====================================================================

_NL_ActivateLayerRaisesLimit() {
	global LayerEnabled := false
	global CapsWordEnabled := false
	ResetStubRecorders()
	; Start from AHK's own low default so the raise is observable.
	A_MaxHotkeysPerInterval := 70
	ActivateLayer()
	AssertEqual(NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL, A_MaxHotkeysPerInterval,
		"ActivateLayer must RAISE A_MaxHotkeysPerInterval — bursts happen while the layer is held active, not while it is idle")
}
Test("ActivateLayer: raises A_MaxHotkeysPerInterval to the shared raised ceiling (layer-rate-limit)", _NL_ActivateLayerRaisesLimit)


_NL_DisableLayerRestoresRaisedLimit() {
	global LayerEnabled := true
	global CapsWordEnabled := false
	ResetStubRecorders()
	; Simulate a degraded ceiling to prove DisableLayer restores the single
	; raised boot-time value rather than leaving/lowering it to a different number.
	A_MaxHotkeysPerInterval := 70
	DisableLayer()
	AssertEqual(NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL, A_MaxHotkeysPerInterval,
		"DisableLayer must restore A_MaxHotkeysPerInterval to the same raised boot-time ceiling nav_layer.ahk set, not a different hardcoded number")
}
Test("DisableLayer: restores A_MaxHotkeysPerInterval to the raised boot-time ceiling (layer-rate-limit)", _NL_DisableLayerRestoresRaisedLimit)


_NL_ActivateDisableCycleNeverDropsBelowRaisedLimit() {
	global LayerEnabled := false
	global CapsWordEnabled := false
	ResetStubRecorders()
	A_MaxHotkeysPerInterval := 70
	ActivateLayer()
	DisableLayer()
	AssertEqual(NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL, A_MaxHotkeysPerInterval,
		"After an Activate→Disable cycle A_MaxHotkeysPerInterval must remain at the raised ceiling, never clobbered back down toward the AHK default")
}
Test("Activate/DisableLayer cycle: A_MaxHotkeysPerInterval stays at the raised ceiling (layer-rate-limit)", _NL_ActivateDisableCycleNeverDropsBelowRaisedLimit)

; The tray status borrows the exact pre-existing title, and repeated activation
; never recaptures the layer's own output as the title to restore.
_NL_IndicatorRestoresExactPriorText(PreviousText) {
	Writes := []
	Reads := 0
	ReadTitle() {
		Reads += 1
		return PreviousText
	}
	WriteTitle(Text) {
		Writes.Push(Text)
		return true
	}
	Label := () => "translated navigation layer"
	try {
		AssertTrue(NavigationLayerUpdateIndicator(true, ReadTitle, WriteTitle, Label))
		AssertTrue(NavigationLayerUpdateIndicator(true, ReadTitle, WriteTitle, Label))
		AssertEqual(1, Reads, "the borrowed title must be captured only once")
		AssertTrue(NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label))
		AssertEqual(3, Writes.Length)
		AssertEqual("translated navigation layer", Writes[1])
		AssertEqual("translated navigation layer", Writes[2])
		AssertEqual(PreviousText, Writes[3])
		AssertTrue(NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label))
		AssertEqual(3, Writes.Length, "acknowledged cleanup must be idempotent")
	} finally {
		NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label)
	}
}
Test("navigation indicator: restores the exact prior tray title", _NL_IndicatorRestoresExactPriorText.Bind("foreign tray title — unchanged"))
Test("navigation indicator: restores an empty prior tray title", _NL_IndicatorRestoresExactPriorText.Bind(""))

; Production can refuse before or after a native write. Collect calls in the
; callback and assert afterwards, because the owner's catch must not swallow a
; regression assertion. An unacknowledged cleanup keeps the original receipt.
_NL_IndicatorRecoversRefusal(Mode, CleanupFails) {
	Writes := []
	ReadTitle := () => "original title"
	FailureAt := CleanupFails ? 2 : 1
	WriteTitle(Text) {
		Writes.Push(Text)
		if Writes.Length != FailureAt
			return true
		if Mode == "throws"
			throw Error("injected tray refusal")
		if Mode == "empty"
			return
		return false
	}
	Label := () => "layer title"
	try {
		AssertEqual(CleanupFails, NavigationLayerUpdateIndicator(true, ReadTitle, WriteTitle, Label),
			"publication must report an unacknowledged native write")
		AssertEqual(!CleanupFails, NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label),
			"cleanup must retain an unacknowledged restoration")
		AssertTrue(NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label),
			"a later cleanup must restore the original borrowed title")
		AssertEqual("original title", Writes[Writes.Length])
		AssertEqual(CleanupFails ? 3 : 2, Writes.Length)
	} finally {
		NavigationLayerUpdateIndicator(false, ReadTitle, WriteTitle, Label)
	}
}
Test("navigation indicator: recovers a false publication", _NL_IndicatorRecoversRefusal.Bind("false", false))
Test("navigation indicator: recovers an empty publication", _NL_IndicatorRecoversRefusal.Bind("empty", false))
Test("navigation indicator: recovers a throwing publication", _NL_IndicatorRecoversRefusal.Bind("throws", false))
Test("navigation indicator: retries a false restoration", _NL_IndicatorRecoversRefusal.Bind("false", true))
Test("navigation indicator: retries an empty restoration", _NL_IndicatorRecoversRefusal.Bind("empty", true))
Test("navigation indicator: retries a throwing restoration", _NL_IndicatorRecoversRefusal.Bind("throws", true))

_NL_RetiredOwnerPreservesNewLayer(BeforeActivation) {
	global LayerEnabled, _TH_LayerOwner, NumberOfRepetitions
	AssertFalse(IsObject(_TH_LayerOwner), "A foreign active layer owner cannot be parked")
	Saved := {Enabled: LayerEnabled, Repetitions: NumberOfRepetitions, Paused: A_IsSuspended}
	_TSUH_Begin(Map(), Map())
	B := 0, Clock := 900, Waits := 0
	Replace() {
		Suspend(true)
		try {
			AssertTrue(TapHoldReleaseSyntheticKeys())
			AssertFalse(LayerEnabled, "The actual teardown must retire the layer before resume")
		} finally Suspend(false)
		B := TapHoldNewOwner()
		AssertTrue(ActivateLayer(B), "B must activate the actual layer through its own current owner")
	}
	Now() {
		Clock += 100
		if BeforeActivation && Clock == 1000
			Replace()
		return Clock
	}
	Wait(*) {
		Waits += 1
		AssertTrue(LayerEnabled)
		Replace()
		return true
	}
	try {
		Suspend(false)
		Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2, Wait, (*) => false, Now)
		AssertFalse(Result["tap"])
		AssertTrue(LayerEnabled && _TH_LayerOwner == B, "The retired activation/finalizer must leave B's actual layer enabled")
		AssertEqual(BeforeActivation ? 0 : 1, Waits)
		if BeforeActivation
			AssertFalse(Result["activated"], "A frame revoked in its clock port must not activate or wait")
		AssertTrue(DisableLayer(B), "B must retain its own independent acknowledged deactivation")
		AssertFalse(LayerEnabled)
	} finally {
		if IsObject(B)
			DisableLayer(B)
		LayerEnabled := Saved.Enabled, _TH_LayerOwner := 0, NumberOfRepetitions := Saved.Repetitions
		Suspend(Saved.Paused)
		_TSUH_End()
	}
}
for _NL_OwnerBefore in [false, true]
	Test("Layer owner: revocation before activation=" . _NL_OwnerBefore . " preserves a resumed successor (synthetic-owner-layer)",
		_NL_RetiredOwnerPreservesNewLayer.Bind(_NL_OwnerBefore))

; A key combination's own layer hold asks the activity tracker before its tap:
; a layer key struck under the pair's second key makes the press a hold, as
; the shared pair policy decides (maintainer decision THD-3 of 2026-11-21).
; The old owner reported the tap whatever was struck under it.
_NL_PairLayerTapCancelledByLayerKey(StrikeUnder) {
	global _TH_TapHoldTrackState, LayerEnabled := false
	SavedState := _TH_TapHoldTrackState
	try {
		_TH_TapHoldTrackState := Map("space", Map("down", true, "down_at", A_TickCount))
		_NL_ImmediateReset([7000, 7100], [true])
		Wait := StrikeUnder
			? (KeyName, TimeoutSec) => (TapHoldTrackActivityCancel("", TAPHOLD_CANCEL_BY_OTHER_KEY),
				_NL_ImmediateWait(KeyName, TimeoutSec))
			: _NL_ImmediateWait
		Result := TapHoldOwnImmediateLayer("space", "Space", 0.2, Wait, _NL_ImmediateIsDown,
			_NL_ImmediateNow, _NL_ImmediateActivate, _NL_ImmediateDisable, 0, 0, TapHoldShouldCancelTap)
		if StrikeUnder
			AssertFalse(Result["tap"], "a layer key struck under the pair's layer hold cancels its tap")
		else
			AssertTrue(Result["tap"], "a quick lone release of the pair's second key is still its tap")
	} finally {
		_TH_TapHoldTrackState := SavedState
	}
}
Test("tap-hold layer: a key struck under a pair's layer hold cancels its tap (pair-layer-hold-activity)",
	_NL_PairLayerTapCancelledByLayerKey.Bind(true))
Test("tap-hold layer: a pair's lone layer-hold tap stays a tap (pair-layer-hold-activity)",
	_NL_PairLayerTapCancelledByLayerKey.Bind(false))

; The pair's own layer hold hands the activity tracker to its owner.
_NL_PairLayerPortAsksTheTracker() {
	Body := _DriverFuncBody("_KeyCombinationPorts")
	Assert(Body != "", "_KeyCombinationPorts must be found before its wiring is read")
	Assert(RegExMatch(Body, "s)TapHoldOwnImmediateLayer\(.*TapHoldShouldCancelTap\)"),
		"the pair's own_layer port passes TapHoldShouldCancelTap")
}
Test("key combinations: the pair's layer hold port asks the activity tracker (pair-layer-hold-activity)",
	_NL_PairLayerPortAsksTheTracker)
