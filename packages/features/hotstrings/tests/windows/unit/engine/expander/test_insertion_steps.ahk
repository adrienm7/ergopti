; tests/unit/hotstrings/engine/expander/test_insertion_steps.ahk

; ==============================================================================
; MODULE: Steps of an Insertion
; DESCRIPTION:
; How a text is cut into what is typed, pasted or pressed in each application: its
; length, its line breaks and the characters no key types decide, and nothing of
; the text is lost or added on the way, in the plan or in the keys that play it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The rules =======
; ============================
; ============================

; A rule of its own; More changes its fields.
_HIS_Rule(More*) {
	Rule := Map("id", "test", "paste_above", 5, "line_breaks", "paste", "typed_break", "shift_enter", "paced", false, "key_delay_ms", 0, "pre_paste_ms", 0)
	loop More.Length // 2
		Rule[More[2 * A_Index - 1]] := More[2 * A_Index]
	return Rule
}

; Steps as text, every field of each named.
_HIS_Spell(Steps) {
	if !IsObject(Steps)
		return Steps . ""
	Out := []
	for Step in Steps {
		Text := ""
		for Name, Value in Step
			Text .= (Text == "" ? "" : " ") . (Name == "typed" ? "typed(" . _HIS_Spell(Value) . ")" : Name . "=" . (IsObject(Value) ? "<" . Type(Value) . ">" : StrReplace(Value, "`n", "/")))
		Out.Push(Text)
	}
	return _HUI_Join(Out, ", ")
}

_HIS_Fields(Rule) => _HUI_Join([Rule["id"], Rule["paste_above"], Rule["line_breaks"], Rule["typed_break"], Rule["paced"], Rule["key_delay_ms"], Rule["pre_paste_ms"]])

_HIS_Resolves() {
	Data := Map("key_delay_ms", 11, "pre_paste_ms", 33, "default", Map("paste_above", 9, "line_breaks", "paste", "typed_break", "ctrl_enter", "paced", false))
	for Row in [[Map(), "default|9|paste|ctrl_enter|0|0|0"], [Map("id", "one", "paste_above", "never", "line_breaks", "enter", "typed_break", "enter", "paced", true), "one|-1|enter|enter|1|11|33"], [Map("paste_above", 0, "paced", 1), "default|0|paste|ctrl_enter|1|11|33"]] {
		Rule := _InsertionPolicyResolve(Data, Row[1])
		AssertSameText(Row[2], _HIS_Fields(Rule), "row " . A_Index)
		AssertEqual(7, Rule.Count)
	}
	for Wrong in ["always", -1, "9", 1.5]
		_HTRR_Refuses("ValueError", "no paste_above", _InsertionPolicyResolve.Bind(Data, Map("paste_above", Wrong)), "a wrong length")
	_HTRR_Refuses("ValueError", "unknown typed_break tab", _InsertionPolicyResolve.Bind(Data, Map("typed_break", "tab")), "a wrong chord")
	for Chord, Prefix in Map("enter", "", "shift_enter", "+", "alt_enter", "!", "ctrl_enter", "^")
		AssertSameText(Prefix, _InsertionPolicyBreakPrefix(Chord), Chord)
}
Test("insertion steps: an application's rule fills in from the default one (insertion-steps)", _HIS_Resolves)

_HIS_Shipped() {
	Data := InsertionPolicyShippedData()
	AssertTrue(_InsertionPolicyShipped() == _InsertionPolicyShipped(), "read once")
	for Host in Data["hosts"] {
		Names := InsertionPolicyProcesses(Host["id"]), Expected := _HIS_Fields(_InsertionPolicyResolve(Data, Host))
		AssertEqual(Host["windows"].Length, Names.Count, Host["id"])
		for Name in Host["windows"] {
			AssertTrue(Names.Has(Name), Name)
			AssertSameText(Expected, _HIS_Fields(InsertionPolicyRule(" " . StrUpper(Name) . " ")), Name)
		}
	}
	AssertEqual(0, InsertionPolicyProcesses("nobody").Count)
	AssertSameText(_HIS_Fields(_InsertionPolicyResolve(Data, Map())), _HIS_Fields(InsertionPolicyRule("nobody.exe")), "any other application")
	AssertSameText("default", InsertionPolicyRule("nobody.exe")["id"])
}
Test("insertion steps: each application is known by its process names (insertion-steps)", _HIS_Shipped)





; ===========================
; ===========================
; ======= 2/ The plan =======
; ===========================
; ===========================

_HIS_Text(Text) => [Map("text", Text)]

