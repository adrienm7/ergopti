; tests/unit/keyboard/engine/tap_hold/test_tap_dance_machine.ahk

; ==============================================================================
; MODULE: The tap-dance decisions, one key at a time
; DESCRIPTION:
; Replays _shared/tests/corpus/tap_dance/vectors.json, the presses every driver
; must judge alike, on the Windows machine (tap_hold/engine/tap_dance.ahk), then
; the presses the corpus leaves out: a key pressed again exactly when the wait
; ends, a delay of zero, a shape the settings file could hold but no key can.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Playing a machine =======
; ====================================
; ====================================

_THTD_Corpus() {
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\tap_dance\vectors.json", "UTF-8"))
}

; The machine a corpus row describes: each listed count has an action, the
; counts of same_hold have the key's ordinary one.
_THTD_CorpusMachine(Dance) {
	Taps := Map(1, "tap 1"), Holds := Map(), Early := Map()
	for Count in Dance["taps"]
		Taps[Count] := "tap " . Count
	for Count in Dance["holds"]
		Holds[Count] := "hold " . Count
	for Count in Dance.Get("same_hold", [])
		Holds[Count] := Holds[1]
	for Count in Dance.Get("early", [])
		Early[Count] := true
	return TapDanceMachine(Taps, Holds, Dance["term_ms"], Dance["interrupt"], TapDanceMaxCount(),
		Dance.Get("at_once", false), Dance.Get("lone_tap_ms", 0), Dance.Get("tap_min_ms", 0), Early)
}

; The decisions of one event, as the corpus spells them: "tap:1 hold:2".
_THTD_Judge(Machine, Op, At) {
	switch Op {
		case "down": Decisions := Machine.Down(At)
		case "up": Decisions := Machine.Up(At)
		case "other_down": Decisions := Machine.OtherDown(At)
		case "tick": Decisions := Machine.Tick(At)
		case "cancel": Decisions := Machine.Cancel()
		default: throw ValueError("Unknown tap-dance event.", -1, Op)
	}
	Text := ""
	for Decision in Decisions
		Text .= (Text == "" ? "" : " ") . Decision["kind"] . ":" . Decision["count"]
	return Text
}

; Plays [op, at, expected decisions, expected deadline] rows; the deadline is
; checked only where a row gives one.
_THTD_Replay(Name, Machine, Steps*) {
	for Index, Step in Steps {
		Where := Name . ", step " . Index . " (" . Step[1] . " at " . Step[2] . " ms)"
		AssertEqual(Step[3], _THTD_Judge(Machine, Step[1], Step[2]), Where)
		if (Step.Length > 3)
			AssertEqual(Step[4], Machine.Deadline(), Where . ": the next instant it can decide")
	}
}





; =====================================
; =====================================
; ======= 2/ The shared corpus ========
; =====================================
; =====================================

_THTD_CorpusIsReplayed() {
	Rows := _THTD_Corpus()["cases"]
	AssertTrue(Rows.Length >= 40, "the shared corpus is there")
	for Row in Rows {
		Machine := _THTD_CorpusMachine(Row["dance"])
		AssertEqual(!!Row["is_dance"], !!Machine.IsDance(), Row["id"] . ": whether the key needs a dance")
		Steps := []
		for Step in Row["steps"] {
			Steps.Push([Step[1], Step[2], Step[3]])
			if (Step.Length > 3 && Step[4].Has("deadline"))
				Steps[Steps.Length].Push(Step[4]["deadline"] == "none" ? "" : Step[4]["deadline"])
		}
		_THTD_Replay(Row["id"], Machine, Steps*)
	}
}
Test("tap dance machine: every press of the shared corpus is judged as on the other systems (tap-dance-corpus)", _THTD_CorpusIsReplayed)





; ========================================
; ========================================
; ======= 3/ Outside the corpus ==========
; ========================================
; ========================================

_THTD_Machine(Taps, Holds := Map(), Interrupt := "hold", Rest*) => TapDanceMachine(Taps, Holds, 200, Interrupt, 5, Rest*)

