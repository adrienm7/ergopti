; tests/unit/keyboard/engine/tap_hold/test_key_rshift.ahk

; ==============================================================================
; MODULE: Right Shift As A Tap-Hold Key
; DESCRIPTION:
; Presses Right Shift under every kind of setting and reads what it does: the
; key stays a Shift whatever its tap, the tap fires once and only for a short
; press on its own, and a hold modifier is owned from key-down.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KRS_Taps() => KeyFileExpect("_RShiftDispatch", [
	["nothing configured", "", "SC036", "native"],
	["a tap", "tap.right_shift=enter;ms.right_shift=3500", "SC036", "~ wait(SC036,3500) tap(right_shift) action:enter"],
	["under a held Ctrl", "tap.right_shift=enter", "^SC036", "~ wait(SC036,200) tap(right_shift) action:enter"],
	["at the longest tap", "tap.right_shift=enter;elapsed=200", "SC036", "~ wait(SC036,200) tap(right_shift) action:enter"],
	["just too long", "tap.right_shift=enter;elapsed=201", "SC036", "~ wait(SC036,200)"],
	["still held", "tap.right_shift=enter;timeout=SC036", "SC036", "~ wait(SC036,200)"],
	["at the shortest tap", "tap.right_shift=enter;elapsed=40", "SC036", "~ wait(SC036,200) tap(right_shift) action:enter"],
	["brushed in a roll", "tap.right_shift=enter;elapsed=39", "SC036", "~ wait(SC036,200)"],
	["another key in between", "tap.right_shift=enter;prior=0", "SC036", "~ wait(SC036,200)"],
	["pressed under its shortcut partner", "tap.right_shift=enter;partner=right_shift", "SC036", "~ wait(SC036,200)"],
	["the layer is on", "tap.right_shift=enter;on=layer", "SC036", "native"],
	["held as a layer, which no picker offers", "tap.right_shift=enter;layer.right_shift=nav", "SC036", "native"]
])
Test("right shift key: a short press on its own taps, and the key stays a Shift (keyboard-windows)", _KRS_Taps)

_KRS_Holds() => KeyFileExpect("_RShiftDispatch", [
	["held as Shift, the key itself is the hold", "mod.right_shift=shift;ms.right_shift=350;tap=0", "SC036", "~ hold(right_shift,SC036,RShift,350,through)"],
	["tapped under Shift", "tap.right_shift=enter;mod.right_shift=shift", "SC036", "~ hold(right_shift,SC036,RShift,200,through) tap(right_shift) action:enter"],
	["held as Ctrl, the owner presses it", "tap.right_shift=enter;mod.right_shift=ctrl;tap=0", "SC036", "hold(right_shift,SC036,LCtrl,200)"],
	["tapped under Ctrl", "tap.right_shift=enter;mod.right_shift=ctrl", "SC036", "hold(right_shift,SC036,LCtrl,200) tap(right_shift) action:enter"],
	["at the shortest tap", "tap.right_shift=enter;mod.right_shift=ctrl;elapsed=40", "SC036", "hold(right_shift,SC036,LCtrl,200) tap(right_shift) action:enter"],
	["brushed in a roll", "tap.right_shift=enter;mod.right_shift=ctrl;elapsed=39", "SC036", "hold(right_shift,SC036,LCtrl,200)"],
	["another key in between", "tap.right_shift=enter;mod.right_shift=ctrl;prior=0", "SC036", "hold(right_shift,SC036,LCtrl,200)"],
	["pressed under its shortcut partner", "tap.right_shift=enter;mod.right_shift=ctrl;partner=right_shift", "SC036", "hold(right_shift,SC036,LCtrl,200)"],
	["held as Shift with the layer on", "mod.right_shift=shift;on=layer", "SC036", "native"],
	["held as Ctrl with the layer on", "mod.right_shift=ctrl;on=layer", "SC036", "native"]
])
Test("right shift key: a hold owns its modifier and a short press taps (keyboard-windows)", _KRS_Holds)

_KRS_Repeat() => KeyFileExpect("_RShiftDispatch", [
	["a repeat of its own press", "tap.right_shift=enter;on=layer;owned=right_shift", "SC036", "nothing"],
	["a repeat of another key's press", "tap.right_shift=enter;on=layer;owned=left_shift", "SC036", "native"]
])
Test("right shift key: its own repeat is swallowed while its press is owned (keyboard-windows)", _KRS_Repeat)
