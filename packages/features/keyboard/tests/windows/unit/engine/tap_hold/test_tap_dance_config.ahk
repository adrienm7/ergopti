; tests/unit/keyboard/engine/tap_hold/test_tap_dance_config.ahk

; ==============================================================================
; MODULE: A tap dance follows the settings
; DESCRIPTION:
; A dance (tap_hold/engine/tap_dance.ahk) is built from the key's settings and
; kept while they stay the same. These tests change one setting between two
; presses, as the menu or the settings file does, and read what the next press
; does; and they change one under the finger, where the press must end as it
; began. The delays of a press alone and of a brush are here too.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ A setting that changed =======
; =========================================
; =========================================

; Runs Before then After on one key, each [entry, press alone ms, shortest tap
; ms], and returns what Read(World) answers under each.
_THTD_AcrossAnEdit(KeyId, Before, After, Read) {
	Answers := []
	Body(World) {
		global TapHold, TAP_HOLD_LONE_TAP_MAX_MS, TAP_MIN_DURATION_MS
		for Index, Settings in [Before, After] {
			TapHold["keys"][KeyId] := Settings[1]
			TAP_HOLD_LONE_TAP_MAX_MS := Settings[2], TAP_MIN_DURATION_MS := Settings[3]
			Answers.Push(Read.Call(World, Index * 100000))
		}
	}
	_THTD_Live(Map(KeyId, Map()), Body)
	return Answers
}

; Each pair of settings reads the same once run together, and only the next
; press tells them apart.
_THTD_EveryEditIsSeen() {
	Entry(Fields*) {
		Settings := Map("hold_modifier", "ctrl", _THTD_TapField(2), "escape")
		Settings.Set(Fields*)
		return Settings
	}
	; What a press of 60 ms sends, then a press held and let go 400 ms later.
	Sends(World, At) => _THTD_Press(World, ["down", At, "caps_lock"], ["up", At + 60, "caps_lock"], ["tick", At + 900])
	Holds(World, At) {
		global LayerEnabled
		Text := _THTD_Press(World, ["down", At, "caps_lock"], ["other", At + 20])
		Text .= LayerEnabled ? "layer" : ""
		_THTD_Press(World, ["up", At + 60, "caps_lock"])
		return Text
	}
	Waits(World, At) {
		_THTD_Press(World, ["down", At, "caps_lock"])
		Wait := _THTD_WaitMs()
		_THTD_Press(World, ["other", At + 5], ["up", At + 10, "caps_lock"])
		return Wait
	}
	Check(Expected1, Expected2, Before, After, Read, What) {
		Answers := _THTD_AcrossAnEdit("caps_lock", Before, After, Read)
		AssertEqual(Expected1, Answers[1], What . ": before the change")
		AssertEqual(Expected2, Answers[2], What . ": at the next press")
	}
	Ctrl := "{LCtrl Down} {LCtrl Up}", Second := _THTD_TapField(2), Third := _THTD_TapField(3)
	Check(501, 564, [Entry("time_activation_seconds", 0.5), 625600, 0], [Entry("time_activation_seconds", 0.5625), 600, 0],
		Waits, "the delay")
	Check(Ctrl, Ctrl . " {Blind}{CapsLock}", [Entry(), 500, 500], [Entry(), 50050, 0],
		(World, At) => Sends(World, At), "the shortest tap")
	Check("", 201, [Map("tap_action", "paste_plain", Second, "escape"), 500, 0],
		[Map("tap_action", "paste", "hold_modifier", "_plain", Second, "escape"), 500, 0], Waits, "a hold given to the key")
	Check("{LCtrl Down}", "layer", [Entry("hold_modifier", "ctrl"), 500, 50], [Entry("hold_modifier", "", "hold_layer", "ctrl"), 500, 50],
		Holds, "the hold made a layer")
	Check(Ctrl . " {Escape}", Ctrl . " {Blind}{CapsLock} {Blind}{CapsLock}",
		[Entry(), 0, 0], [Entry(Second, "", Third, "escape"), 0, 0],
		(World, At) => _THTD_Press(World, ["down", At, "caps_lock"], ["up", At + 60, "caps_lock"],
			["down", At + 120, "caps_lock"], ["up", At + 180, "caps_lock"], ["tick", At + 900]), "the double tap made a triple one")
}
Test("tap dance: the next press follows a setting that changed (tap-dance-rebuild)", _THTD_EveryEditIsSeen)





; ============================================
; ============================================
; ======= 2/ A press is ended as begun =======
; ============================================
; ============================================

