; tests/unit/keyboard/engine/tap_hold/test_writer_layer.ahk

; ==============================================================================
; MODULE: Tap-Hold Navigation Layer
; DESCRIPTION:
; The layer a hold brings along: a key set to hold the navigation layer needs a
; layers.toml that binds it. The recommended one is created once, an existing
; one is the user's, and a refused hold takes back only what it created.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The shipped layer =======
; ====================================
; ====================================

; Body answers Expected (Integer) and logs exactly Line, for an owner that does
; not change its caller's Critical state.
_THWR_Says(Label, Expected, Line, Body, Pairs := []) {
	Heard := _THWR_Listen(Body, Pairs)
	AssertEqual("", Heard.thrown, Label . " throws nothing")
	_THWR_Strict(Label, Expected, Heard.result)
	AssertEqual(Line, _THWR_Lines(Heard.errors), Label . " says why")
	return Heard
}

_THWR_Throws(Label, Message, Body, Pairs := []) {
	AssertEqual(Message, _THWR_Listen(Body, Pairs).thrown, Label)
}

_THWR_RecommendedLayer(Target) {
	SplitPath(Target, , &Folder)
	Path := Folder . "\layouts\data\layers.recommended.toml"
	Unread := "The recommended navigation layer '" . Path . "' cannot be read."
	NotOne := "The recommended navigation layer '" . Path . "' must bind exactly one layer."
	Read := TapHoldRecommendedLayer.Bind(Folder . "\/")
	_THWR_Throws("a missing file", Unread, Read)
	DirCreate(Folder . "\layouts\data")
	Write := (Text) => Assert(FSWriteDurable(Path, Text))
	Write.Call("")
	_THWR_Throws("an empty file", Unread, Read)
	for Text in ["# no layer`n", "[layers.nav.all]`nx = 1`n[layers.other.all]`nx = 1`n"] {
		Write.Call(Text)
		_THWR_Throws("layer text " . A_Index, NotOne, Read)
	}
	; The first header may open the file, and a layer has one table per system.
	Text := "[layers.nav.all]`nx = 1`n[layers.nav.windows]`nx = 2`n"
	Write.Call(Text)
	Layer := Read.Call()
	AssertEqual("nav", Layer["layer_id"])
	AssertEqual(Text, Layer["text"], "the exact text of the file")
}
Test("tap-hold layer: the shipped layer file binds one layer or is refused by name",
	() => _THWR_In(_THWR_RecommendedLayer))

_THWR_PresetEntersLayer(Target) {
	Defaults := Target . ".preset"
	Assert(FSWriteDurable(Defaults, '[tap_hold.keys.tab]`ntap_action = "copy"`n[tap_hold.keys.space]`nhold_layer = "nav"`n'))
	Enters := (KeyIds, LayerId := "nav") => TapHoldPresetEntersLayer(Defaults, KeyIds, LayerId)
	_THWR_Strict("one of the keys", 1, Enters.Call(["tab", 5, "none", "space"]))
	_THWR_Strict("another layer", 0, Enters.Call(["space"], "symbols"))
	; A key without a hold enters no layer, whatever the layer is called.
	_THWR_Strict("a key without a layer", 0, Enters.Call(["tab"], "mutated"))
	_THWR_Strict("no key", 0, Enters.Call([]))
}
Test("tap-hold layer: the recommendation enters the layer only through a key that holds it",
	() => _THWR_In(_THWR_PresetEntersLayer))

_THWR_LayerImage(Target) {
	global _SharedDir
	SplitPath(Target, , &Folder)
	Path := Folder . "\layers.toml"
	Expect(Label, Present, Source, Content) {
		Image := TapHoldLayerImportImage(_SharedDir, Path)
		AssertEqual(5, Image.Count, Label)
		AssertEqual("ok rendered", Image["status"] . " " . Image["kind"], Label)
		_THWR_Strict(Label, Present, Image["source_present"])
		AssertEqual(Source, Image["source_content"], Label)
		AssertEqual(Content, Image["content"], Label)
	}
	Expect("an absent file", 0, "", TapHoldRecommendedLayer(_SharedDir)["text"])
	Assert(FSWriteDurable(Path, "# mine`n"))
	Expect("the user's file", 1, "# mine`n", "# mine`n")
	_THWR_WriteInvalidUtf8(Path)
	Expect("a file that is not UTF-8", 1, "", "")
}
Test("tap-hold layer: an image never changes a layer file that exists",
	() => _THWR_In(_THWR_LayerImage))





