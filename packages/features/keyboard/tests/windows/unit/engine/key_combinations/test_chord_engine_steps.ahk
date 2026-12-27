; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_engine_steps.ahk

; ==============================================================================
; MODULE: Key Chord Engine Steps
; DESCRIPTION:
; The wait for a chord, step by step: a first key waits, a second one completes
; the chord or sends both on, letters queue behind, and everything ends when the
; keys come up. Then the same steps with a pause landing in each of them: the
; batch of before must send, run and arm nothing more, and must not touch the
; batch the resumed driver has already begun.
; ==============================================================================

#Requires AutoHotkey v2.0

; The keyboard and the outside of the engine. At runs During right after the nth
; time the engine asked something of them or checked its own authority. What it
; does next is late, unless it had just made sure that it may.
class KCES_Stage {
	Now := 1000, Held := Map(), AltGr := false, Events := "", Steps := 0, At := 0, During := 0, Checks := 0, CriticalChecks := 0, JustChecked := false

	Step(Text, Answer := 0, IsCheck := false) {
		if (Text != "")
			this.Events .= " " . (this.At && this.Steps >= this.At && !this.JustChecked && Text != "poll 0" ? "LATE " : "") . Text . (A_IsCritical ? "!" : "")
		this.Steps += 1
		if (this.Steps == this.At)
			this.JustChecked := IsCheck, this.During.Call()
		return Answer
	}
	Ports() => Map("tick", () => this.Step("", this.Now), "is_held", (Id) => this.Step("", this.Held.Has(Id)),
		"send", (Keys) => this.Step(Keys . " at " . A_SendLevel . " as " . _KeyCombinationChordReplaying),
		"run_action", (First, Second, Action) => this.Step("runs " . First . "+" . Second . "=" . Action),
		"arm_poll", (On) => this.Step("poll " . On), "arm_drain", () => this.Step("drain"))
	; The engine's own check. Outside a critical section, a pause may land after it.
	IsCurrent(Owner) {
		_KeyCombinationChordIsCurrent.DeleteProp("Call")
		try Current := _KeyCombinationChordIsCurrent(Owner)
		finally _KeyCombinationChordIsCurrent.DefineProp("Call", { Call: (Self, Owner) => this.IsCurrent(Owner) })
		this.Checks += 1, this.CriticalChecks += A_IsCritical ? 1 : 0
		return A_IsCritical ? Current : this.Step("", Current, true)
	}
	; Presses Id as AutoHotkey does: the criterion, the handler, then the key is down.
	Press(Id) => (this.Ask(Id), this.Handle(Id))
	Ask(Id) => KeyCombinationChordOwns(Id)
	Handle(Id) => (Answer := KeyCombinationChordHandle(Id), this.Held[Id] := true, Answer)
	Told(Answer) => KCX_Told(Answer) . " |" . this.Events . " | " . _KCES_State()
}

_KCES_State() {
	global _KeyCombinationChordWaiting, _KeyCombinationChordWaitAt, _KeyCombinationChordTaken, _KeyCombinationChordQueue
	global _KeyCombinationChordBusy, _KeyCombinationChordReplaying
	return "waiting '" . _KeyCombinationChordWaiting . "' taken " . KCX_Told(_KeyCombinationChordTaken) . " queue " . KCX_Told(_KeyCombinationChordQueue)
		. (_KeyCombinationChordBusy ? " busy" : "") . (_KeyCombinationChordReplaying == "" ? "" : " replaying " . _KeyCombinationChordReplaying)
}

; Runs Body on a stage with « Caps Lock and Tab » as the only chord.
_KCES_World(Body) {
	KCX_World(_KCES_WorldBody.Bind(Body))
}
_KCES_WorldBody(Body) {
	global _TH_SyntheticEpoch
	Stage := KCES_Stage(), Epoch := _TH_SyntheticEpoch, Ports := Stage.Ports()
	_KeyCombinationChordsSwap(_KeyCombinationChordsCandidate(Map("caps_lock_then_tab", "copy"), KeyCombinationChordSettings(100, 0)))
	try KCX_Watch(Map("_KeyCombinationChordPorts", (*) => Ports, "_KeyCombinationChordIsCurrent", (Owner) => Stage.IsCurrent(Owner), "LoggerInfo", (*) => Stage.Step("log"),
		"KS_IsDown", (Name) => Name == "SC138" && Stage.AltGr, "KeyCombinationFire", (Id) => Stage.Step("pair of " . Id . (_KeyCombinationChordBusy ? " with typing blocked" : ""))),
		(*) => Body.Call(Stage))
	finally _TH_SyntheticEpoch := Epoch
}

