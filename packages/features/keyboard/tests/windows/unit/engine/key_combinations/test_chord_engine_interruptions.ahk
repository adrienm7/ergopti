; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_engine_interruptions.ahk

; ==============================================================================
; MODULE: Key Chord Engine Interruptions
; DESCRIPTION:
; What becomes of the keys when one thread of the chord engine starts in the
; middle of another: a letter, a look or a drain while a press is handled. Each
; key struck must reach the application once, in the order it was struck, or run
; its chord. Like AutoHotkey, the keyboard of these tests starts no thread
; inside a critical section: it comes as soon as the section is over.
; ==============================================================================

#Requires AutoHotkey v2.0

class KCEI_Keyboard {
	Now := 1000, Held := Map(), Sent := "", Armed := false, Cuts := Map(), Late := []

	; Start runs once, right after the engine next asked Port, or "any": at once,
	; or after the critical section that keeps it out.
	Cut(Port, Start) => this.Cuts[Port] := Start
	At(Port, Answer) {
		for Name in [Port, "any"] {
			if !this.Cuts.Has(Name)
				continue
			Start := this.Cuts.Delete(Name)
			if A_IsCritical
				this.Late.Push(Start)
			else
				Start.Call()
		}
		return Answer
	}
	Ports() => Map("tick", () => this.At("tick", this.Now), "is_held", (Id) => this.At("is_held", this.Held.Has(Id)),
		"send", (Keys) => this.Sent .= " " . Keys, "run_action", (First, Second, Action) => this.Sent .= " " . Action,
		"arm_poll", (On) => 0, "arm_drain", () => this.Armed := true)

	; A press as AutoHotkey gives it: the criterion, the key down, the handler.
	Press(Id) {
		if this.Asks(Id)
			this.Handles(Id)
		this.Rest()
	}
	Asks(Id) => (Owned := KeyCombinationOwnsHotkey("*" . KCEI_Scan(Id)), this.Held[Id] := true, Owned)
	Handles(Id) => KeyCombinationFireHotkey("*" . KCEI_Scan(Id))
	Letter(Scan) => KeyCombinationChordIsBusy() ? KeyCombinationChordInterrupt(Scan) : this.Sent .= " itself"
	Look() => (KeyCombinationChordTick(), this.Rest())
	Drain() {
		while this.Armed
			this.Armed := false, KeyCombinationChordDrain()
	}
	; What a critical section kept out starts now.
	Rest() {
		while this.Late.Length
			this.Late.RemoveAt(1).Call()
	}
}
KCEI_Scan(Id) {
	global _KeyCombinationScanNames
	return _KeyCombinationScanNames[Id]
}

; Runs Body on a keyboard with « Caps Lock and Tab » as the only chord.
_KCEI_World(Body) {
	KCX_World(_KCEI_WorldBody.Bind(Body))
}
_KCEI_WorldBody(Body) {
	Keyboard := KCEI_Keyboard(), Ports := Keyboard.Ports()
	IsDown := (Scan) => Scan != "SC138" && Keyboard.Held.Has(KeyCombinationKeyOfHotkey(Scan))
	_KeyCombinationChordsSwap(_KeyCombinationChordsCandidate(Map("caps_lock_then_tab", "copy"), KeyCombinationChordSettings(100, 0)))
	KCX_Watch(Map("_KeyCombinationChordPorts", (*) => Ports, "KS_IsDown", IsDown, "KS_IsHeld", IsDown, "LoggerInfo", 0,
		"KeyCombinationFire", (Id) => _KeyCombinationTaken.Has(Id) ? (Keyboard.Sent .= " pair:" . Id, "tap") : ""), (*) => Body.Call(Keyboard))
}

