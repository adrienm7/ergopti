; tests/unit/shortcuts/engine/sequences/test_sequences_corpus.ahk

; ==============================================================================
; MODULE: Double-tap and chord-sequence corpus on Windows (ADR 013)
; DESCRIPTION:
; Replays _shared/tests/corpus/shortcuts/sequence_vectors.json and
; _shared/tests/corpus/keyboard/multi_tap_vectors.json through the AutoHotkey
; port of the grammar, the conflict check, the engine and the multi-tap
; counter, as the macOS and Linux unit gates replay them through the shared
; Lua engine, so a double tap or a sequence cannot decide differently on
; Windows.
; ==============================================================================

#Requires AutoHotkey v2.0

_SEQC_Corpus() {
	global _SharedDir
	static Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\shortcuts\sequence_vectors.json", "UTF-8"))
	return Corpus
}

_SEQC_MultiTap() {
	global _SharedDir
	static Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\keyboard\multi_tap_vectors.json", "UTF-8"))
	return Corpus
}

; A JSON null of the corpus as the empty string the port returns for "none".
_SEQC_Value(Value) {
	global JSON_NULL
	return IsObject(Value) && Value == JSON_NULL ? "" : Value
}

; One canonical text for a Map, an Array or a scalar, so two values compare whole.
_SEQC_Canon(Value) {
	if Value is Map {
		Text := "{"
		for Key, Item in Value
			Text .= Key . ":" . _SEQC_Canon(Item) . ","
		return Text . "}"
	}
	if Value is Array {
		Text := "["
		for Item in Value
			Text .= _SEQC_Canon(Item) . ","
		return Text . "]"
	}
	return String(Value)
}

; What a decision sets, in the corpus's shape.
_SEQC_Normalize(Decision) {
	Result := Map()
	if Decision.Get("consume", false)
		Result["consume"] := true
	if Decision.Has("fire")
		Result["fire"] := Decision["fire"]["action"]
	if Decision.Get("replay", "") != ""
		Result["replay"] := Decision["replay"]
	if Decision.Has("replay_times")
		Result["replay_times"] := Decision["replay_times"]
	if Decision.Get("waiting", false)
		Result["waiting"] := true
	if Decision.Get("cancelled", "") != ""
		Result["cancelled"] := Decision["cancelled"]
	if Decision.Has("unknown")
		Result["unknown"] := Decision["unknown"]
	return Result
}

; The option Map of a vector, its defaults filled in.
_SEQC_Options(Vector) {
	Opts := Map()
	for Key, Value in _SEQC_Corpus()["defaults"]
		Opts[Key] := Value
	for Key, Value in Vector.Get("options", Map())
		Opts[Key] := Value
	Opts["bindings"] := _SEQC_Bindings(Vector["bindings"])
	return Opts
}

; The corpus's bindings in the engine's shape: a scope object becomes its mode and apps.
_SEQC_Bindings(List) {
	Bindings := []
	for Item in List {
		Binding := Map("trigger", Item["trigger"], "action", Item["action"], "swallow", Item.Get("swallow", false))
		if Item.Has("scope") {
			Binding["scope"] := Item["scope"]["mode"]
			Binding["apps"] := Item["scope"]["apps"]
		}
		Bindings.Push(Binding)
	}
	return Bindings
}

_SEQC_Grammar() {
	Grammar := _SEQC_Corpus()["grammar"]
	AssertTrue(Grammar["valid"].Length >= 9 && Grammar["invalid"].Length >= 16, "the grammar inventory is kept")
	for Item in Grammar["valid"] {
		Parsed := ShortcutSequenceParse(Item["trigger"])
		AssertFalse(Parsed.Has("refusal"), Item["trigger"] . " parses")
		AssertEqual(Item["kind"], Parsed["kind"], Item["trigger"] . ": kind")
		AssertEqual(Item.Get("count", 0), Parsed["count"], Item["trigger"] . ": count")
		AssertEqual(_SEQC_Canon(Item["steps"]), _SEQC_Canon(Parsed["steps"]), Item["trigger"] . ": steps")
		AssertEqual(Item["trigger"], ShortcutSequenceId(Parsed["kind"], Parsed["steps"], Parsed["count"]), Item["trigger"] . " rebuilds")
	}
	for Trigger in Grammar["invalid"]
		AssertTrue(ShortcutSequenceParse(Trigger).Has("refusal"), "'" . Trigger . "' is refused")
	for Leader in Grammar["leaders"]["valid"]
		AssertEqual(Leader, ShortcutSequenceLeader(Leader).Get("leader", "refused"), "leader '" . Leader . "' is accepted")
	for Leader in Grammar["leaders"]["invalid"]
		AssertTrue(ShortcutSequenceLeader(Leader).Has("refusal"), "leader '" . Leader . "' is refused")
}
Test("shortcut sequences: the shared grammar vectors parse on Windows", _SEQC_Grammar)