; The scenes: what happened before, then the step played.
_KCES_Scenes() {
	Wait := (Stage) => Stage.Press("caps_lock")
	Queue := (Stage, Items) => (Wait(Stage), _KCES_Enqueue(Items))
	Struck := (Id, Before := Wait, Ms := 0) => [(Stage) => (Before(Stage), Stage.Now += Ms, Stage.Ask(Id)), (Stage) => Stage.Handle(Id)]
	return Map(
		"first key", Struck("caps_lock", (Stage) => 0),
		"first key again", Struck("caps_lock"),
		"first key asked", [(Stage) => 0, (Stage) => Stage.Ask("caps_lock")],
		"chord", Struck("tab", , 100),
		"chord key again", Struck("tab", (Stage) => (Wait(Stage), Stage.Press("tab"))),
		"too late", Struck("tab", , 101),
		"other key", Struck("enter"),
		"third key", Struck("space", (Stage) => (Wait(Stage), Stage.Press("enter"))),
		"letter", [Wait, (Stage) => KeyCombinationChordInterrupt(0x010)],
		"letter after a release", [(Stage) => (Wait(Stage), Stage.Held.Clear()), (Stage) => KeyCombinationChordInterrupt(0x010)],
		"drain", [(Stage) => Queue(Stage, [0x010, "key:enter", 0x011]), (Stage) => KeyCombinationChordDrain()],
		"drain of a held key", [(Stage) => (Queue(Stage, ["key:enter"]), Stage.Held["enter"] := true), (Stage) => KeyCombinationChordDrain()],
		"drain of a pair", [(Stage) => (KCX_Assign(Map("caps_lock_then_enter", "copy"), Map()), Queue(Stage, ["key:enter"])), (Stage) => KeyCombinationChordDrain()],
		"AltGr of a pair", [Wait, (Stage) => Stage.Handle("alt_gr")],
		"look, AltGr down", [Wait, (Stage) => (Stage.AltGr := true, KeyCombinationChordTick())],
		"look, still waiting", [Wait, (Stage) => (Stage.Now += 100, KeyCombinationChordTick())],
		"look, too long", [Wait, (Stage) => (Stage.Now += 101, KeyCombinationChordTick())],
		"look, released", [(Stage) => (Wait(Stage), Stage.Held.Clear()), (Stage) => KeyCombinationChordTick()],
		"look, one key up", [(Stage) => (Wait(Stage), Stage.Press("tab"), Stage.Held.Delete("tab")), (Stage) => KeyCombinationChordTick()],
		"look, both up", [(Stage) => (Wait(Stage), Stage.Press("tab"), Stage.Held.Clear()), (Stage) => KeyCombinationChordTick()])
}
; Keys waiting behind a first key that was sent on.
_KCES_Enqueue(Items) {
	global _KeyCombinationChordWaiting := "", _KeyCombinationChordQueue := Items, _KeyCombinationChordBusy := true
}

; Plays one scene, the interruption included, and tells it.
_KCES_Play(Name, At := 0, During := 0) {
	Told := ""
	_KCES_World(_KCES_PlayBody.Bind(&Told, _KCES_Scenes()[Name], At, During))
	return Told
}
_KCES_PlayBody(Told, Scene, At, During, Stage) {
	Scene[1].Call(Stage)
	Stage.Events := "", Stage.Steps := 0, Stage.At := At, Stage.During := During
	Answer := Scene[2].Call(Stage)
	%Told% := { Text: Stage.Told(Answer), Steps: Stage.Steps }
}