_HIS_Plans() {
	Paced := _HIS_Rule("paced", true), Never := _HIS_Rule("paste_above", -1), Soft := _HIS_Rule("line_breaks", "soft"), Keys := _HIS_Rule("line_breaks", "enter", "typed_break", "enter")
	Chord := "line_break=shift_enter", Enter := "line_break=enter"
	Both := "route=paste text=a/b typed(route=type text=a, " . Chord . ", route=type text=b)"
	for Row in [[_HIS_Rule(), "", ""], [_HIS_Rule(), "abcde", "route=type text=abcde"], [_HIS_Rule(), "abcdef", "route=paste text=abcdef typed(route=type text=abcdef)"], [_HIS_Rule(), "abcd😀", "route=type text=abcd😀"],
			[_HIS_Rule("paste_above", 0), "a", "route=paste text=a typed(route=type text=a)"], [Never, "abcdef", "route=type text=abcdef"], [Paced, "ab", "route=paced text=ab"],
			[Paced, "abcdef", "route=paste text=abcdef typed(route=paced text=abcdef)"], [_HIS_Rule(), "a`nb", Both], [_HIS_Rule(), "a`r`nb", Both], [_HIS_Rule(), "a`rb", Both],
			[_HIS_Rule(), "a`n", "route=type text=a, " . Enter], [_HIS_Rule(), "a`n`n", "route=type text=a, " . Enter . ", " . Enter], [_HIS_Rule(), "a`nb`n", "route=paste text=a/b/ typed(route=type text=a, " . Chord . ", route=type text=b, " . Chord . ")"],
			[Soft, "a`n", "route=paste text=a/ typed(route=type text=a, " . Chord . ")"], [Soft, "`n", Chord], [Soft, "`n`n", Chord . ", " . Chord], [_HIS_Rule(), "`n", Enter], [_HIS_Rule(), "`n`na", "route=paste text=//a typed(" . Chord . ", " . Chord . ", route=type text=a)"],
			[Keys, "a`nb`n`nabcdef", "route=type text=a, " . Enter . ", route=type text=b, " . Enter . ", " . Enter . ", route=paste text=abcdef typed(route=type text=abcdef)"], [Keys, "a`n", "route=type text=a, " . Enter]] {
		AssertSameText(Row[3], _HIS_Spell(InsertionPolicyPlan(Row[1], _HIS_Text(Row[2]))), "row " . A_Index)
	}
}
Test("insertion steps: a text is typed, or pasted for its length or its lines (insertion-steps)", _HIS_Plans)

_HIS_Joins() {
	Rule := _HIS_Rule(), Asked := []
	Typable(Text) {
		Asked.Push(Text)
		return Text != "é"
	}
	Parts := [Map("text", "a"), Map("text", "b"), Map("line_break", true), Map("text", "c"), Map("key", "{Left}"), Map("key", "{Up}"), Map("text", "d")]
	AssertSameText("route=paste text=ab/c typed(route=type text=ab, line_break=shift_enter, route=type text=c), key={Left}, key={Up}, route=type text=d", _HIS_Spell(InsertionPolicyPlan(Rule, Parts)))
	AssertSameText("route=type text=a", _HIS_Spell(InsertionPolicyPlan(Rule, _HIS_Text("a"), Typable)))
	AssertSameText("route=paste text=é typed(route=type text=é)", _HIS_Spell(InsertionPolicyPlan(Rule, _HIS_Text("é"), Typable)), "no key types it")
	AssertSameText("a|é", _HUI_Join(Asked))
	AssertSameText("", _HIS_Spell(InsertionPolicyPlan(Rule, [])))
	_HTRR_Refuses("ValueError", "a part is a text", InsertionPolicyPlan.Bind(Rule, [Map("sound", 1)]), "nothing to insert")
}
Test("insertion steps: what stands between two keys is one text (insertion-steps)", _HIS_Joins)

_HIS_PlansText() {
	Keys := _HIS_Rule("line_breaks", "enter"), Rule := _HIS_Rule(), Soft := _HIS_Rule("line_breaks", "soft")
	AssertSameText("0", InsertionPolicyPlanText(Keys, "a`nb"), "a line break would run a command")
	AssertSameText("0", InsertionPolicyPlanText(Keys, "a`rb"))
	AssertSameText("route=type text=ab", _HIS_Spell(InsertionPolicyPlanText(Keys, "ab")))
	for One in [Rule, Soft]
		AssertSameText("route=paste text=a/ typed(route=type text=a, line_break=shift_enter)", _HIS_Spell(InsertionPolicyPlanText(One, "a`n")), "no Enter is pressed")
	Used := (One) => _HUI_With([[InsertionPolicyPlan, (Taken, Parts) => Taken]], () => InsertionPolicyPlanText(One, "a"))
	AssertTrue(Used(Soft) == Soft && Used(Rule) != Rule, "a rule that suits is used as it is")
	AssertSameText("paste|soft|enter", Rule["line_breaks"] . "|" . Soft["line_breaks"] . "|" . Keys["line_breaks"], "the application's rule stays as it was")
}
Test("insertion steps: a prediction never presses Enter (insertion-steps)", _HIS_PlansText)





