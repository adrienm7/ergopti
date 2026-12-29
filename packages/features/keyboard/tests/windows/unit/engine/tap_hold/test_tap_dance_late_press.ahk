; tests/unit/keyboard/engine/tap_hold/test_tap_dance_late_press.ahk

; ==============================================================================
; MODULE: A press that overtakes the tap dance's timer
; DESCRIPTION:
; A busy driver can hear a key again after its wait has ended and before the
; timer ran (tap_hold/engine/tap_dance.ahk). The tap still waiting is typed then,
; and the new press must hold its modifier from its key-down as any other does:
; the tap once let go of it, and a Ctrl+click made at once was a plain click.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The test =======
; ===========================
; ===========================

_THTD_LatePressKeepsItsHold() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		AssertEqual("{Enter} {LCtrl Down}", _THTD_Press(World, ["down", 400, "caps_lock"]), "the tap that waited, then Ctrl")
		AssertEqual("LCtrl", _THTD_Names(TapDanceHeldKeys("caps_lock")), "Ctrl is held at once")
		AssertFalse(TapDanceHoldsKeysBack(), "so a key struck now is Ctrl+key")
		AssertEqual("{LCtrl Up}", _THTD_Press(World, ["other", 430], ["up", 500, "caps_lock"]))
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: a press heard before the late timer holds its modifier (tap-dance-late)", _THTD_LatePressKeepsItsHold)
