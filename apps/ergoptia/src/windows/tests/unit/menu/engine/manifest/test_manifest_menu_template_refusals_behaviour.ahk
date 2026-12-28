; tests/unit/menu/engine/manifest/test_manifest_menu_template_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Child Template Refusal Behavior Tests
; DESCRIPTION:
; A child template with one malformed declaration supplies no rows at all, says
; why in the log, and a decoration that does not qualify is left out alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; The answer of a template as text: its rows, or the refusal value itself.
_MMTR_Answer(Getters := unset, Children := unset) {
	Rows := MenuRenderer_TemplateRows("m", Map("c", (*) => 0, "k", (*) => 0),
		IsSet(Getters) ? Getters : Map(), IsSet(Children) ? Children : Map())
	return Rows is Array ? _MMTP_Text(Rows) : "refused " . Rows
}

; Declares one row and asserts the whole template is refused for it.
_MMTR_Refused(Root, Item, Why, Getters := unset, Children := unset, Line := "") {
	Root["m"] := [Map("type", "label", "id", "kept", "i18n", "k.title"), Item]
	Answer := ""
	Text := _MMDG_Lines(() => Answer := _MMTR_Answer(Getters?, Children?))
	AssertEqual("refused 0", Answer, Why)
	if Line != ""
		AssertContains(Text, Line, Why)
}

_MMTR_Run(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}





; ===============================
; ===============================
; ======= 2/ Row Refusals =======
; ===============================
; ===============================

_MMTR_Declarations(Root) {
	Bad := Map("value_getter", "n")
	_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.a", "platforms", ["hs"],
		"caption_count_policy", Bad), "a count policy is checked on every platform")
	_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.a", "platforms", ["hs"],
		"caption_layout", "middle", "caption_joiner", " "), "a layout is checked on every platform")
	_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.a", "platforms", ["hs"],
		"caption_getters", []), "a getter list is checked on every platform")
	_MMTR_Refused(Root, Map("type", "---", "caption_source", "native"), "a line has no native caption")
	_MMTR_Refused(Root, Map("type", "---", "on_refusal", "omit_presentation"),
		"only an include may be left out", , , "Invalid presentation omission policy in 'm'")
	for Getter in ["", 5]
		_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.a", "caption_getter", Getter),
			"a label's reader is a name", , , "Invalid inert label in template 'm'")
	for Getter in ["", 5]
		_MMTR_Refused(Root, Map("type", "section_header", "id", "a", "i18n", "k.head", "caption_getter", Getter),
			"a header's reader is a name", , , "Invalid section header in template 'm'")
	_MMTR_Refused(Root, Map("type", "section_header", "i18n", "k.head", "caption_getter", "n"),
		"a header read natively needs an id", Map("n", () => "x"), , "Invalid section header in template 'm'")
	_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.value", "caption_getter", "n"),
		"a reader that is not supplied", , , "Missing or invalid caption getter in template 'm'")
	_MMTR_Refused(Root, Map("type", "label", "id", "a", "i18n", "k.pair", "caption_getters", ["n"]),
		"a value that is no text", Map("n", () => 5))
	_MMTR_Refused(Root, Map("type", "slider"), "an unknown type", , ,
		"Missing child data or unsupported row in template 'm'")
}
Test("template refusals: one malformed row refuses the whole template", () => _MMTR_Run(_MMTR_Declarations))

_MMTR_InertCaptions(Root) {
	Item(Key) => Map("type", "label", "id", "a", "i18n", Key, "caption_getter", "n",
		"caption_layout", "prefix", "caption_joiner", ": ")
	Getters := Map("n", () => "Value")
	Root["m"] := [Item("k.title")]
	AssertEqual("Title: Value/g|", _MMTR_Answer(Getters), "a plain title takes its layout")
	for Key in ["k.slot.percent", "k.absent", "k.empty"]
		_MMTR_Refused(Root, Item(Key), "no inert title under " . Key, Getters, ,
			"Invalid inert caption format in template 'm'")
}
_MMTR_InertStrings(Body) {
	Strings := _MMFX_Strings()
	Strings["k.slot.percent"] := "Size %s", Strings["k.empty"] := ""
	_MMFX_With(Map(), Strings, Body)
}
Test("template refusals: an inert caption needs one plain translated title",
	() => _MMTR_InertStrings(_MMTR_InertCaptions))

