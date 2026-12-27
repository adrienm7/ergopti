; tests/unit/gestures/engine/test_gesture_incremental_tracker.ahk

; ==============================================================================
; MODULE: Incremental Tracker Decisions (Windows)
; DESCRIPTION:
; What the incremental tracker asks to be fired, frame by frame: the actions a
; growing swipe earns, what a reversal or a turn does to the count, which slot
; answers a diagonal, what an implausible jump does, and which options a
; tracker refuses to be built with.
;
; FEATURES & RATIONALE:
; 1. The caller's functions are recorded, so each frame states exactly what was
;    fired: the slot, the finger count, the direction and how many actions.
; 2. The pad has one unit per millimeter unless a test says otherwise, so the
;    travel written here is the travel in millimeters.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

class _GIT_Probe {
	__New(Step := 10, UnitsX := 1, UnitsY := 1) {
		this.Fires := []
		this.Asked := []
		this.Modes := []
		this.Steps := []
		this.Step := Step
		this.Mode := "incremental"
		this.Accept := ""
		this.Answer := ""
		this.Tracker := GestureIncrementalTracker(this.Options(UnitsX, UnitsY))
	}

	Options(UnitsX, UnitsY) {
		return Map("units_x", UnitsX, "units_y", UnitsY,
			"minimums", Map("swipe_minimum_mm", 1.5, "pair_swipe_minimum_mm", 3.0, "pair_diagonal_minimum_mm", 5.0),
			"mode_of", ObjBindMethod(this, "ModeOf"), "step_of", ObjBindMethod(this, "StepOf"),
			"slot_of", ObjBindMethod(this, "SlotOf"), "fire", ObjBindMethod(this, "Fire"))
	}

	ModeOf(Slot) {
		this.Modes.Push(Slot)
		return this.Mode
	}

	StepOf(Slot) {
		this.Steps.Push(Slot)
		return this.Step
	}

	SlotOf(Slot, Fingers, Direction, Dominant) {
		this.Asked.Push(Slot . " " . Fingers . " " . Direction . " [" . Dominant . "]")
		return this.Answer = "" ? {slot: Slot, direction: Direction} : this.Answer.Call(Slot, Direction, Dominant)
	}

	Fire(Slot, Fingers, Direction, Count) {
		Taken := this.Accept = "" ? Count : this.Accept.Call(Count)
		this.Fires.Push(Slot . " " . Fingers . " " . Direction . " x" . Count)
		return Taken
	}

	; One frame; answers what it fired, "" for nothing.
	Move(Dx, Dy := 0, Fingers := 3) {
		Before := this.Fires.Length
		this.Tracker.Update({fingers: Fingers, dx: Dx, dy: Dy})
		Out := ""
		loop this.Fires.Length - Before
			Out .= (Out = "" ? "" : ";") . this.Fires[Before + A_Index]
		return Out
	}
}

_GIT_Refused(Callback, Class, Fragment, Label) {
	Raised := ""
	try Callback()
	catch as Err
		Raised := Err
	AssertTrue(IsObject(Raised), Label . ": it must be refused")
	AssertEqual(Class, Type(Raised), Label . ": the kind of refusal")
	AssertContains(Raised.Message, Fragment, Label . ": the reason")
}





; =================================
; =================================
; ======= 2/ Construction =========
; =================================
; =================================

_GIT_Build(Options) => GestureIncrementalTracker(Options)

