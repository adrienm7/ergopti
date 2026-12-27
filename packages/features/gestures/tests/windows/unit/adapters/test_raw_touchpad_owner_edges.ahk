; tests/unit/gestures/adapters/test_raw_touchpad_owner_edges.ahk

; ==============================================================================
; MODULE: Raw Touchpad Owner Edge Tests
; DESCRIPTION:
; The owner of gestures/adapters/raw_touchpad.ahk with several devices at once,
; touches that end without a lift, pause, removal and its action queue, on
; synthetic reports with injected natives: no touchpad, no registration, no key.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Fixtures ========================
; ============================================
; ============================================

; One device's report reader: each finger is a collection 1..5, at 10 logical
; units per millimeter along x.
class _RTE_Reader {
	__New() {
		this.count := 0
		this.fingers := 0
		this.x := 0
		this.carried := 0
	}

	Value(Page, Usage, Link) {
		if (Page = 0x0D && Usage = 0x54)
			return this.count
		if (Link > this.carried)
			return ""
		if (Page = 0x0D && Usage = 0x51)
			return Link
		return Usage = 0x30 ? this.x + Link * 100 : 200
	}

	Tip(Link) => Link <= this.fingers
}

_RTE_Cap(Page, Usage, Link, LogicalMax, PhysicalMax) {
	return Map("usage_page", Page, "usage_min", Usage, "usage_max", Usage, "link_collection", Link,
		"logical_min", 0, "logical_max", LogicalMax, "physical_min", 0, "physical_max", PhysicalMax,
		"units", 0x11, "units_exp", 0x0E)
}

; A five-finger pad spanning 10.00 cm on each axis; a physical size of 0 has none.
_RTE_Caps(XMax := 1000, YMax := 1000, PhysicalX := 1000, PhysicalY := 1000) {
	Caps := [_RTE_Cap(0x0D, 0x54, 0, 5, 0)]
	loop 5 {
		Caps.Push(_RTE_Cap(0x01, 0x30, A_Index, XMax, PhysicalX))
		Caps.Push(_RTE_Cap(0x01, 0x31, A_Index, YMax, PhysicalY))
	}
	return Caps
}

class _RTE_Harness {
	__New(Frames := 1) {
		this.dispatched := []
		this.scheduled := []
		this.readers := Map()
		this.answer := true
		this.owner := RawTouchpadOwner(this.Options(Frames))
	}

	Options(Frames := 1) {
		return Map(
			"minimums", Map("swipe_minimum_mm", 1.5, "pair_swipe_minimum_mm", 3.0, "pair_diagonal_minimum_mm", 5.0),
			"stable_frames", Frames, "handoff_ms", 300,
			"mode_of", (Slot) => "incremental", "step_of", (Slot) => 5,
			"dispatch", ObjBindMethod(this, "Dispatch"), "schedule", ObjBindMethod(this, "Schedule"))
	}

	Dispatch(Slot) {
		this.dispatched.Push(Slot)
		return this.answer
	}

	Schedule(Callback) {
		this.scheduled.Push(Callback)
	}

	Run() {
		while this.scheduled.Length
			this.scheduled.RemoveAt(1).Call()
		return this
	}

	Pad(Handle, Caps := "") {
		this.readers[Handle] := _RTE_Reader()
		return this.owner.AddDevice(Handle, Caps is Array ? Caps : _RTE_Caps(), this.readers[Handle])
	}

	; One report of N fingers moved Mm millimeters; Count is the frame's contacts.
	Report(Handle, Fingers, Mm, Now, Count := Fingers, Carried := Max(1, Fingers)) {
		Reader := this.readers[Handle]
		Reader.count := Count, Reader.fingers := Fingers, Reader.x := Mm * 10, Reader.carried := Carried
		this.owner.FeedReport(Handle, Now)
		return this
	}