_MMTR_Readers(Root) {
	Calls := {N: 0}
	Getters := Map("n", () => (Calls.N += 1, "seven"), "ready", () => 1)
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.value", "caption_getters", ["n"])]
	AssertEqual("Value seven|", _MMTR_Answer(Getters))
	AssertEqual(1, Calls.N, "a command reads its value once")
	Calls.N := 0
	Root["m"] := [Map("type", "check", "id", "k", "i18n", "k.value", "caption_getters", ["n"], "checked_when", ["ready"])]
	AssertEqual("Value seven|", _MMTR_Answer(Getters))
	AssertEqual(1, Calls.N, "a check reads its value once")
}
Test("template refusals: a command caption is read once per row", () => _MMTR_Run(_MMTR_Readers))

_MMTR_Parents(Root) {
	Getters := Map("n", () => "3")
	Root["m"] := [Map("type", "group", "id", "g", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n"),
		Map("type", "group", "id", "h", "i18n", "k.b")]
	Children := Map("g", [], "h", [])
	AssertEqual("No 3|Bee|", _MMTR_Answer(Getters, Children), "each parent has its own caption")
	_MMTR_Refused(Root, Map("type", "group", "id", "g", "i18n", "k.a", "caption_count_policy",
		_MMTR_Policy()), "a count that cannot be read", Map(), Map("g", []))
}
_MMTR_Policy() {
	Platforms(Value) => Map("ahk", Value, "hs", Value, "linux", Value)
	return Map("value_getter", "total", "present_getter", "present", "visibility", Platforms("always"),
		"style", Platforms("space"), "format", "%s (%s)", "maximum", 1000000)
}
Test("template refusals: a parent caption never carries over to the next parent", () => _MMTR_Run(_MMTR_Parents))





; ===================================
; ===================================
; ======= 3/ Include Refusals =======
; ===================================
; ===================================

_MMTR_Includes(Root) {
	Part := [Map("type", "label", "id", "a", "i18n", "k.a")]
	Root["part"] := Part, Root[""] := Part, Root["blank"] := [Map("type", "label", "id", "", "i18n", "k.a")]
	Include(Extra*) => Map("type", "include", Extra*)
	Root["m"] := [Include("section", "part")]
	AssertEqual("Aye/g|", _MMTR_Answer())
	for Section in ["", 5]
		_MMTR_Refused(Root, Include("section", Section), "a section is a name")
	Never := Map("off", () => 0)
	_MMTR_Refused(Root, Include("section", "blank", "row_id", "", "present_when", "off"),
		"a selected row is a name, even when absent for now", Never)
	for Key in ["", 5]
		_MMTR_Refused(Root, Include("section", "part", "present_when", Key), "a presence reader is a name",
			Map("", () => 1, 5, () => 1))
}
Test("template refusals: an include names its section, row and presence reader", () => _MMTR_Run(_MMTR_Includes))

_MMTR_SelectedDirect(Root) {
	Root["part"] := [Map("type", "label", "id", "", "i18n", "k.a")]
	Root["numbered"] := [Map("type", "label", "id", 5, "i18n", "k.a")]
	for Pair in [["part", ""], ["numbered", 5]] {
		Answer := ""
		Text := _MMDG_Lines(((Key, Id) => () => Answer := _MR_TemplateRows(Key, Map(), Map(), Map(), Map(), , Id))(Pair*))
		AssertEqual(0, Answer)
		AssertContains(Text, "Missing or ambiguous child-template row")
	}
	Text := _MMDG_Lines(() => _MR_TemplateRows("absent", Map(), Map(), Map(), Map()))
	AssertContains(Text, "Missing or cyclic child template 'absent'")
}
Test("template refusals: a row is selected by a nonempty text id", () => _MMTR_Run(_MMTR_SelectedDirect))

_MMTR_Inert(Root) {
	Root["s"] := [Map("type", "label", "id", "a", "i18n", "k.a", "reason_key", "k.why")]
	AssertEqual(0, _MR_TemplateInertPresentation("s", Map()), "a label carries no reason")
	Gapped := Array(), Gapped.Push("ahk"), Gapped.Length := 2
	Root["s"] := [Map("type", "label", "id", "a", "i18n", "k.a", "platforms", Gapped)]
	AssertEqual(0, _MR_TemplateInertPresentation("s", Map()), "a platform list with a hole")
}
Test("template refusals: a decoration declares nothing but inert rows", () => _MMTR_Run(_MMTR_Inert))
