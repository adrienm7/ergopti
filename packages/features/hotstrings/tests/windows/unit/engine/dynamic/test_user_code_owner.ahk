; tests/unit/hotstrings/engine/dynamic/test_user_code_owner.ahk

; ==============================================================================
; MODULE: Owner of the User's Programmable Hotstrings
; DESCRIPTION:
; Which rules of the user's code are accepted, when one runs, what its answer
; may write, and what a change, a pause or a failure in between leaves: never a
; late text, never a run nobody can cancel, always one report.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../../_shared/hotstrings/data/catalogue/user_code.ahk





; =================================
; =================================
; ======= 1/ Rules and text =======
; =================================
; =================================

; One accepted rule, with the changes given.
_UCO_Rule(Changes*) {
	Rule := Map("id", "clock", "suffix", "@clock", "preview", "The time", "callback", (*) => "12:34")
	if Changes.Length
		Rule.Set(Changes*)
	return Rule
}

_UCO_Texts() {
	High := Chr(0xD83D), Low := Chr(0xDE00)
	for Text in ["a", "é★", High . Low, "a" . High . Low . "b", Chr(0xD800) . Chr(0xDC00), Chr(0xDBFF) . Chr(0xDFFF),
		Chr(0xD7FF), Chr(0xE000), "two`nlines"]
		AssertEqual(1, UserCodeTextValid(Text), "text " . A_Index)
	for Text in ["", 5, High, "a" . High, Low, Chr(0xDFFF), Chr(0xDC00) . "a", High . "a", High . Chr(0xDBFF), High . Chr(0xE000),
		Chr(0xD800) . "a", Chr(0xDBFF) . "a", High . Low . Low, High . High . Low]
		AssertTrue(UserCodeTextValid(Text) == false, "half a character or no text " . A_Index)
	for Text in ["a`nb", "a`rb"]
		AssertEqual(0, UserCodeTextValid(Text, true), "a name holds one line")
	AssertEqual(1, UserCodeTextValid("a b", true))
	for Value, Accepted in Map(1, 1, 0, 0, 2, 0, "1", 0, "", 0)
		AssertEqual(Accepted, UserCodeAcknowledged(Value), "receipt " . Value)
}
Test("user code owner: only whole characters are text (user-code-owner)", _UCO_Texts)

_UCO_AcceptedRules() {
	Given := [_UCO_Rule(), _UCO_Rule("id", "clock_2", "suffix", "@Clock")]
	Reason := "left over"
	Owned := UserCodeValidate(Given, &Reason)
	AssertEqual("", Reason)
	AssertEqual("clock @clock The time 4", Owned[1]["id"] . " " . Owned[1]["suffix"] . " " . Owned[1]["preview"] . " " . Owned[1].Count)
	AssertEqual("@Clock", Owned[2]["suffix"], "a capital makes another trigger")
	AssertTrue(Owned[1]["callback"] == Given[1]["callback"] && Owned[1] != Given[1], "a copy the user's code cannot change")
	AssertEqual(0, UserCodeValidate([], &Reason).Length)
}
Test("user code owner: the user's rules are kept in order (user-code-owner)", _UCO_AcceptedRules)

_UCO_RefusedRules() {
	Refuse(Rules) {
		Reason := "left over"
		AssertTrue(UserCodeValidate(Rules, &Reason) == false, "a refused list gives no rule")
		return Reason
	}
	AssertEqual("invalid-rules", Refuse(Map()))
	Hole := [_UCO_Rule(), , _UCO_Rule()]
	AssertEqual("invalid-rule-order", Refuse(Hole))
	AssertEqual("invalid-rule", Refuse(["clock"]))
	for Field in ["id", "suffix", "preview", "callback"] {
		Rule := _UCO_Rule()
		Rule.Delete(Field)
		AssertEqual("invalid-rule", Refuse([Rule]), "no " . Field)
		for Value in ["", 5, "a`nb"]
			AssertEqual("invalid-rule", Refuse([_UCO_Rule(Field, Value)]), Field . " " . A_Index)
	}
	for Id in ["Clock", "1clock", "clock-1", "_clock", "clock ", "cloCk"]
		AssertEqual("invalid-rule", Refuse([_UCO_Rule("id", Id)]), "id " . Id)
	for Field in ["enabled", "ID", "Callback"]
		AssertEqual("unknown-rule-field", Refuse([_UCO_Rule(Field, "x")]), Field)
	AssertEqual("duplicate-rule", Refuse([_UCO_Rule(), _UCO_Rule("suffix", "@other")]))
	AssertEqual("duplicate-rule", Refuse([_UCO_Rule(), _UCO_Rule("id", "other")]))
}
Test("user code owner: a wrong rule refuses the whole list with its reason (user-code-owner)", _UCO_RefusedRules)

