; tests/fixtures/platform_child_raw_touchpad.ahk

; ==============================================================================
; MODULE: Raw Touchpad Reader Fixture
; DESCRIPTION:
; Loads gestures/adapters/raw_touchpad.ahk over recorders for the Raw Input
; hub, the device descriptor and report natives, the timers, the logger and the
; action dispatch, so the reader's production lifecycle is driven with no
; touchpad, no registration and no key sent.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\value_schema.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\touchpad_hid.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\raw_touchpad.ahk
#Include %A_LineFile%\..\..\..\gestures\engine\direction.ahk
#Include %A_LineFile%\..\..\..\gestures\engine\incremental.ahk
#Include %A_LineFile%\..\..\..\gestures\engine\incremental_tracker.ahk

global Features := Map("gestures", Map(
	"modes", Map("swipe_3_right", "incremental", "swipe_3_left", "incremental",
		"swipe_4_right", "incremental", "swipe_3_up", "x1"),
	"sensitivities", Map("swipe_3_right", 5, "swipe_3_left", 5, "swipe_4_right", 5)))
; The slots the system routes to Ergopti; swipe_4_right is not one of them.
global Available := Map("swipe_3_right", true, "swipe_3_left", true, "swipe_3_up", true)
global Story := Map("subscribe", "", "release", true)
global Timers := Map()
global Reports := Map()
global Subscriber := ""

LoggerStart(Source, Text, Args*) => Log("start", Text, Args)
LoggerSuccess(Source, Text, Args*) => Log("success", Text, Args)
LoggerInfo(Source, Text, Args*) => Log("info", Text, Args)
LoggerWarn(Source, Text, Args*) => Log("warn", Text, Args)
LoggerError(Source, Text, Args*) => Log("error", Text, Args)
LoggerDebug(Source, Text, Args*) => Log("debug", Text, Args)
Log(Level, Text, Args) {
	Out(Level . " " . (Args.Length ? Format(Text, Args*) : Text))
}

; Only the timings the chain asks for exist: another name throws.
global Timings := Map("finger_join_frames", 2, "incremental_handoff_ms", 300,
	"swipe_minimum_mm", 1.5, "pair_swipe_minimum_mm", 3.0, "pair_diagonal_minimum_mm", 5.0,
	"swipe_axis_max_degrees", 25, "swipe_diagonal_minimum_factor", 1.5,
	"incremental_first_step_mm", 1.5, "incremental_max_actions_per_frame", 100, "incremental_reverse_floor_mm", 1.0)
TimingsGet(Section, Key) => Section == "gestures" ? Timings[Key] : Map()[Section]
TimingsGetNumber(Section, Key) => TimingsGet(Section, Key)

TimerSetCallback(Callback, Period) {
	global Timers
	Timers[Callback.Name] := Callback
	Out("timer " . Callback.Name . " " . Period)
}
TimerArmOneShotMs(Callback, DelayMs) {
	global Timers
	Timers["once"] := Callback
	Out("once " . DelayMs)
}

GestureSystemRefresh() => Out("refresh")
GestureSystemSlotAvailable(Slot) => Available.Has(Slot)
GestureRunSlotAction(Slot) {
	Out("run " . Slot)
	return true
}

class RawInputHub {
	static Subscribe(Usage, Reader, InputFn, RemovedFn) {
		global Story, Subscriber
		Out("subscribe " . Usage . " " . Reader.Prototype.__Class)
		if (Story["subscribe"] != "")
			throw Error(Story["subscribe"])
		Subscriber := {input: InputFn, removed: RemovedFn}
	}

	static Unsubscribe(Usage, Reader) {
		global Story
		Out("unsubscribe " . Usage . " " . Reader.Prototype.__Class)
		return Story["release"]
	}
}

; Device 10 is a touchpad, 20 another page, 30 another usage, 40 unreadable.
RawInput_PreparsedData(Device) {
	Out("describe " . Device)
	if (Device = 40)
		throw Error("no descriptor")
	return Device
}
RawInput_HidCaps(Preparsed) {
	return Map("usage_page", Preparsed = 20 ? 0x01 : 0x0D, "usage", Preparsed = 30 ? 0x02 : 0x05,
		"input_value_caps", 11)
}
; A five-finger pad of 100 x 100 mm, 10 logical units per mm.
RawInput_HidValueCaps(Preparsed, Count, &Got) {
	Caps := [[0x0D, 0x54, 0, 5, 0]]
	loop 5 {
		Caps.Push([0x01, 0x30, A_Index, 1000, 1000])
		Caps.Push([0x01, 0x31, A_Index, 1000, 1000])
	}
	Got := Count
	Buf := Buffer(Count * 72, 0)
	for Index, Cap in Caps {
		At := (Index - 1) * 72
		NumPut("UShort", Cap[1], Buf, At), NumPut("UShort", Cap[3], Buf, At + 6)
		NumPut("UInt", 0x0E, Buf, At + 32), NumPut("UInt", 0x11, Buf, At + 36)
		NumPut("Int", Cap[4], Buf, At + 44), NumPut("Int", Cap[5], Buf, At + 52)
		NumPut("UShort", Cap[2], Buf, At + 56)
	}
	return Buf
}

