; tests/unit/keyboard/engine/tap_hold/test_roll_press.ahk

; ==============================================================================
; MODULE: One press of a typing key, from its key-down to its release
; DESCRIPTION:
; The owner of a press (TapHoldOwnRoll) can be interrupted anywhere: a pause, a
; lock, another typing key, a wait that fails. Whatever happens, a press the
; driver let go of types nothing, presses nothing and leaves nothing for the next
; press: no key that waits, no decision, no claim on the key's repeats.
; ==============================================================================

#Requires AutoHotkey v2.0

; One keyboard, clock and screen, and everything that was asked of them.
class _THRO_Desk {
	Down := Map()
	Now := 1000
	Events := []
	Waits := []
	Sleeps := []
	Looks := 0
	Ticks := 0
	; What happens at each sleep of a waiting key's thread, in order.
	Steps := []

	Log(Text) => this.Events.Push(Text)

	Joined() => _THRO_Words(this.Events)

	Tick() {
		this.Ticks += 1
		return this.Now
	}

	Replay(Keys) => this.Log("replay:" . _THR_Join(Keys))

	KeyPorts() {
		Desk := this
		Look(Sc) {
			Desk.Looks += 1
			return Desk.Down.Has(Sc)
		}
		Pause(Ms) {
			Desk.Sleeps.Push(Ms)
			if (Desk.Steps.Length == 0)
				throw Error("a waiting key looked again after its scenario ended")
			Desk.Steps.RemoveAt(1).Call()
		}
		return Map("is_down", Look, "tick", () => Desk.Tick(), "sleep", Pause,
			"modifiers", () => 0, "replay", (Keys) => Desk.Replay(Keys))
	}

	; A character key goes down.
	Strike(Name, Sc) {
		this.Down[Sc] := true
		TapHoldRollOtherKey(Name, this.KeyPorts())
	}

	; Presses KeyId. Options: Inside (runs in the first wait), Released (what that
	; wait answers), Seconds, Owner, Tap, Press, Own, Tick.
	Press(KeyId, KeyName, Options := {}) {
		Desk := this
		First := true
		Wait(Name, Seconds) {
			Desk.Waits.Push(Name . ":" . Round(Seconds * 1000))
			if !First
				return true
			First := false
			if Options.HasOwnProp("Inside")
				Options.Inside.Call()
			return Options.HasOwnProp("Released") ? Options.Released : true
		}
		Extra(Name) => Options.HasOwnProp(Name) ? Options.%Name%.Call() : 0
		this.Down[_TapHoldScanCodeOf(KeyId)] := true
		return TapHoldOwnRoll(KeyId, KeyName, Options.HasOwnProp("Seconds") ? Options.Seconds : 0.2,
			() => (Desk.Log("tap:" . KeyId), Extra("Tap")),
			() => (Desk.Log("press:" . KeyId), Extra("Press"), true),
			(Pressed) => (Desk.Log("own:" . (Pressed ? "pressed" : "fresh")), Extra("Own")),
			Map("wait_release", Wait, "tick", () => (Extra("Tick"), Desk.Tick()), "replay", (Keys) => Desk.Replay(Keys)),
			Options.HasOwnProp("Owner") ? Options.Owner : 0)
	}
}

_THRO_Words(Parts) {
	Text := ""
	for Part in Parts
		Text .= (Text == "" ? "" : " ") . Part
	return Text
}

_THRO_Answer(Result) {
	return "activated=" . Result["activated"] . " tap=" . Result["tap"] . " decision=" . Result["decision"]
}

global _THRO_NOTHING := "activated=0 tap=0 decision="

; What every pause, lock and shutdown does to the presses under way.
_THRO_LetGo() {
	global _TH_SyntheticEpoch
	_TH_SyntheticEpoch += 1
}

; The claims of the presses, which can be interrupted as the real ones are.
class _THRO_Claims extends Map {
	Made := 0
	OnClaim := 0
	__Item[KeyId] {
		get => super[KeyId]
		set {
			this.Made += 1
			super[KeyId] := value
			if this.OnClaim
				this.OnClaim.Call()
		}
	}
}