_KCES_EachScene() {
	Level := A_SendLevel
	Expected := Map("first key", "'wait' | poll 1 | waiting 'caps_lock' taken {} queue [] busy", "first key asked", "1 | | waiting '' taken {} queue [] busy", "first key again", "'swallowed' | | waiting 'caps_lock' taken {} queue [] busy", "chord", "'chord' | poll 1 log runs caps_lock+tab=copy | waiting '' taken {caps_lock: 1, tab: 1} queue []", "chord key again", "'swallowed' | | waiting '' taken {caps_lock: 1, tab: 1} queue []", "too late", "'queued' | {Blind}{SC03A down} at 1 as caps_lock! drain | waiting '' taken {} queue ['key:tab'] busy",
		"other key", "'queued' | {Blind}{SC03A down} at 1 as caps_lock! drain | waiting '' taken {} queue ['key:enter'] busy", "third key", "'queued' | drain | waiting '' taken {} queue ['key:enter', 'key:space'] busy", "letter", "'' | {Blind}{SC03A down} at 1 as caps_lock! drain | waiting '' taken {} queue [16] busy", "letter after a release", "'' | {Blind}{SC03A} at 1 as caps_lock! drain | waiting '' taken {} queue [16] busy", "drain", "'' | {Blind}{SC010} at 1 as ! {Blind}{SC01C} at 1 as enter! {Blind}{SC011} at 1 as ! | waiting '' taken {} queue []",
		"drain of a held key", "'' | {Blind}{SC01C down} at 1 as enter! | waiting '' taken {} queue []", "look, still waiting", "'' | | waiting 'caps_lock' taken {} queue [] busy", "look, too long", "'' | {Blind}{SC03A down} at 1 as caps_lock! poll 0 | waiting '' taken {} queue []", "look, released", "'' | {Blind}{SC03A} at 1 as caps_lock! poll 0 | waiting '' taken {} queue []",
		"look, one key up", "'' | | waiting '' taken {caps_lock: 1} queue []", "look, both up", "'' | poll 0 | waiting '' taken {} queue []")
	Expected["drain of a pair"] := "'' | pair of enter | waiting '' taken {} queue []", Expected["AltGr of a pair"] := "'queued' | {Blind}{SC03A down} at 1 as caps_lock! drain | waiting '' taken {} queue ['key:alt_gr'] busy", Expected["look, AltGr down"] := "'' | {Blind}{SC03A down} at 1 as caps_lock! poll 0 | waiting '' taken {} queue []"
	SendLevel(0)
	try {
		for Name in _KCES_Scenes() {
			AssertEqual(Expected[Name], _KCES_Play(Name).Text, Name)
			AssertEqual(0, A_SendLevel, Name . ": the send level is given back")
		}
	} finally SendLevel(Level)
}
Test("key chord steps: each step of a wait sends, runs and keeps what it should", _KCES_EachScene)

; The batch a resumed driver begins while the old one is still in a step.
_KCES_Successor() {
	global _TH_SyntheticEpoch, _KeyCombinationChordOwner, _KeyCombinationChordWaiting, _KeyCombinationChordWaitAt, _KeyCombinationChordTaken
	global _KeyCombinationChordQueue, _KeyCombinationChordBusy, _KeyCombinationChordReplaying
	_TH_SyntheticEpoch += 1, _KeyCombinationChordOwner := TapHoldNewOwner()
	_KeyCombinationChordWaiting := "delete", _KeyCombinationChordWaitAt := 5, _KeyCombinationChordTaken := Map("win", true)
	_KeyCombinationChordQueue := ["key:space"], _KeyCombinationChordBusy := true, _KeyCombinationChordReplaying := "escape"
}
_KCES_SuccessorIsLeftAlone() {
	Kept := " | waiting 'delete' taken {win: 1} queue ['key:space'] busy replaying escape"
	for Name in _KCES_Scenes() {
		; The first question finds the batch the step belongs to.
		Usual := _KCES_Play(Name)
		loop Max(Usual.Steps - 1, 0) {
			Told := _KCES_Play(Name, A_Index + 1, _KCES_Successor).Text
			_KCES_AssertRetired(Told, Usual.Text, Name . ", resumed at step " . (A_Index + 1))
			; A wait that ends then ends the new batch's: its key is sent on, not lost.
			if InStr(Told, " as delete")
				continue
			AssertEqual(Kept, SubStr(Told, -StrLen(Kept)), Name . ", resumed at step " . (A_Index + 1) . ": the new batch is as it was")
		}
	}
}
Test("key chord steps: a batch of before a pause leaves the next one alone", _KCES_SuccessorIsLeftAlone)

; Nothing more is done, and the answer is none or the one the step usually gives.
_KCES_AssertRetired(Told, Usual, Context) {
	Answer := StrSplit(Told, " |")[1]
	AssertTrue(Answer == "''" || Answer == "0" || Answer == StrSplit(Usual, " |")[1], Context . ": it answers " . Answer)
	AssertEqual(0, InStr(Told, "LATE"), Context . ": nothing more is done: " . Told)
}

_KCES_PauseEndsTheBatch() {
	global _TH_SyntheticEpoch
	for Name in _KCES_Scenes() {
		Usual := _KCES_Play(Name)
		loop Usual.Steps {
			_KCES_AssertRetired(_KCES_Play(Name, A_Index, () => _TH_SyntheticEpoch += 1).Text, Usual.Text, Name . ", retired at step " . A_Index)
			try _KCES_AssertRetired(_KCES_Play(Name, A_Index, () => Suspend(true)).Text, Usual.Text, Name . ", paused at step " . A_Index)
			finally Suspend(false)
		}
	}
}
Test("key chord steps: a pause at any step ends the batch there", _KCES_PauseEndsTheBatch)