; Reports are looked up by the address the reader is pointed at.
class RawInputHidReader {
	__New(Preparsed) {
		this.report := ""
	}

	Point(ReportPtr, Length) {
		global Reports
		Out("point " . ReportPtr . " " . Length)
		this.report := Reports[ReportPtr]
	}

	Value(Page, Usage, Link) {
		if (Usage = 0x54)
			return this.report.fingers || 1
		if (Link > Max(1, this.report.fingers))
			return ""
		if (Usage = 0x51)
			return Link
		return Usage = 0x30 ? this.report.x * 10 + Link * 100 : 200
	}

	Tip(Link) => Link <= this.report.fingers
}

; Delivers one payload of reports [fingers, millimeters] to the reader.
Deliver(Device, Frames*) {
	global Subscriber, Reports
	for Index, Frame in Frames
		Reports[1000 + (Index - 1) * 40] := {fingers: Frame[1], x: Frame[2]}
	Subscriber.input.Call({device: Device, ptr: 1000, size: 40, count: Frames.Length})
}

; Runs the scheduled drain of the queued actions, if one is armed.
Drain() {
	global Timers
	if Timers.Has("once")
		Timers.Delete("once").Call()
}

Claim(Slot) => Out("claim " . Slot . " " . RawTouchpadClaimsShortcut(Slot))

Lifecycle() {
	global Story
	Out("stop " . RawTouchpadStop())
	Out("pause " . RawTouchpadOnPause())
	Story["subscribe"] := "refused by Windows"
	Out("start " . RawTouchpadStart())
	Claim("swipe_3_right")
	Out("stop " . RawTouchpadStop())
	Story["subscribe"] := ""
	Out("start " . RawTouchpadStart())
	try RawTouchpadStart()
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
	Out("stop " . RawTouchpadStop())
	Out("stop " . RawTouchpadStop())
	RawTouchpadStart()
	Story["release"] := false
	Out("stop " . RawTouchpadStop())
	Out("stop " . RawTouchpadStop())
}

Devices() {
	global Subscriber
	RawTouchpadStart()
	Out("---")
	for Device in [20, 30, 40, 10] {
		Deliver(Device, [3, 0])
		Deliver(Device, [3, 0])
	}
	Subscriber.removed.Call(10)
	Deliver(10, [0, 0])
	Out("--- stopped")
	RawTouchpadStop()
	Deliver(10, [3, 0])
	Subscriber.removed.Call(10)
}

Swipe() {
	RawTouchpadStart()
	Out("---")
	; Three reports in one payload: the fingers land and hold, then move 12 mm.
	Deliver(10, [3, 0], [3, 0], [3, 12])
	Drain()
	Deliver(10, [0, 0])
	Out("--- unrouted")
	Deliver(10, [4, 0], [4, 0], [4, 12])
	Drain()
	Deliver(10, [0, 0])
	Out("--- pair")
	Deliver(10, [2, 0], [2, 0], [2, 12])
	Deliver(10, [0, 0])
}

Claims() {
	global Timers, _RawTouchpadOwner
	Claim("swipe_3_right")
	RawTouchpadStart()
	Out("---")
	Claim("swipe_3_right")
	Deliver(10, [3, 0], [3, 0], [3, 12])
	Claim("tap_3")
	Claim("swipe_3_right")
	Out("pause " . RawTouchpadOnPause())
	Drain()
	Claim("swipe_3_right")
	Out("--- still")
	Deliver(10, [3, 0], [3, 0])
	Claim("swipe_3_left")
	; The reader's clock is the last frame's age: frames still arriving, then
	; a silence one handoff window long, with no wait either way.
	_RawTouchpadOwner._last_frame := A_TickCount + 60000
	Timers["_RawTouchpadWatchdog"].Call()
	Out("waited")
	_RawTouchpadOwner._last_frame := A_TickCount - 300
	Timers["_RawTouchpadWatchdog"].Call()
	Drain()
	Out("--- stopped")
	RawTouchpadStop()
	Timers["_RawTouchpadWatchdog"].Call()
}

ChildMain(Map("lifecycle", Lifecycle, "devices", Devices, "swipe", Swipe, "claims", Claims))
