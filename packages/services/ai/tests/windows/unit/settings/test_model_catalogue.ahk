; tests/unit/ai/settings/test_model_catalogue.ahk

; ==============================================================================
; MODULE: Model Catalogue (Windows)
; DESCRIPTION:
; What the AI menu and the prediction engine read from models.json: the order of
; the providers, the metadata of each model with a neutral value for whatever a
; record leaves out, the Ollama tag behind a stored name and the model picked
; when none is chosen. Small catalogues are written for each case.
;
; ROOT CAUSE ENCODED:
; A record with a field missing, null or of another type must give a row without
; that figure. Read as zero, as text or as another model's value, it advises a
; model the machine cannot run.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body on a shared folder holding these files, with nothing read before.
_LMCT_WithCatalogue(Files, Body, Installed := unset) {
	global _LLM_PresetsCache, _LLM_IndexCache, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	LLM_GetModelIndex()
	Presets := _LLM_PresetsCache, Index := _LLM_IndexCache
	Tags := IsSet(_LLM_InstalledTagsCache) ? _LLM_InstalledTagsCache : 0, At := _LLM_InstalledTagsCacheAt
	try {
		_LLM_PresetsCache := unset, _LLM_IndexCache := unset, _LLM_InstalledTagsCache := unset
		if IsSet(Installed)
			_LLM_InstalledTagsCache := Installed
		_LCMN_WithShared(Files, Body)
	} finally {
		_LLM_PresetsCache := Presets, _LLM_IndexCache := Index, _LLM_InstalledTagsCacheAt := At
		_LLM_InstalledTagsCache := unset
		if Tags is Array
			_LLM_InstalledTagsCache := Tags
	}
}

; A one-family catalogue of these model records.
_LMCT_Json(Models*) {
	Text := ""
	for Model in Models
		Text .= (A_Index == 1 ? "" : ",") . Model
	return Map("models.json", '[{"label":"Maker","families":[{"label":"Family","models":[' . Text . ']}]}]')
}

_LMCT_Joined(List) {
	Text := ""
	for Item in List
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}

; The metadata of a record read through the catalogue.
_LMCT_Info(Record) {
	Info := 0
	_LMCT_WithCatalogue(_LMCT_Json(Record), () => Info := LLM_GetModelInfo("m"))
	return Info
}





; ===================================
; ===================================
; ======= 2/ Reading the file =======
; ===================================
; ===================================

_LMCT_File() {
	for Row in [["{}", "an object"], ['"x"', "a text"], ["[1,", "a cut file"], ["", "an empty file"]]
		_LMCT_WithCatalogue(Map("models.json", Row[1]), Empty.Bind(Row[2] . " is no catalogue"))
	_LMCT_WithCatalogue(Map(), Empty.Bind("a missing file is an empty catalogue"))
	Empty(Message) {
		AssertEqual(0, LLM_GetModelPresets().Length, Message)
	}
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"m"}'), Kept)
	Kept() {
		Presets := LLM_GetModelPresets()
		AssertEqual("Maker", Presets[1]["label"])
		AssertEqual(ObjPtr(Presets), ObjPtr(LLM_GetModelPresets()), "the file is read once")
		AssertEqual(ObjPtr(LLM_GetModelIndex()), ObjPtr(LLM_GetModelIndex()), "so is its index")
	}
}
Test("model catalogue: a missing or malformed file is an empty catalogue", _LMCT_File)

_LMCT_Unreadable() {
	Lines := []
	_LMCT_WithCatalogue(Map("models.json", "[1,"), () => _LMCT_WithSink(Lines, () => LLM_GetModelPresets()))
	AssertEqual(1, Lines.Length, "a broken file is reported once")
	AssertContains(Lines[1], "Failed to load models.json")
	AssertContains(Lines[1], "[1,", "with the start of its text")
}

; Runs Body while the lines of the model registry are collected.
_LMCT_WithSink(Lines, Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := _LOGGER_TEST_SINK
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	LoggerSetTestSink((Line) => InStr(Line, "[LLM.models]", true) ? Lines.Push(Line) : 0)
	try Body.Call()
	finally _LOGGER_TEST_SINK := Saved
}
Test("model catalogue: a broken file is reported with its text", _LMCT_Unreadable)

_LMCT_Index() {
	Odd := '[5,{"label":"A"},{"families":5},{"families":[5,{"label":"F"},{"models":5},'
		. '{"models":[5,{"id":"nameless"},{"name":""},{"name":"b"}]}]},'
		. '{"label":"Second","families":[{"models":[{"name":"a"},{"name":"C"}]}]}]'
	_LMCT_WithCatalogue(Map("models.json", Odd), Body)
	Body() {
		Index := LLM_GetModelIndex()
		AssertEqual(3, Index.Count, "only named models are kept")
		AssertEqual("", Index["b"]["provider"], "a provider without a label")
		AssertEqual("Second", Index["a"]["provider"])
		AssertEqual("a|b|C", _LMCT_Joined(LLM_GetAllModelNames()), "names in alphabetical order, whatever their case")
	}
	AssertEqual(0, _LLM_BuildFlatIndex("x").Count, "no list, no model")
	_LMCT_WithCatalogue(Map(), () => AssertEqual(0, LLM_GetAllModelNames().Length))
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"e"}', '{"name":"d"}', '{"name":"c"}', '{"name":"b"}'),
		() => AssertEqual("b|c|d|e", _LMCT_Joined(LLM_GetAllModelNames()), "a reversed list needs several passes"))
}
Test("model catalogue: every named model is found, the malformed rows are skipped", _LMCT_Index)





