; tests/unit/keyboard/engine/altgr/test_star_slot_press.ahk

; ==============================================================================
; MODULE: One Press Of Win And A Key
; DESCRIPTION:
; What a press runs when several owners want it: the user's shortcut on that
; key, the user's shortcut on the ★ key, a feature, Win+★, then the layout.
; Windows asks the broker twice, once to know whether the driver takes the
; press and once to run it; both answers follow the same order.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The order =======
; ============================
; ============================

; Who wants which key: SC010 the user, SC020 a feature, SC01E the layout, SC02E
; types ★ and also carries a shortcut of the user, a feature and the layout.
_SSTP_State(Feature, Layout) => Map("initialized", true, "configuration_generation", 6, "source_generation", 5,
	"decision", Map("source", Map("native_code", 0x2E)),
	"ordinary_physical", Map("SC010", Map("slot", "meta_4")),
	"ordinary_claim", Map("slot", "meta_c"),
	"legacy", Map("SC020", Feature, "SC02E", Feature),
	"layouts", Map("SC01E", [Map("callback", Layout, "criterion", 0)], "SC02E", [Map("callback", Layout, "criterion", 0)]))

; The live gates: Open unless a case closes one.
_SSTP_Gates(Changes) {
	Gates := { Master: true, Inhibited: false, Current: true, Deliver: true, Unarmed: "" }
	for Name, Value in Changes.OwnProps()
		Gates.%Name% := Value
	return Gates
}

_SSTP_Asking(Gates, Body) => _HUI_With([
	[_StarSlotAdmission, () => Map("master", Gates.Master, "paused", false, "inhibited", Gates.Inhibited)],
	[_StarSlotSourceIsCurrent, () => Gates.Current],
	[_StarSlotDeliveryState, () => "now"],
	[StarSlotCanDeliver, (Decision, Now) => (AssertEqual("46 now", Decision["source"]["native_code"] . " " . Now), Gates.Deliver)],
	[_StarSlotArmedAction, (Slot) => InStr(" " . Gates.Unarmed . " ", " " . Slot . " ") ? "none" : "copy"]], Body)

; The winner of a press of Scan, in words.
_SSTP_Winner(Scan, Changes := {}) {
	Winner := _SSTP_Asking(_SSTP_Gates(Changes), _StarSlotBrokerWinner.Bind(Scan))
	if !(Winner is Map)
		return AssertEqual(0, Winner, "nobody is told as 0") . "nobody"
	return Winner["kind"] . (Winner.Has("slot") ? " " . Winner["slot"] : "")
		. (Winner.Has("callback") ? " " . Winner["callback"].Call() : "")
		. (Winner.Has("decision") ? " " . Winner["decision"]["source"]["native_code"] : "")
}

; Each row is [expected winner, key, what is closed].
_SSTP_Expect(Rows*) {
	for Row in Rows
		AssertEqual(Row[1], _SSTP_Winner(Row[2], Row.Length > 2 ? Row[3] : {}), Row[2] . ", case " . A_Index)
}

_SSTP_OrderOfTheKeys(State) {
	_SSTP_Expect(
		["ordinary meta_4", "SC010"],
		["nobody", "SC010", { Master: false }],
		["nobody", "SC010", { Inhibited: true }],
		["nobody", "SC010", { Unarmed: "meta_4" }],
		["legacy feature", "SC020"],
		["nobody", "SC020", { Master: false }],
		["nobody", "SC020", { Inhibited: true }],
		["layout layout", "SC01E"],
		["layout layout", "SC01E", { Master: false, Inhibited: true, Current: false, Deliver: false }],
		["nobody", "SC030"])
}
Test("★ key press: the user's shortcut, a feature and the layout each answer their own key",
	_SSTA_With.Bind(_SSTP_State(() => "feature", () => "layout"), _SSTP_OrderOfTheKeys))

_SSTP_OrderOnTheStarKey(State) {
	_SSTP_Expect(
		["ordinary meta_c", "SC02E"],
		["legacy feature", "SC02E", { Unarmed: "meta_c" }],
		["legacy feature", "SC02E", { Current: false }],
		["contextual 46", "SC02E", { Master: false }],
		["contextual 46", "SC02E", { Inhibited: true }],
		["layout layout", "SC02E", { Master: false, Deliver: false }])
	State["ordinary_claim"] := 0
	_SSTP_Expect(["legacy feature", "SC02E"])
	State["legacy"] := Map()
	_SSTP_Expect(["contextual 46", "SC02E"], ["layout layout", "SC02E", { Deliver: false }], ["layout layout", "SC01E"])
	State["decision"] := Map("source", 0)
	_SSTP_Expect(["layout layout", "SC02E"])
	State["decision"] := 0
	_SSTP_Expect(["layout layout", "SC02E"])
}
Test("★ key press: on the ★ key, the user's shortcut comes first and the layout last",
	_SSTA_With.Bind(_SSTP_State(() => "feature", () => "layout"), _SSTP_OrderOnTheStarKey))

