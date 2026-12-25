; tests/unit/hotstrings/engine/template/functions/test_letter_case.ahk

; ==============================================================================
; MODULE: Template Functions That Change Letters
; DESCRIPTION:
; Accents removed, names written in the programming cases, sentences and swapped
; case: short texts, then random ones with the answers of the shared Lua engine.
; The helpers of the sibling tests are here too.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A function applied alone, as « text » or « text !refusal ».
_TFS_Applied(Name, Value, Fields := 0) {
	Filter := { name: Name, n: 1, text: "", language: "", mark: "", decimals: "" }
	Context := { lang: "en", mark: "" }
	if IsObject(Fields) {
		for Field, Content in Fields.OwnProps() {
			if (Field = "lang")
				Context.lang := Content
			else if (Field = "contextMark")
				Context.mark := Content
			else
				Filter.%Field% := Content
		}
	}
	Reason := "left over"
	Answer := HsTplFilterApply(HsTplSharedRegistry(), Filter, Value, Context, &Reason)
	return Answer . (Reason == "" ? "" : " !" . Reason)
}

; Checks « text, answer » rows of a function.
_TFS_All(Name, Fields, Rows) {
	for Row in Rows
		AssertExact(Row[2], _TFS_Applied(Name, Row[1], Fields), "{…|" . Name . "} of « " . Row[1] . " », row " . A_Index)
}

