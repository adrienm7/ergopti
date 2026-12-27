; tests/unit/hotstrings/engine/expander/test_opportunity_rules.ahk

; ==============================================================================
; MODULE: Rules of a Missed Hotstring
; DESCRIPTION:
; Which hotstring is worth naming when its text was typed by hand: the one that
; would really have typed it, shortest first, never a private one nor one that
; saves nothing, and only for a whole word the user typed, with at most a few
; closing marks after it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The catalogue =======
; ================================
; ================================

; An active hotstring; More changes its other fields.
_HOP_Entry(Trigger, Output, More := 0) {
	static Seq := 0
	Entry := { Trigger: Trigger, Output: Output, Mode: "exact", OneChar: false, Priority: 0, Seq: ++Seq, IsPrivate: false, Opaque: false, Spec: "spec " . Trigger }
	if IsObject(More)
		for Name, Value in More.OwnProps()
			Entry.%Name% := Value
	return Entry
}

_HOP_Index(Entries, MinSaved := 2, MaxClosing := 3) {
	Job := HotstringOpportunity_NewBuild(Entries, MinSaved, MaxClosing)
	AssertTrue(HotstringOpportunity_BuildStep(Job, 1000) == true)
	return Job.Index
}

; The triggers offered for Text, the best first: each is blocked in turn.
_HOP_Offered(Index, Text) {
	Blocked := Map(), Offered := ""
	while IsObject(Found := HotstringOpportunity_Find(Index, Text . " ", StrLen(Text) + 1, true, (Entry) => Blocked.Has(Entry.Trigger))) {
		Offered .= (Offered == "" ? "" : " ") . Found.Trigger
		Blocked[Found.Entry.Trigger] := 1
	}
	AssertSameText("0", Found, "none is left")
	return Offered
}

_HOP_Builds() {
	Job := HotstringOpportunity_NewBuild([_HOP_Entry("ab", "abricot"), _HOP_Entry("ce", "cerise"), _HOP_Entry("po", "pomme")], 2, 3)
	AssertTrue(Job.Index.Size == 0 && Job.Index.Longest == 0 && Job.Index.ByOutput.Count == 0 && Job.Index.MaxClosing == 3)
	Answers := ""
	loop 7
		Answers .= HotstringOpportunity_BuildStep(Job, 1)
	AssertSameText("0000011", Answers, "one entry a turn, read twice")
	AssertTrue(Job.Index.Size == 3 && Job.Index.Longest == 7, "and none filed twice")
	Job := HotstringOpportunity_NewBuild([_HOP_Entry("ab", "abricot"), _HOP_Entry("ce", "cerise")], 2, 3)
	AssertSameText("01", HotstringOpportunity_BuildStep(Job, 3) . HotstringOpportunity_BuildStep(Job, 3))
	Job := HotstringOpportunity_NewBuild([], 2, 3)
	AssertTrue(HotstringOpportunity_BuildStep(Job, 1) == true && Job.Index.Size == 0, "nothing to read")
	Job := HotstringOpportunity_NewBuild([_HOP_Entry("ab", "abricot")], 2, 3)
	AssertSameText("01", HotstringOpportunity_BuildStep(Job, 1) . HotstringOpportunity_BuildStep(Job, 1))
	AssertEqual(1, Job.Index.Size)
}
Test("missed hotstring: the catalogue is read a few entries at a time (missed-hotstring)", _HOP_Builds)