; ======================================
; ======================================
; ======= 2/ A hold on the layer =======
; ======================================
; ======================================

_THWR_NavHold() => Map("kind", "layer", "id", "nav")

_THWR_SetHoldRefusals(Target) {
	SplitPath(Target, , &Folder)
	Invalid := "Refusing an invalid tap-hold hold update."
	Writes := []
	Write := (Args*) => (Writes.Push(Args), 1)
	for Row in [[5, Folder], [Map("id", "nav"), Folder], [Map("kind", "layer"), Folder], [_THWR_NavHold(), 5]]
		_THWR_Says("argument case " . A_Index, 0, Invalid, TapHoldSetHold.Bind("tab", Row[1], Row[2], Write))
	; Without its layer the key would type nothing: the hold is not written either.
	_THWR_Says("a layer that cannot be read", 0,
		"The recommended navigation layer cannot be read: gone. The hold was not changed.",
		TapHoldSetHold.Bind("tab", _THWR_NavHold(), Folder, Write), [[TapHoldRecommendedLayer, _THWR_Fail.Bind("gone")]])
	_THWR_Says("the import of that layer", 0, "The recommended navigation layer cannot be read: gone. The hold was not changed.",
		TapHoldHoldLayerImport.Bind(_THWR_NavHold(), Folder), [[TapHoldRecommendedLayer, _THWR_Fail.Bind("gone")]])
	AssertEqual(0, Writes.Length, "a refused hold is never written")
	_THWR_Says("a hold written", 1, "", TapHoldSetHold.Bind("tab", _THWR_NavHold(), Folder, Write))
	AssertEqual(1, Writes.Length)
	AssertEqual("tab", Writes[1][1])
	for Answer in [2, "1", 0, ""] {
		FileDelete(Folder . "\layers.toml")
		_THWR_Says("the key writer answers " . Type(Answer) . " " . Answer, 0, "",
			TapHoldSetHold.Bind("tab", _THWR_NavHold(), Folder, _THWR_Say.Bind(Answer)))
		Assert(!FileExist(Folder . "\layers.toml"), "the layer goes with the hold that brought it")
		Assert(FSWriteDurable(Folder . "\layers.toml", "# mine`n"))
	}
}
Test("tap-hold layer: a hold without its layer, or refused, writes no key and leaves no layer",
	() => _THWR_In(_THWR_SetHoldRefusals))

_THWR_NothingToImport(Target) {
	SplitPath(Target, , &Folder)
	Path := Folder . "\layers.toml"
	Expect(Label, Import, FilePath) {
		Assert(Import is Map, Label)
		AssertEqual(3, Import.Count, Label)
		AssertEqual(FilePath, Import["path"], Label)
		_THWR_Strict(Label, 0, Import["created"])
		AssertEqual("", Import["content"], Label)
	}
	Expect("a modifier", TapHoldHoldLayerImport(Map("kind", "modifier", "id", "nav"), Folder), "")
	Expect("no folder", TapHoldHoldLayerImport(_THWR_NavHold(), ""), "")
	Expect("another layer", TapHoldHoldLayerImport(Map("kind", "layer", "id", "symbols"), Folder), "")
	Assert(!FileExist(Path), "none of them creates a file")
	Assert(FSWriteDurable(Path, "# mine`n"))
	Expect("the user's file", TapHoldHoldLayerImport(_THWR_NavHold(), Folder), Path)
	Assert(FSUtf8ExactMatches(Path, "# mine`n"), "the user's file keeps every byte")
	FileDelete(Path)
	DirCreate(Path)
	_THWR_Says("a folder at its place", 0,
		"Cannot read the existing navigation layer '" . Path . "'. The hold was not changed.",
		TapHoldHoldLayerImport.Bind(_THWR_NavHold(), Folder))
	DirDelete(Path)
	; The user's file appears between the check and the creation.
	Appear(Self, FilePath, Text) {
		Assert(FSWriteDurable(FilePath, "# mine`n"))
		return _THWR_Real(Self, FilePath, Text)
	}
	Heard := _THWR_Listen(TapHoldHoldLayerImport.Bind(_THWR_NavHold(), Folder), [[FSWriteCreateDurable, Appear]])
	AssertEqual("", Heard.thrown . _THWR_Lines(Heard.errors), "a file that appeared is no error")
	Expect("a file that appeared", Heard.result, Path)
	Assert(FSUtf8ExactMatches(Path, "# mine`n"))
}
Test("tap-hold layer: a hold that needs no layer, or finds one, creates nothing",
	() => _THWR_In(_THWR_NothingToImport))

