; tests/unit/core/text/toml/read_write_rules/test_document_reader_rules.ahk

; ==============================================================================
; MODULE: Semantic TOML Document Reader Rules
; DESCRIPTION:
; The strict reader decides which table each assignment belongs to, refuses
; every second owner of one name, and hands out exact source spans. Each case
; states the source and the document, the span or the refusal it must give.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

; Runs Callback against empty parse-owner and repeat records, then puts the
; session's own records back.
_TDRC_WithFreshOwners(Callback) {
	global _TOML_DocumentParseOwners, _TOML_ParseRepeatSources, _TOML_ParseRepeatOwners
	Owners := _TOML_DocumentParseOwners, Sources := _TOML_ParseRepeatSources, Repeats := _TOML_ParseRepeatOwners
	_TOML_DocumentParseOwners := Map()
	_TOML_ParseRepeatSources := Map("document", Map(), "flat", Map())
	_TOML_ParseRepeatOwners := Map("document", Map(), "flat", Map())
	try Callback()
	finally _TOML_DocumentParseOwners := Owners, _TOML_ParseRepeatSources := Sources, _TOML_ParseRepeatOwners := Repeats
}

_TDRC_Documents() {
	_TLSB_Rows((Text) => TOML_ParseDocument(Text), [
		["{}", ""], ["{}", "# c`n`n"], ["{x=i:1}", "x = 1"], ["{x=i:1}", Chr(0xFEFF) . "x = 1"],
		["{a={b={x=i:1}}}", "[a.b]`r`nx = 1`r`n"], ["{a={b={c=i:1|d=i:2}}}", "a.b.c = 1`na.b.d = 2"],
		["{a={b={c=i:1}|d={x=i:1}}}", "[a]`nb.c = 1`n[a.d]`nx = 1"], ["{a={b={}|x=i:1}}", "[a.b]`n[a]`nx = 1"],
		["{A=i:1|a=i:2}", "A = 1`na = 2"], ["{a={b={}}}", "[ a . b ] # c"], ["{a={b.c=i:1}}", '[a]`n"b.c" = 1'],
		["{a=[{x=i:1}|{x=i:2}]}", "[[a]]`nx = 1`n[[a]]`nx = 2"], ["{a=[{}]}", "[[a]]"],
		["{a=[{b={y=i:2}|x=i:1}]}", "[[a]]`nx = 1`n[a.b]`ny = 2"], ["{a=[{b={}}|{b={}}]}", "[[a]]`n[a.b]`n[[a]]`n[a.b]"],
		["{a=[{}|{b=[{x=i:1}|{}]}]}", "[[a]]`n[[a]]`n[[a.b]]`nx = 1`n[[a.b]]"],
		["{a={b=[{}]}}", "[[a.b]]`n[a]"], ["{t={a={b=i:1|c={}}}}", "[t]`na.b = 1`n[t.a.c]"],
		["{x=[i:1|i:2]|y=i:3}", "x = [1, # c`n2]`ny = 3"], ["{y=i:1}", "junk`ny = 1"],
		["TypeError: TOML document source must be a String", 5]])
}
Test("toml document: every header and dotted key lands in one table", _TDRC_Documents)

