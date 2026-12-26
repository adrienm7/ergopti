; tests/unit/hotstrings/engine/template/test_filter_limits.ahk

; ==============================================================================
; MODULE: Hotstring Template Functions at their Limits
; DESCRIPTION:
; What {clipboard|function} types for the texts the shared corpus leaves out:
; the first and last character of each range, the emoji, the empty text, and
; what is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================
; ======================
; ======= 1/ Bed =======
; ======================
; ======================

; What « {clipboard|Functions} » types when Value was copied, or « refused:reason ».
_TFL_Typed(Functions, Value, Lang := "en") {
	Registry := HsTplSharedRegistry()
	Compiled := HsTplCompile(Registry, "{clipboard|" . Functions . "}", "windows")
	if !Compiled["ok"]
		return "malformed:" . Compiled["reason"]
	Env := { Os: "windows", Now: Map(), Timestamp: 0, Lang: Lang,
		Provider: HsTplValuesProvider(Map(HsTplProviderKey("clipboard"), Map("value", Value))) }
	Result := HsTplRender(Registry, Compiled, Env)
	if !Result["ok"]
		return "refused:" . Result["reason"]
	return Result["ops"].Length ? Result["ops"][1]["text"] : ""
}

; Checks « functions, copied text, typed text » triples.
_TFL_AssertAll(Triples, Lang := "en") {
	loop Triples.Length // 3 {
		At := A_Index * 3 - 2
		Got := _TFL_Typed(Triples[At], Triples[At + 1], Lang)
		AssertTrue(Got == Triples[At + 2], "{clipboard|" . Triples[At] . "} of « " . Triples[At + 1]
			. " » gives « " . Got . " » instead of « " . Triples[At + 2] . " »")
	}
}





; =============================
; =============================
; ======= 2/ Characters =======
; =============================
; =============================

_TFL_Emoji() {
	Lone := Chr(0xD83D)
	Lowest := Chr(0x10000), Highest := Chr(0x10FFFF)
	_TFL_AssertAll(["length", "a😀b", "3", "length", Lowest . Highest, "2", "length", "😀😀", "2",
		"length", Lone . "a", "2", "length", "a" . Lone, "2", "length", Chr(0xE000) . Chr(0xD7FF), "2",
		"reverse", "a😀b", "b😀a", "reverse", Lowest . "x" . Highest, Highest . "x" . Lowest,
		"truncate:2", "a😀b", "a😀", "truncate:3", "a😀b", "a😀b", "truncate:4", "a😀b", "a😀b",
		"pad:4,0", "a😀b", "0a😀b", "pad:3,0", "a😀b", "a😀b", "pad:5,a", "xyz", "aaxyz", "pad:5,ab", "xyz", "malformed:bad_argument",
		"capitalize", "élan VITAL", "Élan VITAL", "title", "jean-pierre DE la tour", "Jean-Pierre De La Tour",
		"title", "a`tb`nc", "A`tB`nC"])
}
Test("template functions: an emoji is one character (template-filter-limits)", _TFL_Emoji)

_TFL_WebAddresses() {
	_TFL_AssertAll(["urlencode", "09AZaz-._~", "09AZaz-._~", "urlencode", "/:@[``{", "%2F%3A%40%5B%60%7B",
		"urlencode", " é€", "%20%C3%A9%E2%82%AC", "urldecode", "%41%7a%C3%A9", "Azé", "urldecode", "%4", "%4",
		"urldecode", "100%", "100%", "urldecode", "%GG%4G%G4", "%GG%4G%G4", "urldecode", "%2f%2F", "//",
		"urldecode", "a%20b%", "a b%", "urldecode", "%30%39%61%66", "09af", "urldecode", "%/0%:0%@0%g0", "%/0%:0%@0%g0",
		"slug", "--Été à Paris!--", "ete-a-paris", "slug", "a", "a", "slug", "A  B", "a-b"])
}
Test("template functions: web addresses, each end of the safe letters (template-filter-limits)", _TFL_WebAddresses)

_TFL_Pieces() {
	_TFL_AssertAll(["line:2", "a`r`nb`rc", "b", "line:3", "a`r`nb`rc", "c", "line:4|default:none", "a`r`nb`rc", "none",
		"lines:2", "a`nb`nc", "a`nb", "lines:9", "a`nb", "a`nb", "first_line", "a`nb", "a", "word:1", "  one two", "one",
		"word:2", "one two", "two", "word:3|default:none", "one two", "none", "between:(,)", "f(x)(y)", "x",
		"between:(,)", "f(x", "x", "between:(,)|default:none", "f x)", "none", "between:,)", "a)b", "a",
		"between:(,", "a(b", "b", "digits", "+33 6-12", "33612", "replace:a,b", "aAa", "bAb", "replace:a,", "banana", "bnn",
		"squash", "a `t`r`nb", "a b", "trim", " `t`r`na b`f`v", "a b", "prefix:x", "a", "xa", "suffix:x", "a", "ax"])
}
Test("template functions: lines, words and pieces of a text (template-filter-limits)", _TFL_Pieces)

