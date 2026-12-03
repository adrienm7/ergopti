; tests/unit/modules/shortcuts/test_keep_awake_presets.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets (Windows port)
; DESCRIPTION:
; Replays _shared/tests/corpus/keep_awake/keep_awake_presets_vectors.json,
; which the macOS and Linux suites replay through
; _shared/shortcuts/engine/keep_awake/presets.lua, through
; modules/shortcuts/keep_awake_presets.ahk.
;
; ROOT CAUSE ENCODED:
; The presets document moves between machines and OSes. A port that accepted
; an edit the shared store refuses, or chose another preset after a deletion,
; would write a document the other drivers reject or run another preset.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKP_Json(Relative) {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\" . Relative, "UTF-8"))
}

_TKP_Step(Doc, Step, &Reason) {
	Args := Step["args"]
	switch Step["op"] {
		case "set_active": return KeepAwakePresetsSetActive(Doc, Args[1], &Reason)
		case "set_switch": return KeepAwakePresetsSetSwitch(Doc, Args[1], Args[2], Args[3], &Reason)
		case "duplicate": return KeepAwakePresetsDuplicate(Doc, Args[1], Args[2], Args[3], &Reason)
		case "add": return KeepAwakePresetsAdd(Doc, Args[1], &Reason)
		case "rename": return KeepAwakePresetsRename(Doc, Args[1], Args[2], &Reason)
		case "remove": return KeepAwakePresetsRemove(Doc, Args[1], &Reason)
		case "set_apps": return KeepAwakePresetsSetApps(Doc, Args[1], Args[2], Args[3], &Reason)
		case "put_target": return KeepAwakePresetsPutTarget(Doc, Args[1], Args[2], Args[3], &Reason)
		case "remove_target": return KeepAwakePresetsRemoveTarget(Doc, Args[1], Args[2], &Reason)
	}
	throw ValueError("Unknown corpus op " . Step["op"])
}

_TKP_Vector(Starters, Vector) {
	Doc := KeepAwakePresetsLoad(Starters, "")
	for Index, Step in Vector["steps"] {
		Reason := ""
		Ok := _TKP_Step(Doc, Step, &Reason)
		AssertEqual(Step["ok"], Ok ? 1 : 0, Vector["id"] . " step " . Index)
		if Step.Has("reason")
			AssertEqual(Step["reason"], Reason, Vector["id"] . " reason " . Index)
	}
	AssertEqual(Vector["expect_active"], Doc["active"], Vector["id"] . " active")
	Ids := ""
	for Preset in Doc["presets"]
		Ids .= (Ids = "" ? "" : ",") . Preset["id"]
	Expected := ""
	for Id in Vector["expect_ids"]
		Expected .= (Expected = "" ? "" : ",") . Id
	AssertEqual(Expected, Ids, Vector["id"] . " ids")
	if Vector.Has("expect_name")
		AssertEqual(Vector["expect_name"]["name"], KeepAwakePresetsGet(Doc, Vector["expect_name"]["id"])["name"],
			Vector["id"] . " name")
	AssertTrue(IsObject(KeepAwakePresetsLoad(Starters, Doc)), Vector["id"] . " the edited document reloads")
}

_TKP_Edits() {
	Corpus := _TKP_Json("tests\corpus\keep_awake\keep_awake_presets_vectors.json")
	Starters := _TKP_Json("shortcuts\data\keep_awake_presets.json")
	Checked := 0
	for Vector in Corpus["edits"] {
		_TKP_Vector(Starters, Vector)
		Checked += 1
	}
	AssertTrue(Checked >= 9, "expected the edit vectors, found " . Checked)
	Broken := KeepAwakePresetsLoad(Starters, Map("version", Starters["version"], "presets", []), &Reason)
	AssertFalse(IsObject(Broken), "a broken saved document is refused")
	AssertEqual("presets_document_invalid", Reason, "its reason")
}
Test("anti-sleep presets: the port replays every corpus edit (keep-awake-presets-vectors)", _TKP_Edits)