; Checks the rows of a file: function, text, settings, then the answer and the refusal of the shared Lua engine.
_TFS_SameAsLua(File, Count) {
	Rows := JsonParse(FileRead(A_ScriptDir . "\fixtures\hotstrings\template\" . File . ".json", "UTF-8"))
	AssertExact(Count, Rows.Length, "the rows of the file")
	for Row in Rows {
		Fields := {}
		for Field, Content in Row[3]
			Fields.%Field% := Content
		AssertExact(Row[4] . (Row[5] == "" ? "" : " !" . Row[5]), _TFS_Applied(Row[1], Row[2], Fields), "row " . A_Index . ", {…|" . Row[1] . "} of « " . Row[2] . " »")
	}
}





; ==========================
; ==========================
; ======= 2/ Accents =======
; ==========================
; ==========================

_TFC_Accents() {
	_TFS_All("unaccent", 0, [["", ""], ["Œ", "OE"], ["Œu", "Oeu"], ["ŒU", "OEU"], ["Œ1", "OE1"], ["aŒ", "aOE"], ["Æb", "Aeb"], ["ÆB", "AEB"], ["Þo", "Tho"],
		["É", "E"], ["é", "e"], ["éa", "ea"], ["ß", "ss"], ["Ω", "Ω"], ["好😀", "好😀"], ["a" . Chr(0x2FF) . "b", "a" . Chr(0x2FF) . "b"], ["a" . Chr(0x300) . "b", "ab"],
		["a" . Chr(0x301) . "b", "ab"], ["a" . Chr(0x36F) . "b", "ab"], ["aͰb", "aͰb"], ["e" . Chr(0x301) . "t", "et"], [Chr(0x301), ""]])
	Fold := Map("e", "é")
	Registry := { Data: Map("slug_fold", Fold), Fold: "" }
	AssertExact("e", HsTplUnaccent(Registry, "é"))
	Fold["e"] := "x"
	AssertExact("ex", HsTplUnaccent(Registry, "éx"), "the table of accents is built once")
}
Test("template functions: accents removed (template-letter-case)", _TFC_Accents)





; ==================================
; ==================================
; ======= 3/ Words of a name =======
; ==================================
; ==================================

_TFC_Words() {
	_TFS_All("snake", 0, [["", ""], ["HTTPServer fooBar", "http_server_foo_bar"], ["-a--b-", "a_b"], ["É", "e"], ["mot", "mot"], ["a", "a"], ["A", "a"], ["AB", "ab"],
		["aB", "a_b"], ["AbC", "ab_c"], ["ABc", "a_bc"], ["ABcD", "a_bc_d"], ["A1B", "a1_b"], ["1A", "1_a"], ["a1", "a1"], ["HTTP", "http"], [" a", "a"], [" ", ""],
		["a ", "a"], ["A b", "a_b"], ["ÉcoleÉté", "ecole_ete"], ["élan vital", "elan_vital"], ["aЯb", "a_яb"], ["straße", "strasse"]])
	_TFS_All("kebab", 0, [["", ""], ["HTTPServer fooBar", "http-server-foo-bar"], ["-a--b-", "a-b"], ["É", "e"], ["mot", "mot"], ["a!b", "a-b"], ["a/b", "a-b"],
		["a0b", "a0b"], ["a9b", "a9b"], ["a:b", "a-b"], ["a@b", "a-b"], ["aAb", "a-ab"], ["aZb", "a-zb"], ["a[b", "a-b"], ["a``b", "a-b"], ["aab", "aab"], ["azb", "azb"],
		["a{b", "a-b"], ["a©b", "a-b"], ["aªb", "aªb"], ["a«b", "a-b"], ["a´b", "a-b"], ["a¶b", "a-b"], ["a·b", "a-b"], ["a" . Chr(0xB9) . "b", "a-b"], ["aºb", "aºb"],
		["a»b", "a-b"], ["a¿b", "a-b"], ["a×b", "a-b"], ["a÷b", "a-b"], ["a" . Chr(0x1FFF) . "b", "a" . Chr(0x1FFF) . "b"], ["a" . Chr(0x2000) . "b", "a-b"],
		["a" . Chr(0x206F) . "b", "a-b"], ["a" . Chr(0x2070) . "b", "a" . Chr(0x2070) . "b"], ["a⿿b", "a⿿b"], ["a" . Chr(0x3000) . "b", "a-b"], ["a〄b", "a-b"],
		["a" . Chr(0x3005) . "b", "a" . Chr(0x3005) . "b"], ["a〇b", "a〇b"], ["a〈b", "a-b"], ["a〠b", "a-b"], ["a〡b", "a〡b"],
		["a" . Chr(0xFEFE) . "b", "a" . Chr(0xFEFE) . "b"], ["a" . Chr(0xFEFF) . "b", "a-b"], ["a" . Chr(0xFF00) . "b", "a" . Chr(0xFF00) . "b"]])
	_TFS_All("constant", 0, [["", ""], ["HTTPServer fooBar", "HTTP_SERVER_FOO_BAR"], ["-a--b-", "A_B"], ["É", "E"], ["mot", "MOT"], ["élan", "ELAN"]])
	_TFS_All("pascal", 0, [["", ""], ["HTTPServer fooBar", "HttpServerFooBar"], ["-a--b-", "AB"], ["É", "E"], ["mot", "Mot"], ["x", "X"], ["éA b", "EAB"]])
	_TFS_All("camel", 0, [["", ""], ["HTTPServer fooBar", "httpServerFooBar"], ["-a--b-", "aB"], ["É", "e"], ["mot", "mot"], ["xAy BZ", "xAyBz"], ["AB c", "abC"]])
}
Test("template functions: a text cut into the words of a name (template-letter-case)", _TFC_Words)





; ============================
; ============================
; ======= 4/ Sentences =======
; ============================
; ============================

_TFC_Sentences() {
	_TFS_All("sentence", 0, [["", ""], ["a", "A"], ["A", "A"], ["É", "É"], ["bONJOUR. çA VA? oui! non… si", "Bonjour. Ça va? Oui! Non… Si"], ["a.b c", "A.b c"],
		["a. b", "A. B"], ["a.`tb", "A.`tB"], ["a.`rb", "A.`rB"], ["a`nb", "A`nB"], ["a`rb", "A`rB"], ["a b", "A b"], ["-a -b", "-A -b"], [". -a b", ". -A b"],
		["1a b", "1a b"], ["a. 1b c", "A. 1b c"], ["a.1 b", "A.1 b"], ["a. b. c d", "A. B. C d"], ['"a." b', '"A." B'], ["a.) b", "A.) B"],
		["a!" . Chr(0xA0) . "b", "A!" . Chr(0xA0) . "b"], ["😀 a", "😀 A"], ["a`n`nb c", "A`n`nB c"]])
	_TFS_All("swap_case", 0, [["", ""], ["aB", "Ab"], ["éÉ1-ж好" . Chr(0x1D400), "Éé1-Ж好" . Chr(0x1D400)], ["Œœ", "œŒ"]])
}
Test("template functions: sentences and swapped case (template-letter-case)", _TFC_Sentences)





; ===============================
; ===============================
; ======= 5/ Random texts =======
; ===============================
; ===============================

_TFC_Random() {
	_TFS_SameAsLua("casing", 303)
}
Test("template functions: letters of random texts, as on macOS and Linux (template-letter-case)", _TFC_Random)