; Whether a press of a chord's first key begins a wait, in these circumstances.
_KCES_Admission(Prepare, Id := "caps_lock") {
	Told := ""
	_KCES_World((Stage) => (Prepare.Call(Stage), Told := Stage.Ask(Id) . " " . (_KeyCombinationChordBusy ?? "unset")))
	return Told
}
_KCES_Admits() {
	global _KeyCombinationChordBusy, _KeyCombinationChordFirsts, _KeyCombinationChordTaken, _KeyCombinationChordReplaying, _KeyCombinationChordOwner
	global LayerEnabled, CategoryEnabled, _TH_SyntheticEpoch
	AssertEqual("1 1", _KCES_Admission((*) => 0), "a chord's first key waits")
	AssertEqual("0 0", _KCES_Admission((*) => 0, "tab"), "no other key does")
	AssertEqual("0 0", _KCES_Admission((Stage) => Stage.Held["enter"] := true), "nor does it under a held key")
	AssertEqual("0 0", _KCES_Admission((Stage) => Stage.Held["caps_lock"] := true), "its own repeat included")
	AssertEqual("0 0", _KCES_Admission((*) => LayerEnabled := true), "nor in the navigation layer")
	AssertEqual("1 1", _KCES_Admission((*) => LayerEnabled := unset), "which may not be loaded")
	AssertEqual("0 0", _KCES_Admission((*) => CategoryEnabled["KeyCombinations"] := false), "nor with the combinations off")
	AssertEqual("0 0", _KCES_Admission((*) => _KeyCombinationChordReplaying := "caps_lock"), "nor while it is itself sent on")
	AssertEqual("1 0", _KCES_Admission((*) => _KeyCombinationChordTaken["caps_lock"] := true), "a key a chord took stays with it")
	; A pause, over or not, or another batch, while the held keys are read.
	During := (Fn) => (Stage) => (Stage.Steps := 0, Stage.At := 1, Stage.During := Fn)
	AssertEqual("0 0", _KCES_Admission(During(() => _TH_SyntheticEpoch += 1)), "nor when a pause passed meanwhile")
	AssertEqual("0 0", _KCES_Admission(During(() => _KeyCombinationChordOwner := TapHoldNewOwner())), "nor when another key began its own wait")
	try AssertEqual("0 0", _KCES_Admission(During(() => Suspend(true))), "nor when the driver pauses meanwhile")
	finally Suspend(false)
	State := _TapHoldRollState(), Kept := State["key"]
	try AssertEqual("0 0", _KCES_Admission((*) => State["key"] := "space"), "nor while a typing key is undecided")
	finally State["key"] := Kept
	try AssertEqual("0 0", _KCES_Admission((*) => Suspend(true)), "nor in a paused driver")
	finally Suspend(false)
	for Unread in [(*) => _KeyCombinationChordFirsts := unset, (*) => _KeyCombinationChordTaken := unset, (*) => _KeyCombinationChordReplaying := unset,
			(*) => _KeyCombinationChordOwner := unset]
		AssertEqual("0 0", _KCES_Admission(Unread), "nor before the driver has started (" . A_Index . ")")
	AssertEqual("0 unset", _KCES_Admission((*) => _KeyCombinationChordBusy := unset), "whatever is missing")
}
Test("key chord steps: a key waits only when nothing else has the keyboard", _KCES_Admits)

_KCES_NoBatch() {
	_KCES_World(_KCES_NoBatchBody)
}
_KCES_NoBatchBody(Stage) {
	global _KeyCombinationChordOwner, _KeyCombinationChordBusy, _KeyCombinationChordQueue, _KeyCombinationChordWaiting
	AssertEqual("'' | | " . _KCES_State(), Stage.Told(KeyCombinationChordHandle("tab")), "a key that begins no chord is left to its pair")
	for Fn in [KeyCombinationChordInterrupt.Bind(0x010), KeyCombinationChordDrain, KeyCombinationChordTick, _KeyCombinationChordFlush.Bind(Stage.Ports())]
		AssertEqual("'' | | waiting '' taken {} queue []", Stage.Told(Fn.Call()), "with no wait there is nothing to do (" . A_Index . ")")
	; A wait whose first key another press replaced: nothing waits, nothing is queued.
	_KeyCombinationChordOwner := TapHoldNewOwner(), _KeyCombinationChordBusy := true
	AssertEqual("''", KCX_Told(KeyCombinationChordHandle("tab")), "a wait nobody filled is over")
	AssertEqual("waiting '' taken {} queue []", _KCES_State())
	AssertEqual(0, _KCES_BusyWithoutOwner(), "and keeps no letter waiting")
}
_KCES_BusyWithoutOwner() {
	global _KeyCombinationChordOwner := 0, _KeyCombinationChordBusy := true
	return KeyCombinationChordIsBusy()
}
Test("key chord steps: with no wait under way nothing is touched", _KCES_NoBatch)