; The bindings the runtime reads from a config table over the manifest rows. The
; Map a config table is enumerates its keys in order, as the Lua reader sorts them.
_SEQC_ReadBindings() {
	Vectors := _SEQC_Corpus()["bindings"]
	AssertTrue(Vectors.Length >= 5, "the binding inventory is kept")
	for Vector in Vectors {
		Read := ShortcutSequencesReadBindings(Map(ConfigKey.SHORTCUTS_SEQUENCES, Vector["table"]), Vector["rows"])
		Seen := []
		for Binding in Read
			Seen.Push([Binding["trigger"], Binding["action"]])
		AssertEqual(_SEQC_Canon(Vector["expected"]), _SEQC_Canon(Seen), Vector["id"])
		if !Vector.Has("problems")
			continue
		Named := []
		for Problem in ShortcutSequenceCheck(Read, Map())["problems"]
			Named.Push([Problem["trigger"], Problem["kind"], Problem["other"]])
		AssertEqual(_SEQC_Canon(Vector["problems"]), _SEQC_Canon(Named), Vector["id"] . ": problems")
	}
}
Test("shortcut sequences: the shared binding vectors read the same on Windows", _SEQC_ReadBindings)

_SEQC_Checks() {
	Checks := _SEQC_Corpus()["checks"]
	AssertTrue(Checks.Length >= 9, "the conflict inventory is kept")
	for Item in Checks {
		Checked := ShortcutSequenceCheck(_SEQC_Bindings(Item["bindings"]), Item.Get("options", Map()))
		Triggers := []
		for Binding in Checked["accepted"]
			Triggers.Push(Binding["trigger"])
		AssertEqual(_SEQC_Canon(Item["accepted"]), _SEQC_Canon(Triggers), Item["id"] . ": accepted")
		Problems := []
		for Problem in Checked["problems"] {
			Shaped := [Problem["trigger"], Problem["kind"]]
			if Problem["other"] != ""
				Shaped.Push(Problem["other"])
			Problems.Push(Shaped)
		}
		Expected := []
		for Problem in Item["problems"] {
			Shaped := []
			for Part in Problem {
				if Part != ""
					Shaped.Push(Part)
			}
			Expected.Push(Shaped)
		}
		AssertEqual(_SEQC_Canon(Expected), _SEQC_Canon(Problems), Item["id"] . ": problems")
	}
}
Test("shortcut sequences: the shared conflict vectors decide the same on Windows", _SEQC_Checks)

_SEQC_Vectors() {
	Vectors := _SEQC_Corpus()["vectors"]
	AssertTrue(Vectors.Length >= 25, "the behaviour inventory is kept")
	for Vector in Vectors {
		Engine := ShortcutSequenceEngine(_SEQC_Options(Vector))
		AssertEqual(0, Engine.Problems().Length, Vector["id"] . ": loads without problems")
		if Vector.Has("first_steps")
			AssertEqual(_SEQC_Canon(Vector["first_steps"]), _SEQC_Canon(Engine.FirstSteps()), Vector["id"] . ": first steps")
		for Index, Event in Vector["events"] {
			Kind := Event[1]
			if Kind == "press" {
				Ctx := Event[4]
				Decision := Engine.Press(Event[2], Event[3], Ctx.Get("app", ""), Ctx.Get("repeat", false) == true)
				Expected := Event[5]
			} else if Kind == "tick" {
				Decision := Engine.Tick(Event[2]), Expected := Event[3]
			} else if Kind == "interrupt" {
				Decision := Engine.Interrupt(), Expected := Event[3]
			} else if Kind == "cancel" {
				Decision := Engine.Cancel(), Expected := Event[3]
			} else {
				throw ValueError("unknown corpus event " . Kind)
			}
			AssertEqual(_SEQC_Canon(Expected), _SEQC_Canon(_SEQC_Normalize(Decision)), Vector["id"] . " event " . Index)
		}
		if Vector.Has("hints") {
			AssertEqual(_SEQC_Canon(Vector["hints"]), _SEQC_Canon(Engine.Hints()), Vector["id"] . ": hints")
			AssertEqual(_SEQC_Canon(Vector["path"]), _SEQC_Canon(Engine.PathDisplay()), Vector["id"] . ": path")
		}
	}
}
Test("shortcut sequences: the shared behaviour vectors decide the same on Windows", _SEQC_Vectors)

