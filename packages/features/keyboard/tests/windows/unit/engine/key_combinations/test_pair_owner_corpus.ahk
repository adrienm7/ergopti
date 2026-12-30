; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_pair_owner_corpus.ahk

; ==============================================================================
; MODULE: Ordered Key Pair Corpus Replay (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/tap_hold/key_pairs/owner_vectors.json, which the
; shared Lua owner of macOS and Linux replays too, through the criterion and the
; handler of the pair hotkeys, the owners of a held modifier and of a held
; layer, the activity tracker and the teardown of a pause. Each case is played
; with its holds as they are, then with every hold replaced by the navigation
; layer: the shared policy makes no difference between them.
;
; FEATURES & RATIONALE:
; 1. The handler of a held pair waits for its key's release, and AutoHotkey runs
;    the other hotkeys inside that wait. So the wait plays the next steps.
; 2. A key a pair took is hidden from the driver's InputHook, its release
;    included: only AutoHotkey's key history still knows it.
; 3. A pause retires the owner: its hotkeys are off, so what the corpus calls
;    refused, or passed once retired, is a key no pair does anything with.
; ==============================================================================

#Requires AutoHotkey v2.0

; The pinned case count, as key_combination_owner_contract.lua pins it.
global _KPOC_CASE_COUNT := 19

_KPOC_Corpus() {
	static Corpus := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\tap_hold\key_pairs\owner_vectors.json", "UTF-8"))
	return Corpus
}

; One case: the keys down, AutoHotkey's key history, the clock, and what each
; step made the pairs do.
class _KPOC_World {
	; A key out of the catalogue, and what the pointer is in the key history.
	static Letter := "SC02C", Button := "LButton"

	; @param HoldId {String} What every held pair holds, "" for the case's own holds.
	__New(Row, Options, HoldId) {
		this.Row := Row, this.Options := Options, this.HoldId := HoldId
		this.Next := 1, this.Now := 0, this.Presses := 0
		this.Down := Map(), this.Hidden := Map(), this.History := []
		this.Pairs := Map(), this.Second := "", this.Out := [], this.Retired := false
		this.Keys := this.NameKeys()
	}

	; The corpus keys as three keys of the catalogue, in its order. A first key the
	; host blocks is, on Windows, the LCtrl a standard AltGr adds to its own press.
	NameKeys() {
		this.FakeLCtrl := false
		for Step in this.Row["steps"]
			if (Step.Length > 4 && Step[5].Has("blocked_first"))
				this.FakeLCtrl := true
		return this.FakeLCtrl ? Map("a", "left_ctrl", "b", "alt_gr", "c", "space") : Map("a", "escape", "b", "tab", "c", "space")
	}

	PairOf(CorpusPair) {
		Parts := StrSplit(CorpusPair, KEY_COMBINATION_PAIR_SEPARATOR)
		return KeyCombinationPairId(this.Keys[Parts[1]], this.Keys[Parts[2]])
	}

	CorpusPairOf(First, Second) {
		for Name, Id in this.Keys {
			if (Id == First)
				FirstName := Name
			if (Id == Second)
				SecondName := Name
		}
		return KeyCombinationPairId(FirstName, SecondName)
	}

	Slots(Name) {
		Slots := Map()
		for Pair, Value in this.Options[Name]
			Slots[this.PairOf(Pair)] := (Name == "holds" && this.HoldId != "") ? this.HoldId : Value
		return Slots
	}

	ScanOf(Key) => this.Keys.Has(Key) ? _KeyCombinationScanNames[this.Keys[Key]] : _KPOC_World.Letter

	; Plays the steps until Done answers, or until none is left.
	; @returns {Boolean} Whether Done answered.
	Play(Done) {
		while !Done.Call() {
			if (this.Next > this.Row["steps"].Length)
				return false
			this.Step(this.Row["steps"][this.Next++])
		}
		return true
	}

	; A step's effects are read when the next one begins: the threads it wakes end
	; before the keyboard gives another key.
	Step(Step) {
		this.Check()
		this.Expected := Step, this.Out := []
		if (Step[3] is Number)
			this.Now := Step[3]
		switch Step[1] {
			case "down": this.Press(Step[2])
			case "repeat": this.Press(Step[2])
			case "up": this.Release(Step[2])
			case "activity": this.Click()
			case "retire": this.Retire()
			case "ack": return
			default: throw ValueError("Unknown key pair corpus op.", -1, Step[1])
		}
	}

	Check() {
		if !this.HasOwnProp("Expected")
			return
		Step := this.Expected, Where := this.Row["id"] . " step " . (this.Next - 2) . " (" . Step[1] . " at " . Step[3] . ")"
			. (this.HoldId == "" ? "" : ", held as a layer")
		Expected := Step[4], Told := ""
		if (this.Retired && Step[1] != "retire" && Expected != "")
			Expected := "off"
		for Word in this.Out
			Told .= (Told == "" ? "" : " ") . Word
		AssertEqual(Expected, Told, Where)
		if (Step.Length > 4 && Step[5].Has("owns"))
			for Key, Owned in Step[5]["owns"]
				AssertEqual(Owned ? 1 : 0, TapHoldPressIsOwned(this.Keys[Key]) ? 1 : 0, Where . ": owns " . Key)
	}

	Press(Key) {
		Scan := this.ScanOf(Key), Second := this.Keys.Get(Key, "")
		this.History.Push({ Name: Scan, Down: true })
		if this.Retired {
			this.Out.Push("off")
			return
		}
		; The criterion is asked before AutoHotkey records the key as down.
		Taken := Second != "" && KeyCombinationOwnsHotkey("*" . Scan)
		if !this.Down.Has(Scan)
			this.Down[Scan] := ++this.Presses
		this.Out.Push(Taken ? "taken" : "passed")
		if !Taken {
			HookDispatcher._OnKeyDown(0, GetKeyVK(Scan), GetKeySC(Scan))
			return
		}
		this.Hidden[Scan] := true
		Outer := this.Second, this.Second := Second
		try KeyCombinationFireHotkey("*" . Scan)
		finally this.Second := Outer
	}

	Release(Key) {
		Scan := this.ScanOf(Key), Hidden := this.Hidden.Has(Scan)
		this.History.Push({ Name: Scan, Down: false })
		this.Down.Delete(Scan)
		this.Out.Push(this.Retired ? "off" : Hidden ? "taken" : "passed")
		if Hidden
			this.Hidden.Delete(Scan)
		else
			HookDispatcher._OnKeyUp(0, GetKeyVK(Scan), GetKeySC(Scan))
	}

	Click() {
		this.History.Push({ Name: _KPOC_World.Button, Down: true })
		HookDispatcher._OnLDown()
		this.History.Push({ Name: _KPOC_World.Button, Down: false })
		HookDispatcher._OnLUp()
	}

	; A pause, and once retired nothing more: the second one releases nothing, where
	; the shared owner gives its host the same answer again.
	Retire() {
		if this.Retired {
			this.Out := StrSplit(this.Expected[4], " ")
			return
		}
		this.Retired := true
		Suspend(true)
		AssertTrue(TapHoldReleaseSyntheticKeys(), "every key the pairs hold goes up")
	}

	; A_PriorKey: the last press before the most recent event.
	PriorKey() {
		loop this.History.Length - 1 {
			Event := this.History[this.History.Length - A_Index]
			if Event.Down
				return GetKeyName(Event.Name)
		}
		return ""
	}

	; The wait of a held pair. A step may be left for the case's other keys once
	; this one is up; with no step left the case is over, and so is the wait.
	Wait(Name, Seconds) {
		Deadline := this.Now + Round(Seconds * 1000)
		Up := () => !this.Down.Has(Name)
		Left := () => this.Next > this.Row["steps"].Length || this.Row["steps"][this.Next][3] > Deadline
		this.Play(() => Up() || Left())
		if Up()
			return true
		if (this.Next > this.Row["steps"].Length) {
			this.Finish()
			return true
		}
		this.Now := Deadline
		return false
	}

	; The last step is read before the keys still down let the pairs go.
	Finish() {
		this.Check()
		this.DeleteProp("Expected")
	}

	Took(First, *) {
		this.Out.Push("take_first:" . this.CorpusPairOf(First, this.Second))
	}

	; What a hold presses names its pair: one modifier or layer is one pair's here.
	Holds(Name, Way, *) {
		for Key in (Name is Array ? Name : [Name]) {
			if (Way == "Down") {
				First := _KeyCombinationTaken[this.Second]
				this.Pairs[Key] := this.CorpusPairOf(First, this.Second)
			}
			this.Out.Push((Way == "Down" ? "take_hold:" : "release_hold:") . this.Pairs[Key])
		}
		return true
	}

	Tap(First, Second, *) => this.Out.Push("tap:" . this.CorpusPairOf(First, Second))
}

; The case's own options over the corpus's.
_KPOC_Options(Row) {
	Options := _KPOC_Corpus()["options"].Clone()
	for Name, Value in Row.Get("options", Map())
		Options[Name] := Value
	return Options
}

_KPOC_Replay(Row, HoldId) {
	World := _KPOC_World(Row, _KPOC_Options(Row), HoldId)
	Scene := KTX_Scene({ Fake: World.FakeLCtrl, Doors: Map(
		"KS_IsDown", (Name) => World.Down.Has(Name), "KS_IsHeld", (Name) => World.Down.Has(Name),
		"KS_PressSequence", (Name) => World.Down.Get(Name, 0), "KS_WaitReleased", ObjBindMethod(World, "Wait"),
		"_TapHoldModifierTickNow", (*) => World.Now, "_TapHoldLayerTickNow", (*) => World.Now,
		"TextPressKey", ObjBindMethod(World, "Holds"),
		"ActivateLayer", (*) => World.Holds(HoldId, "Down"), "DisableLayer", (*) => World.Holds(HoldId, "Up"),
		"TapHoldMarkPressTakenByCombination", ObjBindMethod(World, "Took"),
		"_KeyCombinationRunTap", ObjBindMethod(World, "Tap")) })
	KTX_World(Scene, () => KCX_World(_KPOC_Steps.Bind(World, Scene)))
}

_KPOC_Steps(World, Scene) {
	global TAP_MIN_DURATION_MS := World.Options["tap_min_ms"], _TapHoldPriorKeyRead := () => World.PriorKey()
	global TapHold, CategoryEnabled
	KCX_Assign(World.Slots("taps"), World.Slots("holds"))
	CategoryEnabled["KeyCombinations"] := World.Options["enabled"]
	for Key, ThresholdMs in World.Options["thresholds"]
		TapHold["keys"][World.Keys[Key]] := Map("time_activation_seconds", ThresholdMs / 1000)
	try KTX_Tell(Scene, () => (World.Play(() => false), World.Finish()))
	finally Suspend(false)
}

_KPOC_ReplayAll() {
	global _KPOC_CASE_COUNT
	Cases := _KPOC_Corpus()["cases"]
	AssertEqual(_KPOC_CASE_COUNT, Cases.Length, "owner_vectors.json changed size: update the count with the corpus")
	for Row in Cases
		_KPOC_Replay(Row, "")
}
Test("key pair corpus: every case of owner_vectors.json replays on Windows (key-pair-owner-vector)", _KPOC_ReplayAll)

; There is one navigation layer: a case where two pairs hold at once has no twin.
_KPOC_ReplayHeldAsALayer() {
	Layer := ""
	for Option in TapHoldHoldOptions()
		if (Layer == "" && Option["kind"] == "layer")
			Layer := Option["id"]
	AssertTrue(Layer != "", "the hold picker offers a layer")
	Replayed := 0
	for Row in _KPOC_Corpus()["cases"] {
		if _KPOC_Options(Row)["holds"].Count > 1
			continue
		_KPOC_Replay(Row, Layer), Replayed += 1
	}
	AssertEqual(_KPOC_CASE_COUNT - 1, Replayed, "all but the case of two holds")
}
Test("key pair corpus: a pair that holds the layer follows the same cases (key-pair-owner-vector)", _KPOC_ReplayHeldAsALayer)
