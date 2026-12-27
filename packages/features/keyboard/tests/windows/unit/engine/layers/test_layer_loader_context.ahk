; packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_context.ahk

; ==============================================================================
; MODULE: Layer Loader Context Tests
; DESCRIPTION:
; The files the driver ships beside its layers: a key registry and a vocabulary.
; A field that is missing or of the wrong kind stops the loader with the name of
; what is wrong, before a layer could load with keys silently missing. Then the
; user's own file: where it lives, and what an absent or locked one answers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk





; =======================================
; =======================================
; ======= 1/ A damaged vocabulary =======
; =======================================
; =======================================

; The context built after one change of the vocabulary: Section missing when Field
; is "", else Section[Field] removed, or set to Value.
_LYC_Damaged(Section, Field, Value?) {
	Sections := TestLayerSections()
	if (Field == "") {
		if IsSet(Value)
			Sections[Section] := Value
		else
			Sections.Delete(Section)
	} else if IsSet(Value)
		Sections[Section][Field] := Value
	else
		Sections[Section].Delete(Field)
	return KeymapLayers_NewContext(TestLayerRegistry(), Sections)
}

_LYC_EveryDamageIsNamed() {
	FromContext := "Error at KeymapLayers_NewContext: The layer vocabulary"
	FromSection := "Error at _KL_RequireSection: The layer vocabulary"
	NoField := FromContext . " lacks layers_schema_version or user_file."
	NoCount := FromContext . " has no usable [parameters.repeat_count]."
	Count := "parameters.repeat_count"
	Rows := []
	for Name in ["_meta", "primary_modifier", "call_handlers", Count] {
		Rows.Push([FromSection . " has no [" . Name . "] section.", Name, ""])
		Rows.Push([FromSection . " has no [" . Name . "] section.", Name, "", "text"])
	}
	for Field in ["platforms", "modifier_order"] {
		Rows.Push([FromContext . " has no [_meta]." . Field . ".", "_meta", Field])
		Rows.Push([FromContext . " has no [_meta]." . Field . ".", "_meta", Field, "windows"])
		Rows.Push([FromContext . " has no [_meta]." . Field . ".", "_meta", Field, []])
	}
	Rows.Push([NoField, "_meta", "layers_schema_version"], [NoField, "_meta", "layers_schema_version", "7"],
		[NoField, "_meta", "user_file"], [NoField, "_meta", "user_file", 5], [NoField, "_meta", "user_file", ""],
		[NoCount, Count, "min"], [NoCount, Count, "min", "2"], [NoCount, Count, "max"], [NoCount, Count, "max", "40"],
		[NoCount, Count, "platforms"], [NoCount, Count, "platforms", "windows"],
		[FromContext . " has no primary modifier for macos.", "primary_modifier", "macos"],
		[FromContext . " has no primary modifier for macos.", "primary_modifier", "macos", "hyper"],
		[FromContext . " has no call-handler list for linux.", "call_handlers", "linux"],
		[FromContext . " has no call-handler list for linux.", "call_handlers", "linux", "maximize_window"],
		[FromContext . "'s [modifiers.fn] has no platforms list.", "modifiers.fn", "platforms"],
		[FromContext . "'s [modifiers.fn] has no platforms list.", "modifiers.fn", "platforms", "macos"],
		[FromContext . "'s [source_kinds.wheel] has no platforms list.", "source_kinds.wheel", "platforms"],
		[FromContext . "'s [source_kinds.wheel] has no platforms list.", "source_kinds.wheel", "platforms", "macos"])
	for Row in Rows {
		Damage := _LYC_Damaged.Bind(Row[2], Row[3])
		if (Row.Length > 3)
			Damage := _LYC_Damaged.Bind(Row[2], Row[3], Row[4])
		AssertEqual(Row[1], TestLayerThrown(Damage), "row " . A_Index . ": [" . Row[2] . "]." . Row[3])
	}
}
Test("layer loader: each missing or mistyped vocabulary field stops the loader with its name", _LYC_EveryDamageIsNamed)

_LYC_NoActionNoKeys() {
	Sections := TestLayerSections(), Bare := Map()
	for Name, Section in Sections {
		if (SubStr(Name, 1, 8) !== "actions.")
			Bare[Name] := Section
	}
	AssertEqual("Error at KeymapLayers_NewContext: The layer vocabulary declares no action.",
		TestLayerThrown(KeymapLayers_NewContext.Bind(TestLayerRegistry(), Bare)))
	for Registry in ["", Map(), Map("keys", []), Map("keys", "KeyA")]
		AssertEqual("Error at KeymapLayers_NewContext: The physical-key registry has no keys table.",
			TestLayerThrown(KeymapLayers_NewContext.Bind(Registry, Sections)), "registry " . A_Index)
}
Test("layer loader: a vocabulary without action and a registry without keys are refused", _LYC_NoActionNoKeys)

