; tests/unit/keyboard/engine/tap_hold/test_key_capslock.ahk

; ==============================================================================
; MODULE: Caps Lock As A Tap-Hold Key
; DESCRIPTION:
; Presses Caps Lock under every kind of setting and reads what it does: its tap
; once under the threshold, its hold modifier or layer, nothing when its hold is
; interrupted, and its own auto-repeat swallowed while a press is owned.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCL_Taps() => KeyFileExpect("_CapsLockDispatch", [
	["nothing configured", "", "SC03A", "native"],
	["an action", "tap.caps_lock=enter", "SC03A", "tap(caps_lock) action:enter"],
	["Backspace alone keeps the modifiers held", "tap.caps_lock=backspace", "^SC03A", "press(BackSpace,Blind)"],
	["Caps Lock itself", "tap.caps_lock=caps_lock", "SC03A", "tap(caps_lock) caps_lock"],
	["the Caps Lock action", "tap.caps_lock=toggle_capslock", "SC03A", "tap(caps_lock) caps_lock"],
	["a tap the activity gate refuses", "tap.caps_lock=enter;deny=tap", "SC03A", "tap(caps_lock)"],
	["the layer is on", "tap.caps_lock=enter;on=layer", "SC03A", "native"],
	["the layer is on, Backspace", "tap.caps_lock=backspace;on=layer", "SC03A", "native"]
])
Test("caps lock key: a tap does what is configured, at once without a hold (keyboard-windows)", _KCL_Taps)

_KCL_Holds() => KeyFileExpect("_CapsLockDispatch", [
	["held as Ctrl", "tap.caps_lock=enter;mod.caps_lock=ctrl;ms.caps_lock=350;tap=0", "SC03A", "hold(caps_lock,CapsLock,LCtrl,350)"],
	["tapped under Ctrl", "tap.caps_lock=enter;mod.caps_lock=ctrl", "SC03A", "hold(caps_lock,CapsLock,LCtrl,200) tap(caps_lock) action:enter"],
	["Backspace under a hold", "tap.caps_lock=backspace;mod.caps_lock=shift", "SC03A", "hold(caps_lock,CapsLock,LShift,200) tap(caps_lock) press(BackSpace,Blind)"],
	["a hold with the layer on", "mod.caps_lock=ctrl;on=layer", "SC03A", "native"],
	["held as the layer", "tap.caps_lock=enter;layer.caps_lock=nav;ms.caps_lock=350;tap=0", "SC03A", "last(CapsLock) layer(caps_lock,CapsLock,350)"],
	["tapped under the layer", "tap.caps_lock=backspace;layer.caps_lock=nav", "SC03A", "last(CapsLock) layer(caps_lock,CapsLock,200) tap(caps_lock) press(BackSpace,Blind)"],
	["at the shortest tap", "tap.caps_lock=enter;layer.caps_lock=nav;elapsed=40", "SC03A", "last(CapsLock) layer(caps_lock,CapsLock,200) tap(caps_lock) action:enter"],
	["brushed in a roll", "tap.caps_lock=enter;layer.caps_lock=nav;elapsed=39", "SC03A", "last(CapsLock) layer(caps_lock,CapsLock,200)"],
	["another key in between", "tap.caps_lock=enter;layer.caps_lock=nav;prior=0", "SC03A", "last(CapsLock) layer(caps_lock,CapsLock,200)"],
	["the layer already on", "layer.caps_lock=nav;on=layer", "SC03A", "native"]
])
Test("caps lock key: a hold owns its modifier or its layer, and a short press taps (keyboard-windows)", _KCL_Holds)

_KCL_Repeat() => KeyFileExpect("_CapsLockDispatch", [
	["a repeat under its own layer", "tap.caps_lock=enter;layer.caps_lock=nav;on=layer;owned=caps_lock", "SC03A", "nothing"],
	["a repeat of another key's press", "layer.caps_lock=nav;on=layer;owned=tab", "SC03A", "native"]
])
Test("caps lock key: its own repeat is swallowed while its press is owned (keyboard-windows)", _KCL_Repeat)
