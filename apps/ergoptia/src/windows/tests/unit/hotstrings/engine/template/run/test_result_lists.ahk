; tests/unit/hotstrings/engine/template/run/test_result_lists.ahk

; ==============================================================================
; MODULE: Template Results And Draws
; DESCRIPTION:
; An entry with several results: which lists are admitted, which one is drawn,
; and what a random text is made of.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

; What an entry with several results becomes, or the whole refusal.
_TRL_Compiled(Output, Alternatives, Pick := "choose", Os := "windows") {
	Compiled := HsTplCompileResults(HsTplSharedRegistry(), Output, Alternatives, Pick, Os)
	if !Compiled["ok"]
		return _TRL_Fields(Compiled)
	Texts := ""
	for Index, Result in Compiled["results"]
		Texts .= " <" . Compiled["texts"][Index] . ":" . Result["nodes"].Length . ">"
	return Compiled["pick"] . (Compiled["secret"] ? " secret" : "") . (Compiled["draw"] == "" ? "" : " draw") . Texts
}

_TRL_Fields(Record) {
	Text := ""
	for Name, Value in Record
		if (Name != "ok")
			Text .= (Text == "" ? "" : " ") . Name . "=" . (IsObject(Value) ? Type(Value) : Value)
	return Text
}

_TRL_Lists() {
	Nineteen := []
	loop 19
		Nineteen.Push("r" . A_Index)
	Twenty := Nineteen.Clone()
	Twenty.Push("last")
	_TXP_AssertAll("the results", _TRL_Compiled, [["a", ["b", "c{enter}"], "choose <a:1> <b:1> <c{enter}:2>"], ["a", ["b"], "random", "random <a:1> <b:1>"], ["a", ["A"], "choose <a:1> <A:1>"], ["a", ["b{password}"], "choose secret <a:1> <b{password}:2>"], ["{password}", ["b"], "choose secret <{password}:1> <b:1>"],
		["a", [], "reason=bad_alternatives"], ["", ["b"], "reason=bad_alternatives"], ["a", [""], "reason=bad_alternatives"], ["a", ["a"], "reason=bad_alternatives"], ["a", ["b", "b"], "reason=bad_alternatives"], ["a", [3], "reason=bad_alternatives"], ["a", "b", "reason=bad_alternatives"], [3, ["b"], "reason=bad_alternatives"], ["a", Twenty, "reason=bad_alternatives"],
		["a", ["b"], "Random", "reason=bad_pick"], ["a", ["b"], "", "reason=bad_pick"], ["a", ["b"], 3, "reason=bad_pick"], ["a", [], "x", "reason=bad_alternatives"],
		["a{nope}", ["b"], "name=nope pos=2 reason=unknown_variable result=1"], ["a", ["b", "{nope}"], "name=nope pos=1 reason=unknown_variable result=3"], ["a", ["}"], "pos=1 reason=unbalanced_brace result=2"],
		["a", ["{random:#x}"], "name=random pos=1 reason=not_whole_output result=2"], ["{palette:#x}", ["b"], "name=palette pos=1 reason=not_whole_output result=1"], ["a", ["{clipboard_history:1}"], "choose", "linux", "name=clipboard_history pos=1 reason=unavailable_on_os result=2"]])
	AssertExact(20, HsTplCompileResults(HsTplSharedRegistry(), "a", Nineteen, "choose", "windows")["results"].Length, "twenty results at most")
}
Test("template results: which lists are admitted, and which result is wrong (template-result-lists)", _TRL_Lists)