_KCEI_LateDrain() {
	_KCEI_World(_KCEI_LateDrainBody)
}
_KCEI_LateDrainBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Press("enter")
	; A letter interrupts the drain, which then sends it too: the drain the letter
	; armed has nothing left to do.
	Keyboard.Armed := false, Keyboard.Cut("is_held", () => Keyboard.Letter(0x010))
	KeyCombinationChordDrain()
	Before := " {Blind}{SC03A down} {Blind}{SC01C down} {Blind}{SC010}"
	AssertEqual(Before . " 1", Keyboard.Sent . " " . Keyboard.Armed, "prerequisite: everything is sent, and a drain is still to come")
	Keyboard.Held.Clear(), Keyboard.Press("caps_lock")
	Keyboard.Drain()
	AssertTrue(KeyCombinationChordIsBusy(), "the next first key still waits for its partner")
	Keyboard.Now += 101, Keyboard.Look()
	AssertEqual(Before . " {Blind}{SC03A down}", Keyboard.Sent, "and is sent on when none came")
}
Test("key chord interruptions: a drain that comes late loses no waiting key", _KCEI_LateDrain)

_KCEI_SentOnce() {
	_KCEI_World(_KCEI_SentOnceBody)
}
_KCEI_SentOnceBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Now += 101
	; The look first asks whether the key is held; the wait then ends, and asks again.
	Keyboard.Cut("is_held", () => Keyboard.Cut("is_held", () => (Keyboard.Letter(0x010), Keyboard.Drain())))
	Keyboard.Look()
	AssertEqual(" {Blind}{SC03A down} itself", Keyboard.Sent, "the key is sent once, then the letter")
}
Test("key chord interruptions: a letter struck as a wait ends does not send its key twice", _KCEI_SentOnce)

_KCEI_PressAsTheWaitEnds() {
	_KCEI_World(_KCEI_PressAsTheWaitEndsBody)
}
_KCEI_PressAsTheWaitEndsBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Now += 101
	; AutoHotkey asks the criterion while the first key is sent, and calls the
	; handler once the look is over.
	Asked := _KCEI_DuringSend(Keyboard, () => Keyboard.Asks("space"))
	AssertEqual(1, Asked, "prerequisite: the chords take the key")
	AssertFalse(KeyCombinationChordIsBusy(), "prerequisite: and are over when it is handled")
	Keyboard.Handles("space"), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A down} {Blind}{SC039 down}", Keyboard.Sent, "the key is sent on")
	AssertFalse(KeyCombinationChordIsBusy(), "and typing is free")
}
; Looks at the wait, or runs Work, and asks Question from inside the first send.
_KCEI_DuringSend(Keyboard, Question, Work := KeyCombinationChordTick) {
	Answer := ""
	Ports := Keyboard.Ports(), Send := Ports["send"]
	Ports["send"] := (Keys) => (Send.Call(Keys), Answer == "" ? Answer := Question.Call() : 0)
	Work.Call(Ports)
	return Answer
}
Test("key chord interruptions: a key struck as a wait ends is not lost", _KCEI_PressAsTheWaitEnds)

_KCEI_PairAsTheWaitEnds() {
	_KCEI_World(_KCEI_PairAsTheWaitEndsBody)
}
_KCEI_PairAsTheWaitEndsBody(Keyboard) {
	KCX_Assign(Map("caps_lock_then_space", "copy"), Map())
	Keyboard.Press("caps_lock"), Keyboard.Now += 101
	_KCEI_DuringSend(Keyboard, () => Keyboard.Asks("space"))
	Keyboard.Handles("space"), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A down} pair:space", Keyboard.Sent, "its pair takes it, as if struck just after")
	; The next press comes with the first key up: the pair's last one is over.
	Keyboard.Held.Clear(), Keyboard.Sent := ""
	Keyboard.Press("caps_lock"), Keyboard.Now += 101, Keyboard.Held.Delete("caps_lock")
	_KCEI_DuringSend(Keyboard, () => Keyboard.Asks("space"))
	Keyboard.Handles("space"), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A} {Blind}{SC039 down}", Keyboard.Sent, "without its first key, it is itself")
}
Test("key chord interruptions: a second key struck as a wait ends runs its pair", _KCEI_PairAsTheWaitEnds)