_KCES_Retires() {
	_KCES_World(_KCES_RetiresBody)
}
_KCES_RetiresBody(Stage) {
	global _KeyCombinationChordOwner, _KeyCombinationChordWaitAt
	Stage.Press("caps_lock"), Owner := _KeyCombinationChordOwner, Stage.Events := ""
	AssertEqual("0 | | waiting 'caps_lock' taken {} queue [] busy", Stage.Told(_KeyCombinationChordRetire(TapHoldNewOwner(), Stage.Ports())), "a batch is ended only by its own owner")
	AssertEqual("1 | poll 0! | waiting '' taken {} queue []", Stage.Told(_KeyCombinationChordRetire(Owner, Stage.Ports())), "which clears it and stops the look")
	AssertEqual("0 0", _KeyCombinationChordWaitAt . " " . _KeyCombinationChordOwner)
	AssertEqual("0", KCX_Told(_KeyCombinationChordCurrentOwner(Stage.Ports())), "no batch is under way")
	_KeyCombinationChordOwner := unset
	AssertEqual("0", KCX_Told(_KeyCombinationChordCurrentOwner(Stage.Ports())), "nor before the driver has started")
}
Test("key chord steps: a batch is cleared whole, by its owner alone", _KCES_Retires)

; A press of Tab queued under a held Caps Lock goes to its pair, as it would have.
_KCES_QueuedPair() {
	_KCES_World(_KCES_QueuedPairBody)
}
_KCES_QueuedPairBody(Stage) {
	KCX_Assign(Map("caps_lock_then_enter", "copy"), Map())
	Stage.Press("caps_lock"), Stage.Press("enter"), Stage.Events := ""
	KeyCombinationChordDrain()
	AssertEqual("'' | pair of enter | waiting '' taken {} queue []", Stage.Told(""), "the pair fires")
	Stage.Held.Clear(), Stage.Press("caps_lock"), Stage.Checks := 0, Stage.CriticalChecks := 0
	KeyCombinationChordInterrupt(0x010)
	AssertEqual("10 of 11", Stage.CriticalChecks . " of " . Stage.Checks, "each change of the batch is checked where nothing can interrupt it")
}
Test("key chord steps: a queued second key is offered to its pair", _KCES_QueuedPair)

; What only shows from inside a step.
_KCES_InsideAStep() {
	_KCES_World(_KCES_InsideAStepBody)
}
_KCES_InsideAStepBody(Stage) {
	Stage.Press("caps_lock")
	Ports := Stage.Ports(), Busy := ""
	Ports["send"] := (Keys) => Busy .= KeyCombinationChordIsBusy()
	Stage.Now += 101
	KeyCombinationChordTick(Ports)
	AssertEqual("1 0", Busy . " " . KeyCombinationChordIsBusy(), "typing waits until the first key is out, then is free")
	Stage.Press("caps_lock"), Stage.Events := ""
	_KeyCombinationChordSendKey("enter", false, Stage.Ports())
	AssertEqual(" {Blind}{SC01C} at 1 as enter!", Stage.Events, "a key is sent for the batch under way")
	Stage.Events := "", Stage.Steps := 0
	AssertEqual("''", KCX_Told(_KCES_HandleWithoutBatch(Stage)), "a press admitted for a batch that is gone does nothing")
	AssertEqual(0, Stage.Steps, "not even read the time")
}
_KCES_HandleWithoutBatch(Stage) {
	global _KeyCombinationChordOwner := 0, _KeyCombinationChordWaiting := ""
	Answer := "?"
	KCX_Watch(Map("KeyCombinationChordOwns", true), (*) => Answer := KeyCombinationChordHandle("caps_lock", Stage.Ports()))
	return Answer
}
Test("key chord steps: typing waits while the first key is sent on", _KCES_InsideAStep)
