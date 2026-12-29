; tests/unit/keyboard/engine/tap_hold/test_tap_dance_first_press.ahk

; ==============================================================================
; MODULE: The first key struck after the driver starts
; DESCRIPTION:
; A tap dance (tap_hold/engine/tap_dance.ahk) keeps one state from the start of
; the driver on. A child script (fixtures/platform_child_tap_dance.ahk) starts
; with that state untouched and strikes one key, as nothing in this process can.
; ==============================================================================

#Requires AutoHotkey v2.0

_THTD_FirstTapOfTheDriver() {
	PlatformChildExpect("tap_dance.ahk", "first_tap", "press LCtrl", "wait 201", "release LCtrl", "wait 201", "tap enter")
}
Test("tap dance: the first key tapped after the start holds, waits and taps (tap-dance-start)", _THTD_FirstTapOfTheDriver)

_THTD_FirstOtherKeyOfTheDriver() {
	PlatformChildExpect("tap_dance.ahk", "other_key", "waits 0", "held 0", "taken 1")
}
Test("tap dance: a key struck before any dance goes straight through (tap-dance-start)", _THTD_FirstOtherKeyOfTheDriver)