_TDRC_Refusals() {
	Table := "ValueError: Duplicate or closed TOML table namespace"
	Header := "ValueError: TOML header extends a closed value"
	Extends := "ValueError: TOML assignment extends a closed namespace"
	Array := "ValueError: TOML table array redefines a value"
	Malformed := "ValueError: Malformed TOML table header"
	_TLSB_Rows((Text) => TOML_ParseDocument(Text), [
		[Table, "[a]`n[a]"], [Table, "a.b = 1`n[a]"], [Table, "a = {}`n[a]"], [Table, "[[a]]`n[a]"], [Table, "a = 1`n[a]"],
		[Table, "[t]`na.b = 1`n[t.a]"], [Table, "a = {b = {}}`n[a]"],
		[Header, "a = {}`n[a.b]"], [Header, "a = 1`n[a.b]"], [Header, "a = [1]`n[a.b]"], [Header, "a = [{}]`n[a.b]"],
		[Extends, "[a.b]`n[a]`nb.c = 1"], [Extends, "a = {}`na.b = 1"], [Extends, "a = 1`na.b = 1"],
		[Extends, "[[a.b]]`n[a]`nb.c = 1"], [Extends, "a = {b = {}}`na.b.c = 1"],
		[Array, "[a]`n[[a]]"], [Array, "a = []`n[[a]]"], [Array, "a = 1`n[[a]]"],
		["ValueError: Duplicate TOML semantic assignment", "x = 1`nx = 2"],
		["ValueError: Duplicate TOML semantic assignment", "[a.b]`n[a]`nb = 1"],
		[Malformed, "[a] x"], [Malformed, "[[a] ]"], [Malformed, "[[a]] x"],
		["ValueError: Unterminated TOML document record", "[a"], ["ValueError: Unbalanced TOML document container", "[a]]"],
		["ValueError: A TOML key path requires a segment", "[]"]])
}
Test("toml document: a second owner of one name is refused", _TDRC_Refusals)

_TDRC_RecordFields() {
	Source := '# top`n[a."b.c"] # h`n`n"k" = 1 # c`nd.e = "x"`njunk`n[[r]]`r`n' . "'q' = [1,`n2]"
	Document := TOML_ParseDocument(Chr(0xFEFF) . Source, &Records, &Physical)
	Report := ""
	for Record in Records
		Report .= _TLSB_Show(Record.Path) . " " . Record.Raw . " " . _TLSB_Show(Record.Value) . " <" . Record.NativeSection
			. "> <" . Record.NativeKey . "> <" . Record.Key . ">`n"
	AssertEqual('[s:a|s:b.c|s:k] 1 i:1 <a."b.c"> <k> <k>`n'
		. '[s:a|s:b.c|s:d|s:e] "x" s:x <a."b.c"> <d.e> <e>`n'
		. "[s:r|s:q] [1,`n2] [i:1|i:2] <r> <'q'> <q>`n", Report)
	AssertTrue(Records[1].Owner == Document["a"]["b.c"], "a record names the table that holds it")
	AssertTrue(Records[2].Owner == Document["a"]["b.c"]["d"])
	AssertTrue(Records[3].Owner == Document["r"][1])
	Report := "", Joined := ""
	for Record in Physical {
		Report .= Record.Kind . " <" . Record.Section . ">" . (Record.HasOwnProp("Key") ? " " . Record.Key : "") . "`n"
		Joined .= Record.Text
	}
	AssertEqual('trivia <>`nheader <a."b.c">`ntrivia <a."b.c">`nassignment <a."b.c"> k`nassignment <a."b.c"> d.e`n'
		. 'opaque <a."b.c">`nheader <r>`n' . "assignment <r> 'q'`n", Report)
	AssertEqual(Source, Joined, "the physical spans rebuild the source without its byte order mark")
}
Test("toml document: records carry their path, owner and exact spans", _TDRC_RecordFields)

; "token|next position|separated|span start-span end"
_TDRC_Token(Text, Separator, Position := 1, StopAfterContainer := false) {
	Token := _TOML_DocumentToken(Text, &Position, Separator, &Separated, &SpanStart, &SpanEnd, StopAfterContainer)
	return Token . "|" . Position . "|" . Separated . "|" . SpanStart . "-" . SpanEnd
}

