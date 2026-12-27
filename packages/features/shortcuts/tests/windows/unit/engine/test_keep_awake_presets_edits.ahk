; tests/unit/shortcuts/engine/test_keep_awake_presets_edits.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets, Document and Edits (Windows)
; DESCRIPTION:
; Loading the user's document, every edit with its refusals (which must leave
; the document as it was) and the plan Windows runs for a preset.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKPE_Starters() {
	return Map("version", 7, "default_active", "beta",
		"presets", [_TKPV_Preset("id", "alpha", "name_key", "key.alpha", "name", ""),
			_TKPV_Preset("id", "beta", "name_key", "key.beta", "name", "")])
}

_TKPE_Doc() {
	return Map("version", 7, "active", "one",
		"presets", [_TKPV_Preset("id", "one"), _TKPV_Preset("id", "two", "name_key", "key.two")])
}

; The document as text, to prove a refused edit changed nothing.
_TKPE_Snapshot(Doc) => KeepAwakeLibraryJson(Doc)

_TKPE_Ids(Doc) {
	Ids := ""
	for Preset in Doc["presets"]
		Ids .= (Ids = "" ? "" : ",") . Preset["id"]
	return Ids
}

_TKPE_Refused(Expected, Edit, Label) {
	Doc := _TKPE_Doc()
	Before := _TKPE_Snapshot(Doc)
	Reason := ""
	AssertFalse(Edit.Call(Doc, &Reason), Label . " is refused")
	AssertEqual(Expected, Reason, Label)
	AssertEqual(Before, _TKPE_Snapshot(Doc), Label . " changes nothing")
}

_TKPE_FirstRun() {
	Starters := _TKPE_Starters()
	Reason := "left over"
	Doc := KeepAwakePresetsLoad(Starters, "", &Reason)
	AssertEqual("", Reason)
	AssertEqual(7, Doc["version"])
	AssertEqual("beta", Doc["active"], "the starters' default preset runs first")
	AssertEqual("alpha,beta", _TKPE_Ids(Doc))
	Doc["presets"][1]["allowed_apps"]["windows"].Push("B.exe")
	Doc["presets"].Push(_TKPV_Preset("id", "gamma"))
	AssertEqual(1, Starters["presets"][1]["allowed_apps"]["windows"].Length, "a starter is never edited in place")
	AssertEqual(2, Starters["presets"].Length)
	Broken := _TKPE_Starters()
	Broken["presets"][2]["keep_awake"] := 5
	Message := ""
	try KeepAwakePresetsLoad(Broken, "")
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("A starter preset is invalid: beta", Message, "a broken starters file is named, not run")
}
Test("keep-awake presets: a first run copies the starters (keep-awake-preset-first-run)", _TKPE_FirstRun)

_TKPE_BrokenDocuments() {
	Twice := _TKPE_Doc()
	Twice["presets"][2]["id"] := "one"
	BadSecond := _TKPE_Doc()
	BadSecond["presets"][2]["auto_click"] := 3
	OldVersion := _TKPE_Doc()
	OldVersion["version"] := 6
	NoVersion := _TKPE_Doc()
	NoVersion.Delete("version")
	Cases := Map("a list", [], "an old version", OldVersion, "no version", NoVersion,
		"presets keyed", Map("version", 7, "presets", Map()), "no presets", Map("version", 7),
		"no preset at all", Map("version", 7, "presets", []), "one invalid preset", BadSecond,
		"one id twice", Twice)
	for Label, Saved in Cases {
		Reason := ""
		AssertEqual("", KeepAwakePresetsLoad(_TKPE_Starters(), Saved, &Reason), Label)
		AssertEqual("presets_document_invalid", Reason, Label)
	}
}
Test("keep-awake presets: a broken saved document is refused (keep-awake-preset-broken)", _TKPE_BrokenDocuments)

