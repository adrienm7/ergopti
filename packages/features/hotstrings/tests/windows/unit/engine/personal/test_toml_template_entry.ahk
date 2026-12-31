; tests/unit/hotstrings/engine/personal/test_toml_template_entry.ahk

; ==============================================================================
; MODULE: Personal TOML Template Entries (Windows)
; DESCRIPTION:
; The shared personal editor can write `template = true` ({docs}/design/
; hotstring-templates.md). This pins both halves: the personal TOML reader,
; writer and editor bridge keep the flag byte for byte on a round trip, and the
; loader admits a valid template (compiled once) and refuses a broken one with
; its reason instead of typing its braces.
;
; ROOT CAUSE ENCODED:
; The entry pattern did not know the key, so the flag was dropped on every save
; from the editor and the entry was silently skipped at load.

; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================================
; ==============================================
; ======= 1/ Reader and loader admission =======
; ==============================================
; ==============================================

_PTT_Line(Extra) {
	return '"tpl" = { output = "https://x/{clipboard}", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false' . Extra . ' }'
}

_PTT_LoaderAdmitsTemplate() {
	global _HOTSTRING_ENTRY_PATTERN
	Template := _PTT_Line(", template = true")
	AssertTrue(RegExMatch(Template, _HOTSTRING_ENTRY_PATTERN) > 0, "the entry pattern recognizes the key")
	AssertTrue(HS_EntryLineTemplate(Template), "a template = true entry is a template")
	Options := Map()
	AssertTrue(HS_EntryApplyAction(Template, Options, "test"), "the loader admits a valid template")
	AssertTrue(IsObject(Options.Get("Template", 0)) && Options["Template"]["ok"], "and carries it compiled")
	AssertTrue(Options.Get("OnlyText", false) && Options.Get("FinalResult", false),
		"its output is never parsed as key tokens and nothing chains off it")
	; The key anywhere in the table, in any letter case.
	Upper := '"tpl" = { output = "{clipboard}", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false, Template = true }'
	AssertTrue(HS_EntryApplyAction(Upper, Map(), "test"), "a capitalized key is a template too")
	Leading := '"tpl" = { template = true, output = "{clipboard}", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	AssertTrue(RegExMatch(Leading, _HOTSTRING_ENTRY_PATTERN) > 0, "the key may come first")
	; A broken template is refused: never typed with its braces.
	Broken := '"tpl" = { output = "{clipboard|nonsense}", template = true }'
	Refused := Map()
	AssertFalse(HS_EntryApplyAction(Broken, Refused, "test"), "an unknown filter refuses the entry")
	AssertFalse(Refused.Has("Template"), "and registers nothing")
	HS_EntryLineAdmitTemplate(Broken, &Refusal)
	AssertEqual("unknown_filter", Refusal["reason"], "with the parser's reason")
	WithAction := '"tpl" = { output = "{date}", template = true, action = "select_all" }'
	HS_EntryLineAdmitTemplate(WithAction, &Refusal)
	AssertEqual("template_with_action", Refusal["reason"], "a template cannot also run an action")
	AssertFalse(HS_EntryApplyAction(WithAction, Map(), "test"), "so it is skipped")
	; template = false is an ordinary entry; the key spelled in the output is no key.
	Plain := _PTT_Line(", template = false")
	AssertTrue(RegExMatch(Plain, _HOTSTRING_ENTRY_PATTERN) > 0, "template = false still matches")
	AssertFalse(HS_EntryLineTemplate(Plain), "template = false is no template")
	PlainOptions := Map()
	AssertTrue(HS_EntryApplyAction(Plain, PlainOptions, "test"), "and it loads")
	AssertFalse(PlainOptions.Has("Template"), "as plain text")
	Spelled := '"tpl" = { output = "template = true", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	AssertFalse(HS_EntryLineTemplate(Spelled), "a key spelled inside the output is no template")
	AssertTrue(HS_EntryApplyAction(Spelled, Map(), "test"), "and the entry loads")
	; A value that is not a boolean never matches: skipped as before.
	AssertEqual(0, RegExMatch(_PTT_Line(', template = "yes"'), _HOTSTRING_ENTRY_PATTERN), "a non-boolean is no entry")
}
Test("personal-template: the loader admits a valid template = true entry and refuses a broken one (personal-template)",
	_PTT_LoaderAdmitsTemplate)

