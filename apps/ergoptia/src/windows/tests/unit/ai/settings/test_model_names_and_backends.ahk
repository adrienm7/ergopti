; tests/unit/ai/settings/test_model_names_and_backends.ahk

; ==============================================================================
; MODULE: Model Names And Backends (Windows)
; DESCRIPTION:
; The order and the resolution of model names at their edges, the identifiers a
; user may add, and the brands of the AI backends.
;
; ROOT CAUSE ENCODED:
; A one-gigabyte model shown as needing nothing, and a backend file without a
; brand that left a menu row without its name.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The Names =======
; ============================
; ============================

_LMNB_Order() {
	Names := ""
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"C"}', '{"name":"B"}', '{"name":"a"}', '{"name":"D"}', '{"name":"b2"}', '{"name":"c"}'),
		() => Names := _LMCT_Joined(LLM_GetAllModelNames()))
	AssertEqual("a|B|b2|C|c|D", Names, "in the order of the alphabet, whatever the case, and it ends")
}
Test("model catalogue: the names are sorted whatever their case", _LMNB_Order)

_LMNB_CatalogueFirst() {
	Catalogue := _LMCT_Json('{"name":"qwen","urls":{"ollama":"https://o/library/qwen3:4b"}}')
	Lines := []
	_LMCT_WithCatalogue(Catalogue, () => AssertEqual("qwen3:4b", _LLM_ResolveOllamaTagCore("qwen"), "the catalogue's tag"), ["qwen", "other"])
	_LMCT_WithCatalogue(Catalogue, () => _LMCT_WithSink(Lines, () => AssertEqual("none", _LLM_ResolveOllamaTagCore("none"))), [])
	AssertEqual(0, Lines.Length, "a name only looked at is not reported")
	Picked := ""
	_LMCT_WithCatalogue(Map(), () => Picked := LLM_PickBestInstalledDisplayName(), ["only:1b"])
	AssertEqual("only:1b", Picked, "the only model installed, though the catalogue ignores it")
}
Test("installed models: the catalogue names the tag, and one installed model is enough", _LMNB_CatalogueFirst)

_LMNB_Figures() {
	Ram := 0
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"m","hardware_requirements":{"ollama":{"ram_gb":1}}}'), () => Ram := LLM_GetModelRam("m"))
	AssertEqual(1, Ram, "one gigabyte is a need")
	Info := _LMCT_Info('{"name":"m","parameters":{"total":"8B","active":"1B"}}')
	AssertEqual(1, Info["active_b"], "one billion active parameters")
	AssertEqual(8, _LMCT_Info('{"name":"m","parameters":{"total":"8B"}}')["active_b"], "all of them when the record does not tell")
}
Test("model catalogue: the smallest figures count", _LMNB_Figures)

_LMNB_Unreadable() {
	Lines := []
	_LMCT_WithCatalogue(Map("models.json", "[]"), () => _LMCT_WithSink(Lines, () => _AAG_WithFn(FSRead, (Self, Path) => false,
		() => AssertTrue(LLM_GetModelPresets() is Array, "a file that cannot be read is an empty catalogue"))))
	AssertEqual(0, Lines.Length, "whose text is not to blame")
	Long := "[" . Format("{:0300}", 0)
	_LMCT_WithCatalogue(Map("models.json", Long), () => _LMCT_WithSink(Lines, () => LLM_GetModelPresets()))
	AssertContains(Lines[1], SubStr(Long, 1, 200), "a broken one is reported with its first 200 characters")
	AssertFalse(InStr(Lines[1], SubStr(Long, 1, 201)) > 0, "and no more")
}
Test("model catalogue: a file that cannot be read is not reported as malformed", _LMNB_Unreadable)

_LMNB_Identifiers() {
	Long := Format("{:0199}", 0)
	for Row in [["ollama", "a" . Long, true], ["ollama", "ab" . Long, false], ["ollama", "a/b/c", true], ["ollama", "a/b/c/d", false],
			["mlx", "Owner/Repo", true], ["mlx", "a/b/c", false], ["other", "a/b", false], ["", "a/b", false]]
		AssertEqual(Row[3], LLM_ValidModelIdentifier(Row[1], Row[2]), Row[1] . " " . A_Index)
}
Test("model catalogue: an identifier has a length, a shape and a backend", _LMNB_Identifiers)





; ===============================
; ===============================
; ======= 2/ The Backends =======
; ===============================
; ===============================

; Runs Body with this backends.json, or none, and nothing read before.
_LMNB_WithBackends(Text, Body) {
	global _LLM_BackendBrandsCache
	Saved := LLM_GetBackendBrands()
	try {
		_LLM_BackendBrandsCache := unset
		_LCMN_WithShared(Text == "" ? Map() : Map("backends.json", Text), Body)
	} finally _LLM_BackendBrandsCache := Saved
}

_LMNB_Brands() {
	_LMNB_WithBackends('{"backends":{"x":{"brand":"Ex","emoji":"E"}}}', Read)
	Read() {
		AssertEqual("Ex E", LLM_BackendBrandLabel("x"), "the brand, then its emoji")
		AssertEqual("E", LLM_BackendEmoji("x"))
		AssertEqual("E m:1", LLM_ModelSelectorCaption("x", "m:1"))
		_AAG_WithFn(FSRead, (Self, Path) => false, () => AssertEqual("E", LLM_BackendEmoji("x"), "the file is read once"))
		for Refuse in [LLM_BackendBrandLabel, LLM_BackendEmoji] {
			AssertEqual("No backend 'y' in backends.json.", _LNQF_Refusal(Refuse.Bind("y")))
			AssertEqual("No backend 'Array' in backends.json.", _LNQF_Refusal(Refuse.Bind(["x"])))
			AssertEqual("No backend 'Integer' in backends.json.", _LNQF_Refusal(Refuse.Bind(5)))
		}
		for Text in ["", 5]
			AssertEqual("The model button needs a non-empty model text.", _LNQF_Refusal(LLM_ModelSelectorCaption.Bind("x", Text)))
	}
}
Test("AI backends: each has its brand and emoji", _LMNB_Brands)

_LMNB_BrokenBackends() {
	Table := "_shared/ai/data/backends.json has no backends table.", Entry := "Backend 'x' has no brand or emoji in backends.json."
	for Row in [["", "_shared/ai/data/backends.json is missing."], ["[]", Table], ["{}", Table], ['{"backends":[]}', Table],
			['{"backends":{"x":5}}', Entry], ['{"backends":{"x":{"emoji":"E"}}}', Entry], ['{"backends":{"x":{"brand":"Ex"}}}', Entry],
			['{"backends":{"x":{"brand":5,"emoji":"E"}}}', Entry], ['{"backends":{"x":{"brand":"Ex","emoji":5}}}', Entry]]
		_LMNB_WithBackends(Row[1], Refused.Bind(Row[2]))
	_LMNB_WithBackends("{}", () => _AAG_WithFn(FSRead, (Self, Path) => false, Refused.Bind("_shared/ai/data/backends.json could not be read.")))
	Refused(Reason) {
		AssertEqual(Reason, _LNQF_Refusal(LLM_GetBackendBrands))
	}
}
Test("AI backends: a broken file is refused by its reason", _LMNB_BrokenBackends)