; ===========================
; ===========================
; ======= 3/ Metadata =======
; ===========================
; ===========================

_LMCT_Metadata() {
	Full := _LMCT_Info('{"name":"m","type":"completion","urls":{"ollama":"https://ollama.com/library/qwen3:4b",'
		. '"mlx":"https://huggingface.co/mlx-community/Qwen3-4B"},"parameters":{"total":"30.53B","active":"750M"},'
		. '"capabilities":{"speed_tok_s":42},"hardware_requirements":{"ollama":{"ram_gb":5.5,"download_gb":2.6},"mlx":{"ram_gb":4}}}')
	for Pair in [["ollama", "qwen3:4b"], ["mlx", "Qwen3-4B"], ["type", "completion"], ["params_b", 30.53], ["active_b", 0.75],
			["ram_gb", 5.5], ["disk_gb", 2.6], ["speed_tok_s", 42], ["provider", "Maker"]]
		AssertEqual(Pair[2], Full[Pair[1]], Pair[1])
	for Record in ['{"name":"m"}', '{"name":"m","urls":5,"parameters":5,"capabilities":5,"hardware_requirements":5}',
			'{"name":"m","urls":{},"parameters":{},"capabilities":{},"hardware_requirements":{"ollama":5,"mlx":5}}',
			'{"name":"m","urls":{"ollama":null,"mlx":null},"parameters":{"total":null},'
			. '"hardware_requirements":{"ollama":{"ram_gb":null,"download_gb":null},"mlx":{"ram_gb":"8"}}}'] {
		Info := _LMCT_Info(Record)
		for Pair in [["ollama", ""], ["mlx", ""], ["type", "chat"], ["params_b", 0.0], ["active_b", 0.0], ["ram_gb", 0.0],
				["disk_gb", 0.0], ["speed_tok_s", 0]]
			AssertEqual(Pair[2], Info[Pair[1]], Pair[1] . " of " . Record)
	}
}
Test("model catalogue: each figure is read, and is neutral when the record lacks it", _LMCT_Metadata)

_LMCT_Memory() {
	Need := (Json) => _LMCT_Info('{"name":"m","hardware_requirements":' . Json . '}')["ram_gb"]
	AssertEqual(4, Need.Call('{"mlx":{"ram_gb":4}}'), "the MLX figure stands in for a missing one")
	AssertEqual(4, Need.Call('{"ollama":{"ram_gb":null},"mlx":{"ram_gb":4}}'), "or for a null one")
	AssertEqual(6, Need.Call('{"ollama":{"ram_gb":6},"mlx":{"ram_gb":4}}'), "Ollama's own comes first")
	AssertEqual(0.0, _LMCT_Info('{"name":"m","hardware_requirements":{"mlx":{"download_gb":3}}}')["disk_gb"],
		"the MLX download is not what Ollama stores")
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"m","hardware_requirements":{"ollama":{"ram_gb":6}}}', '{"name":"n"}'), Getter)
	Getter() {
		AssertEqual(6, LLM_GetModelRam("m"))
		AssertEqual(0, LLM_GetModelRam("n"))
		AssertEqual(0, LLM_GetModelRam("unknown"))
		AssertEqual("0", String(LLM_GetModelRam("unknown")), "an unknown need is a plain zero")
	}
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"m","hardware_requirements":{"ollama":{"ram_gb":-4}}}'),
		() => AssertEqual(0, LLM_GetModelRam("m"), "a negative figure is no need"))
}
Test("model catalogue: the memory a model needs", _LMCT_Memory)

_LMCT_Billions() {
	for Row in [["30.53B", 30.53], ["3b", 3], ["750M", 0.75], ["750 m", 0.75], ["500K", 0.0005], ["2 k", 0.000002], ["7", 7], ["1.5", 1.5], ["7 B (MoE)", 7],
			["", 0.0], ["N/A", 0.0], ["about 3B", 0.0], [".5B", 0.0], [Map(), 0.0], [[], 0.0]]
		AssertEqual(Row[2], _LLM_ParseBillions(Row[1]), "parameters, case " . A_Index)
	for Row in [["https://x/y/tag:1b", "tag:1b"], ["/a", "a"], ["https://x/y/", ""], ["tag", ""], ["", ""]] {
		AssertEqual(Row[2], _LLM_TagFromUrl(Row[1]), "tag of <" . Row[1] . ">")
		AssertEqual(Row[2], LLM_ExtractTagFromURL(Row[1]), "typed address <" . Row[1] . ">")
	}
	AssertEqual("", _LLM_TagFromUrl(Map()), "an address that is no text")
	for Row in [[0, true], [1.5, true], ["5", false], ["", false], [JSON_NULL, false], [[], false]]
		AssertEqual(Row[2], _LLM_IsNumber(Row[1]), "number, case " . A_Index)
}
Test("model catalogue: parameter counts and tags", _LMCT_Billions)

_LMCT_Unknown() {
	_LMCT_WithCatalogue(_LMCT_Json('{"name":"m"}'), Body)
	Body() {
		Info := LLM_GetModelInfo("absent")
		AssertEqual(8, Info.Count, "every field can be read")
		for Pair in [["ollama", ""], ["mlx", ""], ["type", "chat"], ["params_b", 0.0], ["active_b", 0.0], ["ram_gb", 0.0],
				["disk_gb", 0.0], ["speed_tok_s", 0]]
			AssertEqual(Pair[2], Info[Pair[1]], Pair[1] . " of an unknown model")
	}
}
Test("model catalogue: an unknown model has neutral metadata", _LMCT_Unknown)