_TDRC_Tokens() {
	Newline := "ValueError: A single-line TOML string contains a newline"
	Unbalanced := "ValueError: Unbalanced TOML document container"
	Unterminated := "ValueError: Unterminated TOML document record"
	Closure := "ValueError: Invalid TOML multiline string closure"
	_TLSB_Rows(_TDRC_Token, [
		["s:a = 1|7|1|1-5", "a = 1, b", ","], ["s:b|9|0|8-8", "a = 1, b", ",", 7], ["s:a|5|1|2-2", " a ,", ","],
		["s:|2|1|0-0", ",a", ","], ["s:|1|0|0-0", "", ","], ["s:|3|0|0-0", "  ", ","],
		["s:x|5|0|4-4", "#c`nx", ","], ["s:1|6|0|1-1", "1 # c", ","], ["s:1|7|1|1-1", "1 # c`n2", "`n"],
		['s:"a,b"|7|1|1-5', '"a,b",', ","], ["s:'a,b'|7|1|1-5", "'a,b',", ","], ['s:"a\"b" x|10|1|1-8', '"a\"b" x,', ","],
		['s:" a "|6|0|1-5', '" a "', ","], ["s:[1,2] x|9|1|1-7", "[1,2] x,", ","],
		["s:a`r`nb|5|0|1-4", "a`r`nb", ","], ["s:a|4|0|1-1", "a`r`n", ","], ["s:O'B|5|1|1-3", "O'B,", ","],
		['s:""' . '"a,"b""' . '"|12|1|1-10', '""' . '"a,"b""' . '",', ","], ['s:""' . '""' . '""|7|0|1-6', '""' . '""' . '""', ","],
		['s:""' . '"a""' . '""' . '"|10|0|1-9', '""' . '"a""' . '""' . '"', ","], [Closure, '""' . '"a""' . '""' . '""', ","],
		["s:'''a`n'b'''|11|0|1-10", "'''a`n'b'''", ","], ['s:""' . '"\""' . '""|9|0|1-8', '""' . '"\""' . '""', ","],
		["s:'''\'''|8|0|1-7", "'''\'''", ","],
		["s:{a=1}|6|0|1-5", "{a=1} # c", Chr(0), 1, true], ["s:{a={b=1}}|10|0|1-9", "{a={b=1}} x", Chr(0), 1, true],
		["s:{a=1} x|10|0|3-9", "  {a=1} x", ""], ["s:x|6|0|1-1", "x # c", ""],
		[Newline, '"a`nb"', ","], [Newline, "'a`rb'", ","], [Unbalanced, "]", ","], [Unbalanced, "[a}", ","],
		[Unbalanced, "a}", ","], [Unterminated, "[a", ","], [Unterminated, '"a', ","], [Unterminated, '""' . '"a"', ","],
		[Unterminated, '"a\"', ","]])
}
Test("toml document lexer: tokens, separators and spans follow quotes, comments and containers", _TDRC_Tokens)

_TDRC_MultilineStrings() {
	Q := '""' . '"', L := "'''"
	_TLSB_Rows(_TOML_DocumentValue, [
		["s:a`nb", Q . "`na`nb" . Q], ["s:a`nb", Q . "`r`na`r`nb" . Q], ["s:`na", Q . "`n`na" . Q], ["s:", Q . Q],
		["s:a\tb", L . "`na\tb" . L], ["s:a`tb", Q . "a\tb" . Q], ["s:ab", Q . "a\`n  `n `tb" . Q],
		["s:ab", Q . "a\ `t`nb" . Q], ["s:a b", Q . "a\ b" . Q], ["s:\`nx", Q . "\\`nx" . Q], ["s:a", Q . "a\`n  " . Q],
		['s:a"', Q . 'a"' . Q], ["s:A", Q . "\u0041" . Q],
		["ValueError: A TOML multiline string ends with a backslash and blanks", Q . "a\ `t" . Q],
		["ValueError: Unterminated TOML multiline string", Q . 'a"'], ["ValueError: Unterminated TOML multiline string", L . 'a' . Q]])
}
Test("toml document: a multi-line string drops its first line break and escaped ones", _TDRC_MultilineStrings)

