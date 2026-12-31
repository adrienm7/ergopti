; tests/unit/dictionary/test_learned_host.ahk

; ==============================================================================
; MODULE: What AutoHotkey Provides To The Learned Words
; DESCRIPTION:
; Each function of dictionary/engine/learned_host.ahk on its own, at the inputs
; the shared stories do not name: an empty text, a letter in the other case, a
; straight apostrophe, two words that differ by where one stops.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Texts =======
; ========================
; ========================

TestLearnedHost_Case() {
	Letters := _DCS_Charset()
	for Row in [["", "", "", ""], ["aÉ", "aé", "AÉ", "ae"], ["B-é", "b-é", "B-É", "b-e"], ["a'É", "aé", "A'É", "a’e"]] {
		if A_Index < 4
			AssertEqual(Row[2], _LearnedHost_Lower(Letters, Row[1]), "lower « " . Row[1] . " »")
		AssertEqual(Row[3], _LearnedHost_Upper(Letters, Row[1]), "upper « " . Row[1] . " »")
		AssertEqual(Row[4], _LearnedHost_Fold(Letters, Row[1]), "key of « " . Row[1] . " »")
	}
	AssertEqual(_LearnedHost_Fold(Letters, "a’b"), _LearnedHost_Fold(Letters, "a'b"),
		"a word is the same word whichever apostrophe was typed")
}
Test("learned host: the letters come from the charset, both apostrophes are one", TestLearnedHost_Case)

TestLearnedHost_Search() {
	AssertEqual(0, _LearnedHost_Find("ABC", "b"), "the case counts")
	AssertEqual(2, _LearnedHost_Find("abc", "b"))
	AssertEqual(false, _LearnedHost_HasAny("ABC", "xb"), "the case counts")
	AssertEqual(true, _LearnedHost_HasAny("abc", "xb"))
	AssertEqual(false, _LearnedHost_HasAny("abc", ""))
	Empty := _LearnedHost_Split("", ",")
	AssertEqual(1, Empty.Length, "an empty text is one part")
	AssertEqual("", Empty[1], "which is empty")
	AssertEqual("a||b", _LearnedHost_Join(_LearnedHost_Split("a,,b", ","), "|"))
	for Row in [["0", 0], ["999999999", 999999999], ["1000000000", -1], ["", -1], ["-1", -1], ["1x", -1]]
		AssertEqual(Row[2], _LearnedHost_ToNumber(Row[1]), "the number « " . Row[1] . " »")
}
Test("learned host: a search counts the case and a wrong number is minus one", TestLearnedHost_Search)





; ========================
; ========================
; ======= 2/ Lists =======
; ========================
; ========================

TestLearnedHost_Order() {
	Entry(Times, Day, Word, Before := "") => { Times: Times, Day: Day, Word: Word, Before: Before }
	; The words in the order Sort gives them, with the word before each.
	Order(Entries*) {
		_LearnedHost_Sort(Entries)
		Text := ""
		for One in Entries
			Text .= One.Before . ">" . One.Word . " "
		return Text
	}
	AssertEqual("z>a a>ab ", Order(Entry(1, 1, "ab", "a"), Entry(1, 1, "a", "z")),
		"a word ends before the one that goes on, whatever came before them")
	AssertEqual("a>x b>x ", Order(Entry(1, 1, "x", "b"), Entry(1, 1, "x", "a")), "then the word before")
	AssertEqual(">c >b >a ", Order(Entry(9, 5, "a"), Entry(10, 1, "b"), Entry(100, 1, "c")), "the most typed first")
	AssertEqual(">b >a ", Order(Entry(2, 9, "a"), Entry(2, 10, "b")), "then the latest")
	Many := []
	loop 12
		Many.Push(Entry(A_Index, 1, "w" . A_Index))
	AssertEqual(">w12 >w11 >w10 >w9 >w8 >w7 >w6 >w5 >w4 >w3 >w2 >w1 ", Order(Many*), "more than nine words keep their places")
	AssertEqual("", Order(), "nothing to sort")
}
Test("learned host: the most typed, then the latest, then by letters", TestLearnedHost_Order)

; The day is whatever the caller's clock says: one far before the first day
; still sorts after it.
TestLearnedHost_FarDays() {
	Letters := _DCS_Charset(), Memory := Learned_Create()
	Limits := { Times: 1, Shortest: 1, Longest: 9, MostWords: 9, MostPairs: 9, MostAddresses: 9 }
	Learned_Learn(Memory, Limits, Letters, "", "a", false, -80000000000)
	Learned_Learn(Memory, Limits, Letters, "", "b", false, 0)
	AssertEqual("b,a", _DT_Text(_LearnedTest_Words(Learned_Known(Memory, Limits))), "the latest word first")
}
Test("learned host: a day far in the past stays the older one", TestLearnedHost_FarDays)





; =========================
; =========================
; ======= 3/ Limits =======
; =========================
; =========================

TestLearnedLimits_Offers() {
	Letters := _DCS_Charset(), Memory := Learned_Create(), Limits := { Times: 1, Shortest: 3, Longest: 40 }
	for Word in ["maison", "maisons", "maisonnette"]
		Learned_Restore(Memory, Letters, "", Word, 5 - A_Index, 1)
	AssertEqual(3, Learned_Starting(Memory, Limits, Letters, "mai", 9).Length)
	AssertEqual("maison maisons", _LearnedHost_Join(Learned_Starting(Memory, Limits, Letters, "mai", 2), " "),
		"the most typed, no more than asked")
	AssertEqual(0, Learned_Starting(Memory, Limits, Letters, "zzz", 9).Length, "nothing begins so")
	_Learned_DropPair(Memory, "absent", "maison")
	Learned_Restore(Memory, Letters, "la", "maison", 2, 1)
	Learned_Restore(Memory, Letters, "la", "maisons", 1, 1)
	AssertEqual("maison", _LearnedHost_Join(Learned_Following(Memory, Limits, Letters, "la", 1), " "),
		"the word that follows most often, no more than asked")
	Pairs := Memory.PairCount
	_Learned_DropPair(Memory, "la", "absent")
	AssertEqual(Pairs, Memory.PairCount, "a pair nobody typed is not counted as forgotten")
}
Test("learned limits: words are offered up to the number asked", TestLearnedLimits_Offers)

TestLearnedLimits_Addresses() {
	Letters := _DCS_Charset(), Known := []
	LearnedAddresses_Learn(Known, 5, "not an address")
	AssertEqual(0, Known.Length)
	for Address in ["ana@a.fr", "anna@b.fr", "anouk@c.fr"]
		LearnedAddresses_Learn(Known, 5, Address)
	AssertEqual("anouk@c.fr anna@b.fr", _LearnedHost_Join(LearnedAddresses_Starting(Known, Letters, "an", [], 2), " "),
		"the last ones typed, no more than asked")
}
Test("learned limits: addresses are offered up to the number asked", TestLearnedLimits_Addresses)