_THTD_AnEditUnderTheFinger() {
	Body(World) {
		global TapHold
		Edited := Map("hold_modifier", "ctrl", _THTD_TapField(2), "enter")
		AssertEqual("", _THTD_Press(World, ["down", 0, "left_shift"]), "Windows got the Shift")
		TapHold["keys"]["left_shift"] := Edited
		AssertTrue(TapDanceKeyEligible("left_shift", true), "its release passes too, or Shift stays down")
		AssertFalse(TapDanceKeyEligible("left_shift"), "and no other hotkey takes it")
		AssertEqual("", _THTD_Press(World, ["down", 30, "left_shift"], ["up", 60, "left_shift"]))
		AssertFalse(TapDanceKeyEligible("left_shift", true), "the next press follows the new hold")
		AssertTrue(TapDanceKeyEligible("left_shift"))
		AssertEqual("{LCtrl Down}", _THTD_Press(World, ["tick", 261], ["down", 1000, "left_shift"]), "a Shift that holds Ctrl")
		TapHold["keys"].Delete("left_shift")
		AssertEqual("{LCtrl Up}", _THTD_Press(World, ["other", 1100], ["up", 1200, "left_shift"]), "a key switched off lets go of Ctrl")
	}
	_THTD_Live(Map("left_shift", Map("hold_modifier", "shift", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a setting changed under the finger waits for the release (tap-dance-rebuild)", _THTD_AnEditUnderTheFinger)

; The settings unchanged, the count goes on from one press to the next.
_THTD_SameSettingsSameDance() {
	Body(World) {
		global TapHold
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		TapHold["keys"]["caps_lock"] := TapHold["keys"]["caps_lock"].Clone()
		AssertEqual("{Escape}", _THTD_Press(World, ["down", 120, "caps_lock"], ["up", 180, "caps_lock"]))
	}
	_THTD_Live(Map("caps_lock", Map(_THTD_TapField(2), "escape")), Body)
}
Test("tap dance: settings written again unchanged do not break a double tap (tap-dance-rebuild)", _THTD_SameSettingsSameDance)





; ===================================
; ===================================
; ======= 3/ Which press taps =======
; ===================================
; ===================================

; [settings, key, press alone ms, shortest tap ms, press ms, what it sends].
_THTD_LoneAndBrushedPresses() {
	Ctrl := "{LCtrl Down} {LCtrl Up}", Shift := "{LShift Down} {LShift Up}"
	Rows := [
		[Map("hold_modifier", "ctrl"), "caps_lock", 500, 50, 49, Ctrl, "a brush of a key held as Ctrl"],
		[Map("hold_modifier", "ctrl"), "caps_lock", 500, 50, 50, Ctrl . " {Blind}{CapsLock}", "the shortest tap"],
		[Map("hold_modifier", "ctrl"), "caps_lock", 500, 50, 500, Ctrl . " {Blind}{CapsLock}", "a press alone, past the delay"],
		[Map("hold_modifier", "ctrl"), "caps_lock", 500, 50, 501, Ctrl, "a press alone, past its window"],
		[Map("hold_layer", "nav"), "caps_lock", 500, 50, 20, "{Blind}{CapsLock}", "a layer key is never brushed"],
		[Map("hold_layer", "nav"), "caps_lock", 500, 50, 400, "", "nor tapped past the delay"],
		[Map("hold_modifier", "shift"), "space", 500, 50, 20, "{Blind}{Space}", "a typing key is never brushed"],
		[Map("hold_modifier", "shift"), "space", 0, 0, 0, "{Blind}{Space}", "even let go in the same millisecond"],
		[Map("hold_modifier", "shift"), "space", 500, 50, 400, Shift, "nor tapped past the delay"],
		[Map(), "caps_lock", 500, 50, 20, "{Blind}{CapsLock}", "a key that holds nothing is never brushed"]]
	for Row in Rows {
		Entry := Row[1], KeyId := Row[2], Press := Row[5]
		Entry[_THTD_TapField(2)] := "escape"
		Read(World, At) {
			Text := _THTD_Press(World, ["down", At, KeyId])
			Late := Press > 200 ? _THTD_Press(World, ["tick", At + 201]) : ""
			return Trim(RegExReplace(Text . " " . Late . " " . _THTD_Press(World, ["up", At + Press, KeyId], ["tick", At + 5000]), " +", " "))
		}
		Settings := [Entry, Row[3], Row[4]]
		AssertEqual(Row[6], _THTD_AcrossAnEdit(KeyId, Settings, Settings, Read)[2], Row[7])
	}
}
Test("tap dance: a brush and a long press alone, for each kind of hold (tap-dance-lone)", _THTD_LoneAndBrushedPresses)

; The delay is told in seconds and runs in milliseconds, whatever its length.
_THTD_LongDelays() {
	for Row in [[0.001, 2], [0.3, 301], [2.0, 2001], [5, 5001]] {
		Seconds := Row[1], Wait := Row[2]
		Body(World) {
			_THTD_Press(World, ["down", 0, "space"])
			AssertEqual(Wait, _THTD_WaitMs(), Seconds . " s: the wait for the hold")
			AssertEqual("", _THTD_Press(World, ["tick", Wait - 1]))
			AssertEqual("{LShift Down}", _THTD_Press(World, ["tick", Wait]))
			AssertEqual("", _THTD_WaitMs(), "nothing left to wait for")
			AssertEqual("{LShift Up}", _THTD_Press(World, ["up", Wait, "space"]), "the hold only, no tap")
		}
		_THTD_Live(Map("space", Map("hold_modifier", "shift", _THTD_TapField(2), "escape")), Body, Seconds)
	}
}
Test("tap dance: the hold comes one ms after the delay, short or long (tap-dance-delay)", _THTD_LongDelays)