_UCO_Transport() {
	AssertTrue(UserCodeEncode("aÉ★") == "61c389e29885")
	AssertEqual("", UserCodeEncode(""))
	AssertTrue(UserCodeDecode("61c389e29885") == "aÉ★")
	AssertEqual("", UserCodeDecode(""))
	AssertEqual("TypeError: User-code transport requires text.", _EXP_Answer(UserCodeEncode.Bind(5)))
	for Value in [61, "6", "616", "6g", "C3", "6 "]
		AssertEqual("ValueError: Invalid user-code transport.", _EXP_Answer(UserCodeDecode.Bind(Value)), "« " . Value . " »")
	for Value in ["ff", "c3", "00", "c080", "6100"]
		AssertEqual("ValueError: Invalid user-code UTF-8 transport.", _EXP_Answer(UserCodeDecode.Bind(Value)), "« " . Value . " »")
}
Test("user code owner: a text crosses to the user's program unchanged (user-code-owner)", _UCO_Transport)





; ==========================
; ==========================
; ======= 2/ A bench =======
; ==========================
; ==========================

; An owner over ports whose answers a test sets in its fields.
class _UCO_Bench {
	__New(Rules := [_UCO_Rule()]) {
		this.current := true, this.commit := true, this.captured := { at: "field" }, this.startAnswer := true
		this.cancelAnswer := true, this.log := [], this.contexts := [], this.operations := []
		this.owner := UserHotstringOwner(Map("capture", (Rule) => this.Answer("captured"), "current", (Capture, Source) => this.Judge(Capture, Source),
			"invoke", (Args*) => this.Launch(Args*), "commit", (Result, Capture, Rule) => this.Write(Result, Capture, Rule),
			"report", (Kind, Id) => (this.log.Push(Kind . ":" . Id), true)))
		AssertTrue(this.owner.Reload(Rules, _UCO_Source()))
		AssertTrue(this.owner.SetEnabled(true))
	}
	; A field's value; a function answers itself, so a test can act in between.
	Answer(Field) => this.%Field% is Func ? this.%Field%.Call() : this.%Field%
	Judge(Capture, Source) {
		AssertTrue(Capture == this.captured && Source["path"] == "mine.ahk")
		return this.Answer("current")
	}
	Launch(Rule, Context, Done, Capture) {
		AssertTrue(Capture == this.captured)
		this.contexts.Push(Context), this.done := Done
		if this.HasOwnProp("launched")
			return this.Answer("launched")
		Operation := { start: (*) => this.Answer("startAnswer"), cancel: (*) => (this.log.Push("cancel"), this.Answer("cancelAnswer")) }
		this.operations.Push(Operation)
		return Operation
	}
	Write(Result, Capture, Rule) {
		AssertTrue(Capture == this.captured)
		this.log.Push("write " . Type(Result) . " " . Result . " " . Rule["id"])
		return this.Answer("commit")
	}
	; What was reported, canceled and written since the last call.
	Told() {
		Text := _JoinParts(this.log), this.log := []
		return Text
	}
	Ask() => this.owner.Request("x@clock")
}

_UCO_Source(Changes*) {
	Source := Map("path", "mine.ahk", "present", 1, "content", "code")
	if Changes.Length
		Source.Set(Changes*)
	return Source
}

_UCO_New(Ports) => UserHotstringOwner(Ports)

_UCO_Ports() {
	Good := Map()
	for Name in ["capture", "current", "invoke", "commit", "report"]
		Good[Name] := (*) => 1
	Owner := UserHotstringOwner(Good)
	AssertEqual("0 0 0 0 0 0 0", Owner.Count() . " " . Owner.generation . " " . Owner.enabled . " " . Owner.stopped . " "
		. Owner.ready . " " . Owner.debt.Length . " " . Owner.source, "an owner starts empty and off")
	AssertEqual("TypeError: Programmable hotstrings require native ports.", _EXP_Answer(_UCO_New.Bind(0)))
	for Name in ["capture", "current", "invoke", "commit", "report"] {
		Missing := Good.Clone(), Missing.Delete(Name)
		Wrong := Good.Clone(), Wrong[Name] := 5
		for Ports in [Missing, Wrong]
			AssertEqual("TypeError: A programmable hotstring native port is missing.", _EXP_Answer(_UCO_New.Bind(Ports)), Name)
	}
}
Test("user code owner: every port is required (user-code-owner)", _UCO_Ports)





