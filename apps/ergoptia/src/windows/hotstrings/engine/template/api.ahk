; hotstrings/engine/template/api.ahk

; ==============================================================================
; MODULE: Hotstring Output Templates
; DESCRIPTION:
; The AutoHotkey port of the shared template engine
; (_shared/hotstrings/engine/template/init.lua and registry.lua). It indexes the
; one registry, _shared/hotstrings/data/template_variables.json, compiles an
; entry's `output` when it loads, lists the provider calls a compiled template
; needs, and renders it to an operation list for an injected env.
;
; FEATURES & RATIONALE:
; 1. One grammar and one registry for macOS, Linux, Windows and the editor: the
;    unit suite replays _shared/tests/corpus/hotstrings/template_vectors.json,
;    which the Lua engine and the JavaScript port replay too.
; 2. The registry is read at run time, never copied: every limit, key name,
;    modifier, token and refusal comes from template_variables.json.
; 3. Providers are injected; the engine never reads the clipboard, the clock or
;    the filesystem (HsTplSharedRegistry aside, which reads the registry file),
;    so it runs without a desktop.
; 4. Async providers fit: HsTplRequirements lists what to fetch, the driver
;    fetches it however it must, then HsTplRender runs synchronously on the
;    fetched values (HsTplValuesProvider).
;
; Contract: packages/features/hotstrings/docs/hotstring-templates.md. The driver's providers and its
; executor are not here.
; Depends on JsonParse (core/text/engine/json.ahk), FSReadStrict
; (core/fs/adapters/file_system.ahk) and _SharedDir.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\renderer.ahk

; The registry format this engine reads.
global HSTPL_REGISTRY_VERSION := 1





; ===========================
; ===========================
; ======= 1/ Registry =======
; ===========================
; ===========================

; A set (Map of each to itself) of the items of a list.
_HsTplSetOf(List) {
	Set := Map()
	for Item in List
		Set[Item] := Item
	return Set
}

; A map from the id of each record of a list to the record; refuses duplicates.
_HsTplIndexById(List, What) {
	Index := Map()
	for Record in List {
		if Index.Has(Record["id"])
			throw ValueError("template registry: duplicate " . What . " " . Record["id"])
		Index[Record["id"]] := Record
	}
	return Index
}

; Indexes a decoded registry; fails fast on a malformed one.
; @param {Map} Data The decoded template_variables.json.
; @returns {Object} { Data, Limits, Var, Filter, Key, PiField, ParseRefusal, RenderRefusal, ProviderReason, HtmlBreak }
HsTplRegistry(Data) {
	static Lists := ["variables", "filters", "keys", "date_tokens", "offset_units", "lorem_words", "pi_fields",
		"provider_reasons", "parse_refusals", "render_refusals", "draw_refusals", "modifier_order", "twelve_hour_tokens",
		"offset_weekdays", "word_separators", "number_marks"]
	static Tables := ["limits", "modifiers", "chord_modifiers", "key_aliases", "default_formats", "slug_fold",
		"date_styles", "quote_styles", "french_spaces", "alphabets", "html_entities", "html_breaks",
		"number_words", "number_words_variants", "locales"]
	if (!(Data is Map) || Data.Get("version", "") !== HSTPL_REGISTRY_VERSION)
		throw ValueError("template registry: version " . HSTPL_REGISTRY_VERSION . " expected")
	for ListName in Lists {
		if (!(Data.Get(ListName, "") is Array) || Data[ListName].Length == 0)
			throw ValueError("template registry: list " . ListName . " is missing")
	}
	for TableName in Tables {
		if !(Data.Get(TableName, "") is Map)
			throw ValueError("template registry: table " . TableName . " is missing")
	}
	HtmlBreak := Map()
	for Kind, Elements in Data["html_breaks"] {
		for Element in Elements
			HtmlBreak[Element] := Kind
	}
	return {
		Data: Data,
		Limits: Data["limits"],
		Var: _HsTplIndexById(Data["variables"], "variable"),
		Filter: _HsTplIndexById(Data["filters"], "filter"),
		Key: _HsTplSetOf(Data["keys"]),
		PiField: _HsTplSetOf(Data["pi_fields"]),
		ParseRefusal: _HsTplSetOf(Data["parse_refusals"]),
		RenderRefusal: _HsTplSetOf(Data["render_refusals"]),
		ProviderReason: _HsTplSetOf(Data["provider_reasons"]),
		HtmlBreak: HtmlBreak,
		Fold: ""
	}
}

; The registry of the shared tree, read once (it does not change while running).
; @returns {Object} See HsTplRegistry.
HsTplSharedRegistry() {
	static Registry := ""
	global _SharedDir
	if !IsObject(Registry)
		Registry := HsTplRegistry(JsonParse(FSReadStrict(_SharedDir . "\hotstrings\data\template_variables.json")))
	return Registry
}





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

; Parses an entry's output.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Template
; @param {String} Os "windows", "macos" or "linux" checks availability; "" skips it.
; @returns {Map} ok = true with nodes, or ok = false with reason, pos and name.
HsTplCompile(Registry, Template, Os := "") {
	if !(Template is String)
		throw TypeError("template output must be a string")
	Result := HsTplParse(Registry, Template, Os)
	if (!Result["ok"] && !Registry.ParseRefusal.Has(Result["reason"]))
		throw ValueError("template parser returned an unknown refusal " . Result["reason"])
	return Result
}

; The provider calls to resolve before HsTplRender.
; @param {Map} Compiled A successful HsTplCompile result.
; @param {Boolean} Acts Set to true when the template presses keys or touches the desktop.
; @returns {Array} Maps { name, argument } in first-use order.
HsTplRequirements(Compiled, &Acts := unset) {
	return HsTplRequirementsOf("", Compiled["nodes"], &Acts)
}

; The provider calls a preview needs: only values already in memory.
; @param {Object} Registry From HsTplRegistry.
; @param {Map} Compiled A successful HsTplCompile result.
; @returns {Array} Maps { name, argument }.
HsTplPreviewRequirements(Registry, Compiled) {
	return HsTplRequirementsOf(Registry, Compiled["nodes"], , true)
}

; Whether a template draws a secret (a password): the driver then keeps its text
; out of the statistics and the histories.
; @param {Map} Compiled A successful HsTplCompile result.
; @returns {Boolean}
HsTplIsSecret(Compiled) {
	return Compiled["secret"] ? true : false
}

; Renders a compiled template.
; @param {Object} Registry From HsTplRegistry.
; @param {Map} Compiled A successful HsTplCompile result.
; @param {Object} Env See HsTplRenderNodes.
; @returns {Map} ok = true with ops and commits, or ok = false with reason and name.
HsTplRender(Registry, Compiled, Env) {
	Result := HsTplRenderNodes(Registry, Compiled["nodes"], Env)
	if (!Result["ok"] && !Registry.RenderRefusal.Has(Result["reason"]))
		throw ValueError("template renderer returned an unknown refusal " . Result["reason"])
	return Result
}

; The key a prefetched provider value is stored under.
; @param {String} Name
; @param {String} Argument "" when the provider takes none.
; @returns {String}
HsTplProviderKey(Name, Argument := "") {
	return Name . ":" . Argument
}

; An env.Provider that serves values a driver fetched beforehand.
; @param {Map} Values HsTplProviderKey -> Map("value", text) or Map("reason", reason).
; @returns {Func} The provider.
HsTplValuesProvider(Values) {
	return _HsTplServeValue.Bind(Values)
}

_HsTplServeValue(Values, Name, Argument := "") {
	return Values.Get(HsTplProviderKey(Name, Argument), Map("reason", "unavailable"))
}
