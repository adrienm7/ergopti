; tests/unit/keyboard/engine/tap_hold/test_key_lalt.ahk

; ==============================================================================
; MODULE: Left Alt As A Tap-Hold Key
; DESCRIPTION:
; Presses Left Alt under every kind of setting and reads what it does: the taps
; with mechanics of their own (one-shot Shift, Alt+Tab, Backspace that repeats),
; its hold modifier or layer, and nothing left held or sent once the driver is
; paused or cleaned up.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLA_Taps() => KeyFileExpect("_LAltDispatch", [
	["nothing configured", "", "SC038", "native"],
	["an action, at once", "tap.left_alt=enter", "SC038", "tap(left_alt) action:enter"],
	["an action under a held Ctrl", "tap.left_alt=enter", "^SC038", "tap(left_alt) action:enter"],
	["Tab, at once", "tap.left_alt=tab", "SC038", "tap(left_alt) action:tab"],
	["the layer is on", "tap.left_alt=enter;on=layer", "SC038", "native"],
	["Tab under a one-shot Shift on Right Ctrl", "tap.left_alt=tab;tap.right_ctrl=one_shot_shift", "SC11D & SC038", "one_shot_off press(Tab,Shift)"],
	["Tab under any other Right Ctrl", "tap.left_alt=tab;tap.right_ctrl=enter", "SC11D & SC038", "native"],
	["a repeat of its own press", "tap.left_alt=enter;on=layer;owned=left_alt", "SC038", "nothing"],
	["a repeat of another key's press", "tap.left_alt=enter;on=layer;owned=alt_gr", "SC038", "native"],
	["one-shot Shift has its own mechanics", "tap.left_alt=one_shot_shift", "ASK", "special"],
	["Alt+Tab has its own mechanics", "tap.left_alt=alt_tab_monitor", "ASK", "special"],
	["Backspace has its own mechanics", "tap.left_alt=backspace", "ASK", "special"],
	["Tab over a layer has its own mechanics", "tap.left_alt=tab;layer.left_alt=nav", "ASK", "special"],
	["Tab alone has none", "tap.left_alt=tab", "ASK", "generic"],
	["another action over a layer has none", "tap.left_alt=enter;layer.left_alt=nav", "ASK", "generic"]
], "key_world_left_alt.ahk")
Test("left alt key: a tap does what is configured, at once without a hold (keyboard-windows)", _KLA_Taps)

_KLA_OneShot() => KeyFileExpect("_LAltDispatch", [
	["pressed, then held as Shift until the release", "tap.left_alt=one_shot_shift", "SC038", "lift(LAlt) one_shot down(LShift) wait(SC038,9000) up(LShift)"],
	["Right Ctrl already held", "tap.left_alt=one_shot_shift;down=SC11D", "SC038", "nothing"],
	["Caps Lock already held", "tap.left_alt=one_shot_shift;down=SC03A", "SC038", "nothing"],
	["Shift already held", "tap.left_alt=one_shot_shift;down=LShift", "SC038", "nothing"],
	["Ctrl already held", "tap.left_alt=one_shot_shift;down=LCtrl", "SC038", "nothing"],
	["a chord keeps its Alt", "tap.left_alt=one_shot_shift", "^SC038", "native"],
	["Alt cannot be lifted", "tap.left_alt=one_shot_shift;deny=lift", "SC038", "lift(LAlt)"],
	["paused while Alt is lifted", "tap.left_alt=one_shot_shift;at=lift(LAlt)#1>suspend", "SC038", "lift(LAlt)"],
	["cleaned up while Alt is lifted", "tap.left_alt=one_shot_shift;at=lift(LAlt)#1>retire", "SC038", "lift(LAlt)"],
	["Shift cannot be pressed", "tap.left_alt=one_shot_shift;deny=down", "SC038", "lift(LAlt) one_shot down(LShift)"],
	["the layer is on", "tap.left_alt=one_shot_shift;on=layer", "SC038", "native"]
], "key_world_left_alt.ahk")
Test("left alt key: one-shot Shift arms on the press and never leaves Shift down (keyboard-windows)", _KLA_OneShot)

