; tests/unit/shortcuts/engine/test_keep_awake_presets_targets.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets, Apps, Targets and Plan (Windows)
; DESCRIPTION:
; The allowed apps and the targets a preset is edited with, and the plan the
; auto-clicker receives: only enabled targets, each with what it needs.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKPT_Apps() {
	Doc := _TKPE_Doc()
	Apps := ["Code.exe", "B.exe"]
	Reason := "left over"
	AssertTrue(KeepAwakePresetsSetApps(Doc, "one", "windows", Apps, &Reason))
	AssertEqual("", Reason)
	Apps.Push("C.exe")
	Stored := KeepAwakePresetsGet(Doc, "one")["allowed_apps"]
	AssertEqual(2, Stored["windows"].Length, "the preset holds its own list")
	AssertEqual("B.exe", Stored["windows"][2])
	AssertEqual("a.b", Stored["macos"][1], "the other OSes keep theirs")
	AssertTrue(KeepAwakePresetsSetApps(Doc, "one", "linux", []))
	AssertEqual(0, Stored["linux"].Length)
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsSetApps(D, "ghost", "windows", [], &R), "unknown")
	_TKPE_Refused("preset_invalid_apps", (D, &R) => KeepAwakePresetsSetApps(D, "one", "beos", [], &R), "an OS")
	for Value in [[""], "A.exe", [5]] {
		Bad := Value
		_TKPE_Refused("preset_invalid_apps", (D, &R) => KeepAwakePresetsSetApps(D, "one", "windows", Bad, &R),
			"a list of " . Type(Bad))
	}
}
Test("keep-awake presets: the allowed apps of one OS (keep-awake-preset-set-apps)", _TKPT_Apps)

_TKPT_PutTarget() {
	Doc := _TKPE_Doc()
	Preset := KeepAwakePresetsGet(Doc, "one")
	Second := _TKPV_Image("id", "second", "file", "second.png")
	Reason := "left over"
	AssertTrue(KeepAwakePresetsPutTarget(Doc, "one", "images", Second, &Reason))
	AssertEqual("", Reason)
	AssertEqual(2, Preset["images"].Length, "a new id is added")
	AssertEqual("second", Preset["images"][2]["id"])
	Second["enabled"] := 0
	AssertEqual(1, Preset["images"][2]["enabled"], "the preset holds its own copy")
	Changed := _TKPV_Image("threshold", 0.7)
	AssertTrue(KeepAwakePresetsPutTarget(Doc, "one", "images", Changed))
	AssertEqual(2, Preset["images"].Length, "a known id is replaced, not added twice")
	AssertEqual(0.7, Preset["images"][1]["threshold"])
	Changed["threshold"] := 0.1
	AssertEqual(0.7, Preset["images"][1]["threshold"])
	AssertTrue(KeepAwakePresetsPutTarget(Doc, "one", "texts", _TKPV_Text("max_distance", 2)))
	AssertEqual(1, Preset["texts"].Length)
	AssertEqual(2, Preset["texts"][1]["max_distance"])
}
Test("keep-awake presets: a target is added or replaced by its id (keep-awake-preset-put-target)", _TKPT_PutTarget)

_TKPT_PutRefusals() {
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsPutTarget(D, "ghost", "images", _TKPV_Image(), &R),
		"an unknown preset")
	for Value in ["apps", "name", ""] {
		Kind := Value
		_TKPE_Refused("preset_invalid_targets", (D, &R) => KeepAwakePresetsPutTarget(D, "one", Kind, _TKPV_Image(), &R),
			"the kind " . Kind)
	}
	for Value in ["button", [], Map("file", "n.png", "enabled", 1), _TKPV_Image("file", "n.gif")] {
		Bad := Value
		_TKPE_Refused("preset_invalid_targets", (D, &R) => KeepAwakePresetsPutTarget(D, "one", "images", Bad, &R),
			"an image of " . Type(Bad))
	}
	_TKPE_Refused("preset_invalid_targets",
		(D, &R) => KeepAwakePresetsPutTarget(D, "one", "texts", _TKPV_Text("id", "button"), &R),
		"a caption taking an image id")
}
Test("keep-awake presets: an invalid target is not kept (keep-awake-preset-put-refusals)", _TKPT_PutRefusals)