_TDRC_Values() {
	Member := "ValueError: Empty TOML array member"
	_TLSB_Rows(_TOML_DocumentValue, [
		["bool:1", "true"], ["bool:0", " false`r`n"], ["bool:1", "True"], ['s:a"b', '"a\"b"'], ["s:", '""'], ["s:a\n", "'a\n'"],
		["i:5", "5"], ["f:1.5", "1.5"], ["s:bare", "bare"], ["s:", ""],
		['[i:1|s:a,b|[i:2]]', '[1, "a,b", [2]]'], ["[]", "[ ]"], ["[i:1]", "[1,]"], ["[i:1]", "[1, # c`n]"], ["[]", "[# c`n]"],
		["{a=[i:1|i:2]|b=bool:1}", "{ a = [1, 2], b = true }"], ["{a={b=i:1}}", "{a.b = 1}"], ["{a=s:x`ny}", '{a = ""' . '"x`ny""' . '"}'],
		[Member, "[,1]"], [Member, "[1,,2]"], [Member, "[1,,]"], ["ValueError: Unterminated TOML array", "[1"],
		["ValueError: Empty TOML inline table member", "{a = 'x', }"], ["ValueError: Empty TOML inline table member", "{a = 'x', , b = 1}"],
		["ValueError: Empty TOML inline table member", "{, a = 'x'}"]])
}
Test("toml document: each value form decodes to its typed value", _TDRC_Values)

_TDRC_Ones(Digit, Count) {
	Text := ""
	loop Count
		Text .= Digit
	return Text
}

_TDRC_SpelledIntegers() {
	Rows := [["i:5", "+5"], ["i:0", "+0"], ["i:1000", "1_000"], ["i:-10", "-1_0"], ["i:31", "0x1F"], ["i:0", "0x0"],
		["i:65535", "0xff_ff"], ["i:15", "0o17"], ["i:5", "0b1_01"],
		["i:999999999999999999", "+999999999999999999"], ["i:1000000000000000000", "+1000000000000000000"],
		["i:1152921504606846975", "0x" . _TDRC_Ones("F", 15)], ["i:1152921504606846975", "0o" . _TDRC_Ones("7", 20)],
		["i:4611686018427387903", "0b" . _TDRC_Ones("1", 62)], ["i:9223372036854775807", "0b" . _TDRC_Ones("1", 63)],
		["i:9223372036854775807", "0o" . _TDRC_Ones("7", 21)], ["i:9223372036854775807", "0x7" . _TDRC_Ones("F", 15)]]
	; Past 64 bits a value alone stays text; the document that holds it is refused.
	for Text in ["0x" . _TDRC_Ones("F", 16), "0o1" . _TDRC_Ones("0", 21), "0b1" . _TDRC_Ones("0", 63),
			"1__0", "_1", "1_", "0x", "0x_1", "0x1_", "0o8", "0b2", "0X1F", "0xG", "+-5", "x0x1"]
		Rows.Push(["s:" . Text, Text])
	_TLSB_Rows(_TOML_DocumentValue, Rows)
	AssertEqual("", _TOML_DocumentSpelledInteger("5"), "a plain decimal belongs to the ordinary reader")
}
Test("toml document: signs, separators and radix prefixes spell integers up to the largest one", _TDRC_SpelledIntegers)

_TDRC_Members() {
	Empty := "ValueError: Empty TOML inline table member"
	_TLSB_Rows(_TOML_DocumentSplit, [
		["[s:a = 1|s:b = 2]", " a = 1 , b = 2 "], ["[s:a = 1|s:b = 'x,y']", "a = 1, b = 'x,y'"], ["[s:a = [1]|s:b = 2]", "a = [1], b = 2"],
		["[]", ""], ["[]", " `t"], ["[s:a|s:b]", "a = b", "="], ["[s:a = 1]", "a = 1 # c"],
		[Empty, "a = [1],"], [Empty, "a = [1], "], [Empty, "a = [1], , b = 2"], [Empty, ", a = 1"], [Empty, "a = 1,"]])
}
Test("toml document: inline members split strictly on both paths", _TDRC_Members)