_KLA_AltTab() => KeyFileExpect("_LAltDispatch", [
	["tapped", "tap.left_alt=alt_tab_monitor;ms.left_alt=350", "SC038", "down(LAlt) wait(SC038,350) release(LAlt) tap(left_alt) alt_tab release(LAlt)"],
	["held as Alt until the release", "tap.left_alt=alt_tab_monitor;timeout=SC038", "SC038", "down(LAlt) wait(SC038,200) wait(SC038,9000) release(LAlt)"],
	["Alt cannot be pressed", "tap.left_alt=alt_tab_monitor;deny=down", "SC038", "down(LAlt)"],
	["Alt cannot be released", "tap.left_alt=alt_tab_monitor;deny=release", "SC038", "down(LAlt) wait(SC038,200) release(LAlt) release(LAlt)"],
	["cleaned up before its tap", "tap.left_alt=alt_tab_monitor;at=tap(left_alt)#1>retire", "SC038", "down(LAlt) wait(SC038,200) release(LAlt) tap(left_alt) untapped release(LAlt)"],
	["the layer is on", "tap.left_alt=alt_tab_monitor;on=layer", "SC038", "native"]
], "key_world_left_alt.ahk")
Test("left alt key: the Alt+Tab tap never leaves Alt down (keyboard-windows)", _KLA_AltTab)

; « press SC000 » is planned on a read of the key that must not happen: that press,
; which no hotkey takes, would leave « native » in the trace.
_KLA_Backspace() => KeyFileExpect("_LAltDispatch", [
	["a short press", "tap.left_alt=backspace", "SC038", "backspace_logic tapkey(BackSpace) sleep(400)"],
	["held, it repeats until the release", "tap.left_alt=backspace;down=SC038:2", "SC038", "backspace_logic tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30) tapkey(BackSpace) sleep(30)"],
	["a chord did the deletion", "tap.left_alt=backspace;on=chord;down=SC038:2", "SC038", "backspace_logic"],
	["the layer is on", "tap.left_alt=backspace;on=layer", "SC038", "native"],
	["paused at backspace_logic", "tap.left_alt=backspace;at=backspace_logic#1>suspend", "SC038", "backspace_logic"],
	["cleaned up at backspace_logic", "tap.left_alt=backspace;at=backspace_logic#1>retire", "SC038", "backspace_logic"],
	["paused at is_down(SC038)", "tap.left_alt=backspace;down=SC038;at=is_down(SC038)#1>suspend", "SC038", "backspace_logic tapkey(BackSpace) sleep(400)"],
	["cleaned up at is_down(SC038)", "tap.left_alt=backspace;down=SC038;at=is_down(SC038)#1>retire", "SC038", "backspace_logic tapkey(BackSpace) sleep(400)"],
	["paused in the repeat, at sleep 400: the key is read no more", "tap.left_alt=backspace;down=SC038;at=sleep(400)#1>suspend;at=is_down(SC038)#1>press SC000", "SC038", "backspace_logic tapkey(BackSpace) sleep(400)"],
	["cleaned up in the repeat, at sleep 400: the key is read no more", "tap.left_alt=backspace;down=SC038;at=sleep(400)#1>retire;at=is_down(SC038)#1>press SC000", "SC038", "backspace_logic tapkey(BackSpace) sleep(400)"],
	["paused in the repeat, at sleep 30: the key is read no more", "tap.left_alt=backspace;down=SC038;at=sleep(30)#1>suspend;at=is_down(SC038)#2>press SC000", "SC038", "backspace_logic tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30)"],
	["cleaned up in the repeat, at sleep 30: the key is read no more", "tap.left_alt=backspace;down=SC038;at=sleep(30)#1>retire;at=is_down(SC038)#2>press SC000", "SC038", "backspace_logic tapkey(BackSpace) sleep(400) tapkey(BackSpace) sleep(30)"]
], "key_world_left_alt.ahk")
Test("left alt key: Backspace repeats while held and stops on a pause or a cleanup (keyboard-windows)", _KLA_Backspace)

