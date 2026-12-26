; tests/unit/keyboard/engine/tap_hold/test_key_left_ctrl.ahk

; ==============================================================================
; MODULE: Left Ctrl As A Tap-Hold Key
; DESCRIPTION:
; Presses Left Ctrl under every kind of setting and reads what it does: the key
; stays a Ctrl whatever its tap, the tap fires once and only for a short press on
; its own (never beside Caps Lock or Left Alt), and each press first forgets the
; mark an unfinished AltGr press left, then is recorded once released.
; Setups and traces: fixtures/keyboard/key_file_world.ahk and
; key_world_left_ctrl.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLC_Expect(Cases) => KeyFileExpect("_LCtrlDispatch", Cases, "key_world_left_ctrl.ahk")

_KLC_Taps() => _KLC_Expect([
	["nothing configured", "", "SC01D", "native"],
	["a tap", "tap.left_ctrl=enter;ms.left_ctrl=3500", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,3500) record tap(left_ctrl) action:enter"],
	["under a held Shift", "tap.left_ctrl=enter", "+SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record tap(left_ctrl) action:enter"],
	["at the longest tap", "tap.left_ctrl=enter;ms.left_ctrl=3500;elapsed=3500", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,3500) record tap(left_ctrl) action:enter"],
	["just too long", "tap.left_ctrl=enter;ms.left_ctrl=3500;elapsed=3501", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,3500) record"],
	["still held", "tap.left_ctrl=enter;timeout=SC01D", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["at the shortest tap", "tap.left_ctrl=enter;elapsed=40", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record tap(left_ctrl) action:enter"],
	["brushed in a roll", "tap.left_ctrl=enter;elapsed=39", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["another key in between", "tap.left_ctrl=enter;prior=0", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["under a held Caps Lock", "tap.left_ctrl=enter;down=SC03A", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["under a held Left Alt", "tap.left_ctrl=enter;down=SC038", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["pressed under its shortcut partner", "tap.left_ctrl=enter;partner=left_ctrl", "SC01D", "~ forget_altgr(left_ctrl) wait(SC01D,200) record"],
	["the layer is on", "tap.left_ctrl=enter;on=layer", "SC01D", "native"],
	["held as a layer, which no picker offers", "tap.left_ctrl=enter;layer.left_ctrl=nav", "SC01D", "native"]
])
Test("left ctrl key: a short press on its own taps, and the key stays a Ctrl (keyboard-windows)", _KLC_Taps)

_KLC_Holds() => _KLC_Expect([
	["held as Ctrl, the key itself is the hold", "mod.left_ctrl=ctrl;ms.left_ctrl=350;tap=0", "SC01D", "~ forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LCtrl,350,through) record"],
	["tapped under Ctrl", "tap.left_ctrl=enter;mod.left_ctrl=ctrl", "SC01D", "~ forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LCtrl,200,through) record tap(left_ctrl) action:enter"],
	["held as Shift, the owner presses it", "tap.left_ctrl=enter;mod.left_ctrl=shift;tap=0", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["tapped under Shift", "tap.left_ctrl=enter;mod.left_ctrl=shift", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record tap(left_ctrl) action:enter"],
	["at the shortest tap", "tap.left_ctrl=enter;mod.left_ctrl=shift;elapsed=40", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record tap(left_ctrl) action:enter"],
	["brushed in a roll", "tap.left_ctrl=enter;mod.left_ctrl=shift;elapsed=39", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["another key in between", "tap.left_ctrl=enter;mod.left_ctrl=shift;prior=0", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["under a held Caps Lock", "tap.left_ctrl=enter;mod.left_ctrl=shift;down=SC03A", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["under a held Left Alt", "tap.left_ctrl=enter;mod.left_ctrl=shift;down=SC038", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["pressed under its shortcut partner", "tap.left_ctrl=enter;mod.left_ctrl=shift;partner=left_ctrl", "SC01D", "forget_altgr(left_ctrl) hold(left_ctrl,SC01D,LShift,200) record"],
	["held as Ctrl with the layer on", "mod.left_ctrl=ctrl;on=layer", "SC01D", "native"],
	["held as Shift with the layer on", "mod.left_ctrl=shift;on=layer", "SC01D", "native"]
])
Test("left ctrl key: a hold owns its modifier and a short press taps (keyboard-windows)", _KLC_Holds)

_KLC_Repeat() => _KLC_Expect([
	["a repeat of its own press", "tap.left_ctrl=enter;on=layer;owned=left_ctrl", "SC01D", "nothing"],
	["a repeat of another key's press", "tap.left_ctrl=enter;on=layer;owned=left_shift", "SC01D", "native"]
])
Test("left ctrl key: its own repeat is swallowed while its press is owned (keyboard-windows)", _KLC_Repeat)

_KLC_DebugLog() => _KLC_Expect([
	["a tap", "tap.left_ctrl=enter;on=debug", "SC01D",
		"~ forget_altgr(left_ctrl) wait(SC01D,200) record"
		. " debug[LCtrl release candidate: released=1, elapsed_ms=100, guard_ms=200.0, prior=, caps_up=1, alt_up=1, tap=1.]"
		. " debug[LCtrl dispatch wrapper entered.] tap(left_ctrl) action:enter"],
	["a press too long", "tap.left_ctrl=enter;on=debug;timeout=SC01D", "SC01D",
		"~ forget_altgr(left_ctrl) wait(SC01D,200) record"
		. " debug[LCtrl release candidate: released=0, elapsed_ms=100, guard_ms=200.0, prior=, caps_up=1, alt_up=1, tap=0.]"
		. " debug[LCtrl tap dispatch blocked after release on ''.]"]
])
Test("left ctrl key: the debug log tells a tap from a refused one (keyboard-windows)", _KLC_DebugLog)
