; tests/unit/keyboard/engine/tap_hold/test_roll_waiting_keys.ahk

; ==============================================================================
; MODULE: The keys struck while a typing key is undecided
; DESCRIPTION:
; A letter struck under Space waits in a thread of its own, which takes the
; decision. These are the cases where that thread must do nothing (another
; press's decision, a pause, a press the driver let go of) and those where
; something else goes first: a tap dance, a chord, a tap still being typed.
; Runs on the keyboard of test_roll_press.ahk (_THRO_Desk).
; ==============================================================================

#Requires AutoHotkey v2.0

_THRO_UndecidedOnlyWhileUndecided() {
	Desk := _THRO_Desk()
	Seen := []
	Look := () => Seen.Push(TapHoldRollUndecided())
	AssertFalse(TapHoldRollUndecided())
	Desk.Press("space", "SC039", { Inside: Look, Released: false, Own: Look })
	AssertTrue(Seen[1], "the next letters wait while Space is neither a tap nor a hold")
	AssertFalse(Seen[2], "once Space is Shift, the letters struck under it are typed at once")
	AssertFalse(TapHoldRollUndecided())
}
Test("tap-hold roll: letters wait for the decision, not for the whole hold", _THRO_UndecidedOnlyWhileUndecided)

; A decision meant for another key or another press changes nothing.
_THRO_ForeignDecisionChangesNothing() {
	State := _TapHoldRollState()
	Desk := _THRO_Desk()
	Inside() {
		_TapHoldRollResolve("tap", "enter")
		_TapHoldRollResolve("tap", , , TapHoldNewOwner())
		AssertTrue(TapHoldRollUndecided(), "Space still waits for its own decision")
	}
	Desk.Press("space", "SC039", { Inside: Inside, Released: false })
	AssertEqual("press:space own:pressed", Desk.Joined())
	_TapHoldRollResolve("tap")
	AssertEqual("press:space own:pressed", Desk.Joined())
	AssertEqual(0, State["outcomes"].Count, "a decision with nothing to decide leaves nothing behind")
}
Test("tap-hold roll: only the owner of a press, or a key struck under it, decides it", _THRO_ForeignDecisionChangesNothing)

; The hold could not be pressed from the letter's thread: the owner presses it.
_THRO_FailedPressIsTakenAgain() {
	Desk := _THRO_Desk()
	Fail() {
		throw Error("the modifier was refused")
	}
	Inside() {
		Desk.Steps := [() => Desk.Down.Delete(0x10)]
		AssertContains(_THRO_ErrorOf(() => Desk.Strike("*SC010", 0x10)), "the modifier was refused")
	}
	Result := Desk.Press("space", "SC039", { Inside: Inside, Press: Fail })
	AssertEqual("press:space own:fresh", Desk.Joined(), "the owner is told the modifier is not down yet")
	AssertEqual("hold", Result["decision"])
}
Test("tap-hold roll: a hold whose press failed is not believed down", _THRO_FailedPressIsTakenAgain)

; Space's tap runs a long hotstring; Enter then « a » are struck meanwhile.
_THRO_KeysDuringNestedTapsKeepTheirOrder() {
	Desk := _THRO_Desk()
	Long() {
		Desk.Press("enter", "SC01C", { Tap: () => Desk.Strike("*SC011", 0x11) })
		Desk.Strike("*SC010", 0x10)
		Desk.Log("output")
	}
	Desk.Press("space", "SC039", { Tap: Long })
	AssertEqual("tap:space tap:enter replay:11 output replay:10", Desk.Joined(),
		"each letter follows the tap it was struck in, and none is lost")
}
Test("tap-hold roll: a letter struck after a nested tap still follows the first one", _THRO_KeysDuringNestedTapsKeepTheirOrder)

_THRO_PausedLetterDecidesNothing() {
	Desk := _THRO_Desk()
	WasSuspended := A_IsSuspended
	Inside() {
		Suspend(true)
		try Desk.Strike("*SC010", 0x10)
		finally Suspend(WasSuspended)
		AssertTrue(TapHoldRollUndecided(), "a letter of a paused driver leaves Space undecided")
	}
	Result := Desk.Press("space", "SC039", { Inside: Inside })
	AssertEqual("tap:space", Desk.Joined())
	AssertEqual("tap", Result["decision"])
}
Test("tap-hold roll: a letter struck under a pause decides nothing", _THRO_PausedLetterDecidesNothing)

_THRO_PauseWhileWaitingCancels() {
	Desk := _THRO_Desk()
	WasSuspended := A_IsSuspended
	Inside() {
		Desk.Steps := [() => Suspend(true)]
		Desk.Strike("*SC010", 0x10)
		AssertFalse(TapHoldRollUndecided(), "the pause ends the wait for every later key, before Space comes up")
	}
	try AssertEqual(_THRO_NOTHING, _THRO_Answer(Desk.Press("space", "SC039", { Inside: Inside })))
	finally Suspend(WasSuspended)
	AssertEqual("", Desk.Joined())
	AssertEqual(2, Desk.Looks, "the keyboard is not looked at under the pause")
}
Test("tap-hold roll: a pause while a letter waits cancels the press at once", _THRO_PauseWhileWaitingCancels)

; The press was dropped, and its owner has not seen it yet.
_THRO_DroppedPressTakesNoLetter() {
	State := _TapHoldRollState()
	Desk := _THRO_Desk()
	Inside() {
		_THRO_LetGo()
		Desk.Strike("*SC010", 0x10)
		AssertEqual("space", State["key"], "the letter decides nothing for a press that is over")
		AssertEqual(0, State["queue"].Length)
	}
	AssertEqual(_THRO_NOTHING, _THRO_Answer(Desk.Press("space", "SC039", { Inside: Inside })))
	AssertEqual("", Desk.Joined())
}
Test("tap-hold roll: a letter never joins a press the driver let go of", _THRO_DroppedPressTakesNoLetter)

; The modifier table, read once per struck key: there the driver can let go.
class _THRO_CutTable extends Array {
	__Enum(Count) {
		_THRO_LetGo()
		return super.__Enum(Count)
	}
}

_THRO_LetterDroppedAsItArrives() {
	_THRO_WithGlobals(_THRO_LetterDroppedAsItArrivesBody)
}
_THRO_LetterDroppedAsItArrivesBody() {
	global TAPHOLD_ROLL_MODIFIER_BITS
	State := _TapHoldRollState()
	Desk := _THRO_Desk()
	Late := []
	Tap() {
		global TAPHOLD_ROLL_MODIFIER_BITS
		TAPHOLD_ROLL_MODIFIER_BITS := _THRO_CutTable(TAPHOLD_ROLL_MODIFIER_BITS*)
		Desk.Strike("*SC010", 0x10)
		Late.Push(State["late"].Length)
	}
	Desk.Press("space", "SC039", { Tap: Tap })
	AssertEqual("tap:space", Desk.Joined())
	AssertEqual(0, Late[1], "a letter whose own thread was dropped waits for nothing")
}
Test("tap-hold roll: a letter dropped as it arrives is not queued", _THRO_LetterDroppedAsItArrives)

; CapsLock tapped once, waiting for a second tap, then a letter.
; @param Cut {Func|0} What the dance's own output does to the driver.
_THRO_DanceGoesBeforeTheLetter(Cut, Expected) {
	WasSuspended := A_IsSuspended
	Desk := _THRO_Desk()
	Body(World) {
		global _TapDanceTapSink
		_TapDanceTapSink := (Dance, Slot, ActionId) => (Desk.Log("dance:" . ActionId), Cut ? Cut.Call() : 0)
		_TTD_Play(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		AssertTrue(TapHoldRollUndecided(), "the letter waits for what the dance types")
		Desk.Strike("*SC010", 0x10)
	}
	try _TTD_With(_TTD_Caps(), Body)
	finally Suspend(WasSuspended)
	AssertEqual(Expected, Desk.Joined())
}
Test("tap-hold roll: a letter follows what a tap dance had to type",
	_THRO_DanceGoesBeforeTheLetter.Bind(0, "dance:enter replay:10"))
Test("tap-hold roll: a tap dance that pauses the driver stops the letter",
	_THRO_DanceGoesBeforeTheLetter.Bind(() => Suspend(true), "dance:enter"))
Test("tap-hold roll: a tap dance during which the driver lets go stops the letter",
	_THRO_DanceGoesBeforeTheLetter.Bind(_THRO_LetGo, "dance:enter"))

; A chord of key combinations is under way: its queue sends the letter, in order.
_THRO_ChordTakesTheLetter() {
	Desk := _THRO_Desk()
	Body(World, Ports) {
		global _KeyCombinationChordOwner, _KeyCombinationChordBusy, _KeyCombinationChordQueue
		Real := _KeyCombinationChordPorts()
		SavedDrain := Real["arm_drain"]
		try {
			Real["arm_drain"] := Ports["arm_drain"]
			_KeyCombinationChordOwner := TapHoldNewOwner(), _KeyCombinationChordBusy := true
			AssertTrue(TapHoldRollUndecided())
			Desk.Strike("^SC010", 0x10)
			AssertEqual(1, _KeyCombinationChordQueue.Length, "the chord has the letter")
			AssertEqual("{Blind}^{SC010}", TapHoldRollReplayKeys(_KeyCombinationChordQueue[1]), "under its Ctrl")
			AssertEqual(1, World.Drains)
		} finally Real["arm_drain"] := SavedDrain
	}
	_KCCE_With(Map(), false, Body)
	AssertEqual("", Desk.Joined(), "and the letter is not sent before the chord's keys")
}
Test("tap-hold roll: a letter struck during a chord joins the chord's queue", _THRO_ChordTakesTheLetter)