_HOP_Offers() {
	for Row in [["ab", "abricot", 0, "ab"], ["ab", "abcd", 0, "ab"], ["ab", "abc", 0, ""], ["ab", "abricot", { IsPrivate: true }, ""], ["ab", "abricot", { Opaque: true }, ""],
			["ab", "😀😀😀", 0, ""], ["ab", "abricot ", 0, "ab"]] {
		Index := _HOP_Index([_HOP_Entry(Row[1], Row[2], Row[3]), _HOP_Entry("zz", "a longer text")])
		AssertSameText(Row[4], _HOP_Offered(Index, RTrim(Row[2])), "row " . A_Index)
	}
	for Output in ["a`nbcdefg", "a`rbcdefg", "a`tbcdefg", " abcdefg", ""]
		AssertTrue(_HotstringOpportunity_IsOfferable(_HOP_Entry("ab", Output), -9) == false, "output " . A_Index)
	AssertTrue(_HotstringOpportunity_IsOfferable(_HOP_Entry("ab", "a b c d"), 2) == true)
}
Test("missed hotstring: one that types a line of text and saves enough (missed-hotstring)", _HOP_Offers)

_HOP_Owners() {
	High := (Trigger, Output, Mode := "exact") => _HOP_Entry(Trigger, Output, { Mode: Mode, Priority: 5 })
	Fold := (Trigger, Output) => _HOP_Entry(Trigger, Output, { Mode: "fold" })
	Low := (Trigger, Output) => _HOP_Entry(Trigger, Output)
	for Row in [[[Low("ab", "abricot"), High("ab", "ablette")], "", "ab"], [[High("ab", "abricot"), Low("ab", "ablette")], "ab", ""],
			[[Low("ab", "abricot"), Low("ab", "ablette")], "ab", ""], [[Fold("Ab", "abricot"), Low("ab", "ablette")], "Ab", ""], [[Low("ab", "abricot"), Fold("AB", "ablette")], "ab", "AB"],
			[[Fold("AB", "abricot"), High("ab", "ablette")], "AB", "ab"], [[Low("ab", "abricot"), High("AB", "ablette", "fold")], "", "AB"], [[Low("ab", "abricot"), High("AB", "ablette")], "ab", "AB"],
			[[Low("ab", "abricot"), _HOP_Entry("ab", "ablette", { Priority: 5, IsPrivate: true })], "", ""], [[Low("ab", "abricot"), High("ab", "abricot")], "ab", ""]] {
		Index := _HOP_Index(Row[1])
		AssertSameText(Row[2] . "|" . Row[3], _HOP_Offered(Index, "abricot") . "|" . _HOP_Offered(Index, "ablette"), "row " . A_Index)
	}
	; A trigger may begin with the mark that tells the two kinds of owner apart.
	for Row in [[Low("=ab", "abricot"), High("=AB", "ablette", "fold")], [Low("~ab", "abricot"), High("AB", "ablette", "fold")], [Low("ab", "abricot"), High("=ab", "ablette", "fold")]]
		AssertSameText(A_Index == 1 ? "" : Row[1].Trigger, _HOP_Offered(_HOP_Index(Row), "abricot"), "owner " . A_Index)
	; Registered in the other order, the earlier rank still wins.
	One := Low("ab", "abricot"), Two := Low("ab", "ablette")
	AssertSameText("ab|", _HOP_Offered(_HOP_Index([Two, One]), "abricot") . "|" . _HOP_Offered(_HOP_Index([Two, One]), "ablette"))
	AssertTrue(_HotstringOpportunity_Outranks(One, One) == false && _HotstringOpportunity_Outranks(One, Two) == true && _HotstringOpportunity_Outranks(Two, One) == false)
	AssertTrue(_HotstringOpportunity_Owns(Map(), One) == false, "a trigger nobody holds")
}
Test("missed hotstring: a trigger another hotstring wins is not named (missed-hotstring)", _HOP_Owners)

_HOP_Best() {
	Long := _HOP_Entry("abri", "abricot"), Middle := _HOP_Entry("abr", "abricot"), Later := _HOP_Entry("abc", "abricot")
	High := _HOP_Entry("abz", "abricot", { Priority: 5 }), Short := _HOP_Entry("ab", "abricot"), Smile := _HOP_Entry("a😀", "abricot")
	for Order in [[Long, Middle, Later, High, Short, Smile], [Smile, Short, High, Later, Middle, Long], [Later, High, Long, Smile, Middle, Short]] {
		Index := _HOP_Index(Order)
		AssertSameText("ab a😀 abz abr abc abri", _HOP_Offered(Index, "abricot"), "order " . A_Index)
		AssertTrue(Index.Size == 6 && Index.Longest == 7)
	}
}
Test("missed hotstring: the shortest trigger first, then the strongest, then the oldest (missed-hotstring)", _HOP_Best)