_TRL_Rows() {
	Several := (Entry) => HsTplHasSeveral(Entry) ? "yes" : "no"
	_TXP_AssertAll("several", (Which) => Several([Map("alternatives", 0), Map("pick", 0), Map("alternatives", ["a"], "pick", "random"), Map("output", "a"), 0, "", ["pick"]][Which]), [[1, "yes"], [2, "yes"], [3, "yes"], [4, "no"], [5, "no"], [6, "no"], [7, "no"]])
	Holed := ["a", , "b"]
	Rows := [Map(), Map("pick", "choose"), Map("pick", 3), Map("alternatives", ["a", "b"]), Map("alternatives", []), Map("alternatives", "a"), Map("alternatives", ["a", 3]), Map("alternatives", [3, "a"]), Map("alternatives", Holed), Map("pick", "x", "alternatives", ["a"]), Map("pick", 3, "alternatives", ["a"]), Map("alternatives", Map())]
	Saveable := ""
	for Row in Rows
		Saveable .= HsTplResultsSaveable(Row) == true ? "yes " : HsTplResultsSaveable(Row) == false ? "no " : "? "
	AssertExact("yes yes no yes yes no no no no yes no no ", Saveable, "what a personal file can hold")
}
Test("template results: what a personal file can hold (template-result-lists)", _TRL_Rows)





; ==========================
; ==========================
; ======= 2/ Drawing =======
; ==========================
; ==========================

; The draw asked for as « low-high » and the result it gives, for each number drawn.
_TRL_DrawnFrom(Count, Last) {
	Asked := ""
	Text := ""
	loop Count {
		Wanted := A_Index
		Index := HsTplDrawResult(Count, Last, (Low, High) => (Asked := Low . "-" . High, Min(Wanted, High)))
		Text .= " " . Index
	}
	return Asked . ":" . Text
}

_TRL_Draws() {
	_TXP_AssertAll("the draw", _TRL_DrawnFrom, [[1, 0, "1-1: 1"], [1, 1, "1-1: 1"], [3, 0, "1-3: 1 2 3"], [3, 1, "1-2: 2 3 3"], [3, 2, "1-2: 1 3 3"], [3, 3, "1-2: 1 2 2"], [3, 4, "1-3: 1 2 3"], [3, -1, "1-3: 1 2 3"], [2, 1, "1-1: 2 2"], [2, 2, "1-1: 1 1"]])
	Plain := HsTplAdmitEntry("a", 1, false)
	AssertTrue(HsTplTakeResult(Plain, 0, &Typed) == Plain, "an entry with one result is itself")
	AssertExact(0, Typed.Call(), "and remembers nothing")
	Compiled := HsTplAdmitEntry("a", 1, false, , Map("alternatives", ["b", "c"], "pick", "random"))
	First := HsTplTakeResult(Compiled, (Low, High) => Low, &Typed)
	AssertTrue(First == Compiled["results"][1])
	AssertFalse(Compiled.Has("last"), "nothing is remembered before it is typed")
	Typed.Call()
	AssertExact(1, Compiled["last"])
	AssertTrue(HsTplTakeResult(Compiled, (Low, High) => Low, &Typed) == Compiled["results"][2])
	Asks := HsTplAdmitEntry("a", 1, false, , Map("alternatives", ["b"]))
	AssertExact("ValueError: a choice is made by the user, not drawn", _TRF_Raised(() => HsTplTakeResult(Asks, (Low, High) => Low, &Typed)))
	Shown := ""
	for Entry in [Plain, Compiled, Asks, HsTplAdmitEntry("{random:#x}", 1, false), HsTplAdmitEntry("{palette:#x}", 1, false)]
		Shown .= HsTplAsks(Entry) ? "asks " : "types "
	AssertExact("types types asks asks asks ", Shown, "which entries open a list or draw from one")
}
Test("template results: never the last one again when there is another (template-result-lists)", _TRL_Draws)