_SSTP_LayoutContexts(State) {
	Row(Name, Criterion) => Map("callback", () => Name, "criterion", Criterion)
	State["layouts"] := Map("SC01E", [Row("first", () => false), Row("second", () => true), Row("third", 0)])
	_SSTP_Expect(["layout second", "SC01E"])
	State["layouts"] := Map("SC01E", [Row("first", () => false)])
	_SSTP_Expect(["nobody", "SC01E"])
	State["layouts"] := Map("SC01E", [Row("first", 0), Row("second", () => true)])
	_SSTP_Expect(["layout first", "SC01E"])
}
Test("★ key press: the layout answers with the first context that is live",
	_SSTA_With.Bind(_SSTP_State(() => "feature", () => "layout"), _SSTP_LayoutContexts))

_SSTP_NothingBeforeTheStartNorPaused(State) {
	Was := A_IsSuspended
	try {
		Suspend(0)
		State["initialized"] := false
		_SSTP_Expect(["nobody", "SC010"], ["nobody", "SC01E"])
		State["initialized"] := true
		_SSTP_Expect(["ordinary meta_4", "SC010"])
		Suspend(1)
		_SSTP_Expect(["nobody", "SC010"], ["nobody", "SC01E"])
	} finally Suspend(Was ? 1 : 0)
}
Test("★ key press: a driver not started or paused takes no press",
	_SSTA_With.Bind(_SSTP_State(() => "feature", () => "layout"), _SSTP_NothingBeforeTheStartNorPaused))





; =================================================
; =================================================
; ======= 2/ Taking the press, then running =======
; =================================================
; =================================================

_SSTP_Taken(Winner, Generations*) => _HUI_With([[_StarSlotBrokerWinner, (Scan) => (AssertEqual("SC01E", Scan), Winner)]],
	() => _StarSlotBrokerCriterion("SC01E", Generations*))

_SSTP_TakesOnlyWhatItCanRun(State) {
	AssertTrue(_SSTP_Taken(Map(), 6, 5, "#SC01E") == true, "somebody answers")
	AssertTrue(_SSTP_Taken(0, 6, 5) == false, "nobody does: the press is the application's")
	AssertTrue(_SSTP_Taken(Map(), 7, 5) == false, "the slots changed since")
	AssertTrue(_SSTP_Taken(Map(), 6, 4) == false, "the layout changed since")
}
Test("★ key press: a press nobody answers is left to the application",
	_SSTA_With.Bind(_SSTP_State(0, 0), _SSTP_TakesOnlyWhatItCanRun))

; What a press runs. Deliver is asked again just before Win+★ runs.
_SSTP_Ran(Winner, Configuration := 6, Source := 5, Deliver := true) {
	Calls := []
	if Winner is Map && Winner["kind"] == "layout"
		Winner["callback"] := (Args*) => Calls.Push("layout " . Args.Length)
	_HUI_With([[_StarSlotBrokerWinner, (Scan) => (AssertEqual("SC01E", Scan), Winner)],
		[_StarSlotDeliveryState, () => "now"],
		[StarSlotCanDeliver, (Decision, Now) => (AssertEqual("decision now", Decision . " " . Now), Deliver)],
		[RunKeyboardShortcutAction, (Slot) => Calls.Push("run " . Slot)]],
		() => _StarSlotBrokerDispatch("SC01E", Configuration, Source, "#SC01E"))
	return _HUI_Join(Calls)
}

_SSTP_RunsTheWinner(State) {
	Ordinary() => Map("kind", "ordinary", "slot", "meta_4")
	Star() => Map("kind", "contextual", "decision", "decision")
	AssertEqual("run meta_4", _SSTP_Ran(Ordinary()), "the user's shortcut")
	AssertEqual("run meta_star", _SSTP_Ran(Star()), "Win+★")
	AssertEqual("", _SSTP_Ran(Star(), , , false), "Win+★ that may no longer run")
	AssertEqual("layout 0", _SSTP_Ran(Map("kind", "layout")), "the layout's own remap")
	AssertEqual("", _SSTP_Ran(0), "nobody any more")
	AssertEqual("", _SSTP_Ran(Ordinary(), 7), "the slots changed since the press")
	AssertEqual("", _SSTP_Ran(Ordinary(), , 4), "the layout changed since the press")
}
Test("★ key press: the press runs its winner once, unless something changed since",
	_SSTA_With.Bind(_SSTP_State(0, 0), _SSTP_RunsTheWinner))
