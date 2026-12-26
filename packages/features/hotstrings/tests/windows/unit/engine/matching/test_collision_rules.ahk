; tests/unit/hotstrings/engine/matching/test_collision_rules.ahk

; ==============================================================================
; MODULE: What The Collision Report Says
; DESCRIPTION:
; Two hotstrings answer the same text, or one that changes nothing hides another:
; which ones are named, in which order, and what the live registry gives.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Records =======
; ==========================
; ==========================

; A record: trigger, output, label, then what differs from the usual.
_CLR_Record(Trigger, Output, Label, Extra := 0) {
	R := Map("trigger", Trigger, "output", Output, "label", Label, "auto", 1, "exact", 0, "priority", 10, "personal", 0, "order", 1)
	if Extra
		for Name, Value in Extra
			R[Name] := Value
	return R
}

_CLR_Line(Records*) {
	return HSE_CollisionFormat(HSE_CollisionDetect(Records), 9)
}

_CLR_Refused() {
	Whole := _CLR_Record("a", "b", "x")
	Without(Name) {
		R := Whole.Clone()
		R.Delete(Name)
		return R
	}
	for Wrong in ["a", Without("trigger"), Without("output"), Without("label"), _CLR_Record("", "b", "x")]
		AssertExact("ValueError: Collision record 2 is malformed.", _EXP_Answer(HSE_CollisionDetect.Bind([Whole, Wrong])))
	AssertExact("", _CLR_Line(Whole), "one hotstring collides with nothing")
}
Test("collision rules: a record that is not whole is refused (collision-rules)", _CLR_Refused)

_CLR_Overrides() {
	Head := "Hotstring collisions: 1 overridden, 0 masked; "
	A := _CLR_Record("ab", "one", "A"), Later := Map("order", 2)
	AssertExact(Head . "'ab' A wins over B (order).", _CLR_Line(_CLR_Record("ab", "two", "B", Later), A), "the earlier one wins")
	AssertExact(Head . "'ab' A wins over B (order).", _CLR_Line(A, _CLR_Record("ab", "two", "B")), "a full tie keeps the first")
	AssertExact(Head . "'ab' B wins over A (priority).", _CLR_Line(A, _CLR_Record("ab", "two", "B", Map("order", 2, "priority", 20))))
	AssertExact(Head . "'ab' A wins over B, C (order).", _CLR_Line(A, _CLR_Record("ab", "two", "B", Later),
		_CLR_Record("ab", "three", "B", Map("order", 3)), _CLR_Record("ab", "four", "C", Map("order", 4))), "a file is named once")
	AssertExact("", _CLR_Line(A, _CLR_Record("ab", "two", "A", Later)), "a file does not win over itself")
	AssertExact("", _CLR_Line(A, _CLR_Record("ab", "one", "B", Later)), "the same text is no conflict")
	Exact := Map("exact", 1, "order", 2)
	AssertExact("", _CLR_Line(_CLR_Record("ab", "one", "A", Map("exact", 1)), _CLR_Record("AB", "two", "B", Exact)), "two exact spellings never meet")
	AssertExact(Head . "'ab' A wins over B (order).", _CLR_Line(_CLR_Record("ab", "one", "A", Map("exact", 1)), _CLR_Record("ab", "two", "B", Exact)))
	AssertExact(Head . "'ab' A wins over B (order).", _CLR_Line(_CLR_Record("ab", "one", "A", Map("exact", 1)), _CLR_Record("AB", "two", "B", Later)))
	AssertExact(Head . "'ab' A wins over B (order).", _CLR_Line(A, _CLR_Record("AB", "two", "B", Exact)))
	AssertExact("", _CLR_Line(A, _CLR_Record("ab", "two", "B", Map("auto", 0))), "one waits for the end character")
}
Test("collision rules: who wins, over whom and why (collision-rules)", _CLR_Overrides)

_CLR_Masks() {
	Head := "Hotstring collisions: 0 overridden, 1 masked; "
	AssertExact(Head . "'ab' A masks 'b' B (mask).", _CLR_Line(_CLR_Record("ab", "ab", "A"), _CLR_Record("b", "x", "B")))
	AssertExact(Head . "'ab' A masks 'b' B (mask).", _CLR_Line(_CLR_Record("ab", "AB", "A"), _CLR_Record("b", "x", "B")), "it follows the typed case")
	AssertExact(Head . "'Ab' A masks 'b' B (mask).", _CLR_Line(_CLR_Record("Ab", "Ab", "A", Map("exact", 1)), _CLR_Record("b", "x", "B")))
	AssertExact("", _CLR_Line(_CLR_Record("Ab", "ab", "A", Map("exact", 1)), _CLR_Record("b", "x", "B")), "an exact one that changes a capital is no mask")
	AssertExact("", _CLR_Line(_CLR_Record("ab", "y", "A"), _CLR_Record("b", "x", "B")), "nor one that changes the text")
	AssertExact("", _CLR_Line(_CLR_Record("ab", "ab", "A"), _CLR_Record("b", "b", "B")), "two masks hide nothing")
	AssertExact("", _CLR_Line(_CLR_Record("ab", "ab", "A"), _CLR_Record("b", "x", "B", Map("auto", 0))), "another end")
	AssertExact(Head . "'xabc' A masks 'abc' B (mask).", _CLR_Line(_CLR_Record("xabc", "xabc", "A"),
		_CLR_Record("c", "x", "C"), _CLR_Record("abc", "x", "B")), "the longest one hidden is named")
	Report := HSE_CollisionDetect([_CLR_Record("ab", "ab", "A"), _CLR_Record("b", "x", "B"), _CLR_Record("b", "y", "C", Map("priority", 20)),
		_CLR_Record("b", "b", "D", Map("priority", 30)), _CLR_Record("b", "z", "E", Map("order", 2))])
	AssertEqual(1, Report["masks"].Length)
	AssertExact("C", Report["masks"][1]["hidden_label"], "the one that would have won")
}
Test("collision rules: a hotstring that changes nothing hides another (collision-rules)", _CLR_Masks)

