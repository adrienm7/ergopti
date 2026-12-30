; tests/unit/core/text/toml/read_write_rules/test_scalar_boundaries.ahk

; ==============================================================================
; MODULE: TOML Lexical And Scalar Boundary Tests
; DESCRIPTION:
; The shared scanners decide where a key ends, where a comment starts, which
; bracket closes an array and which type a bare literal has. Each case states
; the text and the exact answer, on both sides of the rule it exercises.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TLSB_AssignmentDelimiter() {
	_TLSB_Rows(_TOML_AssignmentDelimiter, [
		["i:3", "a = 1"], ["i:1", "= 1"], ["i:3", "a = b = c"],
		["i:7", '"a=b" = 1'], ["i:7", "'a=b' = 1"],
		["i:9", '"a\"=b" = 1'], ["i:6", "'a\' = 1"],
		["i:8", '"' . "a'=b" . '"' . " = 1"], ["i:8", "'a" . '"' . "=b' = 1"],
		["i:5", "O'B = 1"], ["i:9", "a.'b=c' = 1"],
		["i:0", "# a = 1"], ["i:0", "a # = 1"], ["i:0", "abc"], ["i:0", ""],
		["i:0", '"a=b']])
}
Test("toml scan: the assignment separator is the first equals sign outside quotes and comments",
	_TLSB_AssignmentDelimiter)

_TLSB_LiteralStart() {
	Rows := [["i:1", "'a'", 1], ["i:0", "a'", 2], ["i:0", "a 'b", 3], ["i:1", "= 'b", 3],
		["i:1", " 'a", 2], ["i:1", "`t'a", 2], ["i:0", "]'", 2], ["i:0", ":'", 2], ["i:0", "a`t'b", 3]]
	for Boundary in ["`r", "`n", "[", "{", ",", "=", "."]
		Rows.Push(["i:1", "a" . Boundary . "'b", 3])
	_TLSB_Rows(_TOML_IsLiteralStart, Rows)
}
Test("toml scan: an apostrophe opens a literal string only at a token boundary", _TLSB_LiteralStart)

_TLSB_SplitLenient() {
	_TLSB_Rows(TOML_SplitArrayElements, [
		["[s:a|s:b]", "a, b"], ["[s:a|s:|s:b]", "a,,b"], ["[s:a]", "a,"], ["[]", ""], ["[]", "  "],
		['[s:"a,b"|s:c]', '"a,b",c'], ["[s:'a,b'|s:c]", "'a,b',c"],
		["[s:[1,2]|s:3]", "[1,2],3"], ["[s:{a=1,b=2}|s:3]", "{a=1,b=2},3"],
		['[s:"a\",b"|s:c]', '"a\",b",c'], ["[s:'a\'|s:b]", "'a\',b"],
		["[s:" . '"' . "a',b" . '"' . "|s:c]", '"' . "a',b" . '"' . ",c"], ["[s:O'a|s:b]", "O'a,b"],
		["[s:]|s:a]", "],a"], ["[s:[a}|s:b]", "[a},b"], ["[s:[a,b]", "[a,b"],
		["[s:a|s:[x.y]|s:c]", "a.[x.y].c", "."], ["[s:a,b]", "a,b", "."]])
}
Test("toml scan: a lenient split cuts only at the outer level and tolerates loose brackets", _TLSB_SplitLenient)

_TLSB_SplitStrict() {
	Unbalanced := "ValueError: Unbalanced TOML inline table member"
	Unterminated := "ValueError: Unterminated TOML inline table member"
	Empty := "ValueError: Empty TOML inline table member"
	_TLSB_Rows(TOML_SplitArrayElements, [
		["[s:a|s:b]", "a, b", ",", true], ["[]", "", ",", true], ["[]", " ", ",", true],
		["[s:[{x}]|s:b]", "[{x}],b", ",", true],
		[Unbalanced, "]", ",", true], [Unbalanced, "}", ",", true], [Unbalanced, "[a}", ",", true],
		[Unbalanced, "[{]}", ",", true],
		[Unterminated, "[a", ",", true], [Unterminated, "{a", ",", true], [Unterminated, '"a', ",", true],
		[Unterminated, '"a\"', ",", true], [Unterminated, "'a", ",", true],
		[Empty, "a,", ",", true], [Empty, "a, ", ",", true]])
}
Test("toml scan: a strict split refuses unbalanced, unterminated and trailing members", _TLSB_SplitStrict)

