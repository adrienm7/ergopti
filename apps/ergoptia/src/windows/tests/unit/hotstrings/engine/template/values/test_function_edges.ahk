; tests/unit/hotstrings/engine/template/values/test_function_edges.ahk

; ==============================================================================
; MODULE: Template Functions on Empty Texts
; DESCRIPTION:
; What each function makes of an empty text, and the faults a function that
; nobody wrote, or that two files write, must raise when the driver starts.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Empty texts =======
; ==============================
; ==============================

; A function applied alone, as « text » or « text !refusal ».
_TFE_Applied(Name, Value, Fields := 0) {
	Filter := { name: Name, n: 1, text: "x", first: "a", second: "b", language: "", mark: "", decimals: "" }
	if IsObject(Fields)
		for Field, Content in Fields.OwnProps()
			Filter.%Field% := Content
	Reason := "left over"
	Answer := HsTplFilterApply(HsTplSharedRegistry(), Filter, Value, { lang: "en", mark: "" }, &Reason)
	return Answer . (Reason == "" ? "" : " !" . Reason)
}

_TFE_Empty() {
	Never := HsTplRegexCompile("z", 5)
	for Name in ["upper", "lower", "title", "capitalize", "trim", "squash", "line", "lines", "word", "urlencode", "urldecode", "slug", "reverse", "digits", "replace", "between", "truncate", "prefix", "suffix", "swap_case", "snake", "camel"]
		AssertExact("", _TFE_Applied(Name, ""), "{…|" . Name . "} of nothing")
	AssertExact("0", _TFE_Applied("length", ""))
	AssertExact("x", _TFE_Applied("pad", ""), "a number of no digit is filled")
	AssertExact("", _TFE_Applied("regex", "abc", { program: Never }), "a pattern found nowhere")
	AssertExact(" !regex_too_complex", _TFE_Applied("regex", HsTplRepeat("a", 40), { program: HsTplRegexCompile("(a*)*b", 5) }))
	AssertExact("ab", HsTplFilterApply(HsTplSharedRegistry(), { name: "lower" }, "AB", { lang: "en", mark: "" }), "the reason may be left unasked")
}
Test("template functions: nothing in, nothing out (template-function-edges)", _TFE_Empty)

_TFE_Texts() {
	for Row in [["title", "aB-cD eF", 0, "Ab-Cd Ef"], ["title", "-a", 0, "-A"], ["title", "a`vb`fc`rd", 0, "A`vB`fC`rD"], ["capitalize", "a", 0, "A"], ["capitalize", "éCOLE x", 0, "ÉCOLE x"], ["word", "a`tb`nc`rd`fe`vf", { n: 6 }, "f"], ["word", "a b", { n: 3 }, ""], ["word", " aa bb", { n: 1 }, "aa"], ["word", "aa bb", { n: 2 }, "bb"],
		["lines", "a`nb`nc", { n: 1 }, "a"], ["lines", "a`nb`nc", { n: 2 }, "a`nb"], ["lines", "a`nb`nc", { n: 3 }, "a`nb`nc"], ["line", "a`nb", { n: 1 }, "a"], ["line", "a`nb", { n: 2 }, "b"], ["line", "a`nb", { n: 3 }, ""], ["first_line", "a", 0, "a"], ["first_line", "", 0, ""],
		["between", "a1b2b", 0, "1"], ["between", "xa1", 0, "1"], ["between", "A1B", 0, ""], ["between", "a1B2b", 0, "1B2"], ["between", "1b", { first: "" }, "1"], ["between", "a1", { second: "" }, "1"], ["between", "aab", 0, "a"], ["between", "ab", 0, ""], ["between", "<<1>>", { first: "<<", second: ">>" }, "1"],
		["truncate", "ab", { n: 1 }, "a"], ["truncate", "ab", { n: 2 }, "ab"], ["truncate", "ab", { n: 3 }, "ab"], ["pad", "ab", { n: 2 }, "ab"], ["pad", "ab", { n: 3 }, "xab"], ["pad", "ab", { n: 1 }, "ab"], ["prefix", "a", 0, "xa"], ["suffix", "a", 0, "ax"], ["reverse", "abc", 0, "cba"],
		["digits", "a1b22", 0, "122"], ["digits", "/09:", 0, "09"], ["slug", "É_a  b!", 0, "e-a-b"], ["urldecode", "%c3%a9%C3%A9", 0, "éé"], ["urldecode", "%25", 0, "%"], ["urldecode", "a%2", 0, "a%2"], ["urldecode", "%", 0, "%"], ["urldecode", "%7G%/0", 0, "%7G%/0"], ["urlencode", "a b", 0, "a%20b"], ["urlencode", "/0:@AZ[``az{", 0, "%2F0%3A%40AZ%5B%60az%7B"], ["urlencode", ",-./^_``}~" . Chr(127), 0, "%2C-.%2F%5E_%60%7D~%7F"]]
		AssertExact(Row[4], _TFE_Applied(Row[1], Row[2], Row[3]), "{…|" . Row[1] . "} of « " . Row[2] . " »")
}
Test("template functions: each function on a short text (template-function-edges)", _TFE_Texts)





; ========================================
; ========================================
; ======= 2/ Faults of the program =======
; ========================================
; ========================================

_TFE_Faults() {
	AssertExact("ValueError: template filter without implementation: nope", _TRF_Raised(() => _TFE_Applied("nope", "a")))
	Twice := _HUI_With([[HsTplLineFilters, () => Map("snake", 1)]], () => _TRF_Raised(_HsTplFilterFamilies))
	AssertExact("ValueError: template filter implemented twice: snake", Twice, "two files write one function")
	All := _HsTplFilterFamilies()
	for Name in ["snake", "sort_lines", "base64", "french_typography", "number", "number_words"]
		AssertTrue(All.Has(Name) && HasMethod(All[Name]), "the function " . Name)
	for Filter in HsTplSharedRegistry().Data["filters"]
		if !InStr(" default or_raw hide store paste open first_line regex ", " " . Filter["id"] . " ")
			AssertExact("nothing raised", _TRF_Raised(_TFE_Applied.Bind(Filter["id"], "12", { text: Filter["id"] == "quote" ? "double" : "x" })), "{…|" . Filter["id"] . "} is written")
}
Test("template functions: a function missing or written twice is a fault (template-function-edges)", _TFE_Faults)