_TRL_Categories() {
	Row(Id, Trigger, Category, Label) => Map("id", Id, "trigger", Trigger, "category", Category, "category_label", Label)
	Catalogue := Map("entries", [Row("1", "aa", "mail", "Letters"), Row("2", "bb", "MAIL", "Other"), Row("3", "cc", "x", "Mail"), Row("4", "dd", "x", "y"), Row("5", "ee", "x", "z"), Row("6", "ff", "mail", "mail")],
		"records", Map("1", Map("section", ""), "2", Map("section", ""), "3", Map("section", ""), "4", Map("section", "Mail"), "5", Map("section", "mails"), "6", Map("section", "mail")))
	Found(Name) {
		Text := ""
		for Entry in HsTplCategoryRows(Catalogue, Name)
			Text .= Entry["id"]
		return Text
	}
	_TXP_AssertAll("the rows", Found, [["mail", "12346"], ["Mail", "12346"], ["letters", "1"], ["mails", "5"], ["nope", ""], ["Z", "5"]])
	Rows := HsTplCategoryRows(Catalogue, "mail"), Compiled := Map()
	Asked := ""
	Draw(At) => HsTplTakeRow(Compiled, Rows, (Low, High) => (Asked := Low . "-" . High, At), &Typed)["trigger"] . " of " . Asked . (Typed.Call() ? "" : "")
	AssertExact("bb of 1-5", Draw(2), "nothing was drawn before")
	AssertExact("bb", Compiled["last"])
	AssertExact("cc of 1-4", Draw(2), "the last is left out")
	AssertExact("bb of 1-4", Draw(2))
	Compiled["last"] := "BB"
	AssertExact("bb of 1-5", Draw(2), "a trigger is known by its exact letters")
	HsTplTakeRow(Compiled, Rows, (Low, High) => 1, &Typed)
	AssertExact("bb", Compiled["last"], "a refused draw is not remembered")
}
Test("template results: a category by its name, its label or a section (template-result-lists)", _TRL_Categories)





; ===============================
; ===============================
; ======= 3/ Random texts =======
; ===============================
; ===============================

_TRL_RandomTexts() {
	Names := ""
	for Name in ["password", "short_id", "hex_id", "random", "uuid", ""]
		Names .= HsTplIsRandomText(Name) ? Name . " " : ""
	AssertExact("password short_id hex_id ", Names)
	Registry := { Data: Map("alphabets", Map("one", ["abcd"], "two", ["ab", "CD"], "many", ["ab", "CD", "12"])) }
	; The bounds of each draw are noted; the first draws pick, the last ones shuffle.
	Text(Name, Count, Drawn) {
		Asked := "", At := 0
		Source(Low, High) {
			At += 1
			Asked .= " " . Low . "-" . High
			return Min(High, Drawn[At])
		}
		return HsTplRandomText(Registry, { SecureRandom: Source }, Name, Count) . Asked
	}
	_TXP_AssertAll("the text", Text, [["one", 1, [2], "b 1-4"], ["one", 3, [1, 4, 2], "adb 1-4 1-4 1-4"], ["two", 2, [1, 1, 1], "Ca 1-2 1-2 1-2"], ["many", 4, [2, 1, 2, 5, 4, 3, 2], "bC21 1-2 1-2 1-2 1-6 1-4 1-3 1-2"], ["many", 4, [1, 1, 1, 1, 1, 1, 1], "C1aa 1-2 1-2 1-2 1-6 1-4 1-3 1-2"],
		["many", 3, [1, 2, 1, 1, 2], "1Da 1-2 1-2 1-2 1-3 1-2"], ["many", 5, [1, 1, 1, 6, 5, 5, 4, 3, 2], "aC121 1-2 1-2 1-2 1-6 1-6 1-5 1-4 1-3 1-2"]])
	AssertExact("template refusal: provider_unavailable password", _HUI_With([], () => _TRL_Refused()))
}

_TRL_Refused() {
	try HsTplRandomText(HsTplSharedRegistry(), { SecureRandom: (*) => "" }, "password", 8)
	catch HsTplRefusal as Refusal
		return Refusal.Message . " " . Refusal.Name
	return "nothing raised"
}
Test("template results: a password holds one of each kind, then is shuffled (template-result-lists)", _TRL_RandomTexts)
