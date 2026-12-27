; tests/unit/shortcuts/engine/test_keep_awake_presets_validation.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets, Validation (Windows)
; DESCRIPTION:
; What KeepAwakePresetInvalid answers for every field of a preset, at its
; bounds. The document moves between machines and OSes: a preset this port let
; through would be refused elsewhere, or run with a target it cannot use.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKPV_Image(Extra*) {
	Image := Map("id", "button", "file", "button.png", "enabled", 1)
	Image.Set(Extra*)
	return Image
}

_TKPV_Text(Extra*) {
	Text := Map("id", "caption", "variants", ["Allow"], "max_distance", 1, "enabled", 1)
	Text.Set(Extra*)
	return Text
}

_TKPV_Preset(Extra*) {
	Preset := Map("id", "mine", "name", "Mine", "keep_awake", 1, "auto_click", 0,
		"allowed_apps", Map("macos", ["a.b"], "windows", ["A.exe"], "linux", ["a"]),
		"images", [_TKPV_Image()], "texts", [_TKPV_Text()])
	Preset.Set(Extra*)
	return Preset
}

_TKPV_Is(Expected, Preset, Label) {
	AssertEqual(Expected, KeepAwakePresetInvalid(Preset), Label)
}

_TKPV_Ids() {
	_TKPV_Is("", _TKPV_Preset(), "the base preset is valid")
	Long := "abcdefgh"
	Long .= Long
	Long .= Long
	Long .= Long
	AssertEqual(64, StrLen(Long))
	for Good in ["a", "Z9_-x", Long]
		_TKPV_Is("", _TKPV_Preset("id", Good), "accepted id " . Good)
	for Bad in ["", Long . "a", "a b", " a", "a ", "a.b", "é", 5, Map()]
		_TKPV_Is("preset_invalid_id", _TKPV_Preset("id", Bad), "refused id of type " . Type(Bad))
	NoId := _TKPV_Preset()
	NoId.Delete("id")
	_TKPV_Is("preset_invalid_id", NoId, "a preset without an id")
	for Bad in ["", 0, ["id"]]
		_TKPV_Is("preset_invalid_id", Bad, "a preset that is no object of fields")
}
Test("keep-awake presets: an id is 1 to 64 letters, digits, _ or - (keep-awake-preset-id)", _TKPV_Ids)

_TKPV_Names() {
	Bare := _TKPV_Preset()
	Bare.Delete("name")
	_TKPV_Is("preset_invalid_name", Bare, "neither name nor name_key")
	for Bad in ["", 5] {
		_TKPV_Is("preset_invalid_name", _TKPV_Preset("name", Bad), "a name of no text")
		Keyed := Bare.Clone()
		Keyed["name_key"] := Bad
		_TKPV_Is("preset_invalid_name", Keyed, "a name_key of no text")
	}
	Keyed := Bare.Clone()
	Keyed["name_key"] := "keepawake.preset.simple"
	_TKPV_Is("", Keyed, "a name_key alone names a preset")
	_TKPV_Is("", _TKPV_Preset("name", "", "name_key", "k"), "a name_key covers an empty name")
}
Test("keep-awake presets: a preset is named by a text or a name_key (keep-awake-preset-name)", _TKPV_Names)

_TKPV_Switches() {
	for Key in ["keep_awake", "auto_click"] {
		for Good in [0, 1]
			_TKPV_Is("", _TKPV_Preset(Key, Good), Key . " on or off")
		for Bad in [2, -1, "1", 1.0, ""]
			_TKPV_Is("preset_invalid_switch", _TKPV_Preset(Key, Bad), Key . " refuses " . Type(Bad) . " " . Bad)
		Missing := _TKPV_Preset()
		Missing.Delete(Key)
		_TKPV_Is("preset_invalid_switch", Missing, Key . " is required")
	}
}
Test("keep-awake presets: each switch is a boolean (keep-awake-preset-switch)", _TKPV_Switches)