_HOP_Casings() {
	Conform := _HOP_Entry("ct★", "c’était", { Mode: "conform" }), One := _HOP_Entry("a★", "avec", { Mode: "conform", OneChar: true })
	Index := _HOP_Index([Conform, One, _HOP_Entry("Ry", "Royaume Uni"), _HOP_Entry("fo", "forêt", { Mode: "fold" }), _HOP_Entry("ce", "c’est tout"),
		_HOP_Entry("ma", "Mardi Matin"), _HOP_Entry("mm", "mardi matin")])
	for Row in [["c'était", "ct★"], ["C’était", "Ct★"], ["C'ÉTAIT", "CT★"], ["c'ÉTAIT", ""], ["Avec", "A★"], ["AVEC", ""], ["Royaume Uni", "Ry"], ["Royaume" . Chr(0xA0) . "Uni", "Ry"],
			["Royaume" . Chr(0x202F) . "Uni", "Ry"], ["royaume uni", ""], ["forêt", "fo"], ["foret", ""], ["C’est tout", ""], ["mardi matin", "mm"], ["Mardi Matin", "ma"], ["nothing", ""]] {
		Found := HotstringOpportunity_Find(Index, Row[1] . " ", StrLen(Row[1]) + 1, true)
		AssertSameText(Row[2], IsObject(Found) ? Found.Trigger : "", Row[1])
		if IsObject(Found)
			AssertSameText(Row[1], Found.Typed, "as the user typed it")
		else
			AssertSameText("0", Found)
	}
}
Test("missed hotstring: the trigger in the casing that types the same text (missed-hotstring)", _HOP_Casings)





; ===============================
; ===============================
; ======= 2/ The question =======
; ===============================
; ===============================

; What is found, as « trigger|typed|tail|erase|erasable », "0" for nothing.
_HOP_Find(Index, Buffer, HandTyped := 99, StartIsBoundary := true) {
	Found := HotstringOpportunity_Find(Index, Buffer, HandTyped, StartIsBoundary)
	return IsObject(Found) ? _HUI_Join([Found.Trigger, Found.Typed, Found.Tail, Found.Erase, Found.Erasable]) : Found . ""
}

_HOP_Words() {
	Index := _HOP_Index([_HOP_Entry("ab", "abricot"), _HOP_Entry("abm", "abricot mûr"), _HOP_Entry("mu", "mûr sucré rouge")])
	for Row in [["abricot ", "ab|abricot| |8|1"], ["un abricot ", "ab|abricot| |8|1"], ["abricot", "0"], ["abricotx", "0"], ["abricots ", "0"], ["xabricot ", "0"], ["", "0"], [" ", "0"],
			["abricot`n", "ab|abricot|`n|8|0"], ["abricot`t", "ab|abricot|`t|8|0"], ["abricot`r", "ab|abricot|`r|8|0"], ["abricot" . Chr(0xA0), "ab|abricot|" . Chr(0xA0) . "|8|1"],
			["un abricot mûr ", "abm|abricot mûr| |12|1"], ["un abricot vert ", "0"], ["mûr sucré rouge ", "mu|mûr sucré rouge| |16|1"],
			["abricot. ", "ab|abricot|. |9|1"], ["abricot ! ", "ab|abricot| ! |10|1"], ["abricot). ", "ab|abricot|). |10|1"], ["abricot).. ", "ab|abricot|).. |11|1"],
			["abricot)... ", "0"], ["abricot  ", "0"], ["abricot- ", "0"], [". ", "0"], ["😀 abricot ", "ab|abricot| |8|1"]]
		AssertSameText(Row[2], _HOP_Find(Index, Row[1]), "« " . Row[1] . " »")
	AssertSameText("0", _HOP_Find(Index, "abricot ", , false), "the start of the text was not seen")
	AssertSameText("ab|abricot| |8|1", _HOP_Find(Index, "x abricot ", , false))
	AssertSameText("0", _HOP_Find(_HOP_Index([]), "abricot "))
}
Test("missed hotstring: a whole word, and few marks after it (missed-hotstring)", _HOP_Words)

