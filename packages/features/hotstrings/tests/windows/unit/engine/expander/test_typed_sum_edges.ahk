; tests/unit/hotstrings/engine/expander/test_typed_sum_edges.ahk

; ==============================================================================
; MODULE: Edges Of A Typed Sum
; DESCRIPTION:
; Which spaces a sum may hold, what may stand before it, how small, large and round
; results are written, and what the module refuses. The answers of the first table
; are the ones the shared Lua rules of macOS and Linux give.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSE_SameAsLua() {
	Zeros(Count) => StrReplace(Format("{:0" . Count . "}", 0), " ", "0")
	for Row in [
		["1 + 1=", 1, "2"],
		["1" . Chr(0x9) . "+" . Chr(0x9) . "1=", 1, "2"],
		["1" . Chr(0xA0) . "+" . Chr(0xA0) . "1=", 1, "2"],
		["1" . Chr(0x1680) . "+" . Chr(0x1680) . "1=", 1, "2"],
		["1" . Chr(0x2000) . "+" . Chr(0x2000) . "1=", 1, "2"],
		["1" . Chr(0x2005) . "+" . Chr(0x2005) . "1=", 1, "2"],
		["1" . Chr(0x200A) . "+" . Chr(0x200A) . "1=", 1, "2"],
		["1" . Chr(0x2028) . "+" . Chr(0x2028) . "1=", 1, "2"],
		["1" . Chr(0x2029) . "+" . Chr(0x2029) . "1=", 1, "2"],
		["1" . Chr(0x202F) . "+" . Chr(0x202F) . "1=", 1, "2"],
		["1" . Chr(0x205F) . "+" . Chr(0x205F) . "1=", 1, "2"],
		["1" . Chr(0x3000) . "+" . Chr(0x3000) . "1=", 1, "2"],
		["1" . Chr(0xA1) . "+" . Chr(0xA1) . "1=", 1, ""],
		["1" . Chr(0x1681) . "+" . Chr(0x1681) . "1=", 1, ""],
		["1" . Chr(0x200B) . "+" . Chr(0x200B) . "1=", 1, ""],
		["1" . Chr(0x2030) . "+" . Chr(0x2030) . "1=", 1, ""],
		["1" . Chr(0x2060) . "+" . Chr(0x2060) . "1=", 1, ""],
		["1" . Chr(0x3001) . "+" . Chr(0x3001) . "1=", 1, ""],
		["@1+1=", 1, "2"],
		["A1+1=", 1, ""],
		["Z1+1=", 1, ""],
		["[1+1=", 1, "2"],
		["``1+1=", 1, "2"],
		["a1+1=", 1, ""],
		["z1+1=", 1, ""],
		["{1+1=", 1, "2"],
		["1+1=", 1, "2"],
		[Chr(0x80) . "1+1=", 1, "2"],
		[Chr(0xBF) . "1+1=", 1, "2"],
		[Chr(0xC0) . "1+1=", 1, ""],
		[Chr(0x1FFF) . "1+1=", 1, ""],
		[Chr(0x200B) . "1+1=", 1, "2"],
		[Chr(0x2FFF) . "1+1=", 1, "2"],
		[Chr(0x303F) . "1+1=", 1, "2"],
		[Chr(0x3040) . "1+1=", 1, ""],
		[Chr(0x1F600) . "1+1=", 1, ""],
		[".5+1=", 1, "1.5"],
		["5.+1=", 1, "6"],
		["1+.5=", 1, "1.5"],
		["0.001*1=", 1, "0.001"],
		["0.05*1=", 1, "0.05"],
		["1-1=", 1, "0"],
		["1-3=", 1, "-2"],
		["100*10=", 1, "1000"],
		["1000000000000*10=", 1, "10000000000000"],
		["123456789012*1=", 1, "123456789012"],
		["1234567890123*1=", 1, "1234567890120"],
		["100000000000*1000000000000=", 1, "100000000000000000000000"],
		["1000000000000*1000000000000=", 1, ""],
		["10000000000000*1000000000000=", 1, ""],
		["1" . Zeros(37) . "/1" . Zeros(37) . "=", 1, "1"],
		["1" . Zeros(38) . "/1" . Zeros(38) . "=", 1, ""],
		["  1+1=  ", 1, "2"],
		["   ", 1, ""],
		["=", 1, ""],
		["1+1", 1, ""],
		["1,000.5+1=", 1, ""],
		["1/3=", 1, "0,333333333333"],
		["2*3+10%=", 1, "6,6"],
		["(1+2)*3=", 1, "9"],
		["Total : 1+1=", 1, "2"],
		["- 1+1=", 1, "2"],
		["-1+3=", 1, "2"],
		["1/8=", 1, "0,125"],
		["200+10%=", 1, "220"],
		["2*50+10%=", 1, "110"],
		["1.5+1=", 1, "2.5"],
		["1,5+1=", 1, "2,5"],
		["1/0=", 1, ""],
		[", 1+1=", 1, "2"],
		[") 1+1=", 1, "2"],
		[". 1+1=", 1, "2"],
		["5*10%+1=", 1, "1,5"],
		["100+2*10%%=", 1, "100,002"],
		["2*10%%=", 1, "0,002"],
		["1+1=!", 1, ""],
		[" 1+1=", 1, "2"],
		["1+12", 1, ""],
		["1,5+1.5=", 1, ""],
		["1/8=", 0, "0.125"],
		["1.5+1=", 0, "2.5"],
		["1,5+1=", 0, "2,5"]
	]
		AssertExact(Row[3], _TypedSumOf(Row[1], Row[2]), "row " . A_Index . ": " . Row[1])
}
Test("(typed-sum-edges) every edge gives what macOS and Linux give", _TSE_SameAsLua)