_TFL_LetterCases() {
	_TFL_AssertAll(["camel", "HTTPServer name", "httpServerName", "pascal", "http server", "HttpServer",
		"pascal", "x", "X", "snake", "HTTPServer", "http_server", "snake", "aB", "a_b", "snake", "AB", "ab", "kebab", "Un Été", "un-ete",
		"constant", "myValue", "MY_VALUE", "snake", "A1B2", "a1_b2", "swap_case", "Aé1", "aÉ1", "sentence", "FIN. ok ? 3 a", "Fin. Ok ? 3 a",
		"sentence", "a.b c", "A.b c", "sentence", "a`nb", "A`nB", "unaccent", "Œuvre ŒUVRE à Œ", "Oeuvre OEUVRE a OE"])
}
Test("template functions: names and sentences (template-filter-limits)", _TFL_LetterCases)





; ==================================
; ==================================
; ======= 3/ Lines and codes =======
; ==================================
; ==================================

_TFL_Lines() {
	_TFL_AssertAll(["sort_lines", "b`na`n", "a`nb`n", "sort_lines:desc", "a`nc`nb", "c`nb`na", "sort_lines", "b`né`nz`na", "a`nb`né`nz",
		"sort_lines", Chr(0xFF21) . "`n😀", Chr(0xFF21) . "`n😀", "sort_lines", "😀`n" . Chr(0xFF21), Chr(0xFF21) . "`n😀",
		"sort_lines", "a`nA`na", "A`na`na", "sort_lines", Chr(0xE000) . "`n" . Chr(0xD7FF), Chr(0xD7FF) . "`n" . Chr(0xE000),
		"unique_lines", "a`nb`na`n", "a`nb`n", "unique_lines", "a`nA", "a`nA", "number_lines", "a`n`nb", "1. a`n`n2. b",
		"number_lines:5", "a`nb", "5. a`n6. b", "bullet_lines", "a`n `nb`n", "- a`n `n- b`n", "bullet_lines:*", "a", "* a",
		"quote_lines", "a`n`nb", "> a`n>`n> b", "join_lines:+", "a`n`nb`n", "a+b", "count_lines", "a`nb`n", "2",
		"count_lines", "a", "1", "count_words", " one  two`nthree ", "3", "count_words", " `n ", "0"])
}
Test("template functions: sorting, numbering and counting lines (template-filter-limits)", _TFL_Lines)

_TFL_Codes() {
	_TFL_AssertAll(["base64", "é", "w6k=", "base64_decode", "w6k=", "é", "base64_decode", "w6k", "é", "base64_decode", "w 6`nk=", "é",
		"base64_decode", "YWI_", "ab?", "base64_decode", "YT4-", "a>>", "base64_decode", "YT4+", "a>>", "base64_decode", "w6k==", "refused:bad_base64",
		"base64_decode", "w6l=", "refused:bad_base64", "base64_decode", "a", "refused:bad_base64", "base64_decode", "YWJj=", "refused:bad_base64",
		"base64_decode", "/w==", "refused:bad_base64", "base64_decode", "w6*=", "refused:bad_base64", "base64_decode|default:none", "`n", "none",
		"json_escape", 'a"b\c' . "`b`f`n`r`t" . Chr(1) . Chr(31) . " ", 'a\"b\\c\b\f\n\r\t\u0001\u001f '])
}
Test("template functions: Base64 and JSON, and what is no Base64 (template-filter-limits)", _TFL_Codes)

