; tests/unit/ai/settings/test_installed_models.ahk

; ==============================================================================
; MODULE: Installed Models (Windows)
; DESCRIPTION:
; Which Ollama tag a stored model name stands for, which models count as
; installed, and the one picked when the chosen model is absent. The list of
; installed tags is the snapshot the background probe leaves, never a request.
;
; ROOT CAUSE ENCODED:
; config.toml may hold a catalogue name, a raw tag or either in another case. A
; name sent as it is to Ollama answers « model not found » on every prediction.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Names and tags =======
; =================================
; =================================

_LMIN_Catalogue() {
	return _LMCT_Json('{"name":"Qwen 4B","urls":{"ollama":"https://ollama.com/library/qwen3:4b"}}',
		'{"name":"Bare"}', '{"name":"Alpha","urls":{"ollama":"https://ollama.com/library/alpha:1b"}}')
}

_LMIN_Resolve() {
	Lines := []
	_LMCT_WithCatalogue(_LMIN_Catalogue(), Body, ["Mistral:7B", "bare"])
	Body() {
		for Row in [["", ""], ["Qwen 4B", "qwen3:4b"], ["qwen 4b", "qwen3:4b"], ["mistral:7b", "Mistral:7B"], ["Mistral:7B", "Mistral:7B"],
				["Bare", "bare"], ["BARE", "bare"], ["nothing", "nothing"]]
			AssertEqual(Row[2], LLM_ResolveOllamaTag(Row[1]), "tag of <" . Row[1] . ">")
		_LMCT_WithSink(Lines, () => (LLM_ResolveOllamaTag("Qwen 4B"), LLM_IsModelInstalled("nothing")))
		AssertEqual(0, Lines.Length, "a known name, or a menu row, warns of nothing")
		_LMCT_WithSink(Lines, () => LLM_ResolveOllamaTag(""))
		AssertEqual(0, Lines.Length, "no model chosen is no unknown model")
		_LMCT_WithSink(Lines, () => LLM_ResolveOllamaTag("nothing"))
		AssertEqual(1, Lines.Length, "a request for an unknown model says so")
		AssertContains(Lines[1], "Unknown model 'nothing'")
	}
	_LMCT_WithCatalogue(_LMIN_Catalogue(), () => AssertEqual("bare", LLM_ResolveOllamaTag("bare"),
		"a catalogue row without a tag gives the name back"), [])
}
Test("installed models: a stored name gives the tag Ollama knows", _LMIN_Resolve)

_LMIN_Installed() {
	_LMCT_WithCatalogue(_LMIN_Catalogue(), Body, ["other", "QWEN3:4B"])
	Body() {
		AssertEqual(true, LLM_IsModelInstalled("Qwen 4B"), "the case of a tag does not count")
		AssertEqual(true, LLM_IsModelInstalled("other"), "a raw tag")
		AssertEqual(false, LLM_IsModelInstalled("Alpha"))
		AssertEqual(false, LLM_IsModelInstalled(""))
	}
	_LMCT_WithCatalogue(_LMIN_Catalogue(), () => AssertEqual(false, LLM_IsModelInstalled("Qwen 4B")))
	_LMCT_WithCatalogue(_LMIN_Catalogue(), () => AssertEqual(false, LLM_IsModelInstalled(""),
		"a nameless row of the list installs no model"), ["other", ""])
}
Test("installed models: a model is installed when its tag is listed", _LMIN_Installed)





; ===================================
; ===================================
; ======= 2/ The model picked =======
; ===================================
; ===================================

; Runs Body with this chosen default; unset leaves no defaults loaded.
_LMIN_WithDefault(Model, Body) {
	global LLM_Defaults
	_LSDF_KeepDefaults(Changed)
	Changed() {
		LLM_Defaults := Map("llm_model", Model)
		Body.Call()
	}
}

