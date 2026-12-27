; tests/unit/shortcuts/engine/test_keep_awake_presets_absent_index.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets Store, Position of a Preset (Windows)
; DESCRIPTION:
; A preset is found by its 1-based position; 0 says the document has none with
; that id.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKPA_Index() {
	Doc := Map("presets", [Map("id", "a"), Map("id", "b")])
	AssertEqual(2, _KeepAwakeIndexOf(Doc, "b"))
	AssertEqual(0, _KeepAwakeIndexOf(Doc, "c"), "an unknown id has position 0")
}
Test("keep-awake presets: an unknown preset has position 0 (keep-awake-presets-position)", _TKPA_Index)
