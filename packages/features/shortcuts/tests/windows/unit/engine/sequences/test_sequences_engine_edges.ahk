; tests/unit/shortcuts/engine/sequences/test_sequences_engine_edges.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Engine Edges (Windows)
; DESCRIPTION:
; The cases the shared corpus leaves open: which bindings conflict when scopes
; meet, what a run of taps gives back when something else happens, what a
; waiting sequence answers, and the deadlines the runtime arms timers from.
; ==============================================================================

#Requires AutoHotkey v2.0

; An engine over [trigger, action, scope, apps, swallow] rows; 300 ms windows.
_SQEE_Engine(Rows, Unknown := "pass") {
	return ShortcutSequenceEngine(Map("bindings", _SQEE_Bindings(Rows), "double_window_ms", 300,
		"step_wait_ms", 1500, "unknown", Unknown))
}

_SQEE_Bindings(Rows) {
	Bindings := []
	for Row in Rows {
		Binding := Map("trigger", Row[1], "action", Row[2])
		if Row.Length > 2
			Binding["scope"] := Row[3], Binding["apps"] := Row[4]
		if Row.Length > 4
			Binding["swallow"] := Row[5]
		Bindings.Push(Binding)
	}
	return Bindings
}

; "kind trigger other" of every problem, joined.
_SQEE_Problems(Rows) {
	Text := ""
	for Problem in ShortcutSequenceCheck(_SQEE_Bindings(Rows), Map())["problems"]
		Text .= Problem["kind"] . " " . Problem["trigger"] . " " . Problem["other"] . "|"
	return Text
}





; ============================
; ============================
; ======= 1/ Conflicts =======
; ============================
; ============================

_SQEE_Scopes() {
	Meets(ScopeA, AppsA, ScopeB, AppsB, Meet, Label) {
		Expected := Meet ? "duplicate double-primary_a double-primary_a|" : ""
		AssertEqual(Expected, _SQEE_Problems([["double-primary_a", "one", ScopeA, AppsA],
			["double-primary_a", "two", ScopeB, AppsB]]), Label)
	}
	Meets("all", [], "all", [], true, "two bindings everywhere")
	Meets("all", [], "only", ["a.exe"], true, "everywhere and one application")
	Meets("except", ["a.exe"], "except", ["a.exe"], true, "both leave the same application out")
	Meets("only", ["a.exe"], "only", ["b.exe"], false, "two different applications")
	Meets("only", ["a.exe", "b.exe"], "only", ["b.exe"], true, "one application in common")
	Meets("only", ["a.exe"], "except", ["a.exe"], false, "the only application is left out")
	Meets("except", ["a.exe"], "only", ["a.exe"], false, "the same, the other way round")
	Meets("only", ["a.exe", "b.exe"], "except", ["a.exe"], true, "one application is kept")
	Meets("except", ["a.exe"], "only", ["b.exe"], true, "the same, the other way round")
}
Test("shortcut sequences: bindings conflict only where their scopes meet (sequences-scopes)", _SQEE_Scopes)

_SQEE_Refusals() {
	AssertEqual("invalid_scope double-primary_a |", _SQEE_Problems([["double-primary_a", "one", "only", [""]]]))
	AssertEqual("invalid_scope double-primary_a |", _SQEE_Problems([["double-primary_a", "one", "only", [3]]]))
	Checked := ShortcutSequenceCheck([Map("trigger", "double-primary_a", "action", "one", "scope", "")], Map())
	AssertEqual("all", Checked["accepted"][1]["scope"]["mode"], "an empty scope is everywhere")
	AssertEqual(0, Checked["accepted"][1]["scope"]["apps"].Count)
	AssertFalse(Checked["accepted"][1]["swallow"], "a first press is kept unless the binding says otherwise")
	Checked := ShortcutSequenceCheck([Map("trigger", "double-primary_a")], Map())
	AssertEqual("invalid", Checked["problems"][1]["kind"], "a binding with no action is invalid")
	AssertEqual("prefix seq-primary_k-a seq-primary_k-a-b|", _SQEE_Problems([["seq-primary_k-a-b", "one"],
		["seq-primary_k-a-c", "two"], ["seq-primary_k-a", "three"]]), "the first conflicting binding is named")
}
Test("shortcut sequences: an unusable binding is reported with its reason (sequences-scopes)", _SQEE_Refusals)





; ===============================
; ===============================
; ======= 2/ Runs of taps =======
; ===============================
; ===============================

