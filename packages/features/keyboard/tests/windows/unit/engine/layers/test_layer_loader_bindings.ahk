; packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_bindings.ahk

; ==============================================================================
; MODULE: Layer Loader Binding Tests
; DESCRIPTION:
; What each binding a user may write in a layer file resolves to on one system,
; and the exact answer for each one the driver refuses: its code, its place, the
; reason the menu shows and the sentence the log carries. The vocabulary is the
; small one of support/layer_vocabulary.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk

; The answer for a file that binds one key.
_LYB_One(Os, Code, Value, Ctx := TestLayerContext()) {
	return TestLayerAnswer(KeymapLayers_Load(Os, Ctx,
		'[_meta]`nschema_version = 7`n[layers.nav.all]`n' . Code . " = " . Value . "`n"))
}





; ====================================
; ====================================
; ======= 1/ Accepted bindings =======
; ====================================
; ====================================

_LYB_AcceptedBindings() {
	Rows := [
		["windows", "word_left", "keystroke:ctrl+ArrowLeft@repeat (word_left)"],
		["linux", "word_left", "keystroke:ctrl+ArrowLeft@repeat (word_left)"],
		["macos", "word_left", "keystroke:alt+ArrowLeft@repeat (word_left)"],
		["windows", "doc_start", "keystroke:ctrl+shift+Home (doc_start)"],
		["macos", "doc_start", "keystroke:shift+meta+Home (doc_start)"],
		["windows", "end_home", "keystroke:End,ctrl+Home (end_home)"],
		["windows", "maximize", "call:maximize_window@repeat (maximize)"],
		["windows", "nothing", "none (nothing)"],
		["linux", "linux_only", "none (linux_only)"],
		["windows", "repeat_count:2", "repeat_count:2 (-)"],
		["macos", "repeat_count:40", "repeat_count:40 (-)"],
		["windows", "repeat_count:0000000000000000005", "repeat_count:5 (-)"],
		["windows", "keystroke:KeyB", "keystroke:KeyB ()"],
		["windows", "keystroke:shift+ctrl+KeyB,KeyC", "keystroke:ctrl+shift+KeyB,KeyC ()"],
		["windows", "keystroke:primary+ctrl+KeyB", "keystroke:ctrl+KeyB ()"],
		["macos", "keystroke:primary+KeyB", "keystroke:meta+KeyB ()"],
		["macos", "keystroke:fn+alt+KeyB", "keystroke:alt+fn+KeyB ()"]]
	for Row in Rows
		AssertEqual("nav.KeyA = " . Row[3] . " from " . Row[2], _LYB_One(Row[1], "KeyA", '"' . Row[2] . '"'),
			Row[2] . " on " . Row[1])
	AssertEqual("nav.WheelUp = none (nothing) from nothing", _LYB_One("windows", "WheelUp", '"nothing"'),
		"the wheel is a layer key where the vocabulary says so")
	AssertEqual("nav.MouseBack = none (nothing) from nothing", _LYB_One("windows", "MouseBack", '"nothing"'))
}
Test("layer loader: each accepted binding resolves for its system", _LYB_AcceptedBindings)

; The shared Lua format_resolution writes the same text.
_LYB_SequenceWithoutAChord() {
	AssertEqual("keystroke:@repeat",
		KeymapLayers_FormatResolution(Map("kind", "keystroke", "chords", [], "repeatable", true)))
}
Test("layer loader: a sequence without a chord is written as an empty one", _LYB_SequenceWithoutAChord)

; The hotkey table reads the kind and the repeat flag, not the text form above.
_LYB_ResolutionFields() {
	File := '[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = "keystroke:KeyB"`nKeyB = "nothing"`nKeyC = "word_left"`n'
	Keys := KeymapLayers_Load("windows", TestLayerContext(), File)["layers"]["nav"]
	AssertEqual("keystroke", Keys["KeyA"]["kind"])
	AssertFalse(Keys["KeyA"]["repeatable"], "a chord written by hand is sent once")
	AssertEqual("none", Keys["KeyB"]["kind"])
	AssertFalse(Keys["KeyB"]["repeatable"], "doing nothing is never repeated, whatever the vocabulary says")
	AssertTrue(Keys["KeyC"]["repeatable"], "an action follows its vocabulary")
}
Test("layer loader: a resolution carries its kind and whether a count repeats it", _LYB_ResolutionFields)