; Where letters, digits and signs begin and end.
_TSE_Characters() {
	for Row in [[0x2F, 0], [0x30, 1], [0x39, 1], [0x3A, 0], [0x40, 0], [0x41, 1], [0x5A, 1], [0x5B, 0], [0x60, 0], [0x61, 1], [0x7A, 1],
			[0x7B, 0], [0x7F, 0], [0x80, 0], [0xBF, 0], [0xC0, 1], [0xD7, 0], [0xF7, 0], [0x1680, 0], [0x1FFF, 1], [0x2000, 0], [0x2212, 0],
			[0x2FFF, 0], [0x3000, 0], [0x303F, 0], [0x3040, 1]]
		AssertExact(Row[2], _TypedSum_IsLetter(Chr(Row[1])) || _TypedSum_IsDigit(Chr(Row[1])) ? 1 : 0, Format("U+{:04X}", Row[1]))
	Face := Chr(0x1F600), Half := SubStr(Face, 1, 1)
	for Row in [["a" . Face . "b", "1|2|1"], [Half, "1"], [Face, "2"], [Chr(0x10000) . "b", "2|1"], [Chr(0x10FFFF) . "b", "2|1"], [Chr(0xDC00) . "b", "1|1"], [Chr(0xE000) . "b", "1|1"]] {
		Units := ""
		for Char in _TypedSum_Chars(Row[1])
			Units .= (Units == "" ? "" : "|") . StrLen(Char)
		AssertExact(Row[2], Units, "a character outside the first plane is one")
	}
}
Test("(typed-sum-edges) where letters and characters begin and end", _TSE_Characters)

_TSE_Refused() {
	for Row in [[() => TypedSum_Of(12, true, Map()), "TypeError: typed_sum: the text must be a string"],
			[() => TypedSum_Of("1+1=", "1", Map()), "TypeError: typed_sum: DecimalComma must be a boolean"],
			[() => TypedSum_Of("1+1=", 2, Map()), "TypeError: typed_sum: DecimalComma must be a boolean"],
			[() => TypedSum_Of("1+1=", 1, ""), "TypeError: typed_sum: the names of the functions are missing"]]
		AssertExact(Row[2], _EXP_Answer(Row[1]))
	Missing := "ValueError: typed_sum: decimal_comma_languages is missing", Code := "ValueError: typed_sum: a language must be a code"
	Named(Changes*) {
		Functions := Map()
		for Name in ["exp", "ln", "log", "sqrt", "sin", "cos", "tan", "abs", "round", "min", "max"]
			Functions[Name] := Map("en", [Name])
		loop Changes.Length // 2
			Functions[Changes[2 * A_Index - 1]] := Changes[2 * A_Index]
		return Functions
	}
	Data(Version, List, Functions := "") => Map("schema_version", Version, "decimal_comma_languages", List, "functions", Functions)
	Unnamed := Named()
	Unnamed.Delete("tan")
	for Row in [["fr", Missing], [Data(2, ["fr"]), Missing], [Map("decimal_comma_languages", ["fr"]), Missing], [Map("schema_version", 1), Missing],
			[Data(1, "fr"), Missing], [Data(1, [5]), Code], [Data(1, [""]), Code], [Data(1, ["fr"]), "ValueError: typed_sum: functions is missing"],
			[Data(1, ["fr"], Unnamed), "ValueError: typed_sum: the function tan has no name"],
			[Data(1, ["fr"], Named("sum", Map())), "ValueError: typed_sum: functions holds one this driver does not know"],
			[Data(1, ["fr"], Named("max", Map("en", ["min"]))), "ValueError: typed_sum: min names two functions"]]
		AssertExact(Row[2], _EXP_Answer(TypedSum_NewData.Bind(Row[1])), "row " . A_Index)
	Read := TypedSum_NewData(Data(1, ["fr", "de"], Named("sqrt", Map("fr", ["Racine"]))))
	AssertTrue(Read.Languages.Count == 2 && Read.Languages["fr"] == true && Read.Languages["de"] == true)
	AssertExact("sqrt", Read.Names["racine"], "a name is read in any case")
}
Test("(typed-sum-edges) what is no text, no choice or no list is refused", _TSE_Refused)

