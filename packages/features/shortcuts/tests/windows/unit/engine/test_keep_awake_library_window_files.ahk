; tests/unit/shortcuts/engine/test_keep_awake_library_window_files.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window, Preset Files (Windows)
; DESCRIPTION:
; Exporting one preset with its images and importing it back: what is written,
; what is refused, and that an import never overwrites a preset or an image.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKWF_Picker(State, Path) {
	State.Asked := []
	_TKWH_Replace(State, Ui_FileSelect, (Self, Args*) => (State.Asked.Push(Args), Path))
}

_TKWF_AskedFor(State, Options, Root, Key) {
	AssertEqual(1, State.Asked.Length)
	Asked := State.Asked[1]
	AssertEqual(Options, Asked[1])
	AssertEqual(Root, Asked[2])
	AssertEqual(t(Key), Asked[3])
	AssertEqual("JSON (*.json)", Asked[4])
}

_TKWF_Export(State) {
	_TKWH_WriteBytes(State.Images . "\button.png", _TKWH_Png("e"))
	File := State.Root . "\out.json"
	_TKWF_Picker(State, File)
	_KALExport(State.Page, "two")
	_TKWF_AskedFor(State, "S16", A_MyDocuments . "\two.json", "keepawake.library.export")
	Text := FileRead(File, "UTF-8")
	AssertTrue(InStr(Text, '"keep_awake":true'), "another driver can import it")
	Saved := JsonParse(Text)
	AssertEqual("ergopti.keep_awake_preset", Saved["format"])
	AssertEqual(1, Saved["version"])
	AssertEqual("two", Saved["preset"]["id"])
	AssertEqual(2, Saved["preset"]["images"].Length)
	AssertEqual(1, Saved["images"].Count, "only the images on disk")
	AssertEqual(_TKWH_Base64(State.Images . "\button.png"), Saved["images"]["button.png"])
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onExported")
	AssertEqual(1, Answer["ok"])
	AssertEqual("", Answer["reason"])
	AssertEqual(1, State.Logs.Length)
	AssertEqual("info KeepAwakeLibrary: Preset two exported with 2 image(s).", State.Logs[1])
}
Test("keep-awake library: a preset is exported with its images (keep-awake-library-export)",
	() => _TKWH_Run(_TKWF_Export))

_TKWF_ExportRefused(State) {
	_TKWF_Picker(State, "")
	_KALExport(State.Page, "ghost")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onExported")
	AssertEqual(0, Answer["ok"])
	AssertEqual("preset_unknown", Answer["reason"])
	AssertEqual(0, State.Asked.Length, "no file is asked for an unknown preset")
	_KALExport(State.Page, "one")
	AssertEqual(1, State.Page.Scripts.Length, "a closed dialog says nothing")
	AssertEqual(0, State.Logs.Length)
}
Test("keep-awake library: an unknown or canceled export writes nothing (keep-awake-library-export-cancel)",
	() => _TKWH_Run(_TKWF_ExportRefused))

_TKWF_ExportUnwritable(State) {
	_TKWF_Picker(State, State.Images)
	_KALExport(State.Page, "one")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onExported")
	AssertEqual(0, Answer["ok"])
	AssertEqual("presets_write_failed", Answer["reason"])
	AssertTrue(_TKWH_Logged(State,
		"error KeepAwakeLibrary: The preset export could not be written to " . State.Images . "."))
}
Test("keep-awake library: an export that cannot be written is told (keep-awake-library-export-failed)",
	() => _TKWH_Run(_TKWF_ExportUnwritable))

; The exported form of a preset whose one image is button.png.
_TKWF_File(Preset, Extra*) {
	Data := Map("format", "ergopti.keep_awake_preset", "version", 1, "preset", Preset,
		"images", Map("button.png", CryptoBase64Encode(_TKWH_Png("i"))))
	Data.Set(Extra*)
	return Data
}

_TKWF_Import(State, Content) {
	File := State.Root . "\in.json"
	if FileExist(File)
		FileDelete(File)
	FileAppend(Content, File, "UTF-8")
	State.Page.Scripts := []
	_TKWF_Picker(State, File)
	_KALImport(State.Page)
	_TKWF_AskedFor(State, 3, "", "keepawake.library.import")
	return _TKWH_Payload(State.Page.Scripts[1], "onImported")
}

