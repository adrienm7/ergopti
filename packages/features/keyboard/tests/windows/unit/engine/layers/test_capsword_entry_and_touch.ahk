; packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_entry_and_touch.ahk

; ==============================================================================
; MODULE: CapsWord Entry Point and Touch Tests
; DESCRIPTION:
; The functions a shortcut calls to turn CapsWord on and off, with the light they
; change (in a child process, since their file registers hotkeys), and how the
; touch reader treats what a digitizer may send: a device it cannot read, a
; removed one, several reports in one message, a frame split in two, a palm.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/log_capture.ahk
#Include %A_ScriptDir%/support/platform_child.ahk





; ===============================
; ===============================
; ======= 1/ Entry points =======
; ===============================
; ===============================

_CWET_ToggleAndDisable() {
	On := ["arm", "light On", "layer 0", "on=1"], Off := ["disarm", "light Off", "layer 0", "on=0"]
	Lines := []
	for Effect in [On, Off, On, Off]
		Lines.Push(Effect*)
	Lines.Push("light On", "layer 1", "on=0", "release left", "disarm", "light On", "layer 1",
		"release right", "disarm", "light On", "layer 1")
	PlatformChildExpect("capsword.ahk", "entry_points", Lines*)
}
Test("capsword: ToggleCapsWord, DisableCapsWord and UpdateCapsLockLED move the state and the light together",
	_CWET_ToggleAndDisable)

_CWET_LearnsADevice() {
	PlatformChildExpect("capsword.ahk", "learn", "caps of the descriptor of 41", "up to 9 values of the descriptor of 41",
		"descriptor of 41: 2 fingers, names palms 1", "caps of the descriptor of 42", "up to 9 values of the descriptor of 42",
		"descriptor of 42: 1 position in collection 3, names palms 0")
}
Test("capsword touch: a device's descriptor gives its fingers, or a pen's position", _CWET_LearnsADevice)





; ====================================
; ====================================
; ======= 2/ Digitizer reports =======
; ====================================
; ====================================

; The touch reader on a recorded hub: what was registered, learned and landed.
class _CWET_Pad {
	Landed := 0, Learned := [], Registered := "", Points := "", Now := 100000

	__New(Usage, Caps := 0) {
		this.Usage := Usage, this.Caps := Caps ? Caps : _TPH_PadCaps(5), this.Reader := _TPH_Reader()
		this.Reader.DefineProp("Point", {Call: (Self, At, Size) => this.Points .= At . "+" . Size . " "})
		this.Saved := [RawInputHub.RegisterFn, RawInputHub.UsageFn, CapsWordTouch.LearnFn, CapsWordTouch.NowFn]
		RawInputHub.RegisterFn := (Page, Of, Flags, Hwnd) => this.Registered .= Of . (Hwnd ? "+" : "-")
		RawInputHub.UsageFn := (Device) => this.Usage
		CapsWordTouch.LearnFn := (Device, Of) => (this.Learned.Push(Device . ":" . Of), CapsWordTouchDevice(Of, this.Caps, this.Reader))
		CapsWordTouch.NowFn := () => this.Now
	}

	; Starts listening, with every later report past the resting delay.
	Listen() {
		CapsWordTouch.Listen(() => this.Landed += 1)
		this.Now += 100000
	}

	; One message of Count reports, all holding the same fingers.
	Report(Contacts, Fingers, Count := 1) {
		this.Reader.Load(Contacts, Fingers*)
		RawInputHub.Deliver({device: 9, ptr: 100, size: 8, count: Count})
	}

	Close() {
		CapsWordTouch.Release()
		RawInputHub.Removed(9), CapsWordTouch.Forget(9)
		RawInputHub.RegisterFn := this.Saved[1], RawInputHub.UsageFn := this.Saved[2]
		CapsWordTouch.LearnFn := this.Saved[3], CapsWordTouch.NowFn := this.Saved[4]
	}
}

; Runs Body on a digitizer and returns the lines it logged.
_CWET_With(Pad, Body) {
	try
		return TestCaptureLog(Body.Bind(Pad))
	finally
		Pad.Close()
}

