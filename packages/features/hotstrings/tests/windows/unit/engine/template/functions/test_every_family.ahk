; tests/unit/hotstrings/engine/template/functions/test_every_family.ahk

; ==============================================================================
; MODULE: Template Function Families
; DESCRIPTION:
; Each family of functions as it is first built: what every name of it writes,
; whatever another template already built before.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Families =======
; ===========================
; ===========================

; What each « name, text » pair gives with a family built for this call.
_TFE_Written(Build, Rows) {
	Family := Build()
	for Row in Rows {
		Filter := { name: Row[1], n: 3, text: Row.Length > 3 ? Row[4] : "", language: "", mark: "", decimals: "" }
		AssertExact(Row[3], Family[Row[1]].Call(HsTplSharedRegistry(), Filter, Row[2], { lang: "en", mark: "" }, &Reason), "{…|" . Row[1] . "} of « " . Row[2] . " »")
	}
	AssertExact(Family.Count, _TFE_Names(Rows).Count, "every name of the family")
}

_TFE_Names(Rows) {
	Names := Map()
	for Row in Rows
		Names[Row[1]] := true
	return Names
}

_TFE_Letters() {
	_TFE_Written(HsTplCasingFilters, [["sentence", "a b. c", "A b. C"], ["swap_case", "aB", "Ab"], ["unaccent", "é", "e"], ["snake", "Hello World", "hello_world"],
		["kebab", "Hello World", "hello-world"], ["constant", "Hello World", "HELLO_WORLD"], ["pascal", "hello world", "HelloWorld"], ["camel", "Hello World", "helloWorld"]])
}
Test("template families: letters and names (template-families)", _TFE_Letters)

_TFE_Lines() {
	_TFE_Written(HsTplLineFilters, [["join_lines", "a`nb", "a+b", "+"], ["sort_lines", "a`nc`nb", "a`nb`nc", "asc"], ["sort_lines", "a`nc`nb", "c`nb`na", "desc"], ["unique_lines", "a`na", "a"],
		["number_lines", "a`nb", "3. a`n4. b"], ["bullet_lines", "a", "- a", "-"], ["quote_lines", "a", "> a"], ["count_lines", "", "0"], ["count_lines", "a", "1"], ["count_words", "a b", "2"]])
}
Test("template families: lines (template-families)", _TFE_Lines)

_TFE_Amounts() {
	_TFE_Written(HsTplNumberWordFilters, [["number_words", "2.5", "two point five"], ["amount_words", "2.50", "two euros and fifty cents"]])
}
Test("template families: numbers in words (template-families)", _TFE_Amounts)