_TKPV_Apps() {
	for Bad in [[], "", 1]
		_TKPV_Is("preset_invalid_apps", _TKPV_Preset("allowed_apps", Bad), "allowed_apps must be keyed by OS")
	AssertEqual(3, KeepAwakePresetsOses().Length)
	for OsName in ["macos", "windows", "linux"] {
		Preset := _TKPV_Preset()
		Preset["allowed_apps"].Delete(OsName)
		_TKPV_Is("preset_invalid_apps", Preset, OsName . " list missing")
		for Bad in ["x", Map(), [""], [5], ["ok", ""]] {
			Preset := _TKPV_Preset()
			Preset["allowed_apps"][OsName] := Bad
			_TKPV_Is("preset_invalid_apps", Preset, OsName . " refuses a " . Type(Bad))
		}
		Preset := _TKPV_Preset()
		Preset["allowed_apps"][OsName] := []
		_TKPV_Is("", Preset, OsName . " may allow no app")
	}
}
Test("keep-awake presets: each OS has a list of named apps (keep-awake-preset-apps)", _TKPV_Apps)

_TKPV_ImageTargets() {
	Refused := "preset_invalid_targets"
	for Key in ["images", "texts"] {
		_TKPV_Is(Refused, _TKPV_Preset(Key, Map()), Key . " must be a list")
		Missing := _TKPV_Preset()
		Missing.Delete(Key)
		_TKPV_Is(Refused, Missing, Key . " is required")
	}
	_TKPV_Is(Refused, _TKPV_Preset("images", ["button"]), "an image that is no object")
	_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image("id", "a b")]), "an image id with a space")
	_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image(), _TKPV_Image()]), "two images with one id")
	_TKPV_Is("", _TKPV_Preset("images", [_TKPV_Image(), _TKPV_Image("id", "other")]), "two image ids")
	for Bad in [5, "", ".png", "a.jpg", "a.png.exe", "..\a.png", "a b.png", "apng", "x\a.png"]
		_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image("file", Bad)]), "file " . Bad)
	_TKPV_Is("", _TKPV_Preset("images", [_TKPV_Image("file", "A_1-b.png")]), "a plain png file name")
	_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image("enabled", 2)]), "image enabled is a boolean")
	for Bad in ["", 0, -0.5, 1.001, 2]
		_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image("threshold", Bad)]), "threshold " . Bad)
	for Good in [0.001, 0.92, 1]
		_TKPV_Is("", _TKPV_Preset("images", [_TKPV_Image("threshold", Good)]), "threshold " . Good)
	for Bad in ["2", "", 0, -1, 1.0e308, Map()]
		_TKPV_Is(Refused, _TKPV_Preset("images", [_TKPV_Image("capture_scale", Bad)]), "capture scale of " . Type(Bad))
	for Good in [0.001, 1, 1.5, 1.0e307]
		_TKPV_Is("", _TKPV_Preset("images", [_TKPV_Image("capture_scale", Good)]), "capture scale " . Good)
}
Test("keep-awake presets: an image target is a png with a threshold in (0, 1] (keep-awake-preset-image)",
	_TKPV_ImageTargets)

_TKPV_TextTargets() {
	Refused := "preset_invalid_targets"
	_TKPV_Is(Refused, _TKPV_Preset("texts", ["caption"]), "a caption that is no object")
	_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text("id", "a b")]), "a caption id with a space")
	_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text(), _TKPV_Text()]), "two captions with one id")
	_TKPV_Is("", _TKPV_Preset("texts", [_TKPV_Text(), _TKPV_Text("id", "other")]), "two caption ids")
	_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text("id", "button")]), "a caption may not take an image id")
	for Bad in ["Allow", Map(), [], [""], [5], ["Allow", ""]]
		_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text("variants", Bad)]), "variants of " . Type(Bad))
	_TKPV_Is("", _TKPV_Preset("texts", [_TKPV_Text("variants", ["a", "b"])]), "several variants")
	for Bad in [-1, 1.5, "x", ""]
		_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text("max_distance", Bad)]), "distance " . Bad)
	for Good in [0, 3]
		_TKPV_Is("", _TKPV_Preset("texts", [_TKPV_Text("max_distance", Good)]), "distance " . Good)
	_TKPV_Is(Refused, _TKPV_Preset("texts", [_TKPV_Text("enabled", "1")]), "caption enabled is a boolean")
}
Test("keep-awake presets: a text target has variants and a whole distance (keep-awake-preset-text)",
	_TKPV_TextTargets)
