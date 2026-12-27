; tests/unit/shortcuts/engine/test_keep_awake_library_window_answers.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window, Answers (Windows)
; DESCRIPTION:
; The library window's answers the page relies on: a failed image write says it
; failed, each image file is read once for the thumbnails, a drawn button logs
; its scale, and a message that names no preset hands on the empty id.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKLA_ImageUnwritten(State) {
	DirDelete(State.Images)
	FileAppend("in the way", State.Images)
	Source := State.Root . "\source.png"
	_TKWH_WriteBytes(Source, _TKWH_Png())
	_KALKeepImage(State.Page, "one", Source, "button")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(0, Answer["ok"], "an unwritten image is not reported as added")
	AssertEqual("presets_write_failed", Answer["reason"])
	FileDelete(State.Images)
	DirCreate(State.Images)
}
Test("keep-awake library: an unwritten image is answered as failed (keep-awake-answers-image)",
	() => _TKWH_Run(_TKLA_ImageUnwritten))

_TKLA_ImportUnwritten(State) {
	DirDelete(State.Images)
	FileAppend("in the way", State.Images)
	Answer := _TKWF_Import(State, KeepAwakeLibraryJson(_TKWF_File(_TKPV_Preset("id", "new"))))
	AssertEqual(0, Answer["ok"], "an unwritten import is not reported as done")
	AssertEqual("presets_write_failed", Answer["reason"])
	FileDelete(State.Images)
	DirCreate(State.Images)
}
Test("keep-awake library: an import whose image cannot be written is answered as failed (keep-awake-answers-import)",
	() => _TKWH_Run(_TKLA_ImportUnwritten))

_TKLA_ReadsOnce(State) {
	_TKWH_WriteBytes(State.Images . "\button.png", _TKWH_Png("b"))
	Read := []
	_TKWH_Replace(State, FSReadBytesStrict, (Self, Path) => (Read.Push(Path), _TKWH_Png("b")))
	Thumbnails := _KALThumbnails(AutoClickOwner.doc)
	AssertEqual(1, Thumbnails.Count)
	AssertEqual(1, Read.Length, "a shared file is read once and a missing one never")
	AssertEqual(State.Images . "\button.png", Read[1])
}
Test("keep-awake library: each image file is read once for the thumbnails (keep-awake-answers-reads)",
	() => _TKWH_Run(_TKLA_ReadsOnce))

_TKLA_SmallScale(State) {
	_TKWI_Keep(State, "half", "half", 0.5)
	AssertTrue(_TKWH_Logged(State, "info KeepAwakeLibrary: Library image half added to preset one (capture scale 0.5)."),
		"a scale below 1 is known")
}
Test("keep-awake library: a scale below 1 is logged as it is (keep-awake-answers-scale)",
	() => _TKWH_Run(_TKLA_SmallScale))

_TKLA_Unknown(State) {
	AssertEqual(0, _KALEditFn("drop_everything"), "no store function for an unknown edit")
}
Test("keep-awake library: an unknown edit has no store function (keep-awake-answers-edit-fn)",
	() => _TKWH_Run(_TKLA_Unknown))

_TKLA_Routed(State) {
	Asked := []
	_TKWH_Replace(State, _KALAddImage, (Self, Host, PresetId, Source) => Asked.Push("add|" . PresetId . "|" . Source))
	_TKWH_Replace(State, _KALExport, (Self, Host, PresetId) => Asked.Push("export|" . PresetId))
	_KALMessage(State.Page, Map("action", "add_image"))
	_KALMessage(State.Page, Map("action", "add_image", "preset", "two", "source", "capture"))
	_KALMessage(State.Page, Map("action", "export"))
	_KALMessage(State.Page, Map("action", "export", "preset", "two"))
	AssertEqual(4, Asked.Length)
	AssertEqual("add||", Asked[1], "no preset and no source are the empty ones, which match nothing")
	AssertEqual("add|two|capture", Asked[2])
	AssertEqual("export|", Asked[3])
	AssertEqual("export|two", Asked[4])
}
Test("keep-awake library: a message hands on the preset it names, or none (keep-awake-answers-routing)",
	() => _TKWH_Run(_TKLA_Routed))