; @param Step {String} Where the press is cut: "start", "tick" or "claim".
; @param Cut {Func} How: a pause, or the driver letting go of everything.
_THRO_CutPress(Step, Cut) {
	global _TH_OwnedPresses
	Saved := _TH_OwnedPresses, WasSuspended := A_IsSuspended, WasCritical := A_IsCritical
	Claims := _THRO_Claims(), Desk := _THRO_Desk()
	Options := { Owner: TapHoldNewOwner() }
	try {
		_TH_OwnedPresses := Claims
		switch Step {
			case "start": Cut.Call()
			case "tick": Options.Tick := Cut
			case "claim": Claims.OnClaim := Cut
		}
		AssertEqual(_THRO_NOTHING, _THRO_Answer(Desk.Press("space", "SC039", Options)), Step)
		AssertEqual(WasCritical, A_IsCritical, Step . ": the thread can be interrupted again")
	} finally {
		Suspend(WasSuspended)
		_TH_OwnedPresses := Saved
	}
	AssertEqual("", Desk.Joined(), Step . ": nothing typed, pressed or held")
	AssertEqual(0, Desk.Waits.Length, Step . ": nothing waited for")
	AssertEqual(Step == "start" ? 0 : 1, Desk.Ticks, Step . ": the press goes no further than its cut")
	AssertEqual(Step == "claim" ? 1 : 0, Claims.Made, Step . ": a press cut before its claim keeps none of its repeats")
	AssertEqual(0, Claims.Count, Step . ": no claim is left")
	AssertFalse(TapHoldRollUndecided(), Step)
}
for _THRO_Step in ["start", "tick", "claim"] {
	Test("tap-hold roll: a pause at the " . _THRO_Step . " of a press cancels it", _THRO_CutPress.Bind(_THRO_Step, () => Suspend(true)))
	Test("tap-hold roll: a press dropped at its " . _THRO_Step . " does nothing", _THRO_CutPress.Bind(_THRO_Step, _THRO_LetGo))
}

; The press is dropped while it types its tap or presses its hold.
_THRO_DroppedByItsOwnOutput() {
	Desk := _THRO_Desk()
	AssertEqual(_THRO_NOTHING, _THRO_Answer(Desk.Press("space", "SC039", { Tap: _THRO_LetGo })))
	AssertEqual("tap:space", Desk.Joined())
	Desk := _THRO_Desk()
	AssertEqual(_THRO_NOTHING, _THRO_Answer(Desk.Press("space", "SC039", { Released: false, Press: _THRO_LetGo })))
	AssertEqual("press:space", Desk.Joined(), "a hold the driver already lifted is not owned again")
}
Test("tap-hold roll: a press dropped by its own output has no result", _THRO_DroppedByItsOwnOutput)

; How long the key was down when the next one was struck decides, per key.
_THRO_ThresholdIsTheKeysOwn() {
	for Row in [[0.2, 200, "tap"], [0.2, 201, "hold"], [2, 2000, "tap"], [2, 2001, "hold"], [0.05, 50, "tap"], [0.05, 51, "hold"]] {
		Desk := _THRO_Desk(), Ms := Row[2]
		Desk.Steps := [() => Desk.Now := 1000 + Ms, () => Desk.Down.Delete(0x39)]
		Result := Desk.Press("space", "SC039", { Seconds: Row[1], Inside: () => Desk.Strike("*SC010", 0x10) })
		AssertEqual(Row[3], Result["decision"], Row[1] . " s, after " . Ms . " ms")
		AssertEqual(Row[3] == "tap" ? "tap:space replay:10" : "press:space replay:10 own:pressed", Desk.Joined())
		AssertEqual("SC039:" . Round(Row[1] * 1000), Desk.Waits[1])
		AssertEqual(5, Desk.Sleeps[1], "a waiting letter is late by no more than one look, 5 ms")
	}
}
Test("tap-hold roll: a key is its hold just past its own threshold", _THRO_ThresholdIsTheKeysOwn)

_THRO_NextTypingKeyDecidesTheFirst() {
	Desk := _THRO_Desk()
	Answers := []
	First := Desk.Press("space", "SC039", { Inside: () => Answers.Push(_THRO_Answer(Desk.Press("enter", "SC01C"))) })
	AssertEqual("tap:space tap:enter", Desk.Joined(), "the space is typed before the line break struck after it")
	AssertEqual("activated=0 tap=0 decision=tap", Answers[1])
	AssertEqual("activated=0 tap=0 decision=tap", _THRO_Answer(First), "the first key knows it was typed")
}
Test("tap-hold roll: a typing key struck under another one types it first", _THRO_NextTypingKeyDecidesTheFirst)