_KCEI_RepeatAsTheWaitEnds() {
	_KCEI_World(_KCEI_RepeatAsTheWaitEndsBody)
}
_KCEI_RepeatAsTheWaitEndsBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Now += 50
	; The waiting key repeats, comes up and is sent on before the repeat is handled.
	AssertEqual(1, Keyboard.Asks("caps_lock"), "prerequisite: the chords take the repeat")
	Keyboard.Held.Clear(), Keyboard.Look()
	Keyboard.Handles("caps_lock"), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A}", Keyboard.Sent, "a repeat adds no second press")
	Keyboard.Sent := "", Keyboard.Press("caps_lock"), Keyboard.Press("tab")
	AssertEqual(1, Keyboard.Asks("tab"), "prerequisite: a chord takes the repeats of its keys")
	Keyboard.Held.Clear(), Keyboard.Look()
	Keyboard.Handles("tab"), Keyboard.Drain()
	AssertEqual(" copy", Keyboard.Sent, "nor does one that comes after the chord")
}
Test("key chord interruptions: a repeat handled after its key came up types nothing", _KCEI_RepeatAsTheWaitEnds)

_KCEI_LetterBeforeTheWait() {
	_KCEI_World(_KCEI_LetterBeforeTheWaitBody)
}
_KCEI_LetterBeforeTheWaitBody(Keyboard) {
	Keyboard.Cut("tick", () => Keyboard.Letter(0x010))
	Keyboard.Press("caps_lock"), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A down} {Blind}{SC010}", Keyboard.Sent, "the first key, then the letter")
	Keyboard.Sent := "", Keyboard.Held.Clear(), Keyboard.Press("caps_lock")
	Keyboard.Cut("is_held", () => Keyboard.Letter(0x011))
	Keyboard.Letter(0x010), Keyboard.Rest(), Keyboard.Drain()
	AssertEqual(" {Blind}{SC03A down} {Blind}{SC010} {Blind}{SC011}", Keyboard.Sent, "and two letters in their order")
}
Test("key chord interruptions: letters struck around a first key keep their order", _KCEI_LetterBeforeTheWait)

_KCEI_ChordAtTheLimit() {
	_KCEI_World(_KCEI_ChordAtTheLimitBody)
}
_KCEI_ChordAtTheLimitBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Now += 100
	; The look that finds the wait too long starts while the second key is handled.
	Keyboard.Cut("tick", () => (Keyboard.Now += 1, KeyCombinationChordTick()))
	Keyboard.Press("tab"), Keyboard.Drain()
	AssertEqual(" copy", Keyboard.Sent, "the chord runs and its first key is not typed as well")
}
Test("key chord interruptions: a chord at the limit of its delay does not type its first key", _KCEI_ChordAtTheLimit)

_KCEI_WaitDuringALook() {
	_KCEI_World(_KCEI_WaitDuringALookBody)
}
_KCEI_WaitDuringALookBody(Keyboard) {
	_KeyCombinationChordsSwap(_KeyCombinationChordsCandidate(Map("caps_lock_then_tab", "copy", "escape_then_enter", "paste"), KeyCombinationChordSettings(100, 0)))
	Keyboard.Press("caps_lock"), Keyboard.Press("tab"), Keyboard.Held.Clear()
	; The look that finds both keys of the chord up is cut by the next first key.
	Keyboard.Cut("any", () => Keyboard.Press("escape"))
	Keyboard.Look()
	AssertEqual(" copy 1", Keyboard.Sent . " " . KeyCombinationChordIsBusy(), "the key waits, unsent")
	Keyboard.Press("enter")
	AssertEqual(" copy paste", Keyboard.Sent, "for the chord it begins")
}
Test("key chord interruptions: a first key struck during a look begins its own wait", _KCEI_WaitDuringALook)