_LYC_ContextHoldsWhatWasRead() {
	Registry := TestLayerRegistry(), Sections := TestLayerSections()
	Ctx := KeymapLayers_NewContext(Registry, Sections)
	AssertTrue(Ctx["keys"] == Registry["keys"], "the registry's keys")
	AssertEqual(3, Ctx["platforms"].Length, "the three systems")
	AssertEqual("ctrl", Ctx["modifier_order"][1], "the order modifiers are written in")
	AssertEqual(7, Ctx["schema_version"], "the version a layer file must name")
	AssertEqual("my-layers.toml", Ctx["user_file"])
	AssertEqual("meta", Ctx["primary"]["macos"])
	AssertEqual("maximize_window", Ctx["call_handlers"]["windows"][1])
	AssertEqual(40, Ctx["repeat_count"]["max"])
	for Kind, Names in Map("restricted_modifiers", "alt,fn", "source_kinds", "mouse_button,wheel",
		"actions", "Odd-Id,doc_start,end_home,linux_only,maximize,nothing,word_left") {
		Found := ""
		for Name in Ctx[Kind]
			Found .= (A_Index == 1 ? "" : ",") . Name
		AssertEqual(Names, Found, Kind . " keeps each name without its section prefix, and no other section")
	}
	AssertTrue(Ctx["actions"]["maximize"] == Sections["actions.maximize"], "an action keeps its fields")
	AssertTrue(Ctx["source_kinds"]["wheel"] == Sections["source_kinds.wheel"], "a source kind too")
	AssertTrue(Ctx["restricted_modifiers"]["fn"] == Sections["modifiers.fn"], "and a modifier")
}
Test("layer loader: the context holds the registry and each section under its own name", _LYC_ContextHoldsWhatWasRead)





; ================================
; ================================
; ======= 2/ Files on disk =======
; ================================
; ================================

; Runs Body with a new folder, removed afterwards.
_LYC_WithFolder(Body) {
	static Serial := 0
	Serial += 1
	Dir := A_Temp . "\ergopti_layer_context_" . ProcessExist() . "_" . Serial
	DirCreate(Dir)
	try
		Body.Call(Dir)
	finally
		DirDelete(Dir, true)
}

