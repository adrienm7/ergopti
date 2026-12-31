; tests/unit/settings/engine/test_program_parameter_edges.ahk

; ==============================================================================
; MODULE: Program Parameter Edges
; DESCRIPTION:
; Where a stored program descriptor may hold spaces, which text its strings may
; hold, and the stage and kind a failing helper reports.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Spacing =======
; ==========================
; ==========================

; Hand-edited JSON may be spaced and broken over lines anywhere between tokens.
_PPE_Spacing() {
	Tokens := ["{", '"version"', ":", "1", ",", '"arguments"', ":", "[", '"x"', ",", '"y"', "]", ",",
		'"executable"', ":", '"C:\\a.exe"', "}"]
	for Space in [" ", "`t", "`r", "`n", "`r`n`t "] {
		Loop Tokens.Length + 1 {
			Gap := A_Index, Text := ""
			for Token in Tokens
				Text .= (A_Index == Gap ? Space : "") . Token
			Text .= Gap > Tokens.Length ? Space : ""
			Parsed := ProgramParameterParse(Text)
			AssertTrue(Parsed is Map, "a space of character " . Ord(Space) . " before token " . Gap)
			AssertEqual("C:\a.exe", Parsed["executable"])
			AssertEqual(2, Parsed["arguments"].Length)
		}
	}
	Spaced := '{"version":1,"executable":"C:\\a.exe","arguments":[ `n ]}'
	AssertEqual(0, ProgramParameterParse(Spaced)["arguments"].Length, "an empty list may be spaced")
	AssertEqual(1, _ProgramParameterParseWithStage(Spaced, &Stage) is Map)
	AssertEqual("done", Stage)
}
Test("program parameter: spaces are allowed around every token (program-spacing)", _PPE_Spacing)





; ==========================
; ==========================
; ======= 2/ Strings =======
; ==========================
; ==========================

; The string read at the start of Text, and what follows it.
_PPE_Read(Text) {
	Position := 1
	try Answer := _ProgramParameterString(Text, &Position)
	catch as Err
		return Type(Err)
	return Answer is String ? "text " . Answer . "|" . SubStr(Text, Position) : Answer
}

_PPE_Joined(Units) {
	Text := ""
	for Unit in Units
		Text .= Unit is Integer ? Chr(Unit) : Unit
	return Text
}

; A program receives UTF-16 text: half of a pair is refused, a whole one is kept.
_PPE_Pairs() {
	for Units in [[0xD800, 0xDC00], [0xDBFF, 0xDFFF], [0xD800, 0xDFFF], [0xDBFF, 0xDC00], [0xD7FF], [0xE000],
			["a", 0xD83D, 0xDE00], [0xD83D, 0xDE00, 0xD83D, 0xDE01], ["ab", 0xE000, "c"], [""]] {
		Text := _PPE_Joined(Units)
		AssertEqual("text " . Text . "|", _PPE_Read('"' . Text . '"'), "whole text #" . A_Index)
	}
	for Units in [[0xD800], [0xDBFF], [0xDC00], [0xDFFF], ["a", 0xD800], ["ab", 0xDFFF], ["a", 0xDC00],
			["abc", 0xDC00, "d"], [0xD800, 0xD800], [0xD800, 0xDBFF], [0xDBFF, 0xE000], [0xD800, "a"],
			[0xDC00, 0xDC00], [0xDFFF, 0xDFFF], [0xD83D, 0xDE00, 0xDE00], ["ab", 0xD83D, 0xDE00, 0xD83D]]
		AssertEqual(0, _PPE_Read('"' . _PPE_Joined(Units) . '"'), "half a pair #" . A_Index)
}
Test("program parameter: a string never holds half a character (program-pairs)", _PPE_Pairs)

; A program's argument ends at a NUL, so one written in any form is refused.
_PPE_Nul() {
	for Text in ["\u0000", "\u0000a", "a\u0000", "ab\u0000c", "\n\u0000", "\\\u0000", "\\\\a\u0000"]
		AssertEqual(0, _PPE_Read('"' . Text . '"'), Text)
	for Text, Expected in Map("\\u0000", "\u0000", "a\\u0000", "a\u0000", "\u0001", Chr(1), "u0000", "u0000")
		AssertEqual("text " . Expected . "|", _PPE_Read('"' . Text . '"'), Text)
	AssertEqual('text a| "\u0000"', _PPE_Read('            "a" "\u0000"'), "the next string is judged on its own")
}
Test("program parameter: a string never holds a NUL (program-nul)", _PPE_Nul)