_TDRC_SameValues() {
	Object := {}
	for Pair in [["a", "a"], ["", ""], [1, 1], [1, 1.0], [0, 0.0], [-0.0, -0.0], [TOML_Bool(1), TOML_Bool(5)],
			[[], []], [[1, ["x"]], [1, ["x"]]], [Map(), Map()], [Map("a", [1]), Map("a", [1])]]
		AssertTrue(TOML_SameValue(Pair*), "same: " . _TLSB_Show(Pair))
	for Pair in [["a", "A"], ["a", "b"], ["1", 1], [1, 2], [1, TOML_Bool(1)], [TOML_Bool(1), TOML_Bool(0)], [0.0, -0.0],
			[0, -0.0], [-0.0, 0], [[1], [2]], [[1], [1, 2]], [[1, 2], [1]], [[1, 2], [2, 1]], [[], Map()], ["", []],
			[Map("a", 1), Map("a", 2)], [Map("a", 1), Map("b", 1)], [Map("a", 1), Map("A", 1)],
			[Map("a", 1), Map("a", 1, "b", 2)], [Object, Object]]
		AssertEqual(false, TOML_SameValue(Pair*), "different: " . _TLSB_Show(Pair))
}
Test("toml document: values compare by type and content, the sign of zero included", _TDRC_SameValues)

_TDRC_Lookups() {
	Document := Map("a", Map("b", 0), "s", "x")
	Answer(Parts*) {
		Found := _TOML_DocumentLookup(Document, Parts)
		return Found["found"] . " " . Found["blocked"] . " " . (Found.Has("value") ? _TLSB_Show(Found["value"]) : "-")
	}
	_TLSB_Rows(Answer, [["s:1 0 i:0", "a", "b"], ["s:1 0 {b=i:0}", "a"], ["s:0 0 -", "a", "c"], ["s:0 0 -", "c", "d"],
		["s:0 1 -", "s", "d"], ["s:0 1 -", "a", "b", "c"]])
	AssertEqual("1 0 {a={b=i:0}|s=s:x}", Answer(), "no segment names the whole document")
}
Test("toml document: a lookup tells an absent name from one behind a scalar", _TDRC_Lookups)

_TDRC_Clone() {
	Source := Map("t", Map("u", Map("x", 1)), "l", [1])
	Copy := _TOML_DocumentCloneTables(Source)
	AssertEqual("{l=[i:1]|t={u={x=i:1}}}", _TLSB_Show(Copy))
	AssertFalse(Copy == Source || Copy["t"] == Source["t"] || Copy["t"]["u"] == Source["t"]["u"], "every table is copied")
	AssertTrue(Copy["l"] == Source["l"], "arrays are shared")
	AssertEqual("x", _TOML_DocumentCloneTables("x"))
}
Test("toml document: a model clone copies tables and shares the rest", _TDRC_Clone)

_TDRC_Parse(Text) => TOML_ParseDocument(Text)
_TDRC_Flat(Text) => _ParseTomlFileImpl("reader-rules", false, false, Text)
_TDRC_ByOwner(Text) => _TDRC_Parse(Text)
_TDRC_FlatByOwner(Text) => _TDRC_Flat(Text)