_GIT_Construction() {
	Good := _GIT_Probe().Options(1, 1)
	_GIT_Refused(() => GestureIncrementalTracker([]), "TypeError", "needs its options", "no options")
	for _, Name in ["units_x", "units_y"] {
		for _, Bad in [0, -2, "3"] {
			Options := Good.Clone()
			Options[Name] := Bad
			_GIT_Refused(_GIT_Build.Bind(Options), "ValueError", "resolution", Name . " = " . Bad)
		}
		Options := Good.Clone()
		Options.Delete(Name)
		_GIT_Refused(_GIT_Build.Bind(Options), "ValueError", "resolution", Name . " missing")
		Options := Good.Clone()
		Options[Name] := 0.5
		AssertTrue(IsObject(GestureIncrementalTracker(Options)), Name . " under one unit is a resolution")
	}
	for _, Name in ["mode_of", "step_of", "slot_of", "fire"] {
		Options := Good.Clone()
		Options[Name] := "not callable"
		_GIT_Refused(_GIT_Build.Bind(Options), "TypeError", "needs " . Name . ".", Name . " a text")
		Options.Delete(Name)
		_GIT_Refused(_GIT_Build.Bind(Options), "TypeError", "needs " . Name, Name . " missing")
	}
	Options := Good.Clone()
	Options["minimums"] := []
	_GIT_Refused(_GIT_Build.Bind(Options), "TypeError", "swipe minimums", "minimums a list")
	Options.Delete("minimums")
	_GIT_Refused(_GIT_Build.Bind(Options), "TypeError", "swipe minimums", "minimums missing")
}
Test("gesture tracker: a tracker is built only with everything it needs", _GIT_Construction)





; ===============================
; ===============================
; ======= 3/ Stepping ===========
; ===============================
; ===============================

_GIT_Steps() {
	Probe := _GIT_Probe()
	AssertFalse(Probe.Tracker.Fired(), "nothing fired before the first frame")
	Probe.Tracker.Update("")
	AssertFalse(Probe.Tracker.Fired(), "a frame without a swipe is ignored")
	AssertEqual("", Probe.Move(1.4), "under the swipe minimum")
	AssertEqual(0, Probe.Asked.Length, "no slot is named while the axis is undecided")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(1.5), "the first action")
	AssertTrue(Probe.Tracker.Fired(), "the touch has acted")
	AssertEqual("", Probe.Move(11), "not a further step yet")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(11.5), "one step later")
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(31.5), "two steps in one frame")
	AssertEqual("", Probe.Move(29), "drift back under half a step adds nothing")
	AssertEqual("swipe_3_right", Probe.Modes[1], "the mode is the answering slot's")
	AssertEqual("swipe_3_right", Probe.Steps[1], "so is the step")
	AssertEqual("swipe_3_right 3 right []", Probe.Asked[1], "a straight swipe has no dominant fallback")
	AssertTrue(Probe.Tracker.Finish(), "the finished swipe is consumed")
	AssertFalse(Probe.Tracker.Fired(), "the next touch has not acted")
	AssertFalse(Probe.Tracker.Finish(), "nor is it consumed")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(1.5), "a new touch starts from zero")
}
Test("gesture tracker: a swipe earns one action per step", _GIT_Steps)

_GIT_Units() {
	Probe := _GIT_Probe(10, 10, 20)
	AssertEqual("", Probe.Move(14, 0), "14 units are 1.4 mm across")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(15, 0), "15 units are 1.5 mm")
	Probe := _GIT_Probe(10, 10, 20)
	AssertEqual("", Probe.Move(0, -29), "29 units are under 1.5 mm down the pad")
	AssertEqual("swipe_3_up 3 up x1", Probe.Move(0, -30), "30 units are 1.5 mm")
}
Test("gesture tracker: logical units are converted by each axis's resolution", _GIT_Units)

_GIT_Fingers() {
	Probe := _GIT_Probe()
	AssertEqual("", Probe.Move(2.9, 0, 2), "a pair has its own, larger minimum")
	AssertEqual("swipe_2_right 2 right x1", Probe.Move(3, 0, 2), "reached")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(1.5, 0, 3), "a new finger count counts afresh")
	AssertTrue(Probe.Tracker.Fired(), "and the touch has still acted")
	AssertEqual("", Probe.Move(1, 0, 4), "nothing yet for four fingers")
	AssertTrue(Probe.Tracker.Fired(), "a count change keeps what the touch did")
	Probe := _GIT_Probe()
	AssertEqual("", Probe.Move(1, 0, 3), "under the minimum")
	AssertEqual("", Probe.Move(1, 0, 4), "another count, still under")
	AssertFalse(Probe.Tracker.Fired(), "a count change alone is no action")
	AssertEqual("swipe_5_right 6 right x1", Probe.Move(2, 0, 6), "more than five fingers answer as five")
}
Test("gesture tracker: each finger count starts its own count", _GIT_Fingers)

