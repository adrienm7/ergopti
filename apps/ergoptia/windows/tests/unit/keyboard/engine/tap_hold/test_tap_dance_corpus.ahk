; tests/unit/keyboard/engine/tap_hold/test_tap_dance_corpus.ahk

; =============================================================================
; MODULE: Tap-Dance Corpus Replay (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/tap_dance/vectors.json through TapDanceMachine
; (tap_hold/engine/tap_dance.ahk), the port of the shared Lua machine the
; Linux engine runs. Every step's decisions and deadline must match the
; corpus, as tests/meta/corpus/test_corpus_tap_dance.lua checks on Linux.
; =============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Corpus ================
; ==================================
; ==================================

; The case count, pinned as _shared/tests/lua/keyboard/tap_dance_contract.lua
; pins it.
global _CTD_CASE_COUNT := 40

_CTD_Corpus() {
	static Corpus := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\tap_dance\vectors.json", "UTF-8"))
	return Corpus
}

; The machine of a corpus dance: every listed count gets an action named after
; its slot, and count 1 always has its tap.
_CTD_Machine(Dance) {
	Taps := Map(1, "tap_1"), Holds := Map()
	for _, Count in Dance["taps"]
		Taps[Count] := "tap_" . Count
	for _, Count in Dance["holds"]
		Holds[Count] := "hold_" . Count
	for _, Count in Dance.Get("same_hold", [])
		Holds[Count] := Holds[1]
	Early := Map()
	for _, Count in Dance.Get("early", [])
		Early[Count] := true
	return TapDanceMachine(Taps, Holds, Dance["term_ms"], Dance["interrupt"], TapDanceMaxCount(),
		Dance.Get("at_once", false), Dance.Get("lone_tap_ms", 0), Dance.Get("tap_min_ms", 0), Early)
}

_CTD_Spell(Decisions) {
	Text := ""
	for _, Decision in Decisions
		Text .= (Text == "" ? "" : " ") . Decision["kind"] . ":" . Decision["count"]
	return Text
}





; ==================================
; ==================================
; ======= 2/ Replay ================
; ==================================
; ==================================

_CTD_Run(Machine, Op, At) {
	switch Op {
		case "down": return Machine.Down(At)
		case "up": return Machine.Up(At)
		case "other_down": return Machine.OtherDown(At)
		case "tick": return Machine.Tick(At)
		case "cancel": return Machine.Cancel()
	}
	throw ValueError("Unknown tap-dance corpus op.", -1, Op)
}

_CTD_ReplayAll() {
	for _, Vector in _CTD_Corpus()["cases"] {
		Machine := _CTD_Machine(Vector["dance"])
		AssertEqual(Vector["is_dance"] ? 1 : 0, Machine.IsDance() ? 1 : 0, Vector["id"] . ": is_dance")
		for Index, Step in Vector["steps"] {
			Where := Vector["id"] . " step " . Index . " (" . Step[1] . " at " . Step[2] . ")"
			AssertEqual(Step[3], _CTD_Spell(_CTD_Run(Machine, Step[1], Step[2])), Where . ": decisions")
			if (Step.Length >= 4 && Step[4].Has("deadline")) {
				Expected := Step[4]["deadline"]
				AssertEqual(Expected == "none" ? "" : Expected, Machine.Deadline(), Where . ": deadline")
			}
		}
	}
}
Test("tap dance corpus: every case of vectors.json replays on the AutoHotkey machine", _CTD_ReplayAll)

_CTD_CountIsPinned() {
	global _CTD_CASE_COUNT
	AssertEqual(_CTD_CASE_COUNT, _CTD_Corpus()["cases"].Length, "tap_dance/vectors.json changed size: update the count with the corpus")
}
Test("tap dance corpus: holds the pinned number of cases", _CTD_CountIsPinned)

_CTD_TapPlan() {
	Machine := TapDanceMachine(Map(1, "tap", 3, "triple"), Map(), 200, "tap", TapDanceMaxCount())
	AssertEqual("1,2", Machine.TapPlan(2)[1] . "," . Machine.TapPlan(2)[2], "a count without its tap types the single tap twice")
	AssertEqual("3,1", Machine.TapPlan(3)[1] . "," . Machine.TapPlan(3)[2], "a count with its tap runs it once")
}
Test("tap dance: a count without a tap of its own types the single tap that many times", _CTD_TapPlan)

; The spec derives every field from the one maximum, and a count past it is
; told from an unknown field (_shared/tap_hold/engine/tap_dance_fields.lua).
_CTD_FieldsDeriveFromTheMaximum() {
	Section := Map("max_tap_count", 7, "tap_field", "tap_action_{n}", "hold_field", "hold_after_taps_{n}",
		"at_once_keys", [], "risky_keys", [], "superseded_by", Map())
	Spec := TapDanceDeriveSpec(Section)
	AssertEqual(6, Spec["taps"].Length, "one tap field per count from 2")
	AssertEqual("tap_action_2,tap_action_7", Spec["taps"][1] . "," . Spec["taps"][6], "the tap fields")
	AssertEqual("hold_after_taps_1,hold_after_taps_6", Spec["holds"][1] . "," . Spec["holds"][6], "the hold fields")
	for Broken in [1, 2.5, "5"] {
		Section["max_tap_count"] := Broken
		AssertThrows(() => TapDanceDeriveSpec(Section), "an unusable maximum is refused")
	}
}
Test("tap dance: the fields derive from the one maximum (tap-dance-max)", _CTD_FieldsDeriveFromTheMaximum)

_CTD_MaximumFiresAndOnePastIsRefused() {
	Maximum := TapDanceMaxCount()
	Machine := TapDanceMachine(Map(1, "tap", Maximum, "last"), Map(), 200, "hold", Maximum)
	Loop Maximum {
		AssertEqual(A_Index == Maximum ? "tap:" . Maximum : "", _CTD_Spell(Machine.Down(A_Index * 100)), "key-down " . A_Index)
		AssertEqual("", _CTD_Spell(Machine.Up(A_Index * 100 + 40)), "release " . A_Index)
	}
	AssertThrows(() => TapDanceMachine(Map(1, "tap", Maximum + 1, "past"), Map(), 200, "hold", Maximum), "one tap past the maximum is refused")
	AssertEqual(true, TapDanceFieldIsPastLimit("tap_action_" . (Maximum + 1)), "a tap field past the maximum")
	AssertEqual(true, TapDanceFieldIsPastLimit("hold_after_taps_" . Maximum), "a hold field past the maximum")
	AssertEqual(false, TapDanceFieldIsPastLimit("tap_action"), "the single tap is no tap-dance field")
}
Test("tap dance: the maximum fires and one past it is refused (tap-dance-max)", _CTD_MaximumFiresAndOnePastIsRefused)
