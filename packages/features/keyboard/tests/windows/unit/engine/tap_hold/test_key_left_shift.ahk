; tests/unit/keyboard/engine/tap_hold/test_key_left_shift.ahk

; ==============================================================================
; MODULE: Left Shift As A Tap-Hold Key
; DESCRIPTION:
; Presses Left Shift under every kind of setting and reads what it does: the key
; stays a Shift whatever its tap, the tap fires once and only for a short press
; on its own, and a hold modifier is owned from key-down.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLS_Taps() => KeyFileExpect("_LShiftDispatch", [
	["nothing configured", "", "SC02A", "native"],
	["a tap", "tap.left_shift=enter;ms.left_shift=3500", "SC02A", "~ wait(SC02A,3500) tap(left_shift) action:enter"],
	["under a held Ctrl", "tap.left_shift=enter", "^SC02A", "~ wait(SC02A,200) tap(left_shift) action:enter"],
	["at the longest tap", "tap.left_shift=enter;ms.left_shift=3500;elapsed=3500", "SC02A", "~ wait(SC02A,3500) tap(left_shift) action:enter"],
	["just too long", "tap.left_shift=enter;ms.left_shift=3500;elapsed=3501", "SC02A", "~ wait(SC02A,3500)"],
	["still held", "tap.left_shift=enter;timeout=SC02A", "SC02A", "~ wait(SC02A,200)"],
	["at the shortest tap", "tap.left_shift=enter;elapsed=40", "SC02A", "~ wait(SC02A,200) tap(left_shift) action:enter"],
	["brushed in a roll", "tap.left_shift=enter;elapsed=39", "SC02A", "~ wait(SC02A,200)"],
	["another key in between", "tap.left_shift=enter;prior=0", "SC02A", "~ wait(SC02A,200)"],
	["pressed under its shortcut partner", "tap.left_shift=enter;partner=left_shift", "SC02A", "~ wait(SC02A,200)"],
	["the layer is on", "tap.left_shift=enter;on=layer", "SC02A", "native"],
	["held as a layer, which no picker offers", "tap.left_shift=enter;layer.left_shift=nav", "SC02A", "native"]
])
Test("left shift key: a short press on its own taps, and the key stays a Shift (keyboard-windows)", _KLS_Taps)

_KLS_Holds() => KeyFileExpect("_LShiftDispatch", [
	["held as Shift, the key itself is the hold", "mod.left_shift=shift;ms.left_shift=350;tap=0", "SC02A", "~ hold(left_shift,SC02A,LShift,350,through)"],
	["tapped under Shift", "tap.left_shift=enter;mod.left_shift=shift", "SC02A", "~ hold(left_shift,SC02A,LShift,200,through) tap(left_shift) action:enter"],
	["held as Ctrl, the owner presses it", "tap.left_shift=enter;mod.left_shift=ctrl;tap=0", "SC02A", "hold(left_shift,SC02A,LCtrl,200)"],
	["tapped under Ctrl", "tap.left_shift=enter;mod.left_shift=ctrl", "SC02A", "hold(left_shift,SC02A,LCtrl,200) tap(left_shift) action:enter"],
	["at the shortest tap", "tap.left_shift=enter;mod.left_shift=ctrl;elapsed=40", "SC02A", "hold(left_shift,SC02A,LCtrl,200) tap(left_shift) action:enter"],
	["brushed in a roll", "tap.left_shift=enter;mod.left_shift=ctrl;elapsed=39", "SC02A", "hold(left_shift,SC02A,LCtrl,200)"],
	["another key in between", "tap.left_shift=enter;mod.left_shift=ctrl;prior=0", "SC02A", "hold(left_shift,SC02A,LCtrl,200)"],
	["pressed under its shortcut partner", "tap.left_shift=enter;mod.left_shift=ctrl;partner=left_shift", "SC02A", "hold(left_shift,SC02A,LCtrl,200)"],
	["held as Shift with the layer on", "mod.left_shift=shift;on=layer", "SC02A", "native"],
	["held as Ctrl with the layer on", "mod.left_shift=ctrl;on=layer", "SC02A", "native"]
])
Test("left shift key: a hold owns its modifier and a short press taps (keyboard-windows)", _KLS_Holds)

_KLS_Repeat() => KeyFileExpect("_LShiftDispatch", [
	["a repeat of its own press", "tap.left_shift=enter;on=layer;owned=left_shift", "SC02A", "nothing"],
	["a repeat of another key's press", "tap.left_shift=enter;on=layer;owned=left_ctrl", "SC02A", "native"]
])
Test("left shift key: its own repeat is swallowed while its press is owned (keyboard-windows)", _KLS_Repeat)

_KLS_DebugLog() => KeyFileExpect("_LShiftDispatch", [
	["a tap", "tap.left_shift=enter;on=debug", "SC02A",
		"~ wait(SC02A,200) debug[LShift release candidate: released=1, elapsed_ms=100, guard_ms=200.0, prior=, tap=1.]"
		. " debug[LShift dispatch wrapper entered.] tap(left_shift) action:enter"],
	["a press too long", "tap.left_shift=enter;on=debug;timeout=SC02A", "SC02A",
		"~ wait(SC02A,200) debug[LShift release candidate: released=0, elapsed_ms=100, guard_ms=200.0, prior=, tap=0.]"
		. " debug[LShift tap dispatch blocked after release on ''.]"]
])
Test("left shift key: the debug log tells a tap from a refused one (keyboard-windows)", _KLS_DebugLog)