_GIT_Refusals() {
	Probe := _GIT_Probe()
	Probe.Mode := "x1"
	AssertEqual("", Probe.Move(30), "a slot that is not incremental steps nothing")
	AssertEqual(0, Probe.Steps.Length, "and its step is not read")
	AssertFalse(Probe.Tracker.Finish(), "its completed swipe is left to fire")
	for _, Refusal in [0, -1, "yes", 1.5] {
		Probe := _GIT_Probe()
		Probe.Accept := ((Value, *) => Value).Bind(Refusal)
		AssertEqual("swipe_3_right 3 right x2", Probe.Move(11.5), "asked")
		AssertFalse(Probe.Tracker.Fired(), "nothing was accepted: " . Refusal)
		AssertEqual("swipe_3_right 3 right x2", Probe.Move(11.5), "so the same actions are asked again")
	}
	Probe := _GIT_Probe()
	Probe.Accept := (Count) => 1
	AssertEqual("swipe_3_right 3 right x3", Probe.Move(21.5), "three earned")
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(21.5), "one accepted, two still owed")
}
Test("gesture tracker: only accepted actions are counted", _GIT_Refusals)

_GIT_Jump() {
	Probe := _GIT_Probe(1)
	AssertEqual("swipe_3_right 3 right x100", Probe.Move(100), "the largest frame accepted")
	Probe := _GIT_Probe(1)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertEqual("", Probe.Move(101), "a jump of 101 actions is refused")
		AssertEqual("", Probe.Move(2), "and the touch acts no more")
	} finally LoggerClearTestSink()
	Found := ""
	for _, Line in Lines {
		if InStr(Line, "Refused a jump")
			Found := Line
	}
	AssertContains(Found, "Refused a jump of 101 steps on swipe_3_right", "the refusal is logged")
	AssertContains(Found, "gestures.incremental", "under its own tag")
	AssertFalse(Probe.Tracker.Finish(), "nothing was done")
}
Test("gesture tracker: an implausible jump ends the touch", _GIT_Jump)





; ======================================
; ======================================
; ======= 4/ Reversals and turns =======
; ======================================
; ======================================

_GIT_Reversal() {
	Probe := _GIT_Probe()
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(12), "two rightward")
	AssertEqual("", Probe.Move(7.1), "4.9 mm back is drift")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(21.5), "the count goes on from the start")
	AssertEqual("", Probe.Move(16.5), "half a step back reverses, and fires nothing itself")
	AssertEqual("", Probe.Move(15.1), "under the first step the other way")
	AssertEqual("swipe_3_left 3 left x1", Probe.Move(15), "the other direction starts from the turning point")
	AssertEqual("", Probe.Move(20), "half a step back again")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(21.5), "and it fires again")

	Probe := _GIT_Probe()
	AssertEqual("swipe_3_down 3 down x2", Probe.Move(0, 12), "two downward")
	AssertEqual("", Probe.Move(0, 6.9), "back up past half a step")
	AssertEqual("swipe_3_up 3 up x1", Probe.Move(0, 5.4), "upward from the turning point")

	Probe := _GIT_Probe(1)
	AssertEqual("swipe_3_right 3 right x11", Probe.Move(11), "one per millimeter")
	AssertEqual("", Probe.Move(10.1), "0.9 mm back is under the reversal floor")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(12), "still counting")
	AssertEqual("", Probe.Move(11), "1 mm back reverses")
	AssertEqual("swipe_3_left 3 left x1", Probe.Move(9.5), "and leftward starts there")

	Probe := _GIT_Probe()
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(2), "one")
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(22), "going further forward is not a reversal")
}
Test("gesture tracker: coming back half a step reverses the swipe", _GIT_Reversal)