_CLR_Order() {
	Later := Map("order", 2)
	Waiting := Map("auto", 0), WaitingLater := Map("auto", 0, "order", 2)
	Report := HSE_CollisionDetect([_CLR_Record("b", "1", "A"), _CLR_Record("b", "2", "B", Later), _CLR_Record("C", "1", "A"), _CLR_Record("C", "2", "B", Later),
		_CLR_Record("a", "1", "a", Waiting), _CLR_Record("a", "2", "B", WaitingLater), _CLR_Record("a", "1", "b"), _CLR_Record("a", "2", "C", Later),
		_CLR_Record("d", "1", "A"), _CLR_Record("d", "2", "B", Later), _CLR_Record("d", "1", "A", Waiting), _CLR_Record("d", "2", "C", WaitingLater)])
	Names := ""
	for O in Report["overrides"]
		Names .= O["trigger"] . "." . O["winner"] . "." . O["losers"][1] . " "
	AssertExact("C.A.B a.a.B a.b.C b.A.B d.A.B d.A.C ", Names, "by trigger, then by winner, else as found")
	Report := HSE_CollisionDetect([_CLR_Record("zb", "zb", "B"), _CLR_Record("ab", "ab", "a"), _CLR_Record("ab", "ab", "B"), _CLR_Record("Zb", "Zb", "C"), _CLR_Record("b", "x", "X")])
	Names := ""
	for M in Report["masks"]
		Names .= M["trigger"] . "." . M["label"] . " "
	AssertExact("Zb.C ab.B ab.a zb.B ", Names, "capitals first")
}
Test("collision rules: the report has one order (collision-rules)", _CLR_Order)





; ================================
; ================================
; ======= 2/ Live registry =======
; ================================
; ================================

; Runs Body on a registry of these hotstrings; what is logged is noted.
_CLR_Live(Specs, Body) {
	global HSE_RegistryByLastChar
	Saved := HSE_RegistryByLastChar, Calls := []
	HSE_RegistryByLastChar := Map("x", Specs)
	try _HUI_With([[LoggerInfo, (Tag, Text, Values*) => Calls.Push(Tag . ": " . Format(Text, Values*))]], () => Body.Call(Calls))
	finally HSE_RegistryByLastChar := Saved
}

_CLR_Spec(Extra := 0) {
	Spec := { Trigger: "ax", PlainRepl: "one", Star: true, CaseSensitive: false, Priority: 10, Group: "A", GroupOrder: 2, Seq: 7 }
	if Extra
		for Name, Value in Extra.OwnProps()
			Spec.%Name% := Value
	return Spec
}

_CLR_Registry() {
	Body(Calls) {
		Records := HSE_CollisionRecordsFromRegistry()
		AssertEqual(4, Records.Length, "neither the private one, nor the repeat key, nor those without a text")
		AssertExact(2000000007, Records[1]["order"], "the group, then the rank")
		AssertExact("0|1|0|0", _HUI_Join([Records[1]["personal"], Records[2]["personal"], Records[3]["personal"], Records[4]["personal"]], "|"))
		AssertExact("Hotstring collisions: 1 overridden, 0 masked; 'ax' A wins over B (order).", HSE_LogCollisions())
		AssertExact("Hotstrings: Hotstring collisions: 1 overridden, 0 masked; 'ax' A wins over B (order).", _JoinParts(Calls))
	}
	_CLR_Live([_CLR_Spec(), _CLR_Spec({ Trigger: "bx", Category: "personal" }), _CLR_Spec({ PlainRepl: "two", Group: "B", Seq: 8, Category: "common", IsPrivate: false, IsRepeat: false }),
		_CLR_Spec({ Trigger: "cx" }), _CLR_Spec({ Group: "C", IsPrivate: true, PlainRepl: "three" }), _CLR_Spec({ Group: "D", IsRepeat: true, PlainRepl: "four" }),
		_CLR_Spec({ Group: "E", PlainRepl: "" }), _CLR_Spec({ Group: "F", PlainRepl: () => "five" })], Body)
	Quiet(Calls) {
		AssertExact("", HSE_LogCollisions())
		AssertEqual(0, Calls.Length, "nothing collides, nothing is written")
	}
	_CLR_Live([_CLR_Spec()], Quiet)
}
Test("collision rules: the live hotstrings, without the private ones (collision-rules)", _CLR_Registry)

_CLR_Limit() {
	Records := []
	for Trigger in ["a", "b", "c"]
		Records.Push(_CLR_Record(Trigger, "1", "A"), _CLR_Record(Trigger, "2", "B", Map("order", 2)))
	AssertExact("Hotstring collisions: 3 overridden, 0 masked; 'a' A wins over B (order); +2 more.", HSE_CollisionFormat(HSE_CollisionDetect(Records), 1))
	AssertExact("Hotstring collisions: 3 overridden, 0 masked; +3 more.", HSE_CollisionFormat(HSE_CollisionDetect(Records), 0))
}
Test("collision rules: the line names so many, then counts (collision-rules)", _CLR_Limit)
