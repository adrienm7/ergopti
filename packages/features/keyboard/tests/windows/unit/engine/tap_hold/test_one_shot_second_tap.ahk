; tests/unit/keyboard/engine/tap_hold/test_one_shot_second_tap.ahk

; ==============================================================================
; MODULE: A second tap of a one-shot Shift key restarts its time limit
; DESCRIPTION:
; While a one-shot Shift waits for its key, the thread of the tap that armed it
; is still running, so AutoHotkey discards the next press of the same hotkey
; (#MaxThreadsPerHotkey 1) and the first deadline stood. macOS and Linux start
; the limit again (one_shot_second_tap_restarts_its_timeout in
; decision_vectors.json). The physical-key tracker sees that second tap and
; restarts the wait; OneShotShiftRestart itself runs in
; test_one_shot_rearm_admission.ahk (one-shot-second-tap).
; ==============================================================================

#Requires AutoHotkey v2.0

; Plays one tracked press of a key and returns how many restarts it asked for.
; @param KeyId {String} Canonical tap-hold key id.
; @param Sc {Integer} Its scan code.
; @param Tap {String} Its configured tap.
; @param HeldMs {Integer} How long it stayed down.
; @param OtherKey {Boolean} Whether a letter was struck meanwhile.
; @returns {Integer}
_OSST_Restarts(KeyId, Sc, Tap, HeldMs, OtherKey := false) {
	global TapHold, _TH_TapHoldTrackState, _Stub_SentText, TAP_MIN_DURATION_MS
	Saved := { TapHold: TapHold, Track: _TH_TapHoldTrackState, Min: TAP_MIN_DURATION_MS }
	TapHold := Map("keys", Map(KeyId, Map("enabled", true, "tap_action", Tap, "hold_modifier", "shift",
		"hold_layer", "", "time_activation_seconds", 0.3)), "layers", Map())
	_TH_TapHoldTrackState := Map()
	TAP_MIN_DURATION_MS := TimingsGet("tap_hold", "tap_min_duration_ms")
	ResetStubRecorders()
	try {
		TapHoldTrackKeyDownByScancode(0, Sc)
		if OtherKey
			TapHoldTrackOtherKeyActivityByScancode(0x41, 0x01E)
		_TH_TapHoldTrackState[KeyId]["down_at"] := A_TickCount - HeldMs
		TapHoldTrackKeyUpByScancode(0, Sc)
		Restarts := 0
		for Sent in _Stub_SentText
			Restarts += Sent.kind == "one_shot_shift_restart"
		return Restarts
	} finally {
		TapHold := Saved.TapHold
		_TH_TapHoldTrackState := Saved.Track
		TAP_MIN_DURATION_MS := Saved.Min
		ResetStubRecorders()
	}
}

_OSST_OnlyATapRestarts() {
	for Key in [["caps_lock", 0x03A], ["left_shift", 0x02A], ["right_ctrl", 0x11D]]
		AssertEqual(1, _OSST_Restarts(Key[1], Key[2], "one_shot_shift", 100), Key[1] . ": a tap restarts the one-shot")
	AssertEqual(0, _OSST_Restarts("caps_lock", 0x03A, "enter", 100), "a key that taps something else restarts nothing")
	AssertEqual(0, _OSST_Restarts("caps_lock", 0x03A, "one_shot_shift", 1000), "a press held past its threshold is no tap")
	AssertEqual(0, _OSST_Restarts("caps_lock", 0x03A, "one_shot_shift", 0), "a bounce is no tap")
	AssertEqual(0, _OSST_Restarts("caps_lock", 0x03A, "one_shot_shift", 100, true), "a chord is no tap")
}
Test("one-shot Shift: only a second tap of its key restarts the wait (one-shot-second-tap)", _OSST_OnlyATapRestarts)