_TKPT_RemoveTarget() {
	Doc := _TKPE_Doc()
	Preset := KeepAwakePresetsGet(Doc, "one")
	AssertTrue(KeepAwakePresetsPutTarget(Doc, "one", "images", _TKPV_Image("id", "second", "file", "s.png")))
	AssertTrue(KeepAwakePresetsRemoveTarget(Doc, "one", "second"))
	AssertEqual(1, Preset["images"].Length)
	AssertEqual("button", Preset["images"][1]["id"])
	AssertEqual(1, Preset["texts"].Length)
	AssertTrue(KeepAwakePresetsRemoveTarget(Doc, "one", "caption"))
	AssertEqual(0, Preset["texts"].Length)
	AssertEqual(1, Preset["images"].Length)
	AssertTrue(KeepAwakePresetsRemoveTarget(Doc, "one", "button"))
	AssertEqual(0, Preset["images"].Length)
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsRemoveTarget(D, "ghost", "button", &R), "unknown")
	_TKPE_Refused("target_unknown", (D, &R) => KeepAwakePresetsRemoveTarget(D, "one", "ghost", &R), "no target")
}
Test("keep-awake presets: a target is removed by its id (keep-awake-preset-remove-target)", _TKPT_RemoveTarget)

_TKPT_Plan() {
	Preset := _TKPV_Preset("keep_awake", 0, "auto_click", 1,
		"images", [_TKPV_Image("id", "off", "file", "off.png", "enabled", 0), _TKPV_Image(),
			_TKPV_Image("id", "own", "file", "own.png", "threshold", 0.6, "capture_scale", 1.5)],
		"texts", [_TKPV_Text("id", "quiet", "enabled", 0), _TKPV_Text("max_distance", 2)])
	Plan := KeepAwakePresetsPlan(Preset, "linux", "D:\img", "|", Map("threshold", 0.92))
	AssertEqual(0, Plan["keep_awake"])
	AssertEqual(1, Plan["auto_click"])
	AssertEqual(1, Plan["allowed_apps"].Length)
	AssertEqual("a", Plan["allowed_apps"][1], "the apps of the asked OS")
	AssertEqual(2, Plan["templates"].Length, "a disabled image is not searched")
	First := Plan["templates"][1], Second := Plan["templates"][2]
	AssertEqual("button", First["id"])
	AssertEqual("D:\img|button.png", First["path"])
	AssertEqual(0.92, First["threshold"], "the default threshold")
	AssertFalse(First.Has("capture_scale"))
	AssertEqual("own", Second["id"])
	AssertEqual(0.6, Second["threshold"], "the image's own threshold")
	AssertEqual(1.5, Second["capture_scale"])
	AssertEqual(1, Plan["text_targets"].Length, "a disabled caption is not read")
	Target := Plan["text_targets"][1]
	AssertEqual("caption", Target["id"])
	AssertEqual(2, Target["max_distance"])
	AssertEqual("Allow", Target["variants"][1])
	Target["variants"].Push("x")
	Plan["allowed_apps"].Push("x")
	AssertEqual(1, Preset["texts"][2]["variants"].Length, "a plan never edits the preset")
	AssertEqual(1, Preset["allowed_apps"]["linux"].Length)
	Message := ""
	try KeepAwakePresetsPlan(_TKPV_Preset("keep_awake", 7), "windows", "d", "\", Map("threshold", 1))
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("A plan needs a valid preset.", Message)
}
Test("keep-awake presets: a plan holds the enabled targets only (keep-awake-preset-plan)", _TKPT_Plan)