_GIT_LeftwardReversal() {
	Probe := _GIT_Probe(1)
	AssertEqual("swipe_3_left 3 left x11", Probe.Move(-11), "leftward")
	AssertEqual("", Probe.Move(-10), "1 mm back to the right reverses")
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(-8.5), "and rightward starts there")
}
Test("gesture tracker: a leftward swipe reverses at the same distance", _GIT_LeftwardReversal)

; A registry may hold a minimum under a millimeter: travel under one still has
; a direction of its own.
_GIT_FineMinimum() {
	Probe := _GIT_Probe(0.5)
	Options := Probe.Options(1, 1)
	Options["minimums"]["swipe_minimum_mm"] := 0.5
	Probe.Tracker := GestureIncrementalTracker(Options)
	AssertEqual("swipe_3_right 3 right x1", Probe.Move(0.8), "0.8 mm rightward")
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(1.9), "going on is not a reversal")
}
Test("gesture tracker: a swipe under a millimeter keeps its direction", _GIT_FineMinimum)

_GIT_Turn() {
	Probe := _GIT_Probe()
	AssertEqual("swipe_3_right 3 right x2", Probe.Move(12), "rightward")
	AssertEqual("", Probe.Move(12, 40), "turned downward: the count starts from here")
	AssertEqual("", Probe.Move(12, 41), "under the first step downward")
	AssertEqual("swipe_3_down 3 down x1", Probe.Move(12, 41.5), "then the new direction fires")
	AssertTrue(Probe.Tracker.Fired(), "the touch acted")
}
Test("gesture tracker: a swipe that turns counts its new direction from the turn", _GIT_Turn)

_GIT_Diagonal() {
	Probe := _GIT_Probe()
	AssertEqual("", Probe.Move(1, 1), "a diagonal under its own minimum waits")
	AssertEqual("swipe_3_right_down 3 right_down x1", Probe.Move(2, 2), "a bound diagonal fires as itself")
	AssertEqual("swipe_3_right_down 3 right_down [right]", Probe.Asked[1], "its dominant axis is offered")

	Probe := _GIT_Probe()
	Probe.Answer := (Slot, Direction, Dominant) => {slot: "swipe_3_down", direction: Dominant = "" ? Direction : Dominant}
	AssertEqual("swipe_3_down 3 down x1", Probe.Move(2, 3), "an unbound diagonal fires along its dominant axis")
	AssertEqual("swipe_3_down", Probe.Modes[1], "with the answering slot's mode")
	AssertEqual("", Probe.Move(2, 11), "8 mm more along that axis is not a step")
	AssertEqual("swipe_3_down 3 down x1", Probe.Move(2, 11.5), "travel is counted along that axis")

	Probe := _GIT_Probe()
	Probe.Answer := (Slot, Direction, Dominant) => {slot: "shared_slot", direction: Direction}
	AssertEqual("swipe_3_left 3 left x1", Probe.Move(-2), "the swiped slot is fired")
	AssertEqual("shared_slot", Probe.Modes[1], "while the named slot gives the mode")
	AssertEqual("shared_slot", Probe.Steps[1], "and the step")

	Probe := _GIT_Probe()
	Probe.Answer := (Slot, Direction, Dominant) => {slot: Slot, direction: Dominant}
	AssertEqual("swipe_5_down 7 down x1", Probe.Move(2, 3, 7), "the renamed slot keeps the five-finger ceiling")

	for _, Bad in [(*) => "", (*) => {direction: "right"}, (*) => {slot: "swipe_3_right"}] {
		Probe := _GIT_Probe()
		Probe.Answer := Bad
		_GIT_Refused(ObjBindMethod(Probe, "Move", 5), "TypeError", "slot_of must name", "an incomplete answer")
	}
}
Test("gesture tracker: a diagonal answers with the slot slot_of names", _GIT_Diagonal)