_TKPE_SavedDocument() {
	Saved := _TKPE_Doc()
	Saved["active"] := "two"
	Saved["presets"][1].Delete("name")
	Saved["presets"][1]["name_key"] := "key.gone"
	Saved["presets"][2]["name_key"] := "key.gone.too"
	Saved["presets"].Push(_TKPV_Preset("id", "three", "name_key", "key.alpha", "name", ""))
	Saved["presets"][3].Delete("name")
	Doc := KeepAwakePresetsLoad(_TKPE_Starters(), Saved)
	AssertEqual("two", Doc["active"], "the user's choice is kept")
	AssertEqual("one", Doc["presets"][1]["name"], "a removed starter's copy takes its id as its name")
	AssertFalse(Doc["presets"][1].Has("name_key"))
	AssertEqual("Mine", Doc["presets"][2]["name"], "a named preset keeps its name")
	AssertEqual("key.gone.too", Doc["presets"][2]["name_key"])
	AssertEqual("key.alpha", Doc["presets"][3]["name_key"], "a shipped name_key stays translated")
	AssertFalse(Doc["presets"][3].Has("name"))
	AssertTrue(Saved["presets"][1].Has("name_key"), "the parsed file is not rewritten")
	for Active in ["ghost", ""] {
		Saved := _TKPE_Doc()
		Saved["active"] := Active
		AssertEqual("one", KeepAwakePresetsLoad(_TKPE_Starters(), Saved)["active"], "an unknown active: the first")
	}
	Saved := _TKPE_Doc()
	Saved.Delete("active")
	AssertEqual("one", KeepAwakePresetsLoad(_TKPE_Starters(), Saved)["active"], "no active: the first")
}
Test("keep-awake presets: a saved document keeps the user's presets (keep-awake-preset-saved)",
	_TKPE_SavedDocument)

_TKPE_ActiveAndSwitches() {
	Doc := _TKPE_Doc()
	AssertEqual("one", KeepAwakePresetsActive(Doc)["id"])
	AssertEqual("two", KeepAwakePresetsGet(Doc, "two")["id"])
	AssertEqual("", KeepAwakePresetsGet(Doc, "ghost"))
	AssertEqual("", KeepAwakePresetsGet(Doc, "TWO"), "ids are told apart by case")
	AssertTrue(KeepAwakePresetsSetActive(Doc, "two"))
	AssertEqual("two", Doc["active"])
	AssertEqual("two", KeepAwakePresetsActive(Doc)["id"])
	AssertTrue(KeepAwakePresetsSetSwitch(Doc, "two", "auto_click", 1))
	AssertEqual(1, KeepAwakePresetsGet(Doc, "two")["auto_click"])
	AssertTrue(KeepAwakePresetsSetSwitch(Doc, "two", "keep_awake", 0))
	AssertEqual(0, KeepAwakePresetsGet(Doc, "two")["keep_awake"])
	AssertEqual(1, KeepAwakePresetsGet(Doc, "one")["keep_awake"], "only the named preset changes")
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsSetActive(D, "ghost", &R), "an unknown active")
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsSetSwitch(D, "ghost", "auto_click", 1, &R),
		"a switch of an unknown preset")
	_TKPE_Refused("preset_invalid_switch", (D, &R) => KeepAwakePresetsSetSwitch(D, "one", "enabled", 1, &R),
		"a switch that does not exist")
	_TKPE_Refused("preset_invalid_switch", (D, &R) => KeepAwakePresetsSetSwitch(D, "one", "auto_click", 2, &R),
		"a switch value that is no boolean")
}
Test("keep-awake presets: choosing and switching a preset (keep-awake-preset-switches)", _TKPE_ActiveAndSwitches)