_TDRC_OwnerRecords() {
	global _TOML_DocumentParses
	Before := _TOML_DocumentParses
	Added := _TFRB_Counted(() => _TDRC_ByOwner("x = 1"))
	AssertEqual(Before + 1, _TOML_DocumentParses)
	AssertEqual("i:1 i:5", _TLSB_Show(Added["toml.document_parse"]) . " " . _TLSB_Show(Added["toml.document_chars"]))
	AssertEqual("i:0", _TLSB_Show(Added["toml.document_slow_steps"]), "a simple line needs no classification")
	AssertEqual("{}", _TLSB_Show(TOML_ParseRepeatOwnersTake("document")), "a first parse repeats nothing")
	loop 3
		_TDRC_ByOwner("y = 2")
	_TDRC_ByOwner(""), _TDRC_ByOwner("")
	AssertEqual("{_TDRC_Parse<_TDRC_ByOwner=i:6}", _TLSB_Show(TOML_DocumentParseOwnersTake()))
	AssertEqual("{}", _TLSB_Show(TOML_DocumentParseOwnersTake()), "taking the owners clears them")
	AssertEqual("{_TDRC_Parse<_TDRC_ByOwner=i:2}", _TLSB_Show(TOML_ParseRepeatOwnersTake("document")), "an empty text never repeats")
	_TDRC_ByOwner("y = 2")
	AssertEqual("{}", _TLSB_Show(TOML_ParseRepeatOwnersTake("document")), "taking the repeats forgets the texts")
	_TDRC_FlatByOwner("[y]"), _TDRC_FlatByOwner("[y]")
	AssertEqual("{}", _TLSB_Show(TOML_ParseRepeatOwnersTake("document")), "each reader has its own record")
	AssertEqual("{_TDRC_Flat<_TDRC_FlatByOwner=i:1}", _TLSB_Show(TOML_ParseRepeatOwnersTake("flat")))
}
Test("toml document: parses and repeats are counted for their caller", () => _TDRC_WithFreshOwners(_TDRC_OwnerRecords))

_TDRC_OwnerBound() {
	global _TOML_ParseRepeatOwners
	loop 33
		_TOML_DocumentParseOwnerCount("o" . A_Index)
	_TOML_DocumentParseOwnerCount("o1")
	Owners := TOML_DocumentParseOwnersTake()
	AssertEqual(32, Owners.Count, "the thirty-third owner is not recorded")
	AssertFalse(Owners.Has("o33"))
	AssertEqual(2, Owners["o1"], "a known owner still counts at the bound")
	loop 33
		_TDRC_ByOwner("x = " . A_Index)
	_TDRC_ByOwner("x = 32"), _TDRC_ByOwner("x = 33")
	AssertEqual("{_TDRC_Parse<_TDRC_ByOwner=i:1}", _TLSB_Show(TOML_ParseRepeatOwnersTake("document")), "only 32 texts are remembered")
	_TDRC_ByOwner("z = 1")
	loop 32
		_TOML_ParseRepeatOwners["document"]["o" . A_Index] := 1
	_TDRC_ByOwner("z = 1")
	AssertEqual(32, TOML_ParseRepeatOwnersTake("document").Count, "repeat owners share the bound")
}
Test("toml document: owner records stop at their bound", () => _TDRC_WithFreshOwners(_TDRC_OwnerBound))

_TDRC_SharedParse() {
	static Sequence := 0
	Sequence += 1
	Tag := "shared_rules_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Sequence
	Text(Name) => Tag . Name . " = 1"
	Document := TOML_ParseDocumentShared(Text("a"), &Records, &Physical)
	Added := _TFRB_Counted(() => AssertTrue(TOML_ParseDocumentShared(Text("a"), &Again, &Spans) == Document && Again == Records && Spans == Physical))
	AssertEqual("{toml.document_shared_hit=i:1}", _TLSB_Show(Added), "a known text is not parsed again")
	AssertFalse(TOML_ParseDocumentShared(Text("A")) == Document, "a text differing by case is another text")
	loop 3
		TOML_ParseDocumentShared(Text("n" . A_Index))
	Added := _TFRB_Counted(() => AssertFalse(TOML_ParseDocumentShared(Text("a")) == Document))
	AssertEqual(1, Added["toml.document_shared_miss"], "the fifth text drops the oldest")
	AssertFalse(Added.Has("toml.document_shared_hit"))
	for Extra in [0, 1] {
		Long := "# " . Tag
		Long .= Format("{:" . (262144 + Extra - StrLen(Long)) . "}", "")
		First := TOML_ParseDocumentShared(Long)
		AssertEqual(Extra ? 0 : 1, TOML_ParseDocumentShared(Long) == First, "a text over 262144 characters is not kept")
	}
	_TLSB_Rows(TOML_ParseDocumentShared, [["TypeError: TOML document source must be a String", 5]])
}
Test("toml document: the shared parse keeps four texts of bounded size", _TDRC_SharedParse)