_TLSB_Fragment(Text, Depth, Quote, Escaped) {
	Depth := _TOML_ArrayScanFragment(Text, Depth, &Quote, &Escaped)
	return Depth . "/" . Quote . "/" . (Escaped ? 1 : 0)
}

_TLSB_FragmentState() {
	_TLSB_Rows(_TLSB_Fragment, [
		["s:2//0", "[1, [2", 0, "", false], ["s:1//0", "]", 2, "", false], ["s:-1//0", "]", 0, "", false],
		["s:0//0", '"]["', 0, "", false], ["s:0//0", "']['", 0, "", false], ["s:0//0", "{}", 0, "", false],
		['s:1/"/0', '["a', 0, "", false], ['s:0//0', ' ]" ]', 1, '"', false],
		['s:1/"/1', '["a\', 0, "", false], ['s:1/"/0', '"]', 1, '"', true],
		["s:1//0", "['a\'", 0, "", false], ["s:1/'/0", "['a" . '"' . "]", 0, "", false],
		['s:1/"/0', "[" . '"' . "it's ]", 0, "", false], ["s:1/'/0", "O'B[']", 0, "", false],
		["s:0//0", "['']", 0, "", false]])
	_TLSB_Rows(_TOML_ArrayBracketDepth, [["i:1", '[[1], "]"'], ["i:0", "[1]"], ["i:0", ""], ["i:-1", "]"]])
}
Test("toml scan: an array fragment keeps its depth, open quote and pending escape", _TLSB_FragmentState)

_TLSB_StripComment() {
	Triple := '""' . '"', Literal := "'''"
	_TLSB_Rows(TOML_StripInlineComment, [
		["s:a = 1", "a = 1 # c"], ["s:a", "  a  "], ["s:a", "a#"], ["s:", "# c"], ["s:a", " a # b # c"],
		['s:"a#b"', '"a#b" # c'], ['s:"a\"#b"', '"a\"#b" # c'], ["s:'a#b'", "'a#b' # c"],
		["s:'a\'", "'a\'#c"], ["s:O'B", "O'B # c"], ["s:a 'b", "a 'b # c"],
		["s:" . '"' . "a'#b" . '"', '"' . "a'#b" . '"' . " # c"], ["s:'a" . '"' . "#b'", "'a" . '"' . "#b' # c"],
		['s:""', '"" # c'], ['s:"a#b', ' "a#b '],
		["s:" . Triple . 'a"#b' . Triple, Triple . 'a"#b' . Triple . " # c"],
		["s:" . Literal . "a'#b" . Literal, Literal . "a'#b" . Literal . " # c"],
		["s:" . Triple . 'a\""' . '"#b' . Triple, Triple . 'a\""' . '"#b' . Triple . " # c"],
		["s:" . Triple . 'a""' . Triple, Triple . 'a""' . Triple . "#c"],
		["s:" . Triple . '""a' . Triple, Triple . '""a' . Triple . " # c"],
		["s:" . Triple . '\" # c', Triple . '\" # c'],
		["s:" . Triple . "a" . Triple . ', "#"', Triple . "a" . Triple . ', "#" # c']])
}
Test("toml scan: a comment starts at the first hash outside every string form", _TLSB_StripComment)