_SQEE_HookedAndDeadlines() {
	Engine := _SQEE_Engine([["double-primary_a", "one"], ["double-primary_b", "two", "all", [], true],
		["seq-primary_k-s", "three"], ["tap3-primary_a", "four"]])
	AssertTrue(Engine.IsHooked("primary_k"), "a first step is hooked")
	AssertFalse(Engine.IsHooked("zz"), "another key is not")
	AssertEqual("", Engine.NextDeadline(), "nothing is pending")
	AssertEqual(0, Engine.PathDisplay().Length, "nothing was typed")
	AssertEqual(0, Engine.Hints().Length, "nothing can follow")
	Engine.Press("primary_b", 1000)
	AssertEqual(1300, Engine.NextDeadline(), "a swallowed press waits for the window")
	AssertTrue(Engine.IsHooked("zz"), "every key is hooked while a press is held back")
	Engine.Cancel()
	AssertEqual("", Engine.NextDeadline())
	Engine.Press("primary_a", 2000), Engine.Press("primary_a", 2100)
	AssertEqual(2400, Engine.NextDeadline(), "a longer run may follow")
	AssertTrue(Engine.IsHooked("zz"), "every key is hooked while a shorter count waits")
	Engine.Cancel()
	Engine.Press("primary_k", 3000)
	AssertEqual(4500, Engine.NextDeadline(), "the next key of the sequence")
	AssertTrue(Engine.IsHooked("zz"), "every key is hooked while a sequence waits")
	AssertEqual("three", Engine.Press("s", 3100)["fire"]["action"])
	AssertEqual("", Engine.NextDeadline(), "a finished sequence waits for nothing")
}
Test("shortcut sequences: the engine names its next deadline and what it hooks (sequences-runs)", _SQEE_HookedAndDeadlines)

_SQEE_Cancel() {
	Engine := _SQEE_Engine([["double-primary_a", "one", "all", [], true]])
	Engine.Press("primary_a", 1000)
	Engine.Cancel()
	AssertEqual(0, Engine.Tick(5000).Count, "a canceled press is never given back")
	Engine.Press("primary_a", 6000)
	Engine.Cancel()
	AssertFalse(Engine.Press("primary_a", 6100).Has("fire"), "the tap after a cancel is a first tap")
	Engine := _SQEE_Engine([["double-primary_a", "one"], ["tap3-primary_a", "two"]])
	Engine.Press("primary_a", 1000), Engine.Press("primary_a", 1100)
	Engine.Cancel()
	AssertEqual(0, Engine.Tick(5000).Count, "a canceled count never fires")
	Engine := _SQEE_Engine([["double-primary_a", "one"]])
	Engine.Press("primary_a", 1000), Engine.Press("primary_a", 1100)
	Engine.Press("primary_a", 1200)
	AssertEqual("one", Engine.Press("primary_a", 1300)["fire"]["action"], "a fired run starts again")
}
Test("shortcut sequences: a cancel forgets the run of taps (sequences-runs)", _SQEE_Cancel)

_SQEE_OtherStep() {
	Engine := _SQEE_Engine([["double-primary_a", "one", "all", [], true], ["double-primary_b", "two", "all", [], true]])
	Engine.Press("primary_a", 1000)
	Decision := Engine.Press("primary_b", 1050)
	AssertEqual("primary_a", Decision["replay"], "the held press is given back before the other one")
	Engine := _SQEE_Engine([["double-primary_a", "one"], ["tap3-primary_a", "three"], ["double-primary_b", "two"]])
	Engine.Press("primary_a", 1000), Engine.Press("primary_a", 1050)
	AssertEqual("one", Engine.Press("primary_b", 1100)["fire"]["action"], "the reached count runs before the other key")
}
Test("shortcut sequences: another bound key ends the run first (sequences-runs)", _SQEE_OtherStep)

; A press that arrives after the window carries what the expired run owed.
_SQEE_Expired() {
	Engine := _SQEE_Engine([["double-primary_a", "one", "all", [], true]])
	Engine.Press("primary_a", 1000)
	Decision := Engine.Press("primary_a", 5000)
	AssertEqual("primary_a", Decision["replay"], "the late press gives the first one back")
	AssertFalse(Decision.Has("replay_times"))
	Engine := _SQEE_Engine([["tap3-primary_a", "one", "all", [], true]])
	Engine.Press("primary_a", 1000), Engine.Press("primary_a", 1100)
	Decision := Engine.Press("zz", 5000)
	AssertEqual("primary_a", Decision["replay"])
	AssertEqual(2, Decision["replay_times"], "both presses are given back")
	Engine := _SQEE_Engine([["double-primary_a", "one"], ["tap3-primary_a", "two"]])
	Engine.Press("primary_a", 1000), Engine.Press("primary_a", 1100)
	AssertEqual("one", Engine.Press("zz", 5000)["fire"]["action"], "the reached count runs with the late key")
}
Test("shortcut sequences: a late press carries what the expired run owed (sequences-runs)", _SQEE_Expired)