_PTT_AdmissionRules() {
	Compiled := HsTplAdmitEntry("{date:YYYY}", 1, false, &Refusal)
	AssertTrue(IsObject(Compiled) && Compiled["ok"], "a valid template compiles for windows")
	AssertEqual(0, HsTplAdmitEntry("{date}", "yes", false, &Refusal), "a flag that is no boolean")
	AssertEqual("template_not_boolean", Refusal["reason"], "says so")
	AssertEqual(0, HsTplAdmitEntry("{date}", 1, true, &Refusal), "a template with an action")
	AssertEqual("template_with_action", Refusal["reason"], "says so")
	AssertEqual(0, HsTplAdmitEntry("{ask}", 1, false, &Refusal), "a variable Windows does not have")
	AssertEqual("unavailable_on_os", Refusal["reason"], "is refused when it loads")
	AssertTrue(IsObject(HsTplAdmitEntry("{clipboard_history:2}{key:mod+v}", 1, false, &Refusal)),
		"the Windows clipboard history and the mod chord are admitted")
}
Test("personal-template: the template admission mirrors the shared entry rules (personal-template)",
	_PTT_AdmissionRules)

_PTT_ReloadAdmitsTemplate() {
	Body(*) {
		HSE_RegistryClear()
		ReloadPersonalHotstrings()
		Specs := HSE_RegistryByGroup["personal.words"]
		AssertTrue(Specs.Length > 0 && Specs[1].Trigger == "ok", "the valid template is registered after a save")
		AssertTrue(Specs[1].HasOwnProp("EntryTemplate"), "compiled, never typed with its braces")
		for Spec in Specs
			AssertTrue(InStr(Spec.Trigger, "bad") == 0, "the broken one is left out")
	}
	Row(Trigger, Output) => _PSV_Line(Trigger, Output, ", template = true")
	_PLS_WithFile("[[words]]`n" . Row("ok", "{date}") . "`n" . Row("bad", "{unknown tag") . "`n", Map("words", true), Body)
}
Test("personal-template: the live personal reload admits a template entry like the boot loader (personal-template)",
	_PTT_ReloadAdmitsTemplate)

_PTT_ModelRefusesNonBoolean() {
	Data := Map("meta_description", "Template", "sections_order", ["words"],
		"sections", Map("words", Map("description", "Words", "entries", [Map(
			"trigger", "tpl", "output", "x", "is_word", 0, "auto_expand", 1,
			"is_case_sensitive", 0, "final_result", 0, "template", "yes")])))
	Order := _PersonalTomlCanonicalSectionOrder(Data, &Detail)
	AssertTrue(Order is Array, "the order is canonical")
	AssertFalse(_PersonalTomlModelFieldsAreValid(Data, Order, &Detail), "a non-boolean template is refused")
	AssertContains(Detail, "non-Boolean template")
	Data["sections"]["words"]["entries"][1]["template"] := 1
	AssertTrue(_PersonalTomlModelFieldsAreValid(Data, Order, &Detail), "a boolean template is admitted")
}
Test("personal-template: the writer refuses a template that is not a boolean (personal-template)",
	_PTT_ModelRefusesNonBoolean)





; ===========================================
; ===========================================
; ======= 2/ Byte-for-byte round trip =======
; ===========================================
; ===========================================