; A saved document keeps a copy of a starter the starters file no longer ships,
; named after its id once its translated name is gone.
_TKP_Loads() {
	Corpus := _TKP_Json("tests\corpus\keep_awake\keep_awake_presets_vectors.json")
	Starters := _TKP_Json("shortcuts\data\keep_awake_presets.json")
	Checked := 0
	for Vector in Corpus["loads"] {
		Reason := ""
		Doc := KeepAwakePresetsLoad(Starters, Vector["saved"], &Reason)
		AssertTrue(IsObject(Doc), Vector["id"] . " loads: " . Reason)
		AssertEqual(Vector["expect_active"], Doc["active"], Vector["id"] . " active")
		Ids := ""
		for Preset in Doc["presets"]
			Ids .= (Ids = "" ? "" : ",") . Preset["id"]
		Expected := ""
		for Id in Vector["expect_ids"]
			Expected .= (Expected = "" ? "" : ",") . Id
		AssertEqual(Expected, Ids, Vector["id"] . " ids")
		for Name in Vector["expect_names"] {
			Preset := KeepAwakePresetsGet(Doc, Name["id"])
			AssertEqual(Name.Get("name", ""), Preset.Get("name", ""), Vector["id"] . " " . Name["id"] . " name")
			AssertEqual(Name.Get("name_key", ""), Preset.Get("name_key", ""), Vector["id"] . " " . Name["id"] . " name_key")
		}
		AssertTrue(IsObject(KeepAwakePresetsLoad(Starters, Doc)), Vector["id"] . " the loaded document reloads")
		Checked += 1
	}
	AssertTrue(Checked >= 1, "expected the load vectors, found " . Checked)
}
Test("anti-sleep presets: the port replays every corpus load (keep-awake-presets-vectors)", _TKP_Loads)

_TKP_Plans() {
	Corpus := _TKP_Json("tests\corpus\keep_awake\keep_awake_presets_vectors.json")
	Starters := _TKP_Json("shortcuts\data\keep_awake_presets.json")
	Defaults := _TKP_Json("shortcuts\data\auto_click_defaults.json")
	for Vector in Corpus["plans"] {
		Doc := KeepAwakePresetsLoad(Starters, "")
		Plan := KeepAwakePresetsPlan(KeepAwakePresetsGet(Doc, Vector["preset"]), Vector["os"], Vector["images_dir"],
			Vector["separator"], Defaults)
		Expect := Vector["expect"]
		AssertEqual(Expect["keep_awake"], Plan["keep_awake"], Vector["id"] . " keep_awake")
		AssertEqual(Expect["auto_click"], Plan["auto_click"], Vector["id"] . " auto_click")
		AssertEqual(Expect["allowed_apps"].Length, Plan["allowed_apps"].Length, Vector["id"] . " apps")
		AssertEqual(Expect["templates"], Plan["templates"].Length, Vector["id"] . " templates")
		AssertEqual(Expect["text_targets"], Plan["text_targets"].Length, Vector["id"] . " text targets")
	}
}
Test("anti-sleep presets: the port plans every corpus preset (keep-awake-presets-vectors)", _TKP_Plans)

; An image's capture scale (the display scale it was captured at) reaches its template.
_TKP_PlanImages() {
	Corpus := _TKP_Json("tests\corpus\keep_awake\keep_awake_presets_vectors.json")
	Starters := _TKP_Json("shortcuts\data\keep_awake_presets.json")
	Defaults := _TKP_Json("shortcuts\data\auto_click_defaults.json")
	for Vector in Corpus["plan_images"] {
		Doc := KeepAwakePresetsLoad(Starters, "")
		Preset := KeepAwakePresetsGet(Doc, Vector["preset"])
		Preset["images"] := Vector["images"]
		Plan := KeepAwakePresetsPlan(Preset, Vector["os"], Vector["images_dir"], Vector["separator"], Defaults)
		AssertEqual(Vector["expect"].Length, Plan["templates"].Length, Vector["id"] . " templates")
		for Index, Expected in Vector["expect"] {
			Template := Plan["templates"][Index]
			AssertEqual(Expected["id"], Template["id"], Vector["id"] . " id " . Index)
			AssertEqual(Expected.Has("capture_scale") ? 1 : 0, Template.Has("capture_scale") ? 1 : 0,
				Vector["id"] . " has scale " . Index)
			if Expected.Has("capture_scale")
				AssertEqual(Expected["capture_scale"], Template["capture_scale"], Vector["id"] . " scale " . Index)
		}
	}
}
Test("anti-sleep presets: an image's capture scale reaches its template (auto-click-capture-scale)", _TKP_PlanImages)
