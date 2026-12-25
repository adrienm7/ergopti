; tests/unit/hotstrings/engine/dynamic/typography/test_same_as_lua.ahk

; ==============================================================================
; MODULE: Typography, The Same On The Three Systems
; DESCRIPTION:
; 549 odd texts typed key by key: quotes, apostrophes, signs, code, pauses and
; Backspaces in any order. Each row of the file is the text, the settings, the
; screen and the edits the shared Lua rules of macOS and Linux gave for it. They
; were picked among 60,000 random texts for the different paths they take there;
; the last 167 were written or picked for one rule each.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Odd texts =======
; ============================
; ============================

_TSL_SameAsLua() {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	Rows := JsonParse(FileRead(A_ScriptDir . "\fixtures\hotstrings\typography_texts.json", "UTF-8"))
	AssertEqual(549, Rows.Length)
	for Row in Rows {
		Trace := [], Edits := ""
		Screen := _TypographyReplay(Data, Row[1], Row[2], Trace)
		for Edit in Trace
			Edits .= (A_Index > 1 ? Chr(30) : "") . Edit
		AssertExact(Row[3], Screen, "row " . A_Index)
		AssertExact(Row[4], Edits, "the edits of row " . A_Index)
	}
}
Test("typography: odd texts give what they give on macOS and Linux (typography-odd-texts)", _TSL_SameAsLua)

_TSL_Refused() {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	Settings := { Language: "fr", Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true }
	for Wrong in [0, Map("languages", Map()), Map("code", Map())]
		AssertExact("Error: Typography: malformed data.", _EXP_Answer(Typography_New.Bind(Wrong, Settings)))
	Settings.Language := "FR"
	AssertExact("Error: Typography: unknown language FR.", _EXP_Answer(Typography_New.Bind(Data, Settings)))
}
_TSL_Sets() {
	AssertExact("a|", _Typography_Without("abc", "cb") . "|" . _Typography_Without("ab", "ab"))
}
Test("typography: a mark that opens is not taken for one that closes (typography-odd-texts)", _TSL_Sets)

Test("typography: rules that are not whole are refused (typography-odd-texts)", _TSL_Refused)

; What a second apostrophe at the same place gives after Between(Engine) ran.
_TSL_Again(Between) {
	Engine := Typography_New(_TypographyJson("\hotstrings\data\typography.json"),
		{ Language: "fr", Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true })
	AssertExact("’", Typography_Typed(Engine, "'", "l", true).Insert)
	Between(Engine)
	Edit := Typography_Typed(Engine, "'", "l", true)
	return IsObject(Edit) ? Edit.Insert : Edit
}

_TSL_Undone() {
	AssertExact("", _TSL_Again((Engine) => Typography_Undone(Engine, "'")), "what Backspace gave back stays as typed")
	AssertExact("’", _TSL_Again((Engine) => Typography_Undone(Engine, '"')), "another text was undone")
	AfterAKey(Engine) {
		Typography_Typed(Engine, "a", "l’", true)
		Typography_Undone(Engine, "'")
	}
	AssertExact("’", _TSL_Again(AfterAKey), "the edit is no longer the last key")
	AfterAReset(Engine) {
		Typography_Forget(Engine)
		Typography_Undone(Engine, "'")
	}
	AssertExact("’", _TSL_Again(AfterAReset), "the caret went elsewhere")
}
Test("typography: only the last edit, undone, is left alone (typography-odd-texts)", _TSL_Undone)

_TSL_Forgets() {
	Long := ""
	loop 80
		Long .= "mot "
	Closes(Between) {
		Engine := Typography_New(_TypographyJson("\hotstrings\data\typography.json"),
			{ Language: "fr", Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true })
		Typography_Typed(Engine, '"', "", true)
		Between(Engine)
		return IsObject(Typography_Typed(Engine, '"', Long . "fin", true))
	}
	AssertTrue(Closes((*) => 0), "the quotation opened before a long text is closed")
	AssertFalse(Closes(Typography_Forget), "none is open in the text the caret went to")
}
Test("typography: a quotation left behind is not closed elsewhere (typography-odd-texts)", _TSL_Forgets)

; A text longer than what the rules still see: the quotation closed before it is over.
_TSL_LongAfterQuote() {
	Engine := Typography_New(_TypographyJson("\hotstrings\data\typography.json"),
		{ Language: "fr", Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true })
	Screen := ""
	loop parse '"a" ' . StrReplace(Format("{:" . Engine.Limit . "}", ""), " ", "b") . ' "c' {
		Edit := Typography_Typed(Engine, A_LoopField, Screen, true)
		Screen .= A_LoopField
		if IsObject(Edit)
			Screen := SubStr(Screen, 1, StrLen(Screen) - StrLen(Edit.Erase)) . Edit.Insert
	}
	AssertEqual("«", SubStr(Screen, 1, 1))
	AssertEqual("«", SubStr(Screen, -3, 1), "the next quote opens another one")
}
Test("typography: a closed quotation stays closed however long the text goes on (typography-odd-texts)", _TSL_LongAfterQuote)