_PTT_RoundTrip() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_template_roundtrip_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	TemplateRow := _PTT_Line(", template = true")
	PlainRow := '"zz" = { output = "plain", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	Source := "[[words]]`n" . TemplateRow . "`n" . PlainRow . "`n"
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, Source))
		Data := ReadPersonalToml(true)
		Entries := Data["sections"]["words"]["entries"]
		AssertEqual(2, Entries.Length, "both rows are the editor's own")
		AssertTrue(Entries[1]["template"], "the flag reads back")
		AssertFalse(Entries[2].Has("template") && Entries[2]["template"], "a plain row carries no flag")

		; An edit of the other row leaves the template row byte for byte.
		Entries[2]["output"] := "changed"
		AssertTrue(WritePersonalToml(Data), "the writer publishes the edit")
		Actual := FSReadUtf8Exact(Path)
		AssertContains(Actual, TemplateRow . "`n")
		AssertContains(Actual, 'output = "changed"')

		; An edit of the template row itself keeps the flag.
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][1]["output"] := "https://y/{clipboard}"
		AssertTrue(WritePersonalToml(Data), "the writer publishes the template edit")
		Actual := FSReadUtf8Exact(Path)
		AssertContains(Actual, 'output = "https://y/{clipboard}", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = false, template = true }')
		AssertTrue(ReadPersonalToml(true)["sections"]["words"]["entries"][1]["template"], "and it reads back")

		; The editor ticks the box on the plain row, then clears it.
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][2]["template"] := true
		AssertTrue(WritePersonalToml(Data), "the writer publishes the new flag")
		AssertContains(FSReadUtf8Exact(Path), 'output = "changed", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = false, template = true }')
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][2].Delete("template")
		AssertTrue(WritePersonalToml(Data), "the writer publishes the cleared flag")
		Actual := FSReadUtf8Exact(Path)
		AssertContains(Actual, 'output = "changed", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = false }')
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-template: a template row round-trips byte for byte and the flag toggles (personal-template)",
	_PTT_RoundTrip)

_PTT_UntouchedFalseKeepsText() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_template_false_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	FalseRow := _PTT_Line(", template = false")
	OtherRow := '"zz" = { output = "plain", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, "[[words]]`n" . FalseRow . "`n" . OtherRow . "`n"))
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][2]["output"] := "changed"
		AssertTrue(WritePersonalToml(Data), "the writer publishes the edit")
		AssertContains(FSReadUtf8Exact(Path), FalseRow . "`n")
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-template: an untouched template = false row keeps its text (personal-template)",
	_PTT_UntouchedFalseKeepsText)

; Field bug (v1.1.3): saving a template ran the command alias normalizer, which
; renamed {enter} to {Enter}; the reopened entry was refused as an unknown
; variable and could never be saved. A template keeps its lowercase tokens; a
; plain entry still gets its canonical command spelling.
_PTT_SavedTemplateKeepsItsTokens() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_template_tokens_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	Wanted := "Hi{enter}{tab}{key:left}{clipboard}"
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, "[[words]]`n" . _PTT_Line(", template = true") . "`n"
			. '"zz" = { output = "plain", is_word = false, auto_expand = true'
			. ', is_case_sensitive = false, final_result = false }' . "`n"))
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][1]["output"] := Wanted
		Data["sections"]["words"]["entries"][2]["output"] := "a{enter}b"
		AssertTrue(WritePersonalToml(Data), "the writer publishes the template")
		_ReadPersonalTomlCache := false
		Saved := ReadPersonalToml(true)["sections"]["words"]["entries"]
		AssertEqual(Wanted, Saved[1]["output"], "a template keeps {enter} and {tab} as written")
		AssertEqual("a{Enter}b", Saved[2]["output"], "a plain entry still gets the command spelling")
		AssertEqual("a{enter}b{tab}c", NormaliseOutput("a`nb`tc", true), "a raw break in a template is {enter}")
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-template: a saved template keeps its lowercase tokens (personal-template)",
	_PTT_SavedTemplateKeepsItsTokens)

_PTT_EditorBridgeCarriesFlag() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_template_bridge_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, "[[words]]`n" . _PTT_Line(", template = true") . "`n"))
		Js := _HsEdWeb_InitDataJs()
		AssertContains(Js, ",template:true")
		AssertContains(Js, ',platform:"windows"')
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-template: the editor bridge sends the flag back to the page (personal-template)",
	_PTT_EditorBridgeCarriesFlag)

_PTT_Several(Extra) {
	return '"hi" = { output = "Hello", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false' . Extra . ' }'
}

