; tests/support/layer_vocabulary.ahk

; ==============================================================================
; MODULE: Layer Vocabulary Fixture
; DESCRIPTION:
; A small key registry and layer vocabulary for the layer tests, and the answer
; of the loader written as text. The shipped files change with the catalogue;
; these stay, and hold one case of every rule the loader applies.
; ==============================================================================

#Requires AutoHotkey v2.0

; @returns {Map} A decoded key registry.
TestLayerRegistry() {
	Keys := Map()
	for Code in ["KeyA", "KeyB", "KeyC", "Home", "End", "ArrowLeft"]
		Keys[Code] := Map("kind", "key")
	Keys["WheelUp"] := Map("kind", "wheel")
	Keys["MouseBack"] := Map("kind", "mouse_button")
	return Map("keys", Keys)
}

; @returns {Map} The vocabulary's sections, as the shared TOML helper returns them.
TestLayerSections() {
	return Map(
		"_meta", Map("layers_schema_version", 7, "user_file", "my-layers.toml",
			"platforms", ["windows", "macos", "linux"], "modifier_order", ["ctrl", "alt", "shift", "meta", "fn"]),
		"primary_modifier", Map("windows", "ctrl", "macos", "meta", "linux", "ctrl"),
		"call_handlers", Map("windows", ["maximize_window"], "macos", [], "linux", []),
		"editor", Map("groups", ["cursor"]),
		"parameters.repeat_count", Map("min", 2, "max", 40, "platforms", ["windows", "macos"], "reason_key", "reason.count"),
		"modifiers.fn", Map("platforms", ["macos"], "reason_key", "reason.fn"),
		"modifiers.alt", Map("platforms", ["windows", "macos"]),
		"source_kinds.wheel", Map("platforms", ["windows", "macos"], "reason_key", "reason.wheel"),
		"source_kinds.mouse_button", Map("platforms", ["windows"]),
		"actions.word_left", Map("all", "keystroke:ctrl+ArrowLeft", "macos", "keystroke:alt+ArrowLeft", "repeatable", 1),
		"actions.doc_start", Map("all", "keystroke:shift+primary+Home", "repeatable", 0),
		"actions.end_home", Map("all", "keystroke:End,ctrl+Home"),
		"actions.maximize", Map("windows", "call:maximize_window", "repeatable", 1, "reason_key", "reason.maximize"),
		"actions.nothing", Map("all", "none", "repeatable", 1),
		"actions.linux_only", Map("linux", "none"),
		"actions.Odd-Id", Map("all", "none"))
}

; @returns {Map} The loader context of the two above.
TestLayerContext() => KeymapLayers_NewContext(TestLayerRegistry(), TestLayerSections())

; What the loader answered, one line per error then one per bound key, joined
; with " / ": "code|layer|section|key|reason: detail" and
; "layer.key = resolution (action) from value".
; @param Result {Map} A KeymapLayers_Load answer.
; @returns {String} The lines, "nothing" for an empty and accepted file.
TestLayerAnswer(Result) {
	Out := ""
	for Err in Result["errors"]
		Out .= " / " . KeymapLayers_ErrorSignature(Err) . ": " . Err["detail"]
	for LayerId, Bindings in Result["layers"] {
		for Code, Resolution in Bindings
			Out .= " / " . LayerId . "." . Code . " = " . KeymapLayers_FormatResolution(Resolution)
				. " (" . Resolution.Get("action", "-") . ") from " . Result["written"][LayerId][Code]
	}
	if (Result["ok"] != (Result["errors"].Length == 0))
		Out .= " / ok=" . Result["ok"]
	return Out == "" ? "nothing" : SubStr(Out, 4)
}

; Writes a registry of two keys and a vocabulary of one action under Dir, where
; the driver's shared folder holds them.
; @param Dir {String} An existing folder.
TestLayerWriteShared(Dir) {
	DirCreate(Dir . "\layouts\data\keycodes")
	FileAppend('{"keys": {"KeyZ": {"kind": "key", "ahk": "SC02C", "ahk_send": null}, '
		. '"Wheel": {"kind": "wheel", "ahk": "WheelUp", "ahk_send": "WheelUp"}}}',
		Dir . "\layouts\data\keycodes\physical_keys.json", "UTF-8-RAW")
	FileAppend('[_meta]`nlayers_schema_version = 1`nuser_file = "mine.toml"`nplatforms = ["windows"]`n'
		. 'modifier_order = ["ctrl"]`n[primary_modifier]`nwindows = "ctrl"`n[call_handlers]`nwindows = []`n'
		. '[parameters.repeat_count]`nplatforms = ["windows"]`nmin = 1`nmax = 9`n[actions.a]`nall = "none"`n',
		Dir . "\layouts\data\layer_actions.toml", "UTF-8-RAW")
}

; The message and origin of the error Body throws, "" when it throws none.
; @param Body {Func} Called without argument.
; @returns {String} "type at function: message".
TestLayerThrown(Body) {
	try
		Body.Call()
	catch Error as Err
		return Type(Err) . " at " . Err.What . ": " . Err.Message
	return ""
}