_TKWF_ImportTwice(State) {
	Content := KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "one")))
	_TKWH_WriteBytes(State.Images . "\one_2_button.png", _TKWH_Png("old"))
	Answer := _TKWF_Import(State, Content)
	AssertEqual(1, Answer["ok"])
	AssertEqual("one_2", Answer["id"], "a taken preset id gets a fresh one")
	AssertFalse(Answer.Has("reason"))
	Added := AutoClickOwner.doc["presets"][3]
	AssertEqual("one_2", Added["id"])
	AssertEqual("one_2_button_2.png", Added["images"][1]["file"], "an image file on disk is never overwritten")
	AssertEqual(_TKWH_Base64(State.Images . "\one_2_button_2.png"), CryptoBase64Encode(_TKWH_Png("i")))
	AssertEqual(_TKWH_Base64(State.Images . "\one_2_button.png"), CryptoBase64Encode(_TKWH_Png("old")))
	AssertEqual(3, _TKWH_Payload(State.Page.Scripts[2], "onDoc")["doc"]["presets"].Length)
	AssertTrue(_TKWH_Logged(State, "info KeepAwakeLibrary: Preset file imported as one_2."))
	DirDelete(State.Images, true)
	AssertEqual("one_3", _TKWF_Import(State, Content)["id"])
	AssertEqual("one_3_button.png", AutoClickOwner.doc["presets"][4]["images"][1]["file"])
	AssertTrue(FileExist(State.Images . "\one_3_button.png") != "", "the image folder is made again")
}
Test("keep-awake library: an import never overwrites a preset or an image (keep-awake-library-import)",
	() => _TKWH_Run(_TKWF_ImportTwice))

_TKWF_Refused(State, Content, Reason, Label) {
	State.Logs := []
	Answer := _TKWF_Import(State, Content)
	AssertEqual(0, Answer["ok"], Label)
	AssertEqual(Reason, Answer["reason"], Label)
	AssertEqual(1, State.Page.Scripts.Length, Label)
	AssertEqual(2, AutoClickOwner.doc["presets"].Length, Label)
	AssertEqual(0, _TKWH_Count(State.Images . "\*"), Label)
}

_TKWF_Foreign(State) {
	Preset := _TKPV_Preset("id", "new")
	NoFormat := _TKWF_File(Preset)
	NoFormat.Delete("format")
	NoVersion := _TKWF_File(Preset)
	NoVersion.Delete("version")
	NoPreset := _TKWF_File(Preset)
	NoPreset.Delete("preset")
	NoImages := _TKWF_File(Preset)
	NoImages.Delete("images")
	Cases := Map("another format", _TKWF_File(Preset, "format", "other"), "no format", NoFormat,
		"another version", _TKWF_File(Preset, "version", 2), "no version", NoVersion,
		"a preset that is a list", _TKWF_File(Preset, "preset", []), "no preset", NoPreset,
		"images that are a list", _TKWF_File(Preset, "images", []), "no images", NoImages, "a list", [1])
	for Label, Content in Cases {
		_TKWF_Refused(State, KeepAwakeLibraryJson(Content), "presets_document_invalid", Label)
		AssertTrue(_TKWH_Logged(State,
			"warn KeepAwakeLibrary: The preset file is not an exported anti-sleep preset."), Label)
	}
	_TKWF_Refused(State, "not json {", "presets_document_invalid", "a file that is no JSON")
}
Test("keep-awake library: a file that is no exported preset is refused (keep-awake-library-import-foreign)",
	() => _TKWH_Run(_TKWF_Foreign))

_TKWF_BadContent(State) {
	_TKWF_Refused(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "a b"))), "preset_invalid_id",
		"an invalid preset")
	_TKWF_Refused(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "new"), "images", Map())),
		"presets_document_invalid", "a missing image")
	_TKWF_Refused(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "new"),
		"images", Map("button.png", "aGVsbG8gd29ybGQ="))), "presets_document_invalid", "an image that is no PNG")
	DirDelete(State.Images)
	FileAppend("in the way", State.Images)
	State.Logs := []
	Answer := _TKWF_Import(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "new"))))
	AssertEqual("presets_write_failed", Answer["reason"], "an image that cannot be written")
	AssertEqual(1, State.Page.Scripts.Length)
	AssertEqual(2, AutoClickOwner.doc["presets"].Length)
	FileDelete(State.Images)
	DirCreate(State.Images)
}
Test("keep-awake library: an imported preset must be whole (keep-awake-library-import-broken)",
	() => _TKWH_Run(_TKWF_BadContent))

_TKWF_UnsavedImport(State) {
	; The preset document cannot be written: a folder stands where it goes.
	DirCreate(State.Index)
	Answer := _TKWF_Import(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "new"))))
	AssertEqual(0, Answer["ok"], "an unsaved import is not reported as done")
	AssertEqual("new", Answer["id"])
	AssertEqual("presets_write_failed", Answer["reason"])
}
Test("keep-awake library: an import that cannot be saved is told (keep-awake-library-import-unsaved)",
	() => _TKWH_Run(_TKWF_UnsavedImport))
