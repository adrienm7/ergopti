; tests/unit/hotstrings/engine/template/registry/test_registry_checks.ahk

; ==============================================================================
; MODULE: Template Registry Checks
; DESCRIPTION:
; The list of variables and functions is read once when the driver starts: a list
; or a table that is missing, empty or written twice stops it there, by name.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Loading =======
; ==========================
; ==========================

_TRC_Data() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\hotstrings\data\template_variables.json", "UTF-8"))
}

; What a registry changed by Change says when it is loaded.
_TRC_Loaded(Change) {
	Data := _TRC_Data()
	Change.Call(Data)
	return _TRF_Raised(() => HsTplRegistry(Data))
}

_TRC_Lists() {
	AssertExact("nothing raised", _TRC_Loaded((Data) => 0), "the shipped registry")
	for Name in ["variables", "filters", "keys", "date_tokens", "offset_units", "lorem_words", "pi_fields", "provider_reasons", "parse_refusals", "render_refusals", "draw_refusals", "modifier_order", "twelve_hour_tokens", "offset_weekdays", "word_separators", "number_marks"] {
		Expected := "ValueError: template registry: list " . Name . " is missing"
		AssertExact(Expected, _TRC_Loaded(((Which, Data) => Data.Delete(Which)).Bind(Name)), "without " . Name)
		AssertExact(Expected, _TRC_Loaded(((Which, Data) => Data[Which] := []).Bind(Name)), "with no " . Name)
		AssertExact(Expected, _TRC_Loaded(((Which, Data) => Data[Which] := Map()).Bind(Name)), Name . " as a table")
	}
}
Test("template registry: every list is there and holds something (template-registry-checks)", _TRC_Lists)

_TRC_Tables() {
	for Name in ["limits", "modifiers", "chord_modifiers", "key_aliases", "default_formats", "slug_fold", "date_styles", "quote_styles", "french_spaces", "alphabets", "html_entities", "html_breaks", "number_words", "number_words_variants", "locales"] {
		Expected := "ValueError: template registry: table " . Name . " is missing"
		AssertExact(Expected, _TRC_Loaded(((Which, Data) => Data.Delete(Which)).Bind(Name)), "without " . Name)
		AssertExact(Expected, _TRC_Loaded(((Which, Data) => Data[Which] := ["x"]).Bind(Name)), Name . " as a list")
	}
	Version := "ValueError: template registry: version 1 expected"
	for Change in [(Data) => Data.Delete("version"), (Data) => Data["version"] := 2, (Data) => Data["version"] := "one"]
		AssertExact(Version, _TRC_Loaded(Change), "another version")
	AssertExact(Version, _TRF_Raised(() => HsTplRegistry("text")), "no registry at all")
	AssertExact("ValueError: template registry: duplicate variable clipboard", _TRC_Loaded((Data) => Data["variables"].Push(Map("id", "clipboard"))))
	AssertExact("ValueError: template registry: duplicate filter upper", _TRC_Loaded((Data) => Data["filters"].Push(Map("id", "upper"))))
}
Test("template registry: every table is there, and no name twice (template-registry-checks)", _TRC_Tables)

_TRC_Indexes() {
	Registry := HsTplRegistry(_TRC_Data())
	AssertExact("clipboard", Registry.Var["clipboard"]["id"])
	AssertExact("upper", Registry.Filter["upper"]["id"])
	AssertExact(50, Registry.Limits["repeat_max"])
	Sets := ""
	for Name, Member in Map("Key", "page_up", "PiField", "iban", "ParseRefusal", "bad_key", "RenderRefusal", "bad_url", "ProviderReason", "not_found")
		Sets .= Name . (Registry.%Name%.Has(Member) && !Registry.%Name%.Has("nope") ? "" : "?") . " "
	AssertExact("Key ParseRefusal PiField ProviderReason RenderRefusal ", Sets, "each set holds its names")
	AssertExact("paragraph block", Registry.HtmlBreak["p"] . " " . Registry.HtmlBreak["div"])
	AssertExact("", Registry.Fold)
	AssertTrue(HsTplSharedRegistry() == HsTplSharedRegistry(), "it is read once")
}
Test("template registry: names are found at once (template-registry-checks)", _TRC_Indexes)





; ===================================
; ===================================
; ======= 2/ Another registry =======
; ===================================
; ===================================

_TRC_Changed(Change, Template, Os := "windows") {
	Data := _TRC_Data()
	Change.Call(Data)
	Registry := HsTplRegistry(Data)
	return _TRF_Raised(() => HsTplCompile(Registry, Template, Os))
}

; The record of a variable in a decoded registry.
_TRC_Variable(Data, Id) {
	for Record in Data["variables"]
		if (Record["id"] == Id)
			return Record
}

_TRC_UnknownAnswers() {
	Without(List, Word) => (Data) => Data[List] := _TRC_Except(Data[List], Word)
	AssertExact("ValueError: template parser returned an unknown refusal empty_tag", _TRC_Changed(Without("parse_refusals", "empty_tag"), "{}"))
	AssertExact("nothing raised", _TRC_Changed(Without("parse_refusals", "bad_key"), "{}"))
	AssertExact("ValueError: template registry: unknown integer kind int_many", _TRC_Changed((Data) => _TRC_Variable(Data, "lorem")["arg"] := "int_many", "{lorem:3}"))
	AssertExact("TypeError: template output must be a string", _TRF_Raised(() => HsTplCompile(HsTplSharedRegistry(), 3)))
	Data := _TRC_Data()
	Data["render_refusals"] := _TRC_Except(Data["render_refusals"], "empty_value")
	Registry := HsTplRegistry(Data)
	AssertExact("ValueError: template renderer returned an unknown refusal empty_value",
		_TRF_Raised(() => HsTplRender(Registry, HsTplCompile(Registry, "{clipboard}"), _TRD_Env(["clipboard:", ""]))))
	Data := _TRC_Data()
	_TRC_Variable(Data, "if")["os"]["linux"] := "no"
	Registry := HsTplRegistry(Data)
	Refused := HsTplCompile(Registry, "a{if:clipboard}b{/if}", "linux")
	AssertExact("unavailable_on_os 2 if", Refused["reason"] . " " . Refused["pos"] . " " . Refused["name"], "a condition one system has not")
	AssertTrue(HsTplCompile(Registry, "{if:clipboard}b{/if}", "windows")["ok"])
	AssertTrue(HsTplCompile(Registry, "{if:clipboard}b{/if}")["ok"])
}
Test("template registry: an answer or a kind nobody listed is a fault (template-registry-checks)", _TRC_UnknownAnswers)

_TRC_Except(List, Word) {
	Kept := []
	for Item in List
		if (Item !== Word)
			Kept.Push(Item)
	return Kept
}