; ==========================
; ==========================
; ======= 3/ One run =======
; ==========================
; ==========================

_UCO_FindsAndShows() {
	Bench := _UCO_Bench([_UCO_Rule(), _UCO_Rule("id", "short", "suffix", "lock", "preview", "P")]), Owner := Bench.owner
	AssertEqual("clock", Owner.Find("x@clock")["id"], "the first rule that ends the text")
	AssertEqual("short", Owner.Find("block")["id"])
	for Text in ["@clockx", "@Clock ", "BLOCK", "", 5]
		AssertTrue(Owner.Find(Text) == false, "no rule for " . Text)
	Preview := Owner.Preview("block")
	AssertEqual("3 short lock P", Preview.Count . " " . Preview["id"] . " " . Preview["suffix"] . " " . Preview["preview"], "without its code")
	AssertTrue(Owner.Preview("none") == false)
	Records := Owner.Rules()
	AssertEqual("2 2 3 clock @clock The time short", Owner.Count() . " " . Records.Length . " " . Records[1].Count . " " . Records[1]["id"]
		. " " . Records[1]["suffix"] . " " . Records[1]["preview"] . " " . Records[2]["id"])
	Owner.SetEnabled(false)
	AssertTrue(Owner.Find("block") == false, "nothing while it is off")
}
Test("user code owner: the text typed finds its rule (user-code-owner)", _UCO_FindsAndShows)

_UCO_Writes() {
	for Row in [["12:34", "write String 12:34 clock"], [0, "write Integer 0 clock"], [1, "write Integer 1 clock"],
		["", "invalid-result:clock write Integer 0 clock"], [2, "invalid-result:clock write Integer 0 clock"],
		[1.5, "invalid-result:clock write Integer 0 clock"], [Chr(0xD83D), "invalid-result:clock write Integer 0 clock"]] {
		Bench := _UCO_Bench()
		AssertTrue(Bench.Ask() == true, "the run is started")
		AssertEqual("3 clock @clock 0", Bench.contexts[1].Count . " " . Bench.contexts[1]["id"] . " " . Bench.contexts[1]["suffix"]
			. " " . Bench.contexts[1]["cancelled"].Call(), "the code knows its rule and that it is wanted")
		AssertEqual(1, Bench.done.Call(Row[1]))
		AssertEqual(Row[2], Bench.Told(), "result " . A_Index)
		AssertEqual(0, Bench.owner.active.Count)
		AssertEqual(1, Bench.contexts[1]["cancelled"].Call(), "a finished run is over")
		AssertEqual(0, Bench.done.Call("again"))
		AssertEqual("", Bench.Told(), "one run writes once")
	}
	Bench := _UCO_Bench()
	Bench.Ask(), Bench.done.Call("text", "crashed")
	AssertEqual("execution-failed:clock write Integer 0 clock", Bench.Told(), "a crash writes nothing of its text")
	Bench := _UCO_Bench(), Bench.commit := false
	Bench.Ask()
	AssertEqual(0, Bench.done.Call("a"))
	AssertEqual("write String a clock output-refused:clock", Bench.Told())
	AssertEqual(0, Bench.owner.active.Count)
	Bench := _UCO_Bench(), Bench.commit := () => _EXP_Throw("no field")
	Bench.Ask()
	AssertEqual("Error: no field", _EXP_Answer(() => Bench.done.Call("a")))
	AssertEqual(0, Bench.owner.active.Count, "a failed writing ends the run too")
}
Test("user code owner: a run writes its answer once, or says why not (user-code-owner)", _UCO_Writes)