_PPE_NoString() {
	for Text in ["", "x", "7", 'xab"', "'a'", "]", "  "]
		AssertEqual(0, _PPE_Read(Text), "no string: " . Text)
	Position := 3
	AssertEqual(0, _ProgramParameterString("ab, 1", &Position))
	AssertEqual(3, Position, "what is no string is left to be read")
}
Test("program parameter: what is no string is not read as one (program-no-string)", _PPE_NoString)





; =========================
; =========================
; ======= 3/ Stages =======
; =========================
; =========================

_PPE_Descriptor() => '{"version":1,"executable":"C:\\a.exe","arguments":["x"]}'

_PPE_Raise(Failure, *) {
	throw Failure
}

; The stage reported while one member of a class or prototype fails.
_PPE_StageWithout(Owner, Name, Failure, Setter := false) {
	Descriptor := _PPE_Descriptor(), Had := Owner.HasOwnProp(Name)
	Saved := Had ? Owner.GetOwnPropDesc(Name) : 0
	Fail := _PPE_Raise.Bind(Failure)
	Owner.DefineProp(Name, Setter ? { Set: Fail } : { Call: Fail })
	try Answer := _ProgramParameterParseWithStage(Descriptor, &Stage)
	finally {
		if Had
			Owner.DefineProp(Name, Saved)
		else
			Owner.DeleteProp(Name)
	}
	return (Answer is Map ? "read " : "") . Stage
}

_PPE_MemoryStages() {
	AssertEqual("object-map:MemoryError", _PPE_StageWithout(Map, "Call", MemoryError()))
	AssertEqual("object-case:MemoryError", _PPE_StageWithout(Map.Prototype, "CaseSense", MemoryError(), true))
	AssertEqual("argument-push:MemoryError", _PPE_StageWithout(Array.Prototype, "Push", MemoryError()))
}
Test("program parameter: a machine without memory reports how far it came (program-memory)", _PPE_MemoryStages)

; The spaces of the descriptor are skipped once before each of these places.
_PPE_SpaceStages() {
	Seen := ""
	Loop 18
		Seen .= _PPE_StageAtSpaces(A_Index) . " "
	Member := "member-key member-colon member-colon "
	AssertEqual("object-open " . Member . "member-separator " . Member . "executable-string member-separator "
		. Member . "arguments-array argument-string argument-push member-separator object-trailing ", Seen)
	AssertEqual("read done", _PPE_StageAtSpaces(19), "the spaces are skipped eighteen times")
}

; The stage reported when the spaces cannot be skipped the given time.
_PPE_StageAtSpaces(Failing) {
	Calls := 0
	; The descriptor holds no space, so skipping them moves nothing.
	Skip(*) => ++Calls == Failing ? _PPE_Raise(Error("stopped")) : 0
	_ProgramParameterWs.DefineProp("Call", { Call: Skip })
	try Answer := _ProgramParameterParseWithStage(_PPE_Descriptor(), &Stage)
	finally _ProgramParameterWs.DeleteProp("Call")
	return (Answer is Map ? "read " : "") . StrReplace(Stage, ":Error")
}
Test("program parameter: a failure names the place it reached (program-places)", _PPE_SpaceStages)

_PPE_Kinds() {
	for Failure in [TypeError(), ValueError(), UnsetError(), PropertyError(), MethodError(), MemoryError(),
			OSError(5)] {
		Seams := _TXM_Seams()
		try {
			Seams.Stub(JsonParse, _PPE_Raise.Bind(Failure))
			AssertEqual(0, _ProgramParameterParseWithStage('{"version":1}', &Stage))
		} finally Seams.Restore()
		AssertEqual("version-number:" . Type(Failure), Stage)
	}
}
Test("program parameter: each native failure is named by its kind (program-every-kind)", _PPE_Kinds)
