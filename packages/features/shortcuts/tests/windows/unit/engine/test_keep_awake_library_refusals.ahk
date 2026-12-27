; tests/unit/shortcuts/engine/test_keep_awake_library_refusals.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window, Refused Images (Windows)
; DESCRIPTION:
; A captured or imported image the store does not keep leaves no file behind,
; and the page is told why, as on macOS and Linux.
;
; ROOT CAUSE ENCODED:
; The Windows twin wrote the PNG before asking the store and never removed it,
; so a capture for a preset removed meanwhile stayed on disk; its answers had
; no reason; and a preset file whose image entry was no text raised instead of
; being refused.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKWR_Capture(State, PresetId) {
	Source := State.Root . "\capture.png"
	_TKWH_WriteBytes(Source, _TKWH_Png())
	_KALKeepImage(State.Page, PresetId, Source, "button", 1)
}

_TKWR_UnknownPreset(State) {
	_TKWR_Capture(State, "ghost")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(0, Answer["ok"])
	AssertEqual("preset_unknown", Answer["reason"])
	AssertEqual(1, State.Page.Scripts.Length, "nothing else changed")
	AssertEqual(0, _TKWH_Count(State.Images . "\*"), "no screen capture stays behind")
}
Test("keep-awake library: a capture for a preset that is gone is not kept (keep-awake-library-orphan-image)",
	() => _TKWH_Run(_TKWR_UnknownPreset))

_TKWR_RefusedTarget(State) {
	; The preset file cannot take one more valid target: the store refuses.
	AutoClickOwner.doc["presets"][1]["keep_awake"] := 5
	_TKWR_Capture(State, "one")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(0, Answer["ok"])
	AssertEqual("preset_invalid_switch", Answer["reason"], "the page learns why")
	AssertEqual(0, _TKWH_Count(State.Images . "\*"), "the refused image is removed")
	AssertTrue(_TKWH_Logged(State,
		"warn KeepAwakeLibrary: Library image button_2 refused for preset one: reason=preset_invalid_switch."))
	for Line in State.Logs
		AssertFalse(InStr(Line, "added to preset"), "a refused image is not reported as added")
}
Test("keep-awake library: an image the store refuses is removed (keep-awake-library-orphan-image)",
	() => _TKWH_Run(_TKWR_RefusedTarget))

_TKWR_EntryNotText(State) {
	File := State.Root . "\preset.json"
	Data := _KALData()
	FileAppend(KeepAwakeLibraryJson(Map("format", Data["export_format"], "version", Data["export_version"],
		"preset", _TKPV_Preset("id", "new"), "images", Map("button.png", Map("x", "y")))), File, "UTF-8")
	_TKWH_Replace(State, Ui_FileSelect, (Self, *) => File)
	_KALImport(State.Page)
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImported")
	AssertEqual(0, Answer["ok"])
	AssertEqual("presets_document_invalid", Answer["reason"])
	AssertEqual(2, AutoClickOwner.doc["presets"].Length)
}
Test("keep-awake library: an image entry that is no text is refused (keep-awake-library-import-entry)",
	() => _TKWH_Run(_TKWR_EntryNotText))