_TFL_Html() {
	_TFL_AssertAll(["strip_html", "<p>a</p><p>b</p>", "a`n`nb", "strip_html", "a<br>b<BR/>c", "a`nb`nc", "strip_html", "a<br><br>b", "a`n`nb",
		"strip_html", "<div>a</div><div>b</div>", "a`nb", "strip_html", "<td>a</td><td>b</td>", "a`tb", "strip_html", "a &amp; b &#233; &#xE9; &#160;c", "a & b é é  c",
		"strip_html", "&nope; &#0; &#x110000; &#xD800; &#xDFFF; &#x10FFFF;", "&nope; &#0; &#x110000; &#xD800; &#xDFFF; " . Chr(0x10FFFF),
		"strip_html", 'x<a title="a>b">y</a>', "xy", "strip_html", "x<a title='a>b'>y", "xy", "strip_html", "1 < 2 <3", "1 < 2 <3",
		"strip_html", "a<!-- <p> > -->b", "ab", "strip_html", "a<!-- open", "a", "strip_html", "a<b open", "a<b open",
		"strip_html", "a<script>x</script >b<STYLE x>y</style>c", "abc", "strip_html", "a<script>never closed", "a",
		"strip_html", "<header>h</header><head>x</head>", "h", "strip_html", "a" . Chr(1) . Chr(3) . "b", "ab"])
}
Test("template functions: the text of a web page (template-filter-limits)", _TFL_Html)





; ====================================
; ====================================
; ======= 4/ Numbers and marks =======
; ====================================
; ====================================

_TFL_Numbers() {
	Nbsp := Chr(0xA0), Narrow := Chr(0x202F), Thin := Chr(0x2009)
	_TFL_AssertAll(["number:en", "1 234 567", "1,234,567", "number:en", "1" . Nbsp . "234", "1,234", "number:en", "1" . Narrow . "234", "1,234",
		"number:en", "1" . Thin . "234", "1,234", "number:en", "1'234'567", "1,234,567", "number:en", "1’234", "1,234", "number:en", "-0", "0",
		"number:en", "−5", "-5", "number:en", "+5", "5", "number:en", "- 5", "-5", "number:en", "007.50", "7.50", "number:en", ".5", "0.5",
		"number:en", "5.", "refused:bad_number", "number:en", "", "refused:empty_value", "number:en", "1,234", "refused:ambiguous_number",
		"number:en", "0,234", "0.234", "number:en", "1234,567", "1,234.567", "number:en", "12,34", "12.34", "number:en", "1,234,567", "1,234,567",
		"number:en", "1.234,5", "1,234.5", "number:en", "1.234.5", "refused:bad_number", "number:en", "12 34", "refused:bad_number",
		"number:en", "1 2345", "refused:bad_number", "number:en", "1234 567", "refused:bad_number", "number:en", "12 34 567", "1,234,567",
		"number:en", "1 23 4567", "refused:bad_number", "number:en", "1a", "refused:bad_number", "number:en", ".", "refused:bad_number",
		"number:en", "1 234.567.8", "refused:bad_number", "number:en,2", "0.005", "0.01", "number:en,2", "0.004", "0.00", "number:en,2", "2.005", "refused:ambiguous_number", "number:en,0", "9.5", "10",
		"number:en,1", "0.04", "0.0", "number:en,1", "-0.04", "0.0", "number:en,2", "199.9999", "200.00", "number:en,3", "1.5", "1.500"])
}
Test("template functions: a number is read as written, or refused (template-filter-limits)", _TFL_Numbers)

_TFL_FrenchMarks() {
	Narrow := Chr(0x202F), Nbsp := Chr(0xA0)
	Spaces := HsTplSharedRegistry().Data["french_spaces"]
	High := Spaces["high"], Colon := Spaces["colon"], Inner := Spaces["quotes"], Units := Spaces["units"]
	_TFL_AssertAll(["french_typography", "Oui!", "Oui" . High . "!", "french_typography", "Oui !", "Oui" . High . "!", "french_typography", "a:b", "a:b",
		"french_typography", "Note: x", "Note" . Colon . ": x", "french_typography", "Quoi?!", "Quoi" . High . "?!", "french_typography", "!", "!",
		"french_typography", "(!)", "(!)", "french_typography", "a`n!", "a`n!", "french_typography", "x`t!", "x`t!", "french_typography", "a;", "a" . High . ";",
		"french_typography", 'un "mot" ici', "un «" . Inner . "mot" . Inner . "» ici", "french_typography", 'un "mot', 'un "mot',
		"french_typography", 'a "b`nc" d', 'a "b`nc" d', "french_typography", "« a »", "«" . Inner . "a" . Inner . "»", "french_typography", "l'eau 'x'", "l’eau 'x'",
		"french_typography", 'l"a"', "l«" . Inner . "a" . Inner . "»", "french_typography", "10 %", "10" . Units . "%", "french_typography", "a %", "a %",
		"french_typography", "5 €", "5" . Units . "€", "french_typography", "fin...", "fin…", "french_typography", 'l' . "'" . '"a"', "l’«" . Inner . "a" . Inner . "»"])
}
Test("template functions: French spaces, quotes and apostrophes (template-filter-limits)", _TFL_FrenchMarks)