_UCO_StaleRuns() {
	for Stale in [false, "1", () => _EXP_Throw("gone")] {
		Bench := _UCO_Bench()
		Bench.Ask(), Bench.current := Stale
		AssertEqual(1, Bench.contexts[1]["cancelled"].Call())
		AssertEqual(0, Bench.done.Call("late"))
		AssertEqual("", Bench.Told(), "the field changed: nothing is written")
		AssertEqual(0, Bench.owner.active.Count)
	}
	; The rules change while the field is being checked, or while a wrong answer is reported.
	Bench := _UCO_Bench()
	Bench.Ask(), Bench.current := () => (Bench.owner.SetEnabled(false), true)
	AssertEqual(0, Bench.done.Call("late"))
	AssertEqual("cancel", Bench.Told())
	Bench := _UCO_Bench(), Checks := 0
	Bench.Ask(), Bench.current := () => ++Checks == 1
	AssertEqual(0, Bench.done.Call(""))
	AssertEqual("invalid-result:clock", Bench.Told(), "a field left meanwhile receives nothing")
}
Test("user code owner: a run whose field or rules changed writes nothing (user-code-owner)", _UCO_StaleRuns)

_UCO_Launches() {
	Bench := _UCO_Bench()
	AssertEqual(0, Bench.owner.Request("other"))
	Bench.captured := () => _EXP_Throw("no field")
	AssertEqual(0, Bench.Ask())
	AssertEqual("capture-refused:clock", Bench.Told())
	Bench.captured := 0
	AssertEqual(0, Bench.Ask())
	Bench.captured := () => (Bench.owner.Invalidate("typed"), {})
	AssertEqual(0, Bench.Ask(), "the rules changed while the field was read")
	AssertEqual("", Bench.Told())
	AssertEqual(0, Bench.contexts.Length, "none of them ran the code")
	for Launch in [() => _EXP_Throw("no process"), 0, { start: (*) => 1 }, { cancel: (*) => 1 }] {
		Bench := _UCO_Bench(), Bench.launched := Launch
		AssertEqual(0, Bench.Ask())
		AssertEqual("launch-refused:clock", Bench.Told(), "launch " . A_Index)
		AssertEqual("0 0", Bench.owner.active.Count . " " . Bench.owner.debt.Length)
	}
	for Start in [false, "1", () => _EXP_Throw("no start")] {
		Bench := _UCO_Bench(), Bench.startAnswer := Start
		AssertEqual(0, Bench.Ask())
		AssertEqual("cancel", Bench.Told(), "a run that did not start is canceled " . A_Index)
		AssertEqual("0 0", Bench.owner.active.Count . " " . Bench.owner.debt.Length)
	}
	Bench := _UCO_Bench(), Bench.startAnswer := false, Bench.cancelAnswer := false
	AssertEqual(0, Bench.Ask())
	AssertEqual("0 1", Bench.owner.active.Count . " " . Bench.owner.debt.Length, "one that cannot be canceled is remembered")
	AssertTrue(Bench.owner.Find("@clock") == false, "and nothing else runs until it ends")
}
Test("user code owner: a run that cannot start leaves nothing behind (user-code-owner)", _UCO_Launches)





; ===================================
; ===================================
; ======= 4/ Changes of state =======
; ===================================
; ===================================

_UCO_Reloads() {
	Bench := _UCO_Bench(), Owner := Bench.owner
	AssertEqual("2 1 1", Owner.generation . " " . Owner.enabled . " " . Owner.ready, "each change makes older runs stale")
	Given := _UCO_Source("content", "")
	AssertTrue(Owner.Reload([], Given))
	AssertEqual("0 1 1 mine.ahk 1 3", Owner.Count() . " " . Owner.enabled . " " . Owner.ready . " " . Owner.source["path"] . " "
		. Owner.source["present"] . " " . Owner.source.Count, "an empty file is valid and stays on")
	AssertTrue(Owner.source != Given)
	Refuse(Rules, Source, Expected) {
		Fresh := _UCO_Bench()
		AssertEqual(0, Fresh.owner.Reload(Rules, Source))
		AssertEqual(Expected . ":load", Fresh.Told())
		AssertEqual("1 0 0 code", Fresh.owner.Count() . " " . Fresh.owner.enabled . " " . Fresh.owner.ready . " " . Fresh.owner.source["content"],
			"the last good rules are kept, off")
	}
	Rules := [_UCO_Rule()]
	Refuse([5], _UCO_Source(), "invalid-rule")
	Refuse(Rules, _UCO_Source("present", 0, "content", ""), "source-missing")
	Refuse([5], 0, "invalid-source")
	for Field in ["path", "present", "content"] {
		Missing := _UCO_Source(), Missing.Delete(Field)
		Refuse(Rules, Missing, "invalid-source")
	}
	for Wrong in [["path", ""], ["path", "a`nb"], ["present", "1"], ["present", 2], ["content", 5], ["present", 0]]
		Refuse(Rules, _UCO_Source(Wrong*), "invalid-source")
	Bench := _UCO_Bench(), Bench.Ask(), Bench.cancelAnswer := false
	AssertEqual(0, Bench.owner.Reload([], _UCO_Source()))
	AssertEqual("cancel cancel cancellation-refused:reload cancellation-refused:load", Bench.Told())
	AssertEqual("1 0 0 1", Bench.owner.Count() . " " . Bench.owner.enabled . " " . Bench.owner.ready . " " . Bench.owner.debt.Length)
}
Test("user code owner: new rules replace the old ones, wrong ones turn them off (user-code-owner)", _UCO_Reloads)