_TLSB_RecoveryHeader() {
	Rows := []
	for Header in ["[a]", "[[a]]", "[a.b]", '["a".b]', "['x'.y]", "[a . b]", "[ a ]", "[a-b_c]", "[a.1]",
			"[1.a]", "[1.2.3]", '["a\"b".c]', "[0b12]", "[0o9]", "[0xZZ]", "[2026-1-2]", "[1_]"]
		Rows.Push(["i:1", Header])
	for Value in ["[[a]", "[a]]", '["a"]', "['a']", "[1]", "[true]", "[[1]]", "[1.5]", "[1e3]", "[1.5e-3]",
			"[+1]", "[-1]", "[inf]", "[nan]", "[+inf]", "[-nan]", "[0x1F]", "[0xA_B]", "[0o17]", "[0b11]",
			"[1_000]", "[1_000.5]", "[1e1_0]", "[2026-01-02]", "a = 1", "[a],", "[a b]", "[]", "[a.]", "[.a]",
			"[{}]", '["a", "b"]', '["a" "b"]', "x[a]"]
		Rows.Push(["i:0", Value])
	_TLSB_Rows(TOML_ArrayRecoveryHeader, Rows)
}
Test("toml scan: inside an open array only a section-shaped non-value recovers as a header", _TLSB_RecoveryHeader)

_TLSB_LiteralKinds() {
	_TLSB_Rows(TOML_LiteralKind, [
		["s:boolean", "true"], ["s:boolean", "FALSE"], ["s:boolean", " true # c"],
		["s:number", "1"], ["s:number", "-2"], ["s:number", "1.5"], ["s:number", "1e5"], ["s:number", "2 # c"],
		["s:string", '"a"'], ["s:string", '""'], ["s:string", "'a'"], ["s:string", '"a" # c'], ["s:string", '`t"a"`t'],
		["s:array", "[1]"], ["s:array", "[]"],
		["s:unknown", ""], ["s:unknown", '"'], ["s:unknown", '"a'], ["s:unknown", 'a"'], ["s:unknown", "["],
		["s:unknown", "[1"], ["s:unknown", "1]"], ["s:unknown", "a"], ["s:unknown", "{a=1}"], ["s:unknown", "truex"]])
}
Test("toml literal kind: each source spelling names one type", _TLSB_LiteralKinds)

_TLSB_Parsed(Parser, Raw) {
	Value := "stale"
	return Parser(Raw, &Value) . " " . _TLSB_Show(Value)
}

_TLSB_NumberParsers() {
	Refused := "s:0 s:"
	_TLSB_Rows(_TLSB_Parsed.Bind(TOML_TryParseInteger), [["s:1 i:5", "5"], ["s:1 i:-5", "-5"], ["s:1 i:7", "007"],
		[Refused, "+5"], [Refused, ""], [Refused, "5.0"], [Refused, "x5"]])
	_TLSB_Rows(_TLSB_Parsed.Bind(TOML_TryParseFloat), [["s:1 f:1.5", "1.5"], ["s:1 f:1.5", "+1.5"], ["s:1 f:-1.5", "-1.5"],
		["s:1 f:100000.0", "1e5"], ["s:1 f:100000.0", "1E+5"], ["s:1 f:0.25", "2.5e-1"],
		[Refused, "1"], [Refused, "1."], [Refused, ".5"], [Refused, "1.5x"], [Refused, "x1.5"], [Refused, "1e400"]])
	_TLSB_Rows(_TLSB_Parsed.Bind(TOML_TryParseNumber), [["s:1 i:5", "5"], ["s:1 f:1.5", "1.5"], [Refused, "a"]])
}
Test("toml numbers: a refused lexeme answers false and clears the output", _TLSB_NumberParsers)