	; Three fingers from From to To millimeters, one frame each.
	Swipe(Handle, From, To, Now) {
		this.Report(Handle, 3, From, Now)
		this.Report(Handle, 3, To, Now + 8)
		return this
	}

	Lift(Handle, Now) => this.Report(Handle, 0, 0, Now, 1)
}

_RTE_Refusal(Callback) {
	try Callback.Call()
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Runs Body with debug lines on, and returns every log line.
_RTE_Logged(Body) {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED, _LOGGER_DEBUG_ENABLED := true
	Lines := ""
	Collect(Line) {
		Lines .= Line . "`n"
	}
	LoggerSetTestSink(Collect)
	try Body.Call()
	finally {
		LoggerSetTestSink(0)
		_LOGGER_DEBUG_ENABLED := Saved
	}
	return Lines
}





; ============================================
; ============================================
; ======= 2/ Construction and devices ========
; ============================================
; ============================================

_RTE_EveryNativeIsRequired() {
	Harness := _RTE_Harness()
	AssertEqual("TypeError: The raw touchpad owner needs its options.",
		_RTE_Refusal(() => RawTouchpadOwner("options")), "no options")
	for Name in ["mode_of", "step_of", "dispatch", "schedule"] {
		Missing := Harness.Options()
		Missing.Delete(Name)
		Wrong := Harness.Options()
		Wrong[Name] := 1
		for Options in [Missing, Wrong]
			AssertEqual("TypeError: The raw touchpad owner needs " . Name . ".",
				_RTE_Refusal(((O) => () => RawTouchpadOwner(O))(Options)), Name)
	}
	Missing := Harness.Options()
	Missing.Delete("minimums")
	Wrong := Harness.Options()
	Wrong["minimums"] := 1.5
	for Options in [Missing, Wrong]
		AssertEqual("TypeError: The raw touchpad owner needs the swipe minimums.",
			_RTE_Refusal(((O) => () => RawTouchpadOwner(O))(Options)), "minimums")
	AssertTrue(Harness.owner.Handoff() is GestureSwipeHandoff, "the owner holds the swipe ownership")
	Harness.owner.Expire(100000, 300)
	AssertEqual(0, Harness.dispatched.Length, "expiring a new owner acts on nothing")
}
Test("raw touchpad: the owner refuses a missing native (raw-touchpad)", _RTE_EveryNativeIsRequired)

_RTE_DevicesSayWhatTheyAre() {
	Harness := _RTE_Harness()
	Added := []
	Logged := _RTE_Logged(() => Added.Push(Harness.Pad(1, _RTE_Caps(3200, 2000, 970, 650))))
	AssertTrue(Added[1] == Harness.owner.Device(1), "the added device is the one kept")
	AssertTrue(IsObject(Added[1].tracker), "it is tracked")
	AssertContains(Logged, "Touchpad 1: 5 finger(s), 32.99 x 30.77 units per mm;")
	; Half a unit per millimeter is still a size.
	Coarse := _RTE_Harness().Pad(2, _RTE_Caps(50, 50))
	AssertTrue(IsObject(Coarse.tracker), "a coarse pad is tracked")
	for Index, Caps in [_RTE_Caps(1000, 1000, 1000, 0), _RTE_Caps(1000, 1000, 0, 1000)] {
		Sizeless := _RTE_Harness()
		; A handle each, so the logger does not fold the two warnings into one.
		Handle := 10 + Index
		Text := _RTE_Logged(((H, N, C) => () => H.Pad(N, C))(Sizeless, Handle, Caps))
		AssertEqual("", Sizeless.owner.Device(Handle).tracker, "one axis without a size: no tracker")
		AssertContains(Text, "Touchpad " . Handle . " reports no physical size")
	}
	Refused := _RTE_Harness()
	Text := _RTE_Logged(() => Refused.owner.RefuseDevice(7, "not a pad"))
	AssertContains(Text, "Device 7 is not read as a touchpad: not a pad.")
}
Test("raw touchpad: a device is tracked only with a size on both axes (raw-touchpad)", _RTE_DevicesSayWhatTheyAre)

_RTE_RemovalEndsOnlyItsOwnTouch() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	Harness.Pad(2)
	Harness.Pad(3, _RTE_Caps(1000, 1000, 0, 0))
	Harness.owner.RefuseDevice(4, "no pad")
	Harness.Swipe(1, 0, 0, 1000)
	AssertEqual("defer", Harness.owner.ClaimShortcut("swipe_3_left", 1010), "pad 1 holds a shortcut")
	Harness.Report(3, 3, 0, 1012)
	; Removing an idle pad, a pad without a size or a refused device ends nothing.
	Harness.owner.RemoveDevice(2, 1020)
	Harness.owner.RemoveDevice(3, 1020)
	Harness.owner.RemoveDevice(4, 1020)
	AssertEqual("swipe_3_left", Harness.owner.Handoff().Pending(), "pad 1 still touches")
	Logged := _RTE_Logged(() => Harness.owner.RemoveDevice(1, 1030))
	AssertContains(Logged, "Touchpad 1 removed; its descriptor is forgotten.")
	AssertContains(Logged, "swipe_3_left: the touch did not step; its shortcut fires once.")
	Harness.Run()
	AssertEqual(1, Harness.dispatched.Length, "its touch ended with it")
}
Test("raw touchpad: removing a pad ends its touch alone (raw-touchpad)", _RTE_RemovalEndsOnlyItsOwnTouch)





