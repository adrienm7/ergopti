; tests/unit/keyboard/engine/tap_hold/test_key_rctrl.ahk

; ==============================================================================
; MODULE: Right Ctrl As A Tap-Hold Key
; DESCRIPTION:
; Presses Right Ctrl under every kind of setting and reads what it does: the taps
; with mechanics of their own (Backspace that repeats, Tab, one-shot Shift), its
; hold modifier or layer, and nothing more once the driver is paused or cleaned up.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KRC_Taps() => KeyFileExpect("_RCtrlDispatch", [
	["nothing configured", "", "SC11D", "native"],
	["an action, at once", "tap.right_ctrl=enter", "SC11D", "tap(right_ctrl) action:enter"],
	["an action under a held Shift", "tap.right_ctrl=enter", "+SC11D", "tap(right_ctrl) action:enter"],
	["the layer is on", "tap.right_ctrl=enter;on=layer", "SC11D", "native"],
	["a repeat of its own press", "tap.right_ctrl=enter;on=layer;owned=right_ctrl", "SC11D", "nothing"],
	["a repeat of another key's press", "tap.right_ctrl=enter;on=layer;owned=left_ctrl", "SC11D", "native"],
	["Backspace has its own mechanics", "tap.right_ctrl=backspace", "ASK", "special"],
	["Tab has its own mechanics", "tap.right_ctrl=tab", "ASK", "special"],
	["one-shot Shift has its own mechanics", "tap.right_ctrl=one_shot_shift", "ASK", "special"],
	["any other action has none", "tap.right_ctrl=enter", "ASK", "generic"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: a tap does what is configured, at once without a hold (keyboard-windows)", _KRC_Taps)

_KRC_Backspace() => KeyFileExpect("_RCtrlDispatch", [
	["a short press", "tap.right_ctrl=backspace", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["held, it repeats until the release", "tap.right_ctrl=backspace;down=SC11D:2", "SC11D", "tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30) tapkey(BackSpace) sleep(30)"],
	["under Shift, Delete", "tap.right_ctrl=backspace;down=LShift", "SC11D", "press(Delete)"],
	["under a one-shot Shift on Left Alt, the next character goes", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038", "SC11D", "one_shot_off press(Right) press(BackSpace)"],
	["the one-shot Shift is up", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["Left Alt held is a plain Alt", "tap.right_ctrl=backspace;down=SC038", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["the layer is on", "tap.right_ctrl=backspace;on=layer", "SC11D", "native"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: Backspace repeats while held and minds the held Shift (keyboard-windows)", _KRC_Backspace)

; « press SC000 » is planned on a read of the key that must not happen: that press,
; which no hotkey takes, would leave « native » in the trace.
_KRC_Stops() => KeyFileExpect("_RCtrlDispatch", [
	["paused at is_down(LShift)", "tap.right_ctrl=backspace;down=LShift;at=is_down(LShift)#1>suspend", "SC11D", "nothing"],
	["cleaned up at is_down(LShift)", "tap.right_ctrl=backspace;down=LShift;at=is_down(LShift)#1>retire", "SC11D", "nothing"],
	["paused at is_down(SC038)", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=is_down(SC038)#1>suspend", "SC11D", "nothing"],
	["cleaned up at is_down(SC038)", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=is_down(SC038)#1>retire", "SC11D", "nothing"],
	["paused at one_shot_off", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=one_shot_off#1>suspend", "SC11D", "one_shot_off"],
	["cleaned up at one_shot_off", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=one_shot_off#1>retire", "SC11D", "one_shot_off"],
	["paused at press(Right)", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=press(Right)#1>suspend", "SC11D", "one_shot_off press(Right)"],
	["cleaned up at press(Right)", "tap.right_ctrl=backspace;tap.left_alt=one_shot_shift;down=SC038;at=press(Right)#1>retire", "SC11D", "one_shot_off press(Right)"],
	["paused at is_down(LShift)", "tap.right_ctrl=backspace;at=is_down(LShift)#1>suspend", "SC11D", "nothing"],
	["cleaned up at is_down(LShift)", "tap.right_ctrl=backspace;at=is_down(LShift)#1>retire", "SC11D", "nothing"],
	["paused at is_down(SC11D)", "tap.right_ctrl=backspace;down=SC11D;at=is_down(SC11D)#1>suspend", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["cleaned up at is_down(SC11D)", "tap.right_ctrl=backspace;down=SC11D;at=is_down(SC11D)#1>retire", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["paused in the repeat, at sleep 400: the key is read no more", "tap.right_ctrl=backspace;down=SC11D;at=sleep(400)#1>suspend;at=is_down(SC11D)#1>press SC000", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["cleaned up in the repeat, at sleep 400: the key is read no more", "tap.right_ctrl=backspace;down=SC11D;at=sleep(400)#1>retire;at=is_down(SC11D)#1>press SC000", "SC11D", "tapkey(BackSpace) sleep(400)"],
	["paused in the repeat, at sleep 30: the key is read no more", "tap.right_ctrl=backspace;down=SC11D;at=sleep(30)#1>suspend;at=is_down(SC11D)#2>press SC000", "SC11D", "tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30)"],
	["cleaned up in the repeat, at sleep 30: the key is read no more", "tap.right_ctrl=backspace;down=SC11D;at=sleep(30)#1>retire;at=is_down(SC11D)#2>press SC000", "SC11D", "tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30)"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: a pause or a cleanup ends the repeated Backspace (keyboard-windows)", _KRC_Stops)

_KRC_Special() => KeyFileExpect("_RCtrlDispatch", [
	["Tab", "tap.right_ctrl=tab;ms.right_ctrl=350", "SC11D", "~ wait(RControl,350) lift(RCtrl) tap(right_ctrl) tapkey(Tab)"],
	["Tab under Shift", "tap.right_ctrl=tab", "+SC11D", "~ wait(RControl,200) lift(RCtrl) tap(right_ctrl) tapkey(Tab)"],
	["Tab, still held", "tap.right_ctrl=tab;timeout=RControl", "SC11D", "~ wait(RControl,200)"],
	["Tab, another key in between", "tap.right_ctrl=tab;prior=0", "SC11D", "~ wait(RControl,200)"],
	["Tab, Ctrl cannot be lifted", "tap.right_ctrl=tab;deny=lift", "SC11D", "~ wait(RControl,200) lift(RCtrl)"],
	["Tab with the layer on", "tap.right_ctrl=tab;on=layer", "SC11D", "native"],
	["one-shot Shift", "tap.right_ctrl=one_shot_shift;ms.right_ctrl=350", "SC11D", "wait(SC11D,350) tap(right_ctrl) one_shot"],
	["one-shot Shift, cleaned up before its tap", "tap.right_ctrl=one_shot_shift;at=tap(right_ctrl)#1>retire", "SC11D", "wait(SC11D,200) tap(right_ctrl) untapped"],
	["one-shot Shift held is a Shift until the release", "tap.right_ctrl=one_shot_shift;timeout=SC11D", "SC11D", "wait(SC11D,200) down(LShift) wait(SC11D,9000) up(LShift)"],
	["one-shot Shift held, Shift cannot be pressed", "tap.right_ctrl=one_shot_shift;timeout=SC11D;deny=down", "SC11D", "wait(SC11D,200) down(LShift)"],
	["one-shot Shift with the layer on", "tap.right_ctrl=one_shot_shift;on=layer", "SC11D", "native"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: Tab and one-shot Shift wait for the release (keyboard-windows)", _KRC_Special)

_KRC_Holds() => KeyFileExpect("_RCtrlDispatch", [
	["held as Ctrl, the key itself is the hold", "mod.right_ctrl=ctrl;ms.right_ctrl=350;tap=0", "SC11D", "~ hold(right_ctrl,SC11D,RCtrl,350,through)"],
	["tapped under Ctrl", "tap.right_ctrl=enter;mod.right_ctrl=ctrl", "SC11D", "~ hold(right_ctrl,SC11D,RCtrl,200,through) tap(right_ctrl) action:enter"],
	["held as Shift, the owner presses it", "mod.right_ctrl=shift;tap=0", "SC11D", "hold(right_ctrl,SC11D,LShift,200)"],
	["tapped under Shift", "tap.right_ctrl=enter;mod.right_ctrl=shift", "SC11D", "hold(right_ctrl,SC11D,LShift,200) tap(right_ctrl) action:enter"],
	["Tab tapped under Shift", "tap.right_ctrl=tab;mod.right_ctrl=shift", "SC11D", "hold(right_ctrl,SC11D,LShift,200) tap(right_ctrl) tapkey(Tab)"],
	["one-shot Shift tapped under Shift", "tap.right_ctrl=one_shot_shift;mod.right_ctrl=shift", "SC11D", "hold(right_ctrl,SC11D,LShift,200) tap(right_ctrl) one_shot"],
	["Backspace tapped under Shift", "tap.right_ctrl=backspace;mod.right_ctrl=shift", "SC11D", "hold(right_ctrl,SC11D,LShift,200) tap(right_ctrl) tapkey(BackSpace)"],
	["held as Ctrl with the layer on", "mod.right_ctrl=ctrl;on=layer", "SC11D", "native"],
	["held as Shift with the layer on", "mod.right_ctrl=shift;on=layer", "SC11D", "native"],
	["held as the layer", "layer.right_ctrl=nav;ms.right_ctrl=350;tap=0", "SC11D", "layer(right_ctrl,SC11D,350)"],
	["tapped under the layer", "tap.right_ctrl=enter;layer.right_ctrl=nav", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) action:enter"],
	["Tab tapped under the layer", "tap.right_ctrl=tab;layer.right_ctrl=nav", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) tapkey(Tab)"],
	["one-shot Shift tapped under the layer", "tap.right_ctrl=one_shot_shift;layer.right_ctrl=nav", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot"],
	["another key under the layer", "tap.right_ctrl=enter;layer.right_ctrl=nav;prior=0", "SC11D", "layer(right_ctrl,SC11D,200)"],
	["the layer already on", "tap.right_ctrl=enter;layer.right_ctrl=nav;on=layer", "SC11D", "native"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: a hold owns its modifier or its layer, and a short press taps (keyboard-windows)", _KRC_Holds)

_KRC_OwnedBackspace() => KeyFileExpect("_RCtrlDispatch", [
	["alone", "tap.right_ctrl=backspace;layer.right_ctrl=nav", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) tapkey(BackSpace)"],
	["under Shift, Delete", "tap.right_ctrl=backspace;layer.right_ctrl=nav;down=LShift", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) press(Delete)"],
	["under a one-shot Shift on Left Alt, the next character goes", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot_off press(Right) press(BackSpace)"],
	["the one-shot Shift is up", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) tapkey(BackSpace)"],
	["Left Alt held is a plain Alt", "tap.right_ctrl=backspace;layer.right_ctrl=nav;down=SC038", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) tapkey(BackSpace)"],
	["paused at is_down(LShift)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;down=LShift;at=is_down(LShift)#1>suspend", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"],
	["cleaned up at is_down(LShift)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;down=LShift;at=is_down(LShift)#1>retire", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"],
	["paused at is_down(SC038)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=is_down(SC038)#1>suspend", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"],
	["cleaned up at is_down(SC038)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=is_down(SC038)#1>retire", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"],
	["paused at one_shot_off", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=one_shot_off#1>suspend", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot_off"],
	["cleaned up at one_shot_off", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=one_shot_off#1>retire", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot_off"],
	["paused at press(Right)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=press(Right)#1>suspend", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot_off press(Right)"],
	["cleaned up at press(Right)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;tap.left_alt=one_shot_shift;down=SC038;at=press(Right)#1>retire", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl) one_shot_off press(Right)"],
	["paused at is_down(LShift)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;at=is_down(LShift)#1>suspend", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"],
	["cleaned up at is_down(LShift)", "tap.right_ctrl=backspace;layer.right_ctrl=nav;at=is_down(LShift)#1>retire", "SC11D", "layer(right_ctrl,SC11D,200) tap(right_ctrl)"]
], "key_world_right_ctrl.ahk")
Test("right ctrl key: Backspace tapped under a hold minds the held Shift and the pause (keyboard-windows)", _KRC_OwnedBackspace)