_TLSB_Coerced() {
	_TLSB_Rows(TOML_CoerceValue, [
		["s:", ""], ["i:5", "  5 "], ["i:7", "007"], ["f:1.5", "1.5"], ["s:abc", "abc"], ["s:+5", "+5"],
		["i:1", "TRUE"], ["i:0", "False"], ["bool:1", "true", true], ["bool:0", "FALSE", true],
		["s:a`tb", '"a\tb"'], ["s:a\tb", "'a\tb'"], ["s:", "''"], ["s:'", "'"], ["s:", '""'],
		['s:"a', '"a'], ['s:a"', 'a"'], ["s:'a", "'a"], ["s:a'", "a'"],
		["[]", "[]"], ["[]", "[ ]"], ["[i:1|s:a|[f:2.5]]", '[1, "a", [2.5]]'], ["[i:1]", "[true]"],
		["[bool:1|bool:0]", "[true, false]", true], ["s:[1", "[1"], ["s:1]", "1]"],
		["{a=i:1}", "{ a = true }"], ["{a=bool:1}", "{ a = true }", true],
		["ValueError: Unterminated TOML inline table", "{ a = 1"]])
}
Test("toml coercion: every literal form decodes to its native type", _TLSB_Coerced)

_TLSB_Escapes() {
	_TLSB_Rows(TOML_EscapeBasicStringContents, [
		["s:\b\t\n\f\r", Chr(8) . "`t`n" . Chr(12) . "`r"], ['s:\"\\', '"\'],
		["s:\u0001\u001f\u007f", Chr(1) . Chr(0x1F) . Chr(0x7F)],
		["s: ~" . Chr(0x80) . "é😀", " ~" . Chr(0x80) . "é😀"], ["s:", ""], ["s:5", 5],
		["ValueError: The text source contains an unpaired UTF-16 surrogate.", "a" . Chr(0xD800)]])
	AssertEqual('"a\"b"', TOML_RenderString('a"b'))
}
Test("toml strings: controls, quotes and backslashes are escaped and nothing else", _TLSB_Escapes)

_TLSB_Unescapes() {
	Refused := "ValueError: TOML string contains an unsupported Unicode scalar."
	Rows := [["s:" . Chr(8) . "`t`n" . Chr(12) . "`r", "\b\t\n\f\r"], ['s:"\', '\"\\'], ["s:\n", "\\n"],
		["s:éx", "\u00e9x"], ["s:AB", "\u0041\u0042"], ["s:Ax", "\U00000041x"], ["s:😀", "\U0001F600"],
		["s:" . Chr(0xD7FF) . Chr(0xE000), "\uD7FF\uE000"], ["s:" . Chr(0x10FFFF), "\U0010FFFF"],
		["s:u12", "\u12"], ["s:u12G4x", "\u12G4x"], ["s:U0001F60", "\U0001F60"],
		["s:q", "\q"], ["s:TN", "\T\N"], ["s:a\", "a\"], ["s:", ""], ["s:5", 5],
		[Refused, "\u0000"], [Refused, "\uD800"], [Refused, "\uDFFF"], [Refused, "\U00110000"]]
	Same := Rows.Clone()
	for Index, Row in Rows
		Same[Index] := Row.Clone()
	_TLSB_Rows(TOML_UnescapeBasicStringContents, Rows)
	_TLSB_Rows(TOML_Unescape, Same)
}
Test("toml strings: escapes decode once and non-scalar code points are refused", _TLSB_Unescapes)

_TLSB_Rendered() {
	Shared := [1], Cycle := []
	Cycle.Push(Cycle)
	_TLSB_Rows(TOML_RenderValue, [
		["s:true", TOML_Bool(5)], ["s:false", TOML_Bool("")], ["s:1", true], ["s:0", false],
		['s:"5"', "5"], ['s:""', ""], ["s:-5", -5], ["s:1.0", 1.0], ["s:1.5", 1.5], ["s:1e+300", 1e300],
		["s:[]", []], ["s:[1]", [1]], ['s:[1, "a", [true]]', [1, "a", [TOML_Bool(true)]]],
		["s:{}", Map()], ['s:{a = 1, "b.c" = "x"}', Map("a", 1, "b.c", "x")], ["s:[[1], [1]]", [Shared, Shared]],
		["ValueError: TOML collections cannot contain a reference cycle", Cycle],
		["TypeError: TOML inline table keys must be strings", Map(1, 2)],
		["ValueError: TOML serialization requires a finite Float", 1e308 * 10]])
	_TLSB_Rows(TOML_RenderKey, [["s:a-b_C9", "a-b_C9"], ['s:"a.b"', "a.b"], ['s:""', ""], ['s:"é"', "é"],
		['s:"a\"b"', 'a"b'], ['s:"a b"', "a b"],
		["ValueError: The text source contains an unpaired UTF-16 surrogate.", Chr(0xDC00)]])
}
Test("toml rendering: values and keys keep their type, and unrenderable ones are refused", _TLSB_Rendered)

_TLSB_BooleanSentinel() {
	Report := ""
	for Value in [5, -1, "x", 0, "", 0.0]
		Report .= _TLSB_Show(TOML_Bool(Value).Value) . " "
	AssertEqual("i:1 i:1 i:1 i:0 i:0 i:0 ", Report)
}
Test("toml rendering: the Boolean sentinel stores the truth of its value", _TLSB_BooleanSentinel)

_TLSB_Sorting() {
	Names := ["e", "d", "C", "b", "a", "10", "9"]
	AssertTrue(SortArray(Names) == Names, "the array is sorted in place")
	AssertEqual("[s:10|s:9|s:a|s:b|s:C|s:d|s:e]", _TLSB_Show(Names))
	AssertEqual("[s:b|s:B|s:c]", _TLSB_Show(SortArray(["c", "b", "B"])), "equal names keep their order")
	AssertEqual("[s:a|s:b]", _TLSB_Show(SortArray(["b", "a"])))
	AssertEqual("[s:a]", _TLSB_Show(SortArray(["a"])))
	AssertEqual("[]", _TLSB_Show(SortArray([])))
}
Test("toml rendering: section and key names sort in place without regard to case", _TLSB_Sorting)

_TLSB_KeyPaths() {
	_TLSB_Rows(TOML_ParseKeyPath, [
		["[s:a|s:b]", "a.b"], ["[s:a]", " a`t"], ["[s:a|s:b]", "a . b"], ["[s:a.b]", '"a.b"'], ["[s:]", '""'],
		["[s:a|s:b.c|s:d]", 'a."b.c".d'], ["[s:x.y|s:z]", "'x.y'.z"], ['[s:a"b]', '"a\"b"'],
		["[s:a`tb]", '"a`tb"'], ["[s:a`tb]", "'a`tb'"], ["[s:aq]", '"a\q"'],
		["ValueError: A TOML key path requires a segment", ""],
		["ValueError: Invalid TOML key path", "a..b"], ["ValueError: Invalid TOML key path", "a b"],
		["ValueError: Invalid TOML key path", '"a"b'], ["ValueError: Invalid TOML key path", "'a'b"],
		["ValueError: Empty TOML inline table member", "a."],
		["ValueError: Unterminated TOML inline table member", '"a']])
}
Test("toml keys: a dotted path decodes to its exact segments", _TLSB_KeyPaths)

_TLSB_StrictKeyPaths() {
	Control := "ValueError: A TOML key contains a control character"
	LiteralControl := "ValueError: A TOML literal key contains a control character"
	Escape := "ValueError: A TOML key contains an invalid escape"
	Unicode := "ValueError: A TOML key contains an invalid Unicode escape"
	Path := "ValueError: Invalid TOML key path"
	_TLSB_Rows(TOML_ParseKeyPath, [
		["[s:é|s:a]", '"\u00e9".a', true], ["[s:Aq]", '"\u0041q"', true], ["[s:a😀]", '"a\U0001F600"', true],
		["[s:\u12]", '"\\u12"', true], ['[s:' . Chr(8) . "`t`n" . Chr(12) . '`r"\]', '"\b\t\n\f\r\"\\"', true],
		["[s: |s:a]", '" ".a', true], ["[s: |s:a]", "' '.a", true],
		[Escape, '"a\q"', true], [Escape, '"\u0041\q"', true], [Escape, '"\U00000041\q"', true],
		[Unicode, '"\u12"', true], [Unicode, '"\u12G4"', true], [Unicode, '"\U0001F60"', true],
		[Control, '"a`tb"', true], [Control, '"' . Chr(0x1F) . '"', true], [Control, '"a' . Chr(0x7F) . '"', true],
		[LiteralControl, "'a`tb'", true], [LiteralControl, "'" . Chr(0x7F) . "'", true],
		[Path, "a`n", true], [Path, '"a"`n', true], [Path, "'a'`n", true]])
}
Test("toml keys: a document key refuses controls and invalid escapes", _TLSB_StrictKeyPaths)

_TLSB_DecodedKeys() {
	Invalid := "ValueError: Invalid TOML inline table key"
	_TLSB_Rows(TOML_DecodeKey, [["s:a`tb", '"a\tb"'], ["s:a\t", "'a\t'"], ["s:a b", "a b"], ["s:", '""'], ["s:", "''"],
		['s:"a"b"', '"a"b"'], ["s:'a'b'", "'a'b'"], ["s:a-b_9", "a-b_9", true], ["s:a.b", '"a.b"', true],
		[Invalid, "a.b", true], [Invalid, "", true]])
}
Test("toml keys: one key token decodes by its own quoting", _TLSB_DecodedKeys)

_TLSB_InlineTables() {
	Closed := "ValueError: TOML inline table key extends a closed value"
	Duplicate := "ValueError: Duplicate TOML inline table key"
	Pair := "ValueError: TOML inline table members require a key and value"
	Unterminated := "ValueError: Unterminated TOML inline table"
	Raw := (Token) => Token
	_TLSB_Rows((Text) => TOML_ParseInlineTable(Text, Raw), [
		["{}", "{}"], ["{}", " { } "], ['{a=s:1|b={c=s:"x"|d=s:2}}', '{ a = 1, b.c = "x", b.d = 2 }'],
		['{a=s:"x\"y"}', '{a = "x\"y"}'], ["{A=s:1|a=s:2}", "{A = 1, a = 2}"],
		["{A={x=s:1}|a={x=s:2}}", "{A.x = 1, a.x = 2}"], ["{p={A=s:1|a=s:2}}", "{p.A = 1, p.a = 2}"],
		["{=s:1}", '{"" = 1}'], ["{a={b={c=s:1|d=s:2}}}", "{a.b.c = 1, a.b.d = 2}"],
		[Unterminated, "a}"], [Unterminated, "{a"],
		[Duplicate, "{a = 1, a = 2}"], [Duplicate, '{"x" = 1, "x" = 2}'], [Duplicate, "{a.b = 1, a.b = 2}"],
		[Duplicate, "{a.b = 1, a = 2}"], [Closed, "{a = 1, a.b = 2}"], [Closed, "{a.b = 1, a.b.c = 2}"],
		[Pair, "{a}"], [Pair, "{= 1}"], ["ValueError: Empty TOML inline table member", "{a.b = }"], [Pair, "{a.b = 1 = 2}"],
		["ValueError: Empty TOML inline table member", '{a = "x", }']])
	; A decoded inner table is closed even when it holds nothing.
	_TLSB_Rows((Text) => TOML_ParseInlineTable(Text, TOML_CoerceValue), [
		[Closed, "{a = {}, a.b = 1}"], [Closed, "{a.b = {}, a.b.c = 1}"], ["{a={b=i:1}}", "{a = {b = 1}}"]])
	Seen := []
	Splitter(Body, Separator, Strict) {
		Seen.Push(Body . " " . Separator . " " . Strict)
		return TOML_SplitArrayElements(Body, Separator, Strict)
	}
	AssertEqual("{a={b=s:1}}", _TLSB_Show(TOML_ParseInlineTable("{a.b = 1}", Raw, Splitter)))
	AssertEqual("[s:a.b = 1 , 1|s:a.b = 1 = 1]", _TLSB_Show(Seen), "a supplied lexer cuts members and pairs, strictly")
}
Test("toml inline tables: dotted parents extend, closed values and duplicates refuse", _TLSB_InlineTables)
