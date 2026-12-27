; tests/unit/shortcuts/engine/test_keep_awake_presets_number_types.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets, Number Fields (Windows)
; DESCRIPTION:
; A threshold and a distance written as JSON strings are refused, as the shared
; store of macOS and Linux refuses them.
;
; ROOT CAUSE ENCODED:
; The port asked IsNumber and IsInteger, which answer true for a string of
; digits: Windows kept, ran and exported a preset the other drivers refuse.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKPN_NumbersAreNumbers() {
	Preset := JsonParse('{"id":"p","name":"P","keep_awake":true,"auto_click":true,'
		. '"allowed_apps":{"macos":[],"windows":[],"linux":[]},'
		. '"images":[{"id":"i","file":"i.png","enabled":true,"threshold":0.9}],'
		. '"texts":[{"id":"t","variants":["ok"],"max_distance":1,"enabled":true}]}')
	AssertEqual("", KeepAwakePresetInvalid(Preset), "numbers are accepted")
	Preset["images"][1]["threshold"] := "0.9"
	AssertEqual("preset_invalid_targets", KeepAwakePresetInvalid(Preset), "a threshold written as a string")
	Preset["images"][1]["threshold"] := 1
	Preset["texts"][1]["max_distance"] := "1"
	AssertEqual("preset_invalid_targets", KeepAwakePresetInvalid(Preset), "a distance written as a string")
}
Test("keep-awake presets: a number written as a string is refused (keep-awake-preset-number-types)",
	_TKPN_NumbersAreNumbers)
