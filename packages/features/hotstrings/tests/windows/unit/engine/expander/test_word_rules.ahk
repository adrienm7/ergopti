; tests/unit/hotstrings/engine/expander/test_word_rules.ahk

; ==============================================================================
; MODULE: Words of a Text
; DESCRIPTION:
; Which word the caret is in and which one is the last, down to a character
; outside the basic plane or cut in half; and what the words of a sentence say of
; its language, which lets an entry fire that another language keeps out.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ One word =======
; ===========================
; ===========================

_HWR_At() {
	for Row in [["one tw", "o three", 0, 0, "two"], ["one ", "two", 0, 0, "two"], ["one ", "two", 0, 1, ""], ["one ", "two ", 0, 1, "two"], ["one", " two", 0, 0, "one"], ["one", " two", 1, 0, ""],
			[" one", " two", 1, 0, "one"], ["one ", " two", 0, 0, ""], ["on", "e", 1, 1, ""], ["", "", 0, 0, ""], ["a", "", 0, 0, "a"], ["", "a", 0, 0, "a"], ["l’a", "mi", 0, 0, "l’ami"],
			["c'", "est", 0, 0, "c'est"], ["-a", "", 0, 0, "a"], ["a-", "", 0, 0, ""], ["a-", "-b", 0, 0, ""], ["a_", "b", 0, 0, "a_b"], ["_", "", 0, 0, "_"], ["a" . Chr(0xFFFC), "b", 0, 0, "b"], ["a«", "b», c", 0, 0, "b"],
			["a" . Chr(0xA0), "b", 0, 0, "b"], ["x 𐀀", "𐏿 y", 0, 0, "𐀀𐏿"], ["3", "4", 0, 0, "34"], ["a+", "", 0, 0, ""]]
		AssertSameText(Row[5], CaretWord_Find(Map("before", Row[1], "after", Row[2], "cut_before", Row[3], "cut_after", Row[4])), "row " . A_Index)
}
Test("words: the one the caret is in or touches (words)", _HWR_At)

_HWR_Last() {
	for Row in [["one two", 0, "two|one |||3"], ["one two, ", 0, "two|one ||, |3"], ["two", 0, "two|||| 3"], ["two", 1, "0"], [" two", 1, "two| |||3"], [", ", 0, "0"], ["", 0, "0"], ["a", 0, "a||||1"], ["a!", 0, "a||!||1"],
			["b 𐀀𐏿 ", 0, "𐀀𐏿|b || |2"], ["b l'a-b.", 0, "l'a-b|b ||.|5"]] {
		Found := CaretWord_Last(Row[1], Row[2])
		Wanted := StrSplit(Row[3], "|")
		if (Row[3] == "0") {
			AssertSameText("0", Found, "row " . A_Index)
			continue
		}
		AssertSameText(Wanted[1] . "/" . Wanted[2] . "/" . Trim(Wanted[Wanted.Length]), Found.Word . "/" . Found.Before . "/" . Found.Length, "row " . A_Index)
		AssertSameText(Row[1], Found.Before . Found.Word . Found.After, "nothing is lost around it")
	}
}
Test("words: the last one of a text, and what is on each side (words)", _HWR_Last)

; Joins the characters a text is made of, unit by unit.
_HWR_Characters(Codes*) {
	Characters := []
	for Code in Codes
		_CaretWord_Add(Characters, Chr(Code))
	Lengths := ""
	for Character in Characters
		Lengths .= StrLen(Character)
	return Lengths
}

_HWR_Halves() {
	for Row in [["2", 0xD800, 0xDC00], ["2", 0xD83D, 0xDFFF], ["11", 0xD83D, 0xDBFF], ["11", 0xD83D, 0xE000], ["1", 0xDC00], ["21", 0xD83D, 0xDE00, 0xDE00], ["11", 0x61, 0x62]]
		AssertSameText(Row.RemoveAt(1), _HWR_Characters(Row*), "row " . A_Index)
	Characters := ["a"]
	AssertTrue(_CaretWord_IsWord(Characters, 0) == false && _CaretWord_IsWord(Characters, 2) == false && _CaretWord_IsWord(Characters, 1) == true)
}
Test("words: a character of two halves is one character (words)", _HWR_Halves)





; ==========================================
; ==========================================
; ======= 2/ The words of a sentence =======
; ==========================================
; ==========================================

; Reads the words of a language the driver does not know, before any test has read
; the real ones: they are read once.
global _HWR_Unknown := _HWR_ReadUnknown()

_HWR_ReadUnknown() {
	try return _HUI_With([[FunctionWordsData, () => Map("context_words", 1, "evidence_words", 1, "languages", Map("xx", "one two"))]], _SentenceLanguage_Table)
	catch as Err
		return Err.Message
}

