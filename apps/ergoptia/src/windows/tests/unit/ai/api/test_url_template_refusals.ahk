; apps/ergoptia/src/windows/tests/unit/ai/api/test_url_template_refusals.ahk

; ==============================================================================
; MODULE: API URL Template Refusals
; DESCRIPTION:
; The refusals of _shared/ai/data/api_url_template.ahk the shared corpus does
; not reach: each reason an optional_address block is unusable, the arguments
; Expand rejects, and the shortest values and placeholders.
;
; ROOT CAUSE ENCODED:
; The filled address receives the account's key: a value or a block accepted
; one rule short sends it to a host the catalogue never named.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Placeholders =======
; ===============================
; ===============================

_LAUR_Placeholders() {
	AssertEqual(1, ApiUrlTemplateHasPlaceholder("{resource}") ? 1 : 0, "a brace at the very start")
	AssertEqual(1, ApiUrlTemplateHasPlaceholder("https://h/{") ? 1 : 0)
	AssertEqual(0, ApiUrlTemplateHasPlaceholder(5) ? 1 : 0)
	AssertEqual(0, ApiUrlTemplateHasPlaceholder(Map()) ? 1 : 0)
	Parsed := ApiUrlTemplateFields("{a_1}{b}")
	AssertEqual(1, Parsed["valid"])
	AssertEqual(2, Parsed["fields"].Length)
	AssertEqual("a_1", Parsed["fields"][1])
	AssertEqual("b", Parsed["fields"][2])
	Parsed := ApiUrlTemplateFields("https://{a}/}")
	AssertEqual(0, Parsed["valid"])
	AssertEqual(0, Parsed["fields"].Length, "a broken template asks for nothing")
	Parsed := ApiUrlTemplateFields(5)
	AssertEqual(1, Parsed["valid"])
	AssertEqual(0, Parsed["fields"].Length)
}
Test("API URL template refusals: placeholders at the edges of a template", _LAUR_Placeholders)

_LAUR_Values() {
	AssertEqual(1, ApiUrlTemplateValidValue("a") ? 1 : 0)
	AssertEqual(1, ApiUrlTemplateValidValue("7") ? 1 : 0)
	AssertEqual(0, ApiUrlTemplateValidValue(7) ? 1 : 0, "a number is no value")
	AssertEqual(0, ApiUrlTemplateValidValue("_a") ? 1 : 0)
	AssertEqual(0, ApiUrlTemplateValidValue("a ") ? 1 : 0)
}
Test("API URL template refusals: the shortest and non-text values", _LAUR_Values)

; The class and message Expand refuses its arguments with.
_LAUR_Thrown(Template, Values) {
	try ApiUrlTemplateExpand(Template, Values)
	catch Error as Refusal
		return Type(Refusal) . ": " . Refusal.Message
	return "(accepted)"
}

_LAUR_ExpandRefusals() {
	AssertEqual("TypeError: ApiUrlTemplateExpand requires a template string.", _LAUR_Thrown(5, Map()))
	AssertEqual("TypeError: ApiUrlTemplateExpand requires a Map of values.", _LAUR_Thrown("h", []))
	AssertEqual("ValueError: ApiUrlTemplateExpand: a brace outside a {name} placeholder.", _LAUR_Thrown("h{", Map()))
	Result := ApiUrlTemplateExpand("{a}/{b}", Map())
	AssertEqual("a", Result["field"], "the first missing placeholder is named")
	AssertEqual(1, Result.Count)
}
Test("API URL template refusals: Expand refuses what it cannot fill", _LAUR_ExpandRefusals)





; ===================================
; ===================================
; ======= 2/ Optional address =======
; ===================================
; ===================================

; A usable block with one member replaced, or removed when Value is unset.
_LAUR_Block(Name := "", Value := unset) {
	Block := Map("field", "f", "template", "https://{f}/v1", "host_suffix", ".a")
	if (Name != "") {
		if IsSet(Value)
			Block[Name] := Value
		else
			Block.Delete(Name)
	}
	return Block
}

_LAUR_BlockReasons() {
	AssertEqual("", ApiUrlTemplateOptionalProblem(_LAUR_Block()))
	AssertEqual("", ApiUrlTemplateOptionalProblem(_LAUR_Block("host_suffix", ".Ex-1.com")))
	Once := "the template must hold its field once"
	Rows := [["text", "not an object"], [0, "not an object"], [[], "not an object"],
		[_LAUR_Block("field"), "no field name"], [_LAUR_Block("field", 1), "no field name"],
		[_LAUR_Block("field", ""), "no field name"], [_LAUR_Block("field", "f g"), "no field name"],
		[_LAUR_Block("field", " f"), "no field name"], [_LAUR_Block("field", "f "), "no field name"],
		[_LAUR_Block("template"), "no https template"], [_LAUR_Block("template", 1), "no https template"],
		[_LAUR_Block("template", "https://"), "no https template"],
		[_LAUR_Block("template", "xhttps://{f}"), "no https template"],
		[_LAUR_Block("template", "https://{f} x"), "no https template"],
		[_LAUR_Block("template", "https://{f}/}"), Once], [_LAUR_Block("template", "https://h/v1"), Once],
		[_LAUR_Block("template", "https://{f}/{g}"), Once], [_LAUR_Block("template", "https://{g}"), Once],
		[_LAUR_Block("host_suffix"), "no host suffix"], [_LAUR_Block("host_suffix", 1), "no host suffix"],
		[_LAUR_Block("host_suffix", "."), "no host suffix"], [_LAUR_Block("host_suffix", "a.com"), "no host suffix"],
		[_LAUR_Block("host_suffix", ".a/b"), "no host suffix"], [_LAUR_Block("host_suffix", "x.a "), "no host suffix"],
		[_LAUR_Block("host_suffix", ".a..b"), "no host suffix"]]
	for Row in Rows
		AssertEqual(Row[2], ApiUrlTemplateOptionalProblem(Row[1]), "row " . A_Index)
}
Test("API URL template refusals: an unusable optional block says why", _LAUR_BlockReasons)

_LAUR_OptionalValues() {
	Block := _LAUR_Block("host_suffix", ".example.com")
	AssertEqual("https://a.example.com/v1", ApiUrlTemplateOptionalUrl(Block, "a.example.com"))
	for Value in ["a..b.example.com", "a.example.org", "example.com"]
		AssertEqual(0, ApiUrlTemplateOptionalUrl(Block, Value), Value)
}
Test("API URL template refusals: an optional value outside the suffix is refused", _LAUR_OptionalValues)