_LMIN_Pick() {
	global _LLM_LOCAL_DEFAULTS
	for Row in [
		["Qwen 4B", ["alpha:1b", "qwen3:4b"], "Qwen 4B", "the default when it is installed"],
		["Bare", ["z", "qwen3:4b", "alpha:1b"], "Alpha", "else the first installed one of the catalogue"],
		["Bare", ["z", "y"], "z", "else the first installed tag"],
		["Bare", [], "", "else none"],
		["mutated", ["z", "mutated"], "mutated", "a default the catalogue lacks counts when installed"],
		["", ["qwen3:4b"], "Qwen 4B", "an empty default is no choice"],
	]
		_LMIN_WithDefault(Row[1], _LMCT_WithCatalogue.Bind(_LMIN_Catalogue(), Picks.Bind(Row[3], Row[4]), Row[2]))
	Picks(Expected, Message) {
		AssertEqual(Expected, LLM_PickBestInstalledDisplayName(), Message)
	}
	_LSDF_KeepDefaults(_LMCT_WithCatalogue.Bind(_LMIN_Catalogue(), WithoutKey, ["alpha:1b", "qwen3:4b"]))
	WithoutKey() {
		global LLM_Defaults
		SavedLocal := _LLM_LOCAL_DEFAULTS["llm_model"]
		try {
			LLM_Defaults := Map(), _LLM_LOCAL_DEFAULTS["llm_model"] := "Qwen 4B"
			AssertEqual("Qwen 4B", LLM_PickBestInstalledDisplayName(), "the driver's own default when the map lacks it")
			LLM_Defaults := unset
			AssertEqual("Qwen 4B", LLM_PickBestInstalledDisplayName(), "or when none is loaded")
		} finally _LLM_LOCAL_DEFAULTS["llm_model"] := SavedLocal
	}
}
Test("installed models: the default first, then the catalogue, then any tag", _LMIN_Pick)





; ===============================
; ===============================
; ======= 3/ The snapshot =======
; ===============================
; ===============================

_LMIN_Snapshot() {
	_LMCT_WithCatalogue(Map(), Body)
	Body() {
		global _LLM_InstalledTagsCacheAt
		AssertEqual(false, LLM_InstalledTagsCacheReady(), "nothing was listed yet")
		AssertEqual(0, _LLM_GetInstalledTagsCached().Length)
		_LLM_InstalledTagsCacheAt := 0
		LLM_SetInstalledTagsCache(["a", "b"])
		AssertEqual(true, LLM_InstalledTagsCacheReady())
		AssertEqual("a|b", _LMCT_Joined(_LLM_GetInstalledTagsCached()))
		AssertTrue(_LLM_InstalledTagsCacheAt > 0, "the refresh is dated")
		LLM_SetInstalledTagsCache("no list")
		AssertEqual(0, _LLM_GetInstalledTagsCached().Length, "an answer that is no list means none")
		AssertEqual(true, LLM_InstalledTagsCacheReady(), "which is an answer all the same")
	}
	for Row in [[["a", "b"], ["b", "a"], false], [["a"], ["a", "b"], true], [["a", "b"], ["a"], true], [["a", "b"], ["a", "c"], true], [[], [], false],
			["", [], true], [[], "", true]]
		AssertEqual(Row[3], _LLM_InstalledTagsListChanged(Row[1], Row[2]), "changed, case " . A_Index)
}
Test("installed models: the snapshot is dated, and its order does not count", _LMIN_Snapshot)

; Read as this file loads, before any test dates a list or loads the timings.
global _LMIN_AT_START := _LLM_InstalledTagsCacheAt . " " . LLM_INSTALLED_CACHE_TTL_MS

_LMIN_AtStart() {
	global _LMIN_AT_START
	AssertEqual("0 0", _LMIN_AT_START, "a driver that just started has no list to trust, however recent its clock")
}
Test("installed models: no list counts as fresh at start", _LMIN_AtStart)
