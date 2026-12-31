; tests/unit/hotstrings/engine/dynamic/test_typography.ahk

; ==============================================================================
; MODULE: Typography While Typing — Windows port
; DESCRIPTION:
; The Windows port answers every vector of
; common/tests/corpus/hotstrings/typography.cases.json with the shipped data,
; as the shared Lua engine and the browser port do.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces what a text ends with. After a pause the buffer holds only what was
; typed since, so an edit may reach further back than its beginning.
_TypographyReplaceTail(Text, Tail, By) {
	if StrLen(Text) <= StrLen(Tail)
		return By
	return SubStr(Text, 1, StrLen(Text) - StrLen(Tail)) . By
}

; Types a vector as the watcher does and returns the screen. The corpus
; `_comment` names the three command characters. Trace receives « kind|erased|typed » per edit.
_TypographyReplay(Data, Typed, Changes, Trace := []) {
	Settings := { Language: "fr", Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true }
	for Name, Value in Changes
		Settings.%Name% := Value
	Engine := Typography_New(Data, Settings)
	Screen := "", Buffer := "", Known := true, Last := 0
	for Char in _TextCodepoints(Typed) {
		if Char == Chr(0x23F8) {
			Typography_Hold(Engine, Buffer)
			Buffer := "", Known := true
		} else if Char == Chr(0x238B) {
			Buffer := "", Known := false, Last := 0
		} else if Char == Chr(0x232B) {
			if IsObject(Last) {
				Screen := _TypographyReplaceTail(Screen, Last.Insert, Last.Erase)
				Buffer := _TypographyReplaceTail(Buffer, Last.Insert, Last.Erase)
				Typography_Undone(Engine, Last.Erase)
			} else {
				Screen := SubStr(Screen, 1, -1), Buffer := SubStr(Buffer, 1, -1)
			}
			Last := 0
		} else {
			Edit := Typography_Typed(Engine, Char, Buffer, Known)
			Screen .= Char, Buffer .= Char, Last := 0
			if IsObject(Edit) {
				Trace.Push(Edit.Kind . "|" . Edit.Erase . "|" . Edit.Insert)
				AssertEqual(Edit.Erase, SubStr(Screen, -StrLen(Edit.Erase)), "an edit takes away what the screen ends with")
				Screen := _TypographyReplaceTail(Screen, Edit.Erase, Edit.Insert)
				Buffer := _TypographyReplaceTail(Buffer, Edit.Erase, Edit.Insert)
				if Edit.Undoable
					Last := Edit
			}
			if StrLen(Buffer) > Data["context_chars"]
				Buffer := SubStr(Buffer, -Data["context_chars"]), Known := false
		}
	}
	return Screen
}

_TypographyJson(RelativePath) {
	return JsonParse(FileRead(A_ScriptDir . "\..\..\common" . RelativePath, "UTF-8"))
}

TestTypography_Vectors() {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	Corpus := _TypographyJson("\tests\corpus\hotstrings\typography.cases.json")
	Assert(Corpus["vectors"].Length > 0, "the vector corpus must not be empty")
	for Vector in Corpus["vectors"]
		AssertEqual(Vector["screen"], _TypographyReplay(Data, Vector["typed"], Vector.Get("settings", Map())), Vector["name"])
}
Test("(typography) every shared vector gives its screen", TestTypography_Vectors)

TestTypography_WizardExamples() {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	AssertEqual(22, Data["languages"].Count, "every interface language and French of Canada")
	for Language, Profile in Data["languages"]
		AssertEqual(Profile["example"]["shown"],
			_TypographyReplay(Data, Profile["example"]["typed"], Map("language", Language)), Language)
}
Test("(typography) the first-run wizard shows what typing really gives", TestTypography_WizardExamples)

TestTypography_UnchangedTexts() {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	Corpus := _TypographyJson("\tests\corpus\hotstrings\typography.cases.json")
	for Group in ["neutral", "correct"] {
		Assert(Corpus[Group].Length > 0, Group . " must not be empty")
		for Text in Corpus[Group]
			AssertEqual(Text, _TypographyReplay(Data, Text, Map()), Group)
	}
}
Test("(typography) code, addresses and correct text never change", TestTypography_UnchangedTexts)