_LYB_LongestCount() {
	Sections := TestLayerSections()
	Sections["parameters.repeat_count"]["max"] := 999999999999999
	Ctx := KeymapLayers_NewContext(TestLayerRegistry(), Sections)
	AssertEqual("nav.KeyA = repeat_count:999999999999999 (-) from repeat_count:999999999999999",
		_LYB_One("windows", "KeyA", '"repeat_count:999999999999999"', Ctx), "fifteen digits are held exactly")
	AssertEqual("invalid_parameter|nav|all|KeyA|: repeat_count takes an integer from 2 to 999999999999999",
		_LYB_One("windows", "KeyA", '"repeat_count:18446744073709551620"', Ctx),
		"a count too long for a number must not wrap round into range")
}
Test("layer loader: a repeat count is read exactly up to fifteen digits, never wrapped", _LYB_LongestCount)





; ===================================
; ===================================
; ======= 2/ Refused bindings =======
; ===================================
; ===================================

_LYB_RefusedBindings() {
	Count := "invalid_parameter|nav|all|KeyA|: repeat_count takes an integer from 2 to 40"
	Unavailable := "unavailable_on_os|nav|all|KeyA|"
	Rows := [
		["windows", 5, "invalid_value_type|nav|all|KeyA|: a binding must be a string"],
		["windows", '"fly"', "unknown_action|nav|all|KeyA|: 'fly' is not a layer action"],
		["windows", '"Odd-Id"', "unknown_action|nav|all|KeyA|: 'Odd-Id' is not a layer action"],
		["windows", '"jump:KeyB"', "unknown_action|nav|all|KeyA|: 'jump:' is not a binding form"],
		["windows", '"repeat_count:1"', Count], ["windows", '"repeat_count:41"', Count],
		["windows", '"repeat_count:"', Count], ["windows", '"repeat_count:3x"', Count],
		["windows", '"keystroke:"', "invalid_keystroke|nav|all|KeyA|: empty chord in ''"],
		["windows", '"keystroke:KeyB,,KeyC"', "invalid_keystroke|nav|all|KeyA|: empty chord in 'KeyB,,KeyC'"],
		["windows", '"keystroke:ctrl+"', "invalid_keystroke|nav|all|KeyA|: empty chord in 'ctrl+'"],
		["windows", '"keystroke:Nope"',
			"invalid_keystroke|nav|all|KeyA|: 'Nope' is not a keyboard key in the physical-key registry"],
		["windows", '"keystroke:WheelUp"',
			"invalid_keystroke|nav|all|KeyA|: 'WheelUp' is not a keyboard key in the physical-key registry"],
		["windows", '"keystroke:hyper+KeyB"', "invalid_keystroke|nav|all|KeyA|: unknown modifier 'hyper'"],
		["windows", '"keystroke:ctrl+ctrl+KeyB"', "invalid_keystroke|nav|all|KeyA|: modifier 'ctrl' named twice"],
		["windows", '"keystroke:fn+KeyB"', Unavailable . "reason.fn: modifier 'fn' does not exist on windows"],
		["linux", '"keystroke:alt+KeyB"', Unavailable . ": modifier 'alt' does not exist on linux"],
		["linux", '"repeat_count:5"', Unavailable . "reason.count: repeat_count does not exist on linux"],
		["linux", '"maximize"', Unavailable . "reason.maximize: action 'maximize' has no resolution on linux"],
		["windows", '"linux_only"', Unavailable . ": action 'linux_only' has no resolution on windows"]]
	for Row in Rows
		AssertEqual(Row[3], _LYB_One(Row[1], "KeyA", Row[2]), Row[2] . " on " . Row[1])
	AssertEqual("unavailable_on_os|nav|all|WheelUp|reason.wheel: a wheel input cannot be a layer key on linux",
		_LYB_One("linux", "WheelUp", '"nothing"'))
	AssertEqual("unavailable_on_os|nav|all|MouseBack|: a mouse_button input cannot be a layer key on macos",
		_LYB_One("macos", "MouseBack", '"nothing"'))
	Sections := TestLayerSections()
	Sections["parameters.repeat_count"].Delete("reason_key")
	AssertEqual(Unavailable . ": repeat_count does not exist on linux",
		_LYB_One("linux", "KeyA", '"repeat_count:5"', KeymapLayers_NewContext(TestLayerRegistry(), Sections)))
}
Test("layer loader: each refused binding says why, where and with which reason", _LYB_RefusedBindings)