; The modifier watcher over a runtime built without its hooks: a Shift tap the
; tap-hold engine claims (Left Shift copying) is no step and ends the run.
_SEQC_ClaimedTap() {
	global SHORTCUT_SEQUENCES_RUNTIME, TapHold
	SavedRuntime := SHORTCUT_SEQUENCES_RUNTIME, SavedTapHold := IsSet(TapHold) ? TapHold : ""
	Options := Map("bindings", [Map("trigger", "double-shift", "action", "none_such")], "double_window_ms", 60000,
		"step_wait_ms", 1500, "unknown", "pass", "modifier_tap_max_ms", 60000, "hints_on", false)
	Engine := ShortcutSequenceEngine(Options)
	Runtime := Map("engine", Engine, "options", Options, "generation", 0, "capture", "", "hints_shown", false,
		"modifier_down", "", "modifier_at", 0, "modifier_clean", false, "chord", ReleaseChord([], 60000), "layout_switch", "")
	Tap(VK, SC) {
		_ShortcutSequencesOnWatchDown("", VK, SC)
		_ShortcutSequencesOnWatchUp("", VK, SC)
	}
	try {
		SHORTCUT_SEQUENCES_RUNTIME := Runtime
		TapHold := Map("enabled", true, "keys", Map("left_shift", Map("enabled", true, "tap_action", "copy")))
		AssertTrue(_ShortcutSequencesTapHoldTaps("LShift"), "Left Shift's tap is claimed")
		AssertFalse(_ShortcutSequencesTapHoldTaps("RShift"), "Right Shift's is free")
		TapHold["keys"]["right_shift"] := Map("enabled", true, TapDanceTapFields()[1], "cut")
		AssertTrue(_ShortcutSequencesTapHoldTaps("RShift"), "a dance with no single tap claims it too")
		TapHold["keys"].Delete("right_shift")
		Tap(0xA1, 0x136)
		AssertEqual("shift", Engine.Counter.Id, "a free Shift tap counts")
		Tap(0xA0, 0x2A)
		AssertEqual("", Engine.Counter.Id, "the claimed tap ends the run")
		Tap(0xA1, 0x136)
		AssertEqual(1, Engine.Counter.Count, "the next free tap is a first tap")
	} finally {
		; Invalidate the timers the decisions armed.
		Runtime["generation"] += 1
		SHORTCUT_SEQUENCES_RUNTIME := SavedRuntime
		TapHold := SavedTapHold
	}
}
Test("shortcut sequences: a tap the tap-hold engine claims is no step and ends the run", _SEQC_ClaimedTap)

_SEQC_FailsFast() {
	Base := Map("double_window_ms", 300, "step_wait_ms", 1500, "unknown", "pass")
	for Name, Bad in Map("double_window_ms", 0, "step_wait_ms", 1.5, "unknown", "beep") {
		Opts := Base.Clone()
		Opts[Name] := Bad
		AssertThrows(() => ShortcutSequenceEngine(Opts), Name . " is refused")
	}
	Opts := Base.Clone()
	Opts["leader"] := "s"
	AssertThrows(() => ShortcutSequenceEngine(Opts), "a bare key is no leader")
}
Test("shortcut sequences: invalid timings and settings fail fast on Windows", _SEQC_FailsFast)

_SEQC_MultiTapVectors() {
	Corpus := _SEQC_MultiTap()
	AssertTrue(Corpus["vectors"].Length >= 5, "the multi-tap inventory is kept")
	for Vector in Corpus["vectors"] {
		Counter := MultiTapCounter(Vector["window_ms"], Vector["max_count"])
		for Index, Event in Vector["events"] {
			Label := Vector["id"] . " event " . Index
			if Event[1] == "tap" {
				AssertEqual(Event[4], Counter.Tap(Event[2], Event[3]), Label)
			} else if Event[1] == "interrupt" {
				Counter.Interrupt()
			} else if Event[1] == "released" {
				Counter.Released(Event[2])
			} else if Event[1] == "repeat" {
				Counter.RepeatSeen(Event[2])
			} else if Event[1] == "pending" {
				Pending := Counter.Pending(Event[2])
				AssertEqual(_SEQC_Value(Event[3]), Pending["id"], Label . ": id")
				AssertEqual(Event[4], Pending["count"], Label . ": count")
				AssertEqual(String(_SEQC_Value(Event[5])), String(Pending["deadline"]), Label . ": deadline")
			} else {
				throw ValueError("unknown multi-tap event " . Event[1])
			}
		}
	}
}
Test("multi-tap: the shared vectors count the same on Windows", _SEQC_MultiTapVectors)

; Every sign of the shared data names one step key both ways; a key named by
; its scan code is still read by it, since its sign depends on the layout.
_SEQC_KeySigns() {
	Data := ShortcutSequencesData()
	AssertTrue(Data.KeySigns.Count >= 4, "the shared signs are readable")
	for Key, Sign in Data.KeySigns {
		AssertEqual(Key, _ShortcutSequencesKeyOfName(Sign), "the key typed as " . Sign)
		AssertEqual(Sign, _ShortcutSequencesKeyLabel(Key), "the name of " . Key)
	}
	AssertEqual("space", _ShortcutSequencesKeyOfName("space"))
	AssertEqual("k", _ShortcutSequencesKeyOfName("k"))
	AssertEqual("", _ShortcutSequencesKeyOfName("f5"), "a key no step carries")
	AssertEqual(".", _ShortcutSequencesKeyName("primary_period"))
	AssertEqual("sc029", _ShortcutSequencesKeyName("primary_sc029"))
}
Test("shortcut sequences: the shared signs name the step keys both ways on Windows", _SEQC_KeySigns)