; A run canceled by a reload may look for a rule: the old ones are gone already.
_UCO_NoRuleWhileLoading() {
	Bench := _UCO_Bench(), Found := []
	Bench.Ask()
	Bench.cancelAnswer := () => (Found.Push(Bench.owner.Find("x@clock")), true)
	AssertTrue(Bench.owner.Reload([_UCO_Rule()], _UCO_Source()))
	AssertExact("1 0", Found.Length . " " . (Found[1] is Map), "nothing is found while the rules are loaded")
	AssertExact("clock", Bench.owner.Find("x@clock")["id"], "the new ones are found once loaded")
}
Test("user code owner: no rule is found while new ones are loaded (user-code-owner)", _UCO_NoRuleWhileLoading)

_UCO_SwitchesAndStops() {
	Bench := _UCO_Bench(), Owner := Bench.owner
	for Wrong in ["1", 2, -1]
		AssertEqual("0 1", Owner.SetEnabled(Wrong) . " " . Owner.enabled, "a wrong switch changes nothing")
	Bench.Ask()
	AssertEqual("1 0 0", Owner.SetEnabled(false) . " " . Owner.enabled . " " . Owner.active.Count)
	AssertEqual("cancel", Bench.Told(), "turning it off cancels the run")
	Owner.SetEnabled(true), Bench.Ask(), Bench.cancelAnswer := () => _EXP_Throw("stuck")
	AssertEqual("0 0", Owner.SetEnabled(true) . " " . Owner.enabled, "a run that will not end keeps it off")
	AssertEqual("cancel cancellation-failed:operation cancel cancellation-failed:operation cancellation-refused:enabled", Bench.Told())
	Bench.cancelAnswer := true
	AssertEqual("1 0", Owner.Invalidate("retry") . " " . Owner.debt.Length)
	AssertEqual("cancel", Bench.Told())
	Owner.SetEnabled(true)
	AssertEqual("1 0 0", Owner.RefuseSource("unreadable") . " " . Owner.enabled . " " . Owner.ready)
	Bench := _UCO_Bench(), Bench.Ask()
	AssertEqual("1 0 1 0", Bench.owner.Stop() . " " . Bench.owner.enabled . " " . Bench.owner.stopped . " " . Bench.owner.ready)
	AssertEqual("cancel", Bench.Told())
	AssertEqual("0 0", Bench.owner.SetEnabled(true) . " " . Bench.owner.enabled, "a stopped owner never starts again")
	Judged := [], Bench.current := () => (Judged.Push("asked"), true)
	AssertEqual("1 0", Bench.contexts[1]["cancelled"].Call() . " " . Judged.Length, "a run of before is over without looking at its field")
	AssertEqual("1 0", Bench.owner.Reload([_UCO_Rule()], _UCO_Source()) . " " . (Bench.owner.Preview("x@clock") is Map), "even with new rules")
	Bench := _UCO_Bench(), Bench.Ask(), Bench.cancelAnswer := false
	Bench.owner.Stop()
	AssertEqual("cancel cancel cancellation-refused:stop", Bench.Told())
	Bench := _UCO_Bench(), Bench.Ask(), Bench.cancelAnswer := false
	AssertEqual(0, Bench.owner.RefuseSource("unreadable"))
	AssertEqual("cancel cancel cancellation-refused:unreadable", Bench.Told())
}
Test("user code owner: turning it off, stopping or losing the file cancels the run (user-code-owner)", _UCO_SwitchesAndStops)
