; tests/fixtures/platform_child_capsword.ahk

; ==============================================================================
; MODULE: CapsWord Fixture
; DESCRIPTION:
; Loads the CapsWord entry points, which register hotkeys, and its touch reader
; over recorders for the Caps Lock light, the auto-off listeners and the calls
; that read a digitizer, so neither the keyboard nor a device is touched.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

global CapsWordEnabled := false, LayerEnabled := false, _HardwareCapsLockOn := false
global GestureLeftClickHeld := false, GestureRightClickHeld := false

#Include %A_LineFile%\..\..\..\keyboard\engine\capsword_state.ahk
#Include %A_LineFile%\..\..\..\shortcuts\engine\capsword.ahk
#Include %A_LineFile%\..\..\..\shortcuts\engine\capsword_touch.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\touchpad_hid.ahk

SetCapsLockState(State) => Out("light " . State)
NavigationLayerUpdateIndicator(Active) => Out("layer " . Active)
CapsWordAutoOffArm(Ended) => Out("arm")
CapsWordAutoOffDisarm() => Out("disarm")
CapsWordAutoOffEndsOnNativeKey(Key) => false
CapsWordAutoOffNativeKey(Key) => 0
GestureReleaseLeftClick() => Out("release left")
GestureReleaseRightClick() => Out("release right")
LoggerIsDebugEnabled() => false
LoggerDebug(*) => 0
LoggerWarn(*) => 0

EntryPoints() {
	global CapsWordEnabled, _HardwareCapsLockOn, LayerEnabled, GestureLeftClickHeld, GestureRightClickHeld
	for Entry in [ToggleCapsWord, ToggleCapsWord, ToggleCapsWord, DisableCapsWord] {
		Entry.Call()
		Out("on=" . CapsWordEnabled)
	}
	_HardwareCapsLockOn := true, LayerEnabled := true
	UpdateCapsLockLED()
	Out("on=" . CapsWordEnabled)
	GestureLeftClickHeld := true
	CapsWordHandleAutoOff("test", "left_click")
	GestureLeftClickHeld := false, GestureRightClickHeld := true
	CapsWordHandleAutoOff("test", "left_click")
}

; A digitizer whose descriptor the four calls below answer for.
global Descriptor := []
RawInput_PreparsedData(Handle) => "descriptor of " . Handle
RawInput_HidCaps(Preparsed) => (Out("caps of the " . Preparsed), Map("input_value_caps", 9))
RawInput_HidValueCaps(Preparsed, Count, &Got) {
	global Descriptor
	Out("up to " . Count . " values of the " . Preparsed)
	Got := Descriptor.Length
	Caps := Buffer(Count * TouchpadHidValueCapsStride(), 0)
	for Index, Cap in Descriptor {
		At := (Index - 1) * TouchpadHidValueCapsStride()
		NumPut("UShort", Cap[1], Caps, At), NumPut("UShort", Cap[2], Caps, At + 6), NumPut("UShort", Cap[3], Caps, At + 56)
	}
	return Caps
}
class RawInputHidReader {
	__New(Preparsed) => this.Reads := Preparsed
}

Learn() {
	global Descriptor := [[0x0D, 0, 0x54], [0x01, 1, 0x30], [0x01, 1, 0x31], [0x01, 2, 0x30], [0x01, 2, 0x31]]
	Pad := CapsWordTouch.LearnFn.Call(41, CapsWordTouch.TOUCH_PAD)
	Out(Pad.reader.Reads . ": " . Pad.layout["fingers"].Length . " fingers, names palms " . Pad.names_palms)
	Descriptor := [[0x01, 3, 0x30]]
	Pen := CapsWordTouch.LearnFn.Call(42, CapsWordTouch.PEN)
	Out(Pen.reader.Reads . ": " . Pen.pens.Length . " position in collection " . Pen.pens[1] . ", names palms " . Pen.names_palms)
}

ChildMain(Map("entry_points", EntryPoints, "learn", Learn))