_THWR_LayerIsCreatedOnce(Target) {
	global _SharedDir
	SplitPath(Target, , &Folder)
	Path := Folder . "\layers.toml", Text := TapHoldRecommendedLayer(_SharedDir)["text"]
	Bring := TapHoldHoldLayerImport.Bind(_THWR_NavHold(), Folder)
	Failed := "The recommended navigation layer could not be written to '" . Path . "'. The hold was not changed."
	for Answer in [0, 2, "1"] {
		_THWR_Says("the creation answers " . Type(Answer) . " " . Answer, 0, Failed, Bring,
			[[FSWriteCreateDurable, _THWR_Say.Bind(Answer)]])
		AssertEqual(0, _ConfigWriteLeaseCurrent(Path), "a failed creation keeps no owner")
	}
	Owner := _ConfigWriteLeaseTryAcquire(Path, "another-window")
	try _THWR_Says("another owner", 0, "Cannot create '" . Path
		. "': another configuration transaction owns it. The hold was not changed.", Bring)
	finally _ConfigWriteLeaseRelease(Owner)
	Kinds := []
	Create(Self, Args*) {
		Kinds.Push(_ConfigWriteLeaseCurrent(Path).kind)
		return _THWR_Real(Self, Args*)
	}
	Heard := _THWR_Listen(Bring, [[FSWriteCreateDurable, Create]])
	AssertEqual("", _THWR_Lines(Heard.errors))
	AssertEqual("Recommended navigation layer imported into '" . Path . "'.", _THWR_Lines(Heard.infos))
	AssertEqual("nav-layer-import", _THWR_Lines(Kinds), "the file is owned under this import's name")
	AssertEqual(0, _ConfigWriteLeaseCurrent(Path), "and released")
	_THWR_Strict("created", 1, Heard.result["created"])
	AssertEqual(Path, Heard.result["path"])
	AssertEqual(Text, Heard.result["content"])
	Assert(FSUtf8ExactMatches(Path, Text), "the shipped layer, byte for byte")
	Stuck := "The owner of '" . Path . "' could not be released; later configuration changes may be refused."
	for Answer in [0, 2, "1"] {
		FileDelete(Path)
		Heard := _THWR_Listen(Bring, _THWR_ReleaseAnswers(1, Answer))
		AssertEqual(Stuck, _THWR_Lines(Heard.errors), "release answers " . Type(Answer) . " " . Answer)
		_THWR_Strict("the layer is there all the same", 1, Heard.result["created"])
	}
}
Test("tap-hold layer: the recommended layer is created once, owned while it is written",
	() => _THWR_In(_THWR_LayerIsCreatedOnce))

_THWR_LayerUndo(Target) {
	Path := Target . ".layers"
	Import := Map("path", Path, "created", true, "content", "# shipped`n")
	Undo := (Given := Import) => TapHoldHoldLayerImportUndo.Bind(Given)
	_THWR_Says("nothing was imported", 1, "", Undo(5))
	_THWR_Says("the file is already gone", 1, "", Undo())
	Assert(FSWriteDurable(Path, "# shipped`n"))
	Kept := Import.Clone()
	Kept["created"] := false
	_THWR_Says("the file was the user's", 1, "", Undo(Kept))
	Assert(FileExist(Path), "a file this change did not create stays")
	Stuck := "The navigation layer '" . Path . "' a refused hold change created could not be removed."
	for Answer in [_THWR_Say.Bind(0), _THWR_Say.Bind(2), _THWR_Say.Bind("1"), _THWR_Fail.Bind("locked")]
		_THWR_Says("the delete case " . A_Index, 0, Stuck, Undo(), [[FSDeleteStrict, Answer]])
	_THWR_Says("the created file", 1, "", Undo())
	Assert(!FileExist(Path), "it is removed")
	Assert(FSWriteDurable(Path, "# shipped`n# and edited`n"))
	_THWR_Says("a file edited since", 1, "", Undo())
	Assert(FileExist(Path), "an edited layer is the user's")
}
Test("tap-hold layer: undoing a refused hold removes only the file it created, unedited",
	() => _THWR_In(_THWR_LayerUndo))