_HOP_ByHand() {
	Index := _HOP_Index([_HOP_Entry("ab", "abricot"), _HOP_Entry("x", "é")], 0)
	for Row in [["abricot ", 8, "ab"], ["abricot ", 7, ""], [" abricot ", 8, "ab"], [" abricot ", 7, ""], [" abricot ", 9, "ab"], ["xabricot ", 8, ""], ["é ", 2, "x"], ["é ", 1, ""], ["é ", 0, ""]] {
		Found := HotstringOpportunity_Find(Index, Row[1], Row[2], true)
		AssertSameText(Row[3], IsObject(Found) ? Found.Trigger : "", "row " . A_Index)
	}
	Only := _HOP_Index([_HOP_Entry("ab", "abricot")])
	AssertSameText("ab|abricot| |8|1", _HOP_Find(Only, "abricot "), "a catalogue of one")
	_HUI_With([[_HotstringOpportunity_Tail, _HOR_Throw]], () => (AssertSameText("0", _HOP_Find(_HOP_Index([]), "abricot ")), AssertSameText("0", _HOP_Find(Index, "abricot ", 1)))) ; the text is not even read
}
Test("missed hotstring: only what was typed by hand (missed-hotstring)", _HOP_ByHand)

_HOP_Cost() {
	Index := _HOP_Index([_HOP_Entry("a", "one two")], 2, 2), Read := "", Asked := []
	Producer(Any, Text, Blocked) {
		Asked.Push(Text)
		return 0
	}
	Tail(Text, Count) {
		Read .= Count . " "
		return StrSplit(SubStr(Text, -Count))
	}
	_HUI_With([[_HotstringOpportunity_Producer, Producer], [_HotstringOpportunity_Tail, Tail]], () => AssertSameText("0", _HOP_Find(Index, "a b c d e f g h i j. ")))
	AssertSameText("11 ", Read, "the longest text, its marks, the space and what comes before it")
	AssertSameText("j.|i j.|h i j.|j|i j|h i j|g h i j", _HUI_Join(Asked), "no text longer than the longest")
}
Test("missed hotstring: a key costs what the longest text costs (missed-hotstring)", _HOP_Cost)

_HOP_Characters() {
	for Row in [["a😀b", 2, "😀|b"], ["a😀b", 3, "a|😀|b"], ["a😀b", 9, "a|😀|b"], ["ab", 1, "b"], ["ab", 0, ""], ["", 4, ""]]
		AssertSameText(Row[3], _HUI_Join(_HotstringOpportunity_Tail(Row[1], Row[2])), "row " . A_Index)
	for Mark in [".", ",", ";", ":", "!", "?", ")", "]", "}", '"', "'", "…", "»", "”", "’"]
		AssertTrue(_HotstringOpportunity_IsClosingMark(Mark) == true, Mark)
	for Other in ["", "a", "(", "«", "“", "#", "‧", "‚", "¼", "„", " "]
		AssertTrue(_HotstringOpportunity_IsClosingMark(Other) == false, "« " . Other . " »")
	for Row in [[" ", "10"], [Chr(0xA0), "10"], [Chr(0x202F), "10"], ["`n", "11"], ["`r", "11"], ["`t", "11"], ["a", "00"], ["", "00"], ["¡", "00"], ["‰", "00"]]
		AssertSameText(Row[2], HotstringOpportunity_IsWordEnd(Row[1]) . HotstringOpportunity_IsLineEnd(Row[1]), "row " . A_Index)
}
Test("missed hotstring: what ends a word, and what may follow it (missed-hotstring)", _HOP_Characters)