; The same key by another of its hotkeys: each press has one decision, its own.
_THRO_SameKeyTwice() {
	State := _TapHoldRollState()
	Desk := _THRO_Desk()
	Left := []
	Inner() {
		Desk.Press("space", "SC039", { Inside: () => Left.Push(State["outcomes"].Count) })
	}
	Result := Desk.Press("space", "SC039", { Inside: Inner })
	AssertEqual("tap:space tap:space", Desk.Joined())
	AssertEqual(0, Left[1], "a new press starts with no decision")
	AssertEqual(_THRO_NOTHING, _THRO_Answer(Result), "the first press never takes the second's decision")
}
Test("tap-hold roll: a second press of the same key keeps its decision to itself", _THRO_SameKeyTwice)

; Typed by the keys rolling on while Space is still down: wait until it is up.
_THRO_TypedWhileDownWaitsForItsRelease() {
	Desk := _THRO_Desk()
	Desk.Steps := [() => Desk.Strike("*SC011", 0x11)]
	Result := Desk.Press("space", "SC039", { Released: false, Inside: () => Desk.Strike("*SC010", 0x10) })
	AssertEqual("tap:space replay:10+11", Desk.Joined())
	AssertEqual("activated=0 tap=0 decision=tap", _THRO_Answer(Result))
	AssertEqual("SC039:200 SC039:" . STUCK_MODIFIER_RELEASE_TIMEOUT_SEC * 1000, _THRO_Words(Desk.Waits),
		"the press lasts until the key is up, or its repeats would type more spaces")
	AssertEqual(2, Desk.Looks, "the first letter looks at nothing more once the second decided")
	AssertEqual(0, _TapHoldRollState()["queue"].Length, "and nothing is left waiting")
	Desk := _THRO_Desk()
	Desk.Press("space", "SC039")
	AssertEqual(1, Desk.Waits.Length, "a key already up is not waited for again")
	AssertEqual("tap:space", Desk.Joined(), "with no key waiting, nothing is sent again")
}
Test("tap-hold roll: a key typed while down is owned until it comes up", _THRO_TypedWhileDownWaitsForItsRelease)

; A wait that fails while a letter waits: the error is told, and that letter does
; not come back under the next press, where it would be text nobody typed.
_THRO_FailedWaitLeavesNothing() {
	State := _TapHoldRollState()
	Desk := _THRO_Desk()
	Fail() {
		throw Error("the keyboard cannot be read")
	}
	Desk.Steps := [Fail]
	AssertEqual("Error|the keyboard cannot be read", SubStr(_THRO_ErrorOf(
		() => Desk.Press("space", "SC039", { Inside: () => Desk.Strike("*SC010", 0x10) })), 1, 33))
	AssertEqual("", Desk.Joined())
	AssertFalse(TapHoldPressIsOwned("space"))
	AssertFalse(IsObject(State["owner"]), "no press owns the keyboard")
	AssertEqual(0, State["owner"])
	Desk.Strike("*SC011", 0x11)
	AssertEqual("replay:11", Desk.Joined(), "the next letter is itself, at once")

	Desk := _THRO_Desk()
	Desk.Steps := [() => Desk.Down.Delete(0x12)]
	Desk.Press("space", "SC039", { Inside: () => Desk.Strike("*SC012", 0x12) })
	AssertEqual("press:space replay:12 own:pressed", Desk.Joined(), "the next press waits for its own letters only")
}
Test("tap-hold roll: a wait that fails leaves no key behind", _THRO_FailedWaitLeavesNothing)

; The decisions of the presses, which tell whether a thread could cut in.
class _THRO_Outcomes extends Map {
	Interruptible := 0
	Deleted := 0
	Delete(KeyId) {
		this.Deleted += 1
		if !A_IsCritical
			this.Interruptible += 1
		return super.Delete(KeyId)
	}
}

_THRO_PressEndsInOneStep() {
	State := _TapHoldRollState()
	Saved := State["outcomes"], Outcomes := _THRO_Outcomes()
	try {
		State["outcomes"] := Outcomes
		_THRO_Desk().Press("space", "SC039")
	} finally State["outcomes"] := Saved
	AssertEqual(1, Outcomes.Deleted, "the decision is forgotten with its press")
	AssertEqual(0, Outcomes.Count)
	AssertEqual(0, Outcomes.Interruptible, "no key can cut in between the end of a press and its decision")
}
Test("tap-hold roll: a press ends in one step", _THRO_PressEndsInOneStep)

_THRO_PortsMissingFallBack() {
	AssertEqual("own", _TapHoldRollPort(0, "tick", "own"))
	AssertEqual("own", _TapHoldRollPort(Map("sleep", "theirs"), "tick", "own"))
	AssertEqual("theirs", _TapHoldRollPort(Map("tick", "theirs"), "tick", "own"))
}
Test("tap-hold roll: a missing port is the driver's own", _THRO_PortsMissingFallBack)