_LYB_BrokenActionsStopTheLoader() {
	Rows := Map(
		"call:explode", "_KL_ParseResolution: Vocabulary resolution call:explode is not declared for windows.",
		"sing:la", "_KL_ParseResolution: Vocabulary resolution 'sing:la' is not keystroke:, call: or none.",
		"keystroke:hyper+Home",
			"_KL_ParseResolution: Vocabulary resolution 'keystroke:hyper+Home': unknown modifier 'hyper'",
		"keystroke:fn+Home", "_KL_ResolveBinding: Vocabulary action 'broken' uses an unavailable modifier on windows.")
	for Resolution, Message in Rows {
		Sections := TestLayerSections()
		Sections["actions.broken"] := Map("all", Resolution)
		Ctx := KeymapLayers_NewContext(TestLayerRegistry(), Sections)
		AssertEqual("Error at " . Message, TestLayerThrown(_LYB_One.Bind("windows", "KeyA", '"broken"', Ctx)), Resolution)
	}
}
Test("layer loader: an action the driver ships broken throws instead of binding nothing", _LYB_BrokenActionsStopTheLoader)

; The parts answer "" beside a named problem, and clear a problem left by an
; earlier key: the loader reuses one variable from key to key.
_LYB_PartsAnswerNothingOnRefusal() {
	Ctx := TestLayerContext()
	for Value in [5, "fly", "jump:x", "repeat_count:x", "keystroke:Nope"] {
		AssertEqual("", _KL_ParseBinding(Value, Ctx, &Code, &Detail), "'" . Value . "' is no binding")
		AssertTrue(Code != "" && Detail != "", "'" . Value . "' has a code and a sentence")
	}
	AssertEqual("action", _KL_ParseBinding("nothing", Ctx, &Code, &Detail)["type"], "a catalogue action is named one")
	AssertEqual("|", Code . "|" . Detail, "a good binding clears the last refusal")
	for Text in ["", ",KeyB", "Nope", "hyper+KeyB", "ctrl+ctrl+KeyB"] {
		AssertEqual("", _KL_ParseChords(Text, Ctx, &Problem), "'" . Text . "' is no chord")
		AssertTrue(Problem != "")
	}
	Chords := _KL_ParseChords("fn+KeyB", Ctx, &Problem)
	AssertEqual("", Problem, "a good chord clears the last problem")
	AssertEqual("", _KL_ResolveChords(Chords, "windows", Ctx, &Unavailable))
	AssertEqual("reason.fn", Unavailable["reason_key"])
	AssertEqual(1, _KL_ResolveChords(Chords, "macos", Ctx, &Unavailable).Length)
	AssertEqual("", Unavailable, "a chord the system has clears the last absence")
	for Binding in [Map("type", "repeat_count", "count", 5), Map("type", "keystroke", "chords", Chords),
		Map("type", "action", "id", "maximize")] {
		AssertEqual("", _KL_ResolveBinding(Binding, "linux", Ctx, &Unavailable), "binding " . A_Index . " has no Linux form")
		AssertTrue(Unavailable is Map, "binding " . A_Index . " says why")
	}
	AssertTrue(_KL_ResolveBinding(Map("type", "action", "id", "nothing"), "linux", Ctx, &Unavailable) is Map)
	AssertEqual("", Unavailable, "a binding the system has clears the last absence")
	AssertEqual("", _KL_SourceUnavailable("KeyA", "linux", Ctx), "a keyboard key is a layer key everywhere")
	AssertEqual("", _KL_SourceUnavailable("WheelUp", "macos", Ctx))
}
Test("layer loader: a refused part answers nothing, a good one clears the last problem", _LYB_PartsAnswerNothingOnRefusal)





; =================================
; =================================
; ======= 3/ The whole file =======
; =================================
; =================================