_PTT_SeveralResultsLoad() {
	global _HOTSTRING_ENTRY_PATTERN
	Row := _PTT_Several(', template = true, alternatives = ["Hi {clipboard}", "Hey, \"you\" ]"], pick = "random"')
	AssertTrue(RegExMatch(Row, _HOTSTRING_ENTRY_PATTERN) > 0, "the entry pattern recognizes both keys")
	Options := Map()
	AssertTrue(HS_EntryApplyAction(Row, Options, "test"), "the loader admits several results")
	AssertEqual(3, Options["Template"]["results"].Length, "all three are compiled")
	AssertEqual("random", Options["Template"]["pick"], "with their mode")
	for Refused in [
		[', alternatives = ["Hi"]', "alternatives_without_template"],
		[', template = false, pick = "random"', "alternatives_without_template"],
		[', template = true, alternatives = []', "bad_alternatives"],
		[', template = true, alternatives = ["Hello"]', "bad_alternatives"],
		[', template = true, alternatives = ["Hi"], pick = "first"', "bad_pick"],
		[', template = true, alternatives = ["Hi"], pick = ""', "bad_pick"],
		[', template = true, alternatives = ["{nope}"]', "unknown_variable"],
	] {
		Broken := _PTT_Several(Refused[1])
		AssertTrue(RegExMatch(Broken, _HOTSTRING_ENTRY_PATTERN) > 0, "seen as an entry: " . Refused[1])
		AssertFalse(HS_EntryApplyAction(Broken, Map(), "test"), "refused: " . Refused[1])
		HS_EntryLineAdmitTemplate(Broken, &Refusal)
		AssertEqual(Refused[2], Refusal["reason"], Refused[1])
	}
	Spelled := '"hi" = { output = "pick = one", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	AssertFalse(HS_EntryLineTemplate(Spelled), "a key spelled inside the output is no key")
	AssertEqual(0, RegExMatch(_PTT_Several(', template = true, alternatives = [1]'), _HOTSTRING_ENTRY_PATTERN),
		"a list of anything but texts is no entry")
}
Test("personal-template: the loader reads several results and refuses a broken list (personal-template)",
	_PTT_SeveralResultsLoad)

_PTT_SeveralResultsRoundTrip() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_template_results_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	Row := _PTT_Several(', template = true, alternatives = ["Hi {clipboard}", "Hey, \"you\""], pick = "random"')
	OtherRow := '"zz" = { output = "plain", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, "[[words]]`n" . Row . "`n" . OtherRow . "`n"))
		Data := ReadPersonalToml(true)
		Entry := Data["sections"]["words"]["entries"][1]
		AssertEqual("Hi {clipboard}", Entry["alternatives"][1], "the results are read in order")
		AssertEqual("random", Entry["pick"], "with the mode")
		Js := _HsEdWeb_InitDataJs()
		AssertContains(Js, ',alternatives:["Hi {clipboard}","Hey, \"you\""],pick:"random"')

		Data["sections"]["words"]["entries"][2]["output"] := "changed"
		AssertTrue(WritePersonalToml(Data), "an edit of the other row is published")
		AssertContains(FSReadUtf8Exact(Path), Row . "`n")

		Data := ReadPersonalToml(true)
		Entry := Data["sections"]["words"]["entries"][1]
		Entry["alternatives"] := ['Hey, "you"', "Two`nlines"]
		Entry["pick"] := "choose"
		AssertTrue(WritePersonalToml(Data), "reordered results are published")
		AssertContains(FSReadUtf8Exact(Path),
			', template = true, alternatives = ["Hey, \"you\"", "Two{enter}lines"], pick = "choose" }')

		Data := ReadPersonalToml(true)
		Entry := Data["sections"]["words"]["entries"][1]
		Entry["alternatives"] := []
		Entry.Delete("pick")
		AssertTrue(WritePersonalToml(Data), "removing the other results is published")
		Saved := FSReadUtf8Exact(Path)
		AssertFalse(InStr(Saved, "alternatives") > 0, "an empty list is no list")
		AssertFalse(InStr(Saved, "pick") > 0, "and the mode goes with it")

		Order := _PersonalTomlCanonicalSectionOrder(Data, &Detail)
		Entry["alternatives"] := ["a", 1]
		AssertFalse(_PersonalTomlModelFieldsAreValid(Data, Order, &Detail), "a list of anything but texts is refused")
		AssertContains(Detail, "invalid-personal-row")
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-template: several results round-trip and an edit keeps their order (personal-template)",
	_PTT_SeveralResultsRoundTrip)