_SQEE_Repeats() {
	Engine := _SQEE_Engine([["double-primary_a", "one", "all", [], true], ["seq-primary_k-s", "two"]])
	Engine.Press("primary_a", 1000)
	Decision := Engine.Press("primary_b", 1100, "", true)
	AssertFalse(Decision.Has("replay"), "another key repeating does not end the run")
	AssertFalse(Decision.Has("consume"))
	Engine.Press("primary_k", 2000)
	Engine.Press("escape", 2100)
	AssertTrue(Engine.Press("primary_k", 2200, "", true).Get("consume", false), "a held first step stays swallowed")
}
Test("shortcut sequences: an auto-repeat ends only its own run (sequences-runs)", _SQEE_Repeats)

_SQEE_Shared() {
	Engine := _SQEE_Engine([["double-primary_a", "one", "all", [], true], ["tap3-primary_a", "two"]])
	AssertTrue(Engine.FirstSteps()[1]["swallow"], "one swallowing count swallows the first press")
	Engine := _SQEE_Engine([["double-primary_a", "one", "only", ["a.exe"]], ["seq-primary_a-s", "two", "only", ["b.exe"]]])
	AssertEqual(1, Engine.FirstSteps().Length)
	AssertTrue(Engine.FirstSteps()[1]["taps"], "a sequence elsewhere keeps the step's repeated taps")
	Engine := _SQEE_Engine([["release-left_ctrl-left_shift", "one", "only", ["a.exe"]],
		["release-left_ctrl-left_shift", "two", "only", ["b.exe"]]])
	Pair := ["left_ctrl", "left_shift"]
	AssertEqual(1, Engine.ReleasePairs().Length, "one pair, two applications")
	AssertEqual("one", Engine.ReleaseBinding(Pair, "a.exe")["action"])
	AssertEqual("two", Engine.ReleaseBinding(Pair, "b.exe")["action"])
	AssertEqual("", Engine.ReleaseBinding(Pair, "c.exe"), "no binding applies there")
	AssertEqual("", Engine.ReleaseBinding(["left_ctrl", "right_shift"], "a.exe"), "that pair is bound to nothing")
}
Test("shortcut sequences: bindings of one key in several applications all stay (sequences-runs)", _SQEE_Shared)





; ==========================
; ==========================
; ======= 3/ Waiting =======
; ==========================
; ==========================

; « k a » ends in x.exe; the longer « k a b » belongs to y.exe.
_SQEE_Waiting() {
	Engine := _SQEE_Engine([["seq-primary_k-a", "one", "only", ["x.exe"]], ["seq-primary_k-a-b", "two", "only", ["y.exe"]]])
	Engine.Press("primary_k", 1000, "X.EXE")
	AssertEqual(1, Engine.Hints("x.exe").Length, "one key can follow")
	AssertEqual("one", Engine.Hints("x.exe")[1].Get("action", ""), "the step ends a sequence here")
	AssertEqual("seq-primary_k-a", Engine.Hints("y.exe")[1].Get("prefix", ""), "and is a group there")
	AssertEqual(0, Engine.Hints("z.exe").Length, "nothing can follow where no binding applies")
	Decision := Engine.Press("a", 1100, "x.exe")
	AssertEqual("one", Decision["fire"]["action"])
	AssertFalse(Decision.Has("waiting"))
}
Test("shortcut sequences: a step ends or continues by the application (sequences-waiting)", _SQEE_Waiting)

_SQEE_Unknown() {
	Engine := _SQEE_Engine([["seq-primary_k-s", "one"]])
	Engine.Press("primary_k", 1000)
	AssertEqual("unknown", Engine.Press("z", 1100)["cancelled"])
	AssertFalse(Engine.Waiting(), "an unknown key ends the sequence")
	AssertEqual("", Engine.NextDeadline())
}
Test("shortcut sequences: an unknown continuation ends the wait (sequences-waiting)", _SQEE_Unknown)

_SQEE_AppNames() {
	; "mutated" is an application name like any other: an unnamed application is none of them.
	Engine := _SQEE_Engine([["seq-primary_k-s", "one", "except", ["mutated"]]])
	AssertTrue(Engine.Press("primary_k", 1000).Get("waiting", false), "an unnamed application is not left out")
	AssertEqual(1, Engine.Hints().Length, "and its hints are listed")
	Engine.Cancel()
	AssertFalse(Engine.Press("primary_k", 2000, "mutated").Has("waiting"), "the application of that name is")
	Engine := _SQEE_Engine([["seq-primary_k-s", "one", "only", ["notepad.exe"]]])
	AssertTrue(Engine.Press("primary_k", 1000, "NotePad.EXE").Get("waiting", false), "names are compared without case")
}
Test("shortcut sequences: the application is matched by its name alone (sequences-waiting)", _SQEE_AppNames)