_LYB_FileLevelAnswers() {
	Meta := "[_meta]`nschema_version = 7`n"
	Rows := [
		["", "nothing"], ["# only a comment`n", "nothing"], [Meta, "nothing"], [Meta . "[layers]`n", "nothing"],
		['[layers.nav.all]`nKeyA = "nothing"`n', "schema_version_missing||||: [_meta].schema_version is required"],
		["_meta = 3`n", "schema_version_missing||||: [_meta].schema_version is required"],
		["[_meta]`nversion = 7`n", "schema_version_missing||||: [_meta].schema_version is required"],
		["[_meta]`nschema_version = 8`n", "schema_version_unsupported||||: schema_version 8 is not 7"],
		['[_meta]`nschema_version = "7"`n', "schema_version_unsupported||||: schema_version 7 is not 7"],
		["[_meta]`nschema_version = true`n", "schema_version_unsupported||||: schema_version TOML_Bool is not 7"],
		[Meta . 'author = "me"`n[Layers]`n',
			"unknown_field||_meta|author|: [_meta].author is not a field / unknown_field|||Layers|: top-level 'Layers' is not a field"],
		["layers = 5`n" . Meta, "invalid_value_type|||layers|: 'layers' must be a table"],
		[Meta . "[layers.Nav.all]`n", "invalid_layer_id|Nav|||: layer id 'Nav' must be snake_case"],
		[Meta . "[layers]`nnav = 5`n", "invalid_value_type|nav|||: a layer must be a table"],
		[Meta . "[layers.nav.beos]`n", "unknown_layer_section|nav|beos||: 'beos' is not a layer section"],
		[Meta . "[layers.nav]`nall = 5`n", "invalid_value_type|nav|all||: a layer section must be a table"],
		[Meta . '[layers.nav.all]`nKeyQ = "nothing"`n',
			"unknown_key|nav|all|KeyQ|: 'KeyQ' is not in the physical-key registry"]]
	for Row in Rows
		AssertEqual(Row[2], TestLayerAnswer(KeymapLayers_Load("windows", TestLayerContext(), Row[1])), "file " . A_Index)
	Absent := KeymapLayers_Load("windows", TestLayerContext())
	AssertEqual("nothing", TestLayerAnswer(Absent), "no file at all")
	AssertEqual(0, Absent["written"].Count)
}
Test("layer loader: each file-level mistake has its own answer", _LYB_FileLevelAnswers)

; One wrong line costs that line and nothing else, and the section of the system
; wins over the common one even when its own entry is wrong.
_LYB_OneWrongLineCostsItself() {
	File := '[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = "nothing"`nKeyB = "nothing"`nKeyC = "nothing"`n'
		. 'KeyQ = "nothing"`n[layers.nav.windows]`nKeyB = "word_left"`nKeyC = "fly"`n[layers.nav.linux]`nKeyA = "word_left"`n'
		. '[layers.nav.beos]`n[layers.other.windows]`nHome = "maximize"`n[layers.third]`nall = 5`nwindows = 6`n[layers.Bad]`n'
	Loaded := KeymapLayers_Load("windows", TestLayerContext(), File)
	AssertEqual("invalid_layer_id|Bad|||: layer id 'Bad' must be snake_case"
		. " / unknown_key|nav|all|KeyQ|: 'KeyQ' is not in the physical-key registry"
		. " / unknown_layer_section|nav|beos||: 'beos' is not a layer section"
		. " / unknown_action|nav|windows|KeyC|: 'fly' is not a layer action"
		. " / invalid_value_type|third|all||: a layer section must be a table"
		. " / invalid_value_type|third|windows||: a layer section must be a table"
		. " / nav.KeyA = none (nothing) from nothing"
		. " / nav.KeyB = keystroke:ctrl+ArrowLeft@repeat (word_left) from word_left"
		. " / other.Home = call:maximize_window@repeat (maximize) from maximize", TestLayerAnswer(Loaded))
	AssertEqual(2, Loaded["written"]["nav"].Count, "only the keys that work are kept as written")
	AssertEqual(0, Loaded["layers"]["third"].Count)
	AssertEqual("unavailable_on_os|nav|linux|KeyA|reason.maximize: action 'maximize' has no resolution on linux",
		TestLayerAnswer(KeymapLayers_Load("linux", TestLayerContext(),
			'[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = "nothing"`n[layers.nav.linux]`nKeyA = "maximize"`n')),
		"an entry the system cannot run never falls back to the common one, and names its own section")
}
Test("layer loader: one wrong line costs that line, the system's section wins", _LYB_OneWrongLineCostsItself)

_LYB_RejectionEmptiesTheAnswer() {
	Result := Map("ok", true, "errors", [], "layers", Map("nav", Map()))
	Same := _KL_Reject(Result, _KL_Error("code", "layer", "section", "key", "why"))
	AssertTrue(Same == Result, "the caller returns what it was given")
	AssertEqual(0, Result["layers"].Count, "a rejected file binds nothing")
	AssertFalse(Result["ok"])
	AssertEqual("code|layer|section|key|", KeymapLayers_ErrorSignature(Result["errors"][1]))
}
Test("layer loader: rejecting a file drops every layer it had", _LYB_RejectionEmptiesTheAnswer)