_THTD_LatePress() {
	_THTD_Replay("a press at the very end of the wait", _THTD_Machine(Map(1, "a", 2, "b")),
		["down", 0, ""], ["up", 50, "", 251], ["down", 251, "tap:1"], ["up", 300, "", 501], ["tick", 501, "tap:1", ""])
	_THTD_Replay("a press one ms before it", _THTD_Machine(Map(1, "a", 2, "b")),
		["down", 0, ""], ["up", 50, "", 251], ["down", 250, "tap:2"])
	_THTD_Replay("a press long after it", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h")),
		["down", 0, ""], ["up", 50, ""], ["down", 900, "tap:1", 1101], ["tick", 1101, "hold:1"], ["up", 1200, "release:1"])
	_THTD_Replay("a delay of 0 ms", TapDanceMachine(Map(1, "a", 2, "b"), Map(), 0, "hold", 5),
		["down", 10, ""], ["up", 10, "", 11], ["down", 10, "tap:2"], ["up", 10, "", ""])
}
Test("tap dance machine: a press that comes too late starts again, after the tap it missed (tap-dance-late)", _THTD_LatePress)

_THTD_OnlyItsOwnKeyEndsAPress() {
	_THTD_Replay("held after a typed tap", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h"), "tap"),
		["down", 0, ""], ["other_down", 20, "tap:1", ""], ["down", 500, "", ""], ["other_down", 510, ""],
		["tick", 900, ""], ["up", 950, "", ""], ["up", 960, ""], ["down", 1000, "", 1201])
	_THTD_Replay("held after the last tap", _THTD_Machine(Map(1, "a", 2, "b")),
		["down", 0, ""], ["up", 50, ""], ["down", 100, "tap:2", ""], ["down", 600, ""], ["down", 630, ""], ["up", 650, "", ""],
		["down", 700, ""], ["up", 750, "", 951])
	_THTD_Replay("let go in the same millisecond", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h")),
		["down", 0, ""], ["up", 0, "", 201], ["tick", 201, "tap:1"])
	_THTD_Replay("held one ms", TapDanceMachine(Map(1, "a", 2, "b"), Map(1, "h"), 0, "hold", 5),
		["down", 0, "", 1], ["tick", 1, "hold:1"], ["up", 1, "release:1", ""])
	_THTD_Replay("held past the delay", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h")),
		["down", 0, ""], ["tick", 201, "hold:1", ""], ["down", 300, ""], ["down", 330, ""], ["tick", 900, ""],
		["up", 950, "release:1", ""], ["up", 960, ""])
	_THTD_Replay("nothing pressed", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h")),
		["up", 0, "", ""], ["other_down", 10, ""], ["tick", 5000, ""], ["cancel", 5001, "", ""])
	_THTD_Replay("forgotten while down", _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h")),
		["down", 0, ""], ["cancel", 30, "", ""], ["up", 60, "", ""], ["down", 100, "", 301], ["up", 160, "", 361])
}
Test("tap dance machine: a decided press says nothing more until its key comes up (tap-dance-spent)", _THTD_OnlyItsOwnKeyEndsAPress)

_THTD_RepeatingKey() {
	_THTD_Replay("a key that types at once, held", _THTD_Machine(Map(1, "a", 2, "b"), Map(), "tap", true),
		["down", 0, "tap:1", ""], ["down", 400, "tap:1"], ["up", 420, "", ""], ["down", 440, "tap:1"],
		["up", 460, "", 661], ["down", 500, "tap:2"])
	_THTD_Replay("a key that types at once, another key under it", _THTD_Machine(Map(1, "a", 2, "b"), Map(), "tap", true),
		["down", 0, "tap:1"], ["other_down", 20, ""], ["up", 60, "", ""],
		["down", 100, "tap:1"])
}
Test("tap dance machine: a key that types at once repeats while held (tap-dance-repeat)", _THTD_RepeatingKey)

; What a key does while it is down, and whether it waits for a second tap.
_THTD_Presence() {
	Machine := _THTD_Machine(Map(1, "a", 2, "b"), Map(1, "h"))
	Told := ""
	Say() => Told .= (Told == "" ? "" : " ") . (Machine.Busy() ? "busy" : "rest") . (Machine.KeyDown() ? "+down" : "")
	Say(), Machine.Down(0), Say(), Machine.Up(60), Say(), Machine.Tick(261), Say()
	Machine.Down(1000), Machine.Tick(1201), Say(), Machine.Cancel(), Say()
	AssertEqual("rest busy+down busy rest busy+down rest", Told, "at rest, pressed, waiting, done, held, forgotten")
}
Test("tap dance machine: a key is under way from its press to the end of its wait (tap-dance-busy)", _THTD_Presence)

