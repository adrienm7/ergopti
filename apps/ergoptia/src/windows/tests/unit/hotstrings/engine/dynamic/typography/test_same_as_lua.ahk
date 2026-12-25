; tests/unit/hotstrings/engine/dynamic/typography/test_same_as_lua.ahk

; ==============================================================================
; MODULE: Typography, The Same On The Three Systems
; DESCRIPTION:
; 382 odd texts typed key by key: quotes, apostrophes, signs, code, pauses and
; Backspaces in any order. Each row of the file is the text, the settings, the
; screen and the edits the shared Lua rules of macOS and Linux gave for it. They
; were picked among 60,000 random texts for the different paths they take there.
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
	AssertEqual(382, Rows.Length)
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
Test("typography: rules that are not whole are refused (typography-odd-texts)", _TSL_Refused)