; ============================================
; ============================================
; ======= 3/ Frames and silence ==============
; ============================================
; ============================================

_RTE_HalfFramesAndIdleLiftsActOnNothing() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	Harness.Pad(2)
	Harness.Swipe(1, 0, 0, 1000)
	AssertEqual("defer", Harness.owner.ClaimShortcut("swipe_3_left", 1010), "deferred")
	; Half a hybrid frame is not a frame, and another pad's lift is not this touch's.
	Harness.Report(2, 3, 0, 1012, 3, 2)
	Harness.owner.Reset(1014)
	Harness.Swipe(1, 0, 0, 1016)
	Harness.owner.ClaimShortcut("swipe_3_left", 1020)
	Harness.Lift(2, 1030)
	AssertEqual("swipe_3_left", Harness.owner.Handoff().Pending(), "pad 1 still touches")
	Harness.Lift(1, 1040).Run()
	AssertEqual(1, Harness.dispatched.Length, "its own lift releases the shortcut")
}
Test("raw touchpad: only a pad's own lift ends its touch (raw-touchpad)", _RTE_HalfFramesAndIdleLiftsActOnNothing)

_RTE_EachTouchCountsFromZero() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	loop 2 {
		Now := A_Index * 1000
		Harness.Swipe(1, 0, 11, Now).Lift(1, Now + 20).Run()
	}
	; 11 mm at 5 mm a step past the 1.5 mm minimum: at 1.5 and 6.5 mm.
	AssertEqual(4, Harness.dispatched.Length, "the second swipe steps like the first")
}
Test("raw touchpad: a lift ends the count of a swipe (raw-touchpad)", _RTE_EachTouchCountsFromZero)

_RTE_SilenceEndsATouchAtTheLimit() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	Harness.Pad(2)
	Harness.Pad(3, _RTE_Caps(1000, 1000, 0, 0))
	Harness.owner.RefuseDevice(4, "no pad")
	Harness.Report(3, 3, 0, 1000)
	Harness.Swipe(1, 0, 0, 992)
	Harness.owner.ClaimShortcut("swipe_3_right", 1005)
	Harness.owner.Expire(1299, 300)
	AssertEqual("swipe_3_right", Harness.owner.Handoff().Pending(), "still within the window")
	Harness.owner.Expire(1300, 300)
	Harness.Run()
	AssertEqual(1, Harness.dispatched.Length, "300 ms of silence end the touch")
	AssertFalse(Harness.owner.Device(1).decoder.Touching(), "the silent touch is over")
	; The next touch counts from its own start, not from the silent one's.
	Harness.Swipe(1, 40, 40, 2000)
	Harness.Run()
	AssertEqual(1, Harness.dispatched.Length, "no travel is carried over")
}
Test("raw touchpad: silence ends a touch and drops its travel (raw-touchpad)", _RTE_SilenceEndsATouchAtTheLimit)