_LYC_ReadsTheSharedFolder() {
	Body(Dir) {
		TestLayerWriteShared(Dir)
		for Written in [Dir, Dir . "\", Dir . "/"] {
			Ctx := KeymapLayers_LoadContext(Written)
			AssertTrue(Ctx["keys"].Has("KeyZ"), "the registry of that folder")
			AssertEqual("mine.toml", Ctx["user_file"], "and its vocabulary")
			AssertEqual("mine.toml", KeymapLayers_ReadVocabulary(Written)["_meta"]["user_file"])
			AssertEqual("C:\cfg\mine.toml", KeymapLayers_UserFilePathFromVocabulary(Written, "C:\cfg\"))
		}
		Ctx := KeymapLayers_LoadContext(Dir, TestLayerSections())
		AssertEqual("my-layers.toml", Ctx["user_file"], "a vocabulary the caller already read is used, not read again")
	}
	_LYC_WithFolder(Body)
}
Test("layer loader: the registry and the vocabulary are read under the shared folder", _LYC_ReadsTheSharedFolder)

_LYC_MissingAndLockedVocabulary() {
	Body(Dir) {
		TestLayerWriteShared(Dir)
		Path := Dir . "\layouts\data\layer_actions.toml"
		Readers := Map("KeymapLayers_LoadContext", KeymapLayers_LoadContext.Bind(Dir . "\/"),
			"KeymapLayers_ReadVocabulary", KeymapLayers_ReadVocabulary.Bind(Dir . "\/"),
			"KeymapLayers_UserFilePathFromVocabulary", KeymapLayers_UserFilePathFromVocabulary.Bind(Dir . "\/", "C:\cfg"))
		Lock := FileOpen(Path, "rw -rwd")
		try {
			for Name, Reader in Readers
				AssertEqual("Error at " . Name . ": The layer vocabulary at '" . Path . "' could not be read.", TestLayerThrown(Reader))
		} finally {
			Lock.Close()
		}
		FileDelete(Path)
		for Name, Reader in Readers
			AssertEqual("Error at " . Name . ": The layer vocabulary is missing at '" . Path . "'.", TestLayerThrown(Reader))
	}
	_LYC_WithFolder(Body)
}
Test("layer loader: a missing or locked vocabulary is an error naming its file", _LYC_MissingAndLockedVocabulary)

_LYC_ArgumentsAreChecked() {
	for Dir in ["", 5] {
		AssertEqual("ValueError at KeymapLayers_LoadContext: KeymapLayers_LoadContext needs the _shared folder path.",
			TestLayerThrown(KeymapLayers_LoadContext.Bind(Dir)))
		AssertEqual("ValueError at KeymapLayers_ReadVocabulary: KeymapLayers_ReadVocabulary needs the _shared folder path.",
			TestLayerThrown(KeymapLayers_ReadVocabulary.Bind(Dir)))
		AssertEqual("ValueError at KeymapLayers_UserFilePathFromVocabulary: "
			. "KeymapLayers_UserFilePathFromVocabulary needs the _shared folder path.",
			TestLayerThrown(KeymapLayers_UserFilePathFromVocabulary.Bind(Dir, "C:\cfg")))
	}
	AssertEqual("TypeError at KeymapLayers_LoadContext: "
		. "KeymapLayers_LoadContext takes the vocabulary as read by KeymapLayers_ReadVocabulary.",
		TestLayerThrown(KeymapLayers_LoadContext.Bind(A_Temp, "text")))
	for Meta in [Map(), Map("user_file", 5), Map("user_file", "")]
		AssertEqual("Error at KeymapLayers_UserFilePathOf: The layer vocabulary names no user file ([_meta].user_file).",
			TestLayerThrown(KeymapLayers_UserFilePathOf.Bind(Map("_meta", Meta), "C:\cfg")))
	AssertEqual("ValueError at KeymapLayers_Load: Unknown OS 'beos' for a keymap layer.",
		TestLayerThrown(KeymapLayers_Load.Bind("beos", TestLayerContext())))
}
Test("layer loader: a wrong argument is refused by the function that received it", _LYC_ArgumentsAreChecked)

; The names of an answer's fields, in one line.
_LYC_Fields(Answer) {
	Out := ""
	for Field in Answer
		Out .= "|" . Field . "|"
	return Out
}

_LYC_UserFile() {
	Body(Dir) {
		Ctx := TestLayerContext(), Path := Dir . "\my-layers.toml"
		for Written in [Dir, Dir . "\", Dir . "/"] {
			AssertEqual(Path, KeymapLayers_UserFilePath(Ctx, Written))
			AssertEqual(Path, KeymapLayers_UserFilePathOf(TestLayerSections(), Written))
		}
		Absent := KeymapLayers_LoadUserFile(Ctx, Dir)
		AssertEqual("nothing", TestLayerAnswer(Absent), "no file is no layer and no error")
		AssertEqual(Path, Absent["path"], "the answer says where the file would be")
		FileAppend('[_meta]`nschema_version = 7`n[layers.nav.all]`nKeyA = "maximize"`n', Path, "UTF-8")
		Present := KeymapLayers_LoadUserFile(Ctx, Dir)
		AssertEqual("nav.KeyA = call:maximize_window@repeat (maximize) from maximize", TestLayerAnswer(Present),
			"the file is resolved for Windows unless the caller names another system")
		AssertEqual(Path, Present["path"])
		AssertEqual("unavailable_on_os|nav|all|KeyA|reason.maximize: action 'maximize' has no resolution on macos",
			TestLayerAnswer(KeymapLayers_LoadUserFile(Ctx, Dir, "macos")))
		Lock := FileOpen(Path, "rw -rwd")
		try
			Locked := KeymapLayers_LoadUserFile(Ctx, Dir)
		finally
			Lock.Close()
		AssertEqual(1, InStr(TestLayerAnswer(Locked), "file_unreadable||||: "), "a locked file is an error, not an empty layer")
		AssertTrue(StrLen(Locked["errors"][1]["detail"]) > 0, "with the system's reason")
		AssertFalse(Locked["ok"])
		AssertEqual(0, Locked["layers"].Count + Locked["written"].Count)
		AssertEqual(Path, Locked["path"])
		AssertEqual(_LYC_Fields(Absent), _LYC_Fields(Locked), "in the same fields as any other answer")
	}
	_LYC_WithFolder(Body)
}
Test("layer loader: the user's file is found, read for Windows, and refused aloud when locked", _LYC_UserFile)
