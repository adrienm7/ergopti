; tests/fixtures/keyboard/key_world_static_hotkeys.ahk

; ==============================================================================
; MODULE: What The Hotkeys Of The Other Modules Call
; DESCRIPTION:
; Added to key_file_world.ahk for the modules that write a few hotkeys beside
; their functions: touchpad gestures, tap keys, CapsWord, AI suggestions.
;
; SETUP: tap_key=<id>,…       the tap keys whose action may run
;        ends=space,enter     the keys that end CapsWord
;        arrows=Up,…          the arrows that move the marker of the suggestions
;        sides=LShift,…       the Shift keys that do it with Tab
; PRESSES: « caps_word_off » turns CapsWord off, on for each script.
; ==============================================================================

#Requires AutoHotkey v2.0

global CapsWordEnabled := true

KeyFileVariant("caps_word_off", KeyFileAlways, KeyCapsWordOff)
KeyCapsWordOff(*) {
	global CapsWordEnabled := false
	KeyTrace("off")
}

GestureDispatch(Slot) => KeyNote("gesture(" . Slot . ")")
TapKeyShouldFire(Id) => KeyListed("tap_key", Id)
TapKeyFire(Id) => KeyNote("fire(" . Id . ")")
CapsWordAutoOffEndsOnNativeKey(Key) => KeyListed("ends", Key)
CapsWordAutoOffNativeKey(Key) => KeyNote("end_caps_word(" . Key . ")")
LLM_Menu_NavCycleChordIsOwned(Key) => KeyListed("arrows", Key)
LLM_Menu_NavCycleChord(Key) => KeyNote("cycle(" . Key . ")")
LLM_Menu_NavShiftTabIsOwned(Side) => KeyListed("sides", Side)
LLM_Menu_NavShiftTabCycle(Side) => KeyNote("cycle(" . Side . ")")