_RTE_PauseForgetsEveryTouch() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	Harness.Pad(2, _RTE_Caps(1000, 1000, 0, 0))
	Harness.Pad(3)
	Harness.owner.RefuseDevice(4, "no pad")
	Harness.Swipe(1, 0, 3, 1000)
	Harness.Report(2, 3, 0, 1002)
	; Half a frame waits on pad 3.
	Harness.Report(3, 3, 0, 1004, 4, 2)
	Harness.owner.Reset(1010)
	Harness.Run()
	AssertEqual(0, Harness.dispatched.Length, "queued steps are dropped")
	AssertFalse(Harness.owner.Device(1).decoder.Touching(), "the touch is dropped")
	AssertFalse(Harness.owner.Device(2).decoder.Touching(), "on a pad without a size too")
	AssertEqual(0, Harness.owner.Device(3).assembler.Wanted(), "and the half frame")
	AssertEqual("dispatch", Harness.owner.ClaimShortcut("swipe_3_left", 2000), "no touch owns a later shortcut")
	; The same fingers after the pause start their count where they are.
	Harness.Swipe(1, 40, 40, 2000)
	Harness.Run()
	AssertEqual(0, Harness.dispatched.Length, "no travel survives the pause")
	Harness.Swipe(1, 40, 42, 2016).Run()
	AssertEqual("swipe_3_right", Harness.dispatched[1], "and they step again")
}
Test("raw touchpad: pause forgets every touch in progress (raw-touchpad)", _RTE_PauseForgetsEveryTouch)





; ============================================
; ============================================
; ======= 4/ The action queue ================
; ============================================
; ============================================

_RTE_OneDrainRunsTheQueue() {
	Harness := _RTE_Harness()
	Harness.Pad(1)
	Logged := _RTE_Logged(() => Harness.Swipe(1, 0, 12, 1000))
	AssertContains(Logged, "swipe_3_right: 3 step(s) while the fingers move.")
	AssertEqual(3, Harness.owner.Queued(), "three steps wait")
	AssertEqual(1, Harness.scheduled.Length, "for one drain")
	Harness.answer := false
	Logged := _RTE_Logged(() => Harness.Run())
	AssertContains(Logged, "swipe_3_right: a queued step did not run.")
	AssertEqual(3, Harness.dispatched.Length, "every step is tried")
	AssertEqual(0, Harness.owner.Queued(), "the queue is empty")
	Harness.answer := true
	Harness.Report(1, 3, 17, 1020)
	AssertEqual(1, Harness.scheduled.Length, "a later step schedules a drain again")
	Logged := _RTE_Logged(() => Harness.Run())
	AssertEqual(0, InStr(Logged, "did not run"), "a step that runs is not reported")
}
Test("raw touchpad: queued steps run on one scheduled drain (raw-touchpad)", _RTE_OneDrainRunsTheQueue)

_RTE_SixFingersAnswerAsFive() {
	AssertEqual("swipe_5_right", RawTouchpadAnsweringSlot("swipe_5_right_down", 6, "right_down", "right").slot)
	AssertEqual("swipe_4_up", RawTouchpadAnsweringSlot("swipe_4_right_up", 4, "right_up", "up").slot)
}
Test("raw touchpad: a diagonal of many fingers answers as at most five (raw-touchpad)", _RTE_SixFingersAnswerAsFive)
