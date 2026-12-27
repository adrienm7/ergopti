; tests/unit/gestures/adapters/test_touchpad_exact_travel.ahk

; ==============================================================================
; MODULE: Precision Touchpad Exact Travel
; DESCRIPTION:
; A swipe of a round distance travels exactly that distance: the step it earns
; must not be lost to a rounding the centroid picked up on the way.
; ==============================================================================

#Requires AutoHotkey v2.0

; One frame of three fingers down, side by side at X and Y.
_TXT_Frame(X, Y) => [{id: 1, x: X, y: Y, tip: true}, {id: 2, x: X, y: Y, tip: true},
	{id: 3, x: X, y: Y, tip: true}]

_TXT_RoundSwipe() {
	Travel := TouchpadLiveTravel(1)
	Travel.Feed(_TXT_Frame(1000, 500))
	Travel.Feed(_TXT_Frame(1100, 600))
	Live := Travel.Live()
	AssertTrue(IsObject(Live), "three fingers are moving")
	AssertTrue(Live.dx = 100, "100 units across are 100 units, not " . Live.dx)
	AssertTrue(Live.dy = 100, "100 units down are 100 units, not " . Live.dy)
}
Test("touchpad hid: a round swipe travels exactly its distance (raw-touchpad)", _TXT_RoundSwipe)
