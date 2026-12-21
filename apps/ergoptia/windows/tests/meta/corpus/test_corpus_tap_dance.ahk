; tests/meta/corpus/test_corpus_tap_dance.ahk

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
global _CTD_CASE_COUNT := 25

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
	return TapDanceMachine(Taps, Holds, Dance["term_ms"], Dance["interrupt"])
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
	for _, Case in _CTD_Corpus()["cases"] {
		Machine := _CTD_Machine(Case["dance"])
		AssertEqual(Case["is_dance"] ? 1 : 0, Machine.IsDance() ? 1 : 0, Case["id"] . ": is_dance")
		for Index, Step in Case["steps"] {
			Where := Case["id"] . " step " . Index . " (" . Step[1] . " at " . Step[2] . ")"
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
	Machine := TapDanceMachine(Map(1, "tap", 3, "triple"), Map(), 200, "tap")
	AssertEqual("1,2", Machine.TapPlan(2)[1] . "," . Machine.TapPlan(2)[2], "a count without its tap types the single tap twice")
	AssertEqual("3,1", Machine.TapPlan(3)[1] . "," . Machine.TapPlan(3)[2], "a count with its tap runs it once")
}
Test("tap dance: a count without a tap of its own types the single tap that many times", _CTD_TapPlan)