_KLA_Layers() => KeyFileExpect("_LAltDispatch", [
	["Tab, held", "tap.left_alt=tab;layer.left_alt=nav;ms.left_alt=350;tap=0", "SC038", "last(LAlt) layer(left_alt,SC038,350)"],
	["Tab, at the shortest tap", "tap.left_alt=tab;layer.left_alt=nav;elapsed=40", "SC038", "last(LAlt) layer(left_alt,SC038,200) tap(left_alt) tapkey(Tab)"],
	["Tab, brushed in a roll", "tap.left_alt=tab;layer.left_alt=nav;elapsed=39", "SC038", "last(LAlt) layer(left_alt,SC038,200)"],
	["Tab, the layer already on", "tap.left_alt=tab;layer.left_alt=nav;on=layer", "SC038", "native"],
	["Backspace, held", "tap.left_alt=backspace;layer.left_alt=nav;ms.left_alt=350;tap=0", "SC038", "layer(left_alt,SC038,350)"],
	["Backspace, tapped", "tap.left_alt=backspace;layer.left_alt=nav", "SC038", "layer(left_alt,SC038,200) tap(left_alt) thumb_backspace"],
	["Backspace, another key in between", "tap.left_alt=backspace;layer.left_alt=nav;prior=0", "SC038", "layer(left_alt,SC038,200)"],
	["Backspace, released with Caps Lock", "tap.left_alt=backspace;layer.left_alt=nav;down=SC03A", "SC038", "layer(left_alt,SC038,200)"],
	["Backspace, the layer already on", "tap.left_alt=backspace;layer.left_alt=nav;on=layer", "SC038", "native"],
	["no tap, held", "layer.left_alt=nav;ms.left_alt=350;tap=0", "SC038", "last(LAlt) layer(left_alt,SC038,350)"],
	["an action, at the shortest tap", "tap.left_alt=enter;layer.left_alt=nav;elapsed=40", "SC038", "last(LAlt) layer(left_alt,SC038,200) tap(left_alt) action:enter"],
	["an action, brushed in a roll", "tap.left_alt=enter;layer.left_alt=nav;elapsed=39", "SC038", "last(LAlt) layer(left_alt,SC038,200)"],
	["an action, another key in between", "tap.left_alt=enter;layer.left_alt=nav;prior=0", "SC038", "last(LAlt) layer(left_alt,SC038,200)"],
	["an action, the layer already on", "tap.left_alt=enter;layer.left_alt=nav;on=layer", "SC038", "native"]
], "key_world_left_alt.ahk")
Test("left alt key: held as the layer, a short press on its own taps (keyboard-windows)", _KLA_Layers)

_KLA_Modifiers() => KeyFileExpect("_LAltDispatch", [
	["held as Alt, the key itself is the hold", "mod.left_alt=alt;ms.left_alt=350;tap=0", "SC038", "~ mask hold(left_alt,SC038,LAlt,350,through)"],
	["an action tapped under Alt", "tap.left_alt=enter;mod.left_alt=alt", "SC038", "~ mask hold(left_alt,SC038,LAlt,200,through) tap(left_alt) action:enter"],
	["Backspace tapped under Alt", "tap.left_alt=backspace;mod.left_alt=alt", "SC038", "~ mask hold(left_alt,SC038,LAlt,200,through) tap(left_alt) thumb_backspace"],
	["the menu mask cannot be sent", "tap.left_alt=enter;mod.left_alt=alt;deny=mask;tap=0", "SC038", "~ mask logged_error hold(left_alt,SC038,LAlt,200,through)"],
	["held as Alt with the layer on", "tap.left_alt=enter;mod.left_alt=alt;on=layer", "SC038", "native"],
	["Backspace, held as Ctrl", "tap.left_alt=backspace;mod.left_alt=ctrl;ms.left_alt=350;tap=0", "SC038", "hold(left_alt,SC038,LCtrl,350)"],
	["Backspace tapped under Ctrl", "tap.left_alt=backspace;mod.left_alt=ctrl", "SC038", "hold(left_alt,SC038,LCtrl,200) tap(left_alt) thumb_backspace"],
	["Backspace held as Ctrl with the layer on", "tap.left_alt=backspace;mod.left_alt=ctrl;on=layer", "SC038", "native"],
	["no tap, held as Ctrl", "mod.left_alt=ctrl;ms.left_alt=350;tap=0", "SC038", "hold(left_alt,SC038,LCtrl,350)"],
	["an action tapped under Ctrl", "tap.left_alt=enter;mod.left_alt=ctrl", "SC038", "hold(left_alt,SC038,LCtrl,200) tap(left_alt) action:enter"],
	["an action held as Ctrl with the layer on", "tap.left_alt=enter;mod.left_alt=ctrl;on=layer", "SC038", "native"]
], "key_world_left_alt.ahk")
Test("left alt key: a hold owns its modifier and a short press taps (keyboard-windows)", _KLA_Modifiers)