_THTD_HowOftenATapIsTyped() {
	Plan(Machine, Count) => Machine.TapPlan(Count)[1] . " x" . Machine.TapPlan(Count)[2]
	Waiting := _THTD_Machine(Map(1, "a", 3, "c"))
	AtOnce := _THTD_Machine(Map(1, "a", 3, "c"), Map(), "tap", true)
	AssertEqual("1 x1", Plan(Waiting, 1), "one tap")
	AssertEqual("1 x2", Plan(Waiting, 2), "two taps, no action of their own: the single tap twice")
	AssertEqual("3 x1", Plan(Waiting, 3), "three taps have their action")
	AssertEqual("1 x1", Plan(AtOnce, 2), "the first tap ran already on a key that types at once")
}
Test("tap dance machine: taps without an action of their own are typed one by one (tap-dance-plan)", _THTD_HowOftenATapIsTyped)





; ======================================
; ======================================
; ======= 4/ Shapes it refuses =========
; ======================================
; ======================================

; The refusal of TapDanceMachine(Args*): who refused, the message and the value.
_THTD_Refusal(Args*) {
	try {
		TapDanceMachine(Args*)
	} catch ValueError as Refused {
		return Refused.What . " | " . Refused.Message . " | " . Refused.Extra
	}
	return "accepted"
}

_THTD_RefusedShapes() {
	Tap := Map(1, "a"), None := Map(), By := "TapDanceMachine.Prototype.__New | "
	Cases := [
		[[Tap, None, -1, "hold", 5], "A tap dance needs its term in whole ms. | -1"],
		[[Tap, None, 200.5, "hold", 5], "A tap dance needs its term in whole ms. | 200.5"],
		[[Tap, None, 200, "hold", 5, false, -1], "A tap dance needs its lone tap in whole ms. | -1"],
		[[Tap, None, 200, "hold", 5, false, 0, "50"], "A tap dance needs its shortest tap in whole ms. | 50"],
		[[Tap, None, 200, "both", 5], "A tap dance's interrupt is 'hold' or 'tap'. | both"],
		[[Tap, None, 200, "hold", 1], "A tap dance needs the shared maximum of taps. | 1"],
		[[Tap, None, 200, "hold", "5"], "A tap dance needs the shared maximum of taps. | 5"],
		[[Map(0, "a"), None, 200, "hold", 5], "A tap dance counts 1 to 5 taps. | 0"],
		[[Map(6, "a"), None, 200, "hold", 5], "A tap dance counts 1 to 5 taps. | 6"],
		[[Tap, Map("2", "h"), 200, "hold", 5], "A tap dance counts 1 to 5 taps. | 2"],
		[[Tap, Map(6, "h"), 200, "hold", 5], "A tap dance counts 1 to 5 taps. | 6"]]
	for Row in Cases
		AssertEqual(By . Row[2], _THTD_Refusal(Row[1]*))
	AssertEqual("accepted", _THTD_Refusal(Tap, None, 0, "tap", 2), "no delay and two taps at most is the smallest dance")
	AssertEqual("accepted", _THTD_Refusal(Map(1, "a", 5, "e"), Map(5, "h"), 200, "hold", 5), "the last count is allowed")
}
Test("tap dance machine: a shape no key can have is refused, naming what is wrong (tap-dance-shape)", _THTD_RefusedShapes)

_THTD_EmptySlots() {
	Machine := _THTD_Machine(Map(1, "a", 2, ""), Map(1, "h", 3, ""))
	AssertFalse(Machine.IsDance(), "slots left empty make no dance")
	_THTD_Replay("slots left empty", Machine, ["down", 0, "", 201], ["up", 60, "tap:1", ""])
	_THTD_Replay("only three taps do something", _THTD_Machine(Map(1, "", 3, "c")),
		["down", 0, ""], ["up", 40, "", 241], ["down", 80, ""], ["up", 120, "", 321], ["down", 160, "tap:3"])
	AssertTrue(_THTD_Machine(Map(1, "a"), Map(2, "h")).IsDance(), "a hold after a tap makes one")
}
Test("tap dance machine: an empty slot is no slot (tap-dance-empty-slot)", _THTD_EmptySlots)