_CWET_ListenTwiceAndRemove() {
	Body(Pad) {
		Pad.Listen()
		Pad.Report(1, [[1, 1, 10, 10, true, true]]), Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual("9:5", _CWET_Join(Pad.Learned), "a device is read once, whatever it reports")
		Pad.Listen()
		AssertEqual("5+4+2+5-4-2-5+4+2+", Pad.Registered, "a second activation starts from a released reader")
		RawInputHub.Removed(9)
		Pad.Usage := CapsWordTouch.TOUCH_SCREEN
		Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual("9:5,9:4", _CWET_Join(Pad.Learned), "a handle Windows gives to another device is read again")
	}
	AssertEqual(0, _CWET_With(_CWET_Pad(CapsWordTouch.TOUCH_PAD), Body).Length, "without a warning")
}
Test("capsword touch: each activation starts afresh, a removed device is forgotten", _CWET_ListenTwiceAndRemove)

_CWET_Join(List) {
	Out := ""
	for Item in List
		Out .= (A_Index == 1 ? "" : ",") . Item
	return Out
}

_CWET_UnreadableDevice() {
	Body(Pad) {
		Learned := 0
		Refuse(*) {
			Learned += 1
			throw Error("no descriptor " . Learned)
		}
		CapsWordTouch.LearnFn := Refuse
		Pad.Listen()
		loop 3
			Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual(1, Learned, "a device that cannot be read is asked once")
		AssertEqual(0, Pad.Landed)
	}
	Lines := _CWET_With(_CWET_Pad(CapsWordTouch.TOUCH_PAD), Body)
	AssertEqual("[ERROR] [RawInput] A digitizer report was refused: no descriptor 1.", _CWET_Join(Lines), "and reported once")
}
Test("capsword touch: a device that cannot be read stays silent after one report", _CWET_UnreadableDevice)

_CWET_SeveralReportsInOneMessage() {
	Body(Pad) {
		Pad.Listen()
		Pad.Report(0, [], 3)
		AssertEqual("100+8 108+8 116+8 ", Pad.Points, "each report is read at its own place in the message")
		CapsWordTouch.Listen(() => (Pad.Landed += 1, CapsWordTouch.Release()))
		Pad.Now += 100000
		Pad.Points := ""
		Pad.Report(1, [[1, 1, 10, 10, true, true]], 3)
		AssertEqual(1, Pad.Landed, "the finger ends CapsWord once")
		AssertEqual("100+8 ", Pad.Points, "and the rest of the message is left unread")
	}
	AssertEqual(0, _CWET_With(_CWET_Pad(CapsWordTouch.TOUCH_PAD), Body).Length, "without an error")
}
Test("capsword touch: a message of several reports is read one by one, until CapsWord ends", _CWET_SeveralReportsInOneMessage)

_CWET_FrameSplitInTwo() {
	Body(Pad) {
		Pad.Listen()
		Pad.Report(2, [[1, 1, 10, 10, true, true]])
		AssertEqual(0, Pad.Landed, "half a frame is no answer yet")
		Pad.Report(0, [[1, 2, 90, 10, true, true]])
		AssertEqual(1, Pad.Landed, "the whole frame is")
	}
	AssertEqual(0, _CWET_With(_CWET_Pad(CapsWordTouch.TOUCH_PAD), Body).Length, "without an error")
}
Test("capsword touch: a frame sent in two reports counts once complete", _CWET_FrameSplitInTwo)

_CWET_ScreenThatNamesPalms() {
	Body(Pad) {
		Pad.Listen()
		Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual(1, Pad.Landed, "a finger the screen is sure of")
		Pad.Report(2, [[1, 1, 10, 10, true, true], [2, 2, 90, 10, true, false]])
		AssertEqual(1, Pad.Landed, "a screen that has named a finger once names a palm by leaving it out")
	}
	_CWET_With(_CWET_Pad(CapsWordTouch.TOUCH_SCREEN), Body)
}
Test("capsword touch: a touch screen that names its fingers has its palms ignored", _CWET_ScreenThatNamesPalms)

_CWET_PenPositions() {
	Pen := CapsWordTouchDevice(CapsWordTouch.PEN, _TPH_PadCaps(2), 0)
	AssertEqual("1,2", _CWET_Join(Pen.pens), "only the collections with a position are the pen's")
	Refused := ""
	try
		CapsWordTouchDevice(CapsWordTouch.PEN, _TPH_PadCaps(0), 0)
	catch ValueError as Err
		Refused := Err.Message
	AssertEqual("The pen descriptor reports no position.", Refused)
}
Test("capsword touch: a pen is read where it has a position, and refused without one", _CWET_PenPositions)