_KCEI_PauseDuringADrain() {
	global _TH_SyntheticEpoch
	Epoch := _TH_SyntheticEpoch
	try {
		for Pause in [() => _TH_SyntheticEpoch += 1, () => (Suspend(true), 1)]
			_KCEI_World(_KCEI_PauseDuringADrainBody.Bind(Pause))
	} finally {
		Suspend(false)
		_TH_SyntheticEpoch := Epoch
	}
}
_KCEI_PauseDuringADrainBody(Pause, Keyboard) {
	KCX_Assign(Map("caps_lock_then_space", "copy"), Map())
	Keyboard.Press("caps_lock"), Keyboard.Letter(0x010), Keyboard.Press("space"), Keyboard.Sent := ""
	_KCEI_DuringSend(Keyboard, Pause, KeyCombinationChordDrain)
	Suspend(false)
	AssertEqual(" {Blind}{SC010}", Keyboard.Sent, "the pause ends the drain")
	AssertEqual(0, KeyCombinationOwns("space"), "and Space, still held after it, repeats as itself: no pair took it")
}
Test("key chord interruptions: a pause during a drain gives the keys left to no pair", _KCEI_PauseDuringADrain)

_KCEI_PauseBeforeAPress() {
	global _TH_SyntheticEpoch
	Epoch := _TH_SyntheticEpoch
	try _KCEI_World(_KCEI_PauseBeforeAPressBody)
	finally _TH_SyntheticEpoch := Epoch
}
_KCEI_PauseBeforeAPressBody(Keyboard) {
	Keyboard.Press("caps_lock"), Keyboard.Press("enter"), Keyboard.Asks("space")
	; The pause, and the look that clears the batch, come once the handler knows it.
	KCX_Watch(Map("_KeyCombinationChordCurrentOwner", _KCEI_OwnerThenPause), (*) => Keyboard.Handles("space"))
	Keyboard.Drain(), Keyboard.Held.Clear()
	AssertEqual(" {Blind}{SC03A down}", Keyboard.Sent, "nothing more is sent")
	AssertEqual(0, Keyboard.Asks("enter"), "and no key is taken for a batch that is gone")
}
_KCEI_OwnerThenPause(Ports) {
	global _TH_SyntheticEpoch, _KeyCombinationChordOwner
	Owner := _KeyCombinationChordOwner
	_TH_SyntheticEpoch += 1
	_KeyCombinationChordRetire(Owner, Ports)
	return Owner
}
Test("key chord interruptions: a pause just before a press is handled frees the keyboard", _KCEI_PauseBeforeAPress)

_KCEI_LetterBehindAPair() {
	_KCEI_World(_KCEI_LetterBehindAPairBody)
}
_KCEI_LetterBehindAPairBody(Keyboard) {
	KCX_Assign(Map("caps_lock_then_space", "copy"), Map())
	Keyboard.Press("caps_lock"), Keyboard.Press("space"), Keyboard.Letter(0x010), Keyboard.Sent := ""
	; A letter struck while the pair runs, with one still queued behind the pair.
	KCX_Watch(Map("KeyCombinationFire", (Id) => (Keyboard.Sent .= " pair:" . Id, Keyboard.Letter(0x011))), (*) => Keyboard.Drain())
	AssertEqual(" pair:space {Blind}{SC010} {Blind}{SC011}", Keyboard.Sent, "it does not pass the one struck before it")
}
Test("key chord interruptions: a letter struck while a pair runs stays behind the queue", _KCEI_LetterBehindAPair)

; The engine as the driver runs it: the system's clock, and one event per key given back.
_KCX_RealPorts() {
	Ports := _KeyCombinationChordPorts(), Sent := []
	Before := A_TickCount, Now := Ports["tick"].Call()
	AssertTrue(Now >= Before && Now <= A_TickCount, "a delay is counted on the system's clock")
	SendEvent.DefineProp("Call", {call: (This, Keys) => Sent.Push(Keys)})
	try Ports["send"].Call("{Blind}{sc010 down}")
	finally SendEvent.DeleteProp("Call")
	AssertEqual("1 {Blind}{sc010 down}", Sent.Length . " " . Sent[1], "a key that waited is given back to Windows as it is")
}
Test("chord engine: the driver's own ports give a waiting key back to Windows", _KCX_RealPorts)