_TSE_ReadOnce() {
	global _TypedSumData
	Saved := _TypedSumData, Mine := { Languages: Map(), Names: Map() }
	try {
		_TypedSumData := Mine
		AssertTrue(TypedSum_Data() == Mine, "the list already read is the one used")
	} finally _TypedSumData := Saved
}
Test("(typed-sum-edges) the languages are read once", _TSE_ReadOnce)

_TSE_Typing() {
	Check(Screen) {
		global HSE_Buffer, HSE_StartIsWordBoundary
		Said := []
		Of(Text, Known) => (HSE_Buffer := Text, HSE_StartIsWordBoundary := Known, TypedSum_Spec("="))
		_HUI_With([[LoggerDebug, (Tag, Text, Values*) => Said.Push(Tag . ": " . Format(Text, Values*))]], Body)
		Body() {
			AssertExact("", Of("1+1=", false), "a sum that may be the end of a longer number")
			AssertExact("", Of("a=", true), "no sum")
			AssertEqual(0, Said.Length)
			Spec := Of("12+30=", true)
			AssertExact("=42", Spec.Replacement)
			AssertExact("", Spec.Section)
			AssertExact("HSE: A typed sum gets its result (2 characters).", _HUI_Join(Said), "its length is logged, never its text")
		}
	}
	_TypedSumWith(Check)
}
Test("(typed-sum-edges) what is typed after « = » and logged", _TSE_Typing)

_TSE_NotAsked() {
	Check(Screen) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly
		HSE_Buffer := "1+1=", HSE_StartIsWordBoundary := true
		AssertTrue(IsObject(TypedSum_Spec("=")), "control: « = » after a sum")
		AssertExact("", TypedSum_Spec("x"), "another key")
		HSE_PersonalOnly := true
		AssertExact("", TypedSum_Spec("="), "where only the user's own hotstrings run")
		HSE_PersonalOnly := false
		HSE_AnswerModePublish(ConfigLeaf.TYPED_SUMS, "")
		Of(Answer) => _HUI_With([[ManifestDefaultFor, (Path) => Answer]], () => HSE_AnswerModeCurrent(ConfigLeaf.TYPED_SUMS))
		AssertExact("write off", Of("write") . " " . Of("off"), "before the settings are read, the manifest's choice")
	}
	_TypedSumWith(Check)
}
Test("(typed-sum-edges) a key, an application or a setting that asks for none", _TSE_NotAsked)

_TSE_Pieces() {
	global _TypedSumData
	AssertTrue(_TypedSum_Spaces() == _TypedSum_Spaces(), "the set of spaces is made once, not for each character")
	AssertExact("", _TypedSumParser([]).Kind(), "nothing stands after the last token")
	AssertExact("ValueError: typed_sum: unexpected exponent form inf", _EXP_Answer(() => _TypedSum_Plain(1e308 * 10)))
	Saved := [_TypedSumData, A_FileEncoding]
	try {
		_TypedSumData := ""
		FileEncoding("UTF-16")
		AssertTrue(TypedSum_Data().Languages.Has("fr"), "the list is read as UTF-8 whatever the default is")
	} finally _TypedSumData := Saved[1], FileEncoding(Saved[2])
}
Test("(typed-sum-edges) what each piece answers alone", _TSE_Pieces)