_HWR_Table() {
	global _HWR_Unknown
	AssertTrue(InStr(_HWR_Unknown, "lack") && InStr(_HWR_Unknown, "xx"), "a language no entry can name is an error")
	Table := _SentenceLanguage_Table(), Shipped := FunctionWordsData(), All := 0
	AssertTrue(_SentenceLanguage_Table() == Table, "read once")
	AssertTrue(Table.Context == Shipped["context_words"] && Table.Evidence == Shipped["evidence_words"] && Table.Masks.Length == Shipped["languages"].Count)
	for Bit in Table.Masks
		All |= Bit
	AssertTrue(Table.Owners["nous"] == LanguageConflicts_Bit("fr") && Table.Owners["the"] == LanguageConflicts_Bit("en") && Table.Owners["new"] == All, "a word speaks for each of its languages")
	AssertFalse(Table.Owners.Has("the of"))
}
Test("words: each language has its own (words)", _HWR_Table)

_HWR_Context() {
	for Row in [["le chat et la m", 9, "le|chat|et|la"], ["le chat et la ", 2, "et|la"], ["le chat et la ", 4, "le|chat|et|la"], ["le chat et la ", 3, "chat|et|la"], ["l'été, à Köln 25 ", 9, "l|été|à|Köln"], ["", 9, ""], ["mot", 9, ""],
			["Œuvre × ÷ ", 9, "Œuvre"]]
		AssertSameText(Row[3], _HUI_Join(_SentenceLanguage_Context(Row[1], Row[2])), "row " . A_Index)
	for Mark in [".", "!", "?", "…", ":", ";", "(", ")", "«", "»", "“", "”", '"', "`r", "`n", "`t"]
		AssertSameText("la|fin", _HUI_Join(_SentenceLanguage_Context("le mot. un mot" . Mark . " la fin ", 9)), "a sentence starts after " . Mark)
	; The last 400 characters are read; the first word of a cut text may lack its start.
	Rest := " " . StrReplace(Format("{:199}", ""), " ", "a "), Whole := "bc" . SubStr(Rest, 1, 398)
	AssertEqual(400, StrLen(Whole))
	AssertSameText("bc", _SentenceLanguage_Context(Whole, 999)[1], "nothing is cut")
	AssertEqual(199, _SentenceLanguage_Context(Whole, 999).Length)
	AssertSameText("a", _SentenceLanguage_Context("x" . Whole, 999)[1], "half a word speaks for no language")
	AssertSameText("bc", _SentenceLanguage_Context("xyz." . SubStr(Whole, 1, 396), 999)[1])
	AssertSameText("a", _SentenceLanguage_Context("z " . Whole, 999)[1])
	AssertSameText("bc", _SentenceLanguage_Context("z " . "." . SubStr(Whole, 1, 399), 999)[1])
}
Test("words: the whole ones before the trigger, in its own sentence (words)", _HWR_Context)

_HWR_Releases() {
	English := LanguageConflicts_Bit("en"), Italian := LanguageConflicts_Bit("it"), Spanish := LanguageConflicts_Bit("es")
	Own := Map("de", "der die", "en", "the and", "es", "las unos", "fr", "nous vous", "it", "gli della")
	for Language, Words in Own {
		Other := Language == "en" ? Spanish : English
		AssertTrue(SentenceLanguage_Releases(Words . " chose ", Other) == true, "two words of " . Language)
		AssertTrue(SentenceLanguage_Releases(StrSplit(Words, " ")[1] . " chose ", Other) == false, "one is not enough")
		AssertTrue(SentenceLanguage_Releases("chose " . StrSplit(Words, " ")[1] . " ", Other) == true, "beside the trigger it is")
		AssertTrue(SentenceLanguage_Releases(Words . " chose ", LanguageConflicts_Bit(Language)) == false, "the language that keeps the entry out")
	}
	for Row in [["", English, 0], ["chose truc ", English, 0], ["nous chose nous chose ", English, 0], ["nous vous the chose ", English, 0], ["nous vous on chose ", English, 1], ["nous vous will chose ", English, 0],
			["the nous ", English, 0], ["on nous ", English, 1], ["will nous ", English, 0], ["chose UNE ", English, 0], ["chose ON vous truc ", English, 0], ["chose NOUS vous truc ", English, 0], ["chose Nous vous truc ", English, 1], ["chose È ", English, 1], ["chose il truc qui truc ", English, 1],
			["ces ne vous truc chose ", English, 1], ["un gli truc ", English | Italian, 0], ["vous un truc ", English, 1], ["chose des truc ", English, 0], ["je the chose ", English, 0], ["nous the ", English, 0]]
		AssertTrue(SentenceLanguage_Releases(Row[1], Row[2]) == (Row[3] ? true : false), "« " . Row[1] . " »")
}
Test("words: a sentence in another language lets the entry fire (words)", _HWR_Releases)