; ===================================
; ===================================
; ======= 3/ From and to keys =======
; ===================================
; ===================================

_HIS_Reads() {
	Left := Map("kind", "key", "id", "left", "count", 2)
	Parts := InsertionPolicyParts([Map("kind", "text", "value", "ab"), Map("kind", "key", "id", "enter", "count", 2), Left])
	AssertSameText("text=ab, line_break=1, line_break=1, key=<Map>", _HIS_Spell(Parts))
	AssertTrue(Parts[4]["key"] == Left, "a key is given back as it came")
	for Row in [["", ""], ["ab", "text=ab"], ["a{Enter}b", "text=a, line_break=1, text=b"], ["{enter 3}", "line_break=1, line_break=1, line_break=1"], ["{ENTER 0}a", "text=a"], ["{}}{{}{!}a", "text=}{!a"], ["{Asc 233}{asc 0065}", "text=éA"],
			["a{Left}{F12}{Up 12}b", "text=a, key={Left}, key={F12}, key={Up 12}, text=b"], ["^a", "0"], ["a!", "0"], ["+", "0"], ["#", "0"], ["a~", "0"], ["a{Left", "0"], ["{", "0"], ["{Ctrl down}", "0"], ["{Left 2 }", "0"],
			["{U+00E9}", "0"], ["{Asc 65`n}", "0"], ["{Enter 2`n}", "0"], ["{Left`n}", "0"], ["{ Left}", "0"], ["{Entered}", "key={Entered}"], ["{}", "0"], ["{x Asc 65}", "0"], ["{😀}", "0"]]
		AssertSameText(Row[2], _HIS_Spell(InsertionPolicyPartsOfSend(Row[1])), "« " . Row[1] . " »")
}
Test("insertion steps: a registered output reads back as its text and its keys (insertion-steps)", _HIS_Reads)

_HIS_Burst() {
	Paced := _HIS_Rule("paced", true), Rule := _HIS_Rule(), Typed := Map("route", "type", "text", "a"), Pasted := Map("route", "paste", "text", "a", "typed", [Typed])
	for Row in [[Rule, [], true], [Rule, [Typed, Map("key", "{Left}"), Map("line_break", "enter")], true], [Rule, [Typed, Pasted], false], [Rule, [Typed, Map("line_break", "shift_enter")], false], [Paced, [], true], [Paced, [Typed], false]]
		AssertTrue(InsertionPolicyKeepsBurst(Row[1], Row[2]) == Row[3], "row " . A_Index)
	Steps := [Typed, Map("line_break", "shift_enter"), Map("line_break", "enter"), Map("key", "{Left 2}"), Map("route", "paced", "text", "b!"), Map("route", "paste", "text", "X", "typed", [Typed, Map("line_break", "alt_enter")])]
	AssertSameText("a+{Enter}{Enter}{Left 2}b" . SendEscapeLiteral("!") . "a!{Enter}", InsertionPolicyTypedKeys(Steps), "a paste is typed line by line")
	AssertTrue(SendEscapeLiteral("!") != "!")
	AssertSameText("", InsertionPolicyTypedKeys([]))
}
Test("insertion steps: the keys that play them (insertion-steps)", _HIS_Burst)

_HIS_Chooses() {
	Planned := 0, Plan := InsertionPolicyPlan
	Rule := _HIS_Rule(), Paced := _HIS_Rule("paced", true), Never := _HIS_Rule("paste_above", -1)
	for Row in [[Rule, "abcde", true, "0"], [Never, "abcdefgh", true, "0"], [Rule, "abcdef", true, "route=paste text=abcdef typed(route=type text=abcdef)"], [_HIS_Rule("paste_above", 0), "a", true, "route=paste text=a typed(route=type text=a)"],
			[Paced, "a", true, "route=paced text=a"], [Rule, "a`nb", true, "route=paste text=a/b typed(route=type text=a, line_break=shift_enter, route=type text=b)"], [Rule, "a`rb", true, "route=paste text=a/b typed(route=type text=a, line_break=shift_enter, route=type text=b)"],
			[Rule, "{Left}", true, "route=paste text={Left} typed(route=type text={Left})"], [Rule, "{Left}", false, "0"], [Paced, "{Left}", false, "key={Left}"], [Paced, "^a", false, "0"], [Rule, "a+", true, "0"], [Paced, "", false, "0"]]
		AssertSameText(Row[4], _HIS_Spell(HSE_InsertionSteps(Row[1], Row[2], Row[3])), "row " . A_Index)
	; Almost every expansion of an ordinary application: nothing is planned for it.
	_HUI_With([[InsertionPolicyPlan, _HOR_Throw]], () => AssertSameText("0|0", HSE_InsertionSteps(Rule, "abcde", true) . "|" . HSE_InsertionSteps(Never, "abcdefgh", true)))
}
Test("insertion steps: a short text stays one burst (insertion-steps)", _HIS_Chooses)