_TKPE_DuplicateRenameRemove() {
	Doc := _TKPE_Doc()
	AssertTrue(KeepAwakePresetsDuplicate(Doc, "two", "three", "Copy"))
	AssertEqual("one,two,three", _TKPE_Ids(Doc), "the copy comes last")
	Clone := KeepAwakePresetsGet(Doc, "three")
	AssertEqual("Copy", Clone["name"])
	AssertFalse(Clone.Has("name_key"), "a copy is the user's: it has no shipped name")
	AssertEqual("key.two", KeepAwakePresetsGet(Doc, "two")["name_key"], "the source keeps its own")
	Clone["allowed_apps"]["linux"].Push("b")
	AssertEqual(1, KeepAwakePresetsGet(Doc, "two")["allowed_apps"]["linux"].Length, "the copy is its own")
	AssertTrue(KeepAwakePresetsDuplicate(Doc, "one", "four", "Copy of one"), "a source without name_key")
	AssertTrue(KeepAwakePresetsRename(Doc, "two", "Renamed"))
	AssertEqual("Renamed", KeepAwakePresetsGet(Doc, "two")["name"])
	AssertFalse(KeepAwakePresetsGet(Doc, "two").Has("name_key"), "a renamed preset shows its new name")
	AssertTrue(KeepAwakePresetsRename(Doc, "one", "Again"))
	AssertTrue(KeepAwakePresetsRemove(Doc, "three"))
	AssertEqual("one,two,four", _TKPE_Ids(Doc))
	AssertEqual("one", Doc["active"], "removing another preset keeps the active one")
	AssertTrue(KeepAwakePresetsSetActive(Doc, "four"))
	AssertTrue(KeepAwakePresetsRemove(Doc, "four"))
	AssertEqual("one", Doc["active"], "removing the active preset runs the first one")
}
Test("keep-awake presets: duplicate, rename and remove (keep-awake-preset-manage)", _TKPE_DuplicateRenameRemove)

_TKPE_ManageRefusals() {
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsDuplicate(D, "ghost", "new", "N", &R), "unknown source")
	_TKPE_Refused("preset_invalid_id", (D, &R) => KeepAwakePresetsDuplicate(D, "one", "a b", "N", &R), "bad new id")
	_TKPE_Refused("preset_id_taken", (D, &R) => KeepAwakePresetsDuplicate(D, "one", "two", "N", &R), "taken id")
	for Value in ["", 5] {
		Name := Value
		_TKPE_Refused("preset_invalid_name", (D, &R) => KeepAwakePresetsDuplicate(D, "one", "new", Name, &R),
			"a copy named nothing")
		_TKPE_Refused("preset_invalid_name", (D, &R) => KeepAwakePresetsRename(D, "one", Name, &R),
			"a rename to nothing")
	}
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsRename(D, "ghost", "N", &R), "unknown rename")
	_TKPE_Refused("preset_unknown", (D, &R) => KeepAwakePresetsRemove(D, "ghost", &R), "unknown removal")
	Doc := _TKPE_Doc()
	AssertTrue(KeepAwakePresetsRemove(Doc, "two"))
	Reason := ""
	AssertFalse(KeepAwakePresetsRemove(Doc, "one", &Reason))
	AssertEqual("preset_last", Reason, "the last preset cannot be removed")
	AssertEqual("one", _TKPE_Ids(Doc))
}
Test("keep-awake presets: a refused management edit (keep-awake-preset-manage-refusals)", _TKPE_ManageRefusals)

_TKPE_Add() {
	Doc := _TKPE_Doc()
	Added := _TKPV_Preset("id", "new")
	Reason := "left over"
	AssertTrue(KeepAwakePresetsAdd(Doc, Added, &Reason))
	AssertEqual("", Reason)
	AssertEqual("one,two,new", _TKPE_Ids(Doc))
	Added["images"][1]["enabled"] := 0
	AssertEqual(1, KeepAwakePresetsGet(Doc, "new")["images"][1]["enabled"], "the document holds its own copy")
	_TKPE_Refused("preset_invalid_switch",
		(D, &R) => KeepAwakePresetsAdd(D, _TKPV_Preset("id", "new", "auto_click", 9), &R), "an invalid preset")
	_TKPE_Refused("preset_id_taken", (D, &R) => KeepAwakePresetsAdd(D, _TKPV_Preset("id", "two"), &R), "a taken id")
}
Test("keep-awake presets: adding a preset (keep-awake-preset-add)", _TKPE_Add)
