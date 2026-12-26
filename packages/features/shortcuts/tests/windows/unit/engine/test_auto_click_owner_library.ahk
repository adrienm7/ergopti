; tests/unit/shortcuts/engine/test_auto_click_owner_library.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets Owner (Windows)
; DESCRIPTION:
; What shortcuts/engine/auto_click.ahk does with the user's presets document:
; where it lives, what runs while it is absent or broken, what an edit writes,
; what a refused or unwritable edit leaves, and the menu rows it gives.
;
; ROOT CAUSE ENCODED:
; The document is the user's own work: a broken or refused edit that replaced
; it, or a failed write that claimed success, would lose presets without a word.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body(Folder, Lines) with an empty configuration folder, a fresh owner,
; the log kept and the tray rebuild only requested, never run.
_TACO_With(Body) {
	global _ConfigDir, _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootRetryGeneration
	global _TrayRootAutomaticRetryCount, _TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn
	global _TrayRootLatestCallerLlm, _LOGGER_DEDUP_KEY
	SavedDir := _ConfigDir
	Owner := Map()
	for Name in ["doc", "session", "coupled", "clicks", "vision_started", "ports", "timer", "last_refusal"]
		Owner[Name] := AutoClickOwner.%Name%
	Tray := [_TrayRootActive, _TrayRootRequestedGeneration, _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount,
		_TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm]
	Vision := [ScreenVisionOwner.state, ScreenVisionOwner.ready]
	Folder := A_Temp . "\ergopti_taco_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder)
	Lines := []
	try {
		_ConfigDir := Folder . "\"
		AutoClickOwner.doc := 0, AutoClickOwner.session := 0, AutoClickOwner.coupled := false
		AutoClickOwner.clicks := 0, AutoClickOwner.vision_started := false, AutoClickOwner.ports := 0
		AutoClickOwner.timer := 0, AutoClickOwner.last_refusal := ""
		_TrayRootActive := true
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Folder, Lines)
	} finally {
		LoggerClearTestSink()
		for Name, Value in Owner
			AutoClickOwner.%Name% := Value
		_TrayRootActive := Tray[1], _TrayRootRequestedGeneration := Tray[2], _TrayRootRetryGeneration := Tray[3]
		_TrayRootAutomaticRetryCount := Tray[4], _TrayRootLatestAuthorizeFn := Tray[5]
		_TrayRootLatestWorkerFn := Tray[6], _TrayRootLatestCallerLlm := Tray[7]
		ScreenVisionOwner.state := Vision[1], ScreenVisionOwner.ready := Vision[2]
		_ConfigDir := SavedDir
		try DirDelete(Folder, true)
	}
}

_TACO_Index(Folder) {
	return Folder . "\auto_click\presets.json"
}

_TACO_Logged(Lines, Needle) {
	for Line in Lines {
		if InStr(Line, "[AutoClick] " . Needle, true)
			return true
	}
	return false
}

_TACO_Rebuilds() {
	global _TrayRootRequestedGeneration
	return _TrayRootRequestedGeneration
}

_TACO_Write(Folder, Text) {
	DirCreate(Folder . "\auto_click")
	FileAppend(Text, _TACO_Index(Folder), "UTF-8-RAW")
}





; ===========================
; ===========================
; ======= 2/ Document =======
; ===========================
; ===========================

_TACO_Paths(Root, Lines) {
	global _ConfigDir
	for Dir in [Root . "\", Root] {
		_ConfigDir := Dir
		AutoClickLibraryPaths(&Folder, &Images, &Index)
		AssertEqual(Root . "\auto_click", Folder)
		AssertEqual(Root . "\auto_click\images", Images)
		AssertEqual(Root . "\auto_click\presets.json", Index)
	}
	AssertEqual(0.92, _AutoClickShared("shortcuts\data\auto_click_defaults.json")["threshold"])
}
Test("anti-sleep owner: the library lives in the configuration folder", () => _TACO_With(_TACO_Paths))

_TACO_Starters(Folder, Lines) {
	Doc := AutoClickDocument()
	AssertEqual("simple", Doc["active"])
	AssertEqual(2, Doc["presets"].Length)
	AssertFalse(FileExist(_TACO_Index(Folder)) != "", "reading writes nothing")
	AssertFalse(_TACO_Logged(Lines, "The presets document is invalid"), "an absent file is no error")
	_TACO_Write(Folder, "{")
	AssertTrue(AutoClickDocument() == Doc, "the document is read once")
}
Test("anti-sleep owner: without a saved file the starter presets run", () => _TACO_With(_TACO_Starters))

_TACO_Saved() {
	Body(Folder, Lines) {
		Starters := _AutoClickShared("shortcuts\data\keep_awake_presets.json")
		Doc := KeepAwakePresetsLoad(Starters, "")
		Doc["active"] := "vscode"
		_TACO_Write(Folder, KeepAwakeLibraryJson(Doc))
		AssertEqual("vscode", AutoClickDocument()["active"])
		AssertFalse(_TACO_Logged(Lines, "The presets document is invalid"))
	}
	_TACO_With(Body)
}
Test("anti-sleep owner: the saved document is the one that runs", _TACO_Saved)

_TACO_Broken() {
	for Text in ["{ not json", '{"version":1,"presets":[]}'] {
		_TACO_With(((Content, Folder, Lines) => _TACO_BrokenBody(Content, Folder, Lines)).Bind(Text))
	}
}
_TACO_BrokenBody(Content, Folder, Lines) {
	_TACO_Write(Folder, Content)
	Doc := AutoClickDocument()
	AssertEqual("simple", Doc["active"], "the starters run")
	AssertTrue(_TACO_Logged(Lines,
		"The presets document is invalid (presets_document_invalid); the starter presets run until it is fixed."))
	AssertEqual(Content, FileRead(_TACO_Index(Folder), "UTF-8"), "the broken file stays on disk")
}
Test("anti-sleep owner: a broken saved file is reported, kept and replaced by the starters in memory", _TACO_Broken)





; ========================
; ========================
; ======= 3/ Edits =======
; ========================
; ========================

_TACO_Edited(Folder, Lines) {
	AutoClickOwner.last_refusal := "old"
	Before := _TACO_Rebuilds()
	AssertTrue(AutoClickEdit(KeepAwakePresetsSetSwitch, "simple", "auto_click", 1))
	AssertEqual("", AutoClickOwner.last_refusal)
	Saved := FileRead(_TACO_Index(Folder), "UTF-8")
	AssertContains(Saved, '"auto_click":true')
	AssertEqual(1, JsonParse(Saved)["presets"][1]["auto_click"])
	AssertTrue(DirExist(Folder . "\auto_click\images") != "", "the image folder is there")
	AssertFalse(FileExist(_TACO_Index(Folder) . ".partial") != "", "no sibling file is left")
	AssertTrue(_TACO_Logged(Lines, "Preset edit saved."))
	AssertEqual(Before + 1, _TACO_Rebuilds(), "the menu is rebuilt once")
	; A second edit replaces the file.
	AssertTrue(AutoClickEdit(KeepAwakePresetsSetActive, "vscode"))
	AssertEqual("vscode", JsonParse(FileRead(_TACO_Index(Folder), "UTF-8"))["active"])
}
Test("anti-sleep owner: an accepted edit is written and the menu rebuilt", () => _TACO_With(_TACO_Edited))

_TACO_Refused(Folder, Lines) {
	Before := _TACO_Rebuilds()
	AssertFalse(AutoClickEdit(KeepAwakePresetsSetActive, "nope"))
	AssertEqual("preset_unknown", AutoClickOwner.last_refusal)
	AssertTrue(_TACO_Logged(Lines, "Preset edit refused: reason=preset_unknown."))
	AssertFalse(FileExist(_TACO_Index(Folder)) != "", "a refused edit writes nothing")
	AssertFalse(_TACO_Logged(Lines, "Preset edit saved."))
	AssertEqual(Before, _TACO_Rebuilds())
}
Test("anti-sleep owner: a refused edit writes nothing and keeps its reason", () => _TACO_With(_TACO_Refused))

; A folder where the sibling file or the document itself should be.
_TACO_Unwritable(Blocked, Message, Folder, Lines) {
	DirCreate(Folder . "\auto_click\" . Blocked . "\kept")
	AutoClickOwner.doc := KeepAwakePresetsLoad(_AutoClickShared("shortcuts\data\keep_awake_presets.json"), "")
	Before := _TACO_Rebuilds()
	AssertFalse(AutoClickEdit(KeepAwakePresetsSetActive, "vscode"))
	AssertEqual("presets_write_failed", AutoClickOwner.last_refusal)
	AssertTrue(_TACO_Logged(Lines, "The presets document could not be written: " . Message), "the log says what failed")
	AssertFalse(_TACO_Logged(Lines, "Preset edit saved."))
	AssertEqual(Before, _TACO_Rebuilds())
}
Test("anti-sleep owner: a sibling file that cannot be written fails the edit",
	() => _TACO_With(_TACO_Unwritable.Bind("presets.json.partial", "the sibling file ")))
Test("anti-sleep owner: a sibling file that cannot replace the document fails the edit",
	() => _TACO_With(_TACO_Unwritable.Bind("presets.json", "the sibling file could not replace ")))

_TACO_Plan(Folder, Lines) {
	AutoClickOwner.doc := KeepAwakePresetsLoad(_AutoClickShared("shortcuts\data\keep_awake_presets.json"), "")
	AutoClickOwner.doc["active"] := "vscode"
	AutoClickOwner.doc["presets"][2]["images"].Push(Map("id", "b", "file", "b.png", "enabled", 1))
	Plan := AutoClickActivePlan()
	AssertEqual(1, Plan["auto_click"])
	AssertEqual(Folder . "\auto_click\images\b.png", Plan["templates"][1]["path"])
	AssertEqual(0.92, Plan["templates"][1]["threshold"])
	AssertEqual("Code.exe", Plan["allowed_apps"][1], "the Windows apps")
}
Test("anti-sleep owner: the active plan is the Windows one of the active preset", () => _TACO_With(_TACO_Plan))





; ============================
; ============================
; ======= 4/ Menu rows =======
; ============================
; ============================

_TACO_Rows(Folder, Lines) {
	AutoClickOwner.doc := Map("version", 1, "active", "b", "presets", [
		Map("id", "a", "name_key", "keepawake.preset.simple"), Map("id", "b", "name", "Mine")])
	Rows := AutoClickPresetRows()
	AssertEqual(2, Rows.Length)
	AssertEqual(t("keepawake.preset.simple"), Rows[1]["label"])
	AssertEqual("Mine", Rows[2]["label"])
	AssertEqual(0, Rows[1]["checked"])
	AssertEqual(1, Rows[2]["checked"])
	AssertEqual(1, Rows[1]["radio"])
	Doc := KeepAwakePresetsLoad(_AutoClickShared("shortcuts\data\keep_awake_presets.json"), "")
	AutoClickOwner.doc := Doc
	AutoClickPresetRows()[2]["action"].Call("name", 2, 0)
	AssertEqual("vscode", Doc["active"], "choosing a row activates its preset")
	AssertTrue(FileExist(_TACO_Index(Folder)) != "", "and saves it")
}
Test("anti-sleep owner: each preset is a radio row that activates it", () => _TACO_With(_TACO_Rows))

_TACO_Status(Folder, Lines) {
	AutoClickOwner.clicks := 7
	ScreenVisionOwner.state := "stopped"
	Rows := AutoClickStatusRows()
	AssertEqual(1, Rows.Length, "no problem is shown before the vision starts")
	AssertEqual(StrReplace(t("menu.keep_awake.click_count"), "{1}", 7), Rows[1]["label"])
	AssertContains(Rows[1]["label"], "7")
	AssertEqual(1, Rows[1]["disabled"])
	AutoClickOwner.vision_started := true
	Good := Map("ok", true)
	for Ready in [[Map("ok", false, "reason", "capture_unavailable"), Good, "capture_unavailable"],
		[Good, Map("ok", false, "reason", "ocr_unavailable"), "ocr_unavailable"]] {
		ScreenVisionOwner.state := "ready"
		ScreenVisionOwner.ready := Map("ok", true, "capture", Ready[1], "ocr", Ready[2])
		Rows := AutoClickStatusRows()
		AssertEqual(2, Rows.Length)
		AssertEqual("🔴 " . t("keepawake.reason." . Ready[3]), Rows[2]["label"])
		AssertEqual(1, Rows[2]["disabled"])
	}
	ScreenVisionOwner.ready := Map("ok", true, "capture", Good, "ocr", Good)
	AssertEqual(1, AutoClickStatusRows().Length, "all works")
}
Test("anti-sleep owner: the status rows count the clicks and list what does not work",
	() => _TACO_With(_TACO_Status))

_TACO_Switches(Folder, Lines) {
	Doc := AutoClickDocument()
	Preset := Doc["presets"][1]
	AssertEqual(1, _AutoClickSwitchOn("keep_awake"))
	AssertEqual(0, _AutoClickSwitchOn("auto_click"))
	AssertTrue(_AutoClickToggleSwitch("auto_click", "row", 1, 0))
	AssertEqual(1, Preset["auto_click"])
	AssertEqual(1, _AutoClickSwitchOn("auto_click"))
	AssertTrue(_AutoClickToggleSwitch("keep_awake"))
	AssertEqual(0, Preset["keep_awake"])
	AssertEqual(1, JsonParse(FileRead(_TACO_Index(Folder), "UTF-8"))["presets"][1]["auto_click"], "persisted")
}
Test("anti-sleep owner: a switch flips the active preset and persists", () => _TACO_With(_TACO_Switches))

; The command a built menu runs for the row with this caption.
_TACO_Command(Built, Caption) {
	global _MenuDispatchCallbacks
	Loop TrayMenuItemCount(Built) {
		if TrayMenuHandleItemText(Built.Handle, A_Index - 1) == Caption
			return _MenuDispatchCallbacks[_MenuItemIdAtPosition(Built, A_Index - 1)]
	}
	throw Error("No menu row " . Caption . " in " . _MMFX_Native(Built))
}

_TACO_Menu(Folder, Lines) {
	ScreenVisionOwner.state := "stopped"
	Doc := AutoClickDocument()
	Built := _MI_BuildKeepAwakeMenu()
	Text := _MMFX_Native(Built)
	Keep := t("menu.keep_awake.keep_awake"), Auto := t("menu.keep_awake.auto_click")
	AssertContains(Text, t("keepawake.preset.simple") . "/c|" . t("keepawake.preset.vscode") . "|")
	AssertContains(Text, Keep . "/c|" . Auto . "|" . StrReplace(t("menu.keep_awake.click_count"), "{1}", 0) . "/g|",
		"the switches show the preset, auto-click stays clickable")
	AssertTrue(_TACO_Command(Built, t("menu.keep_awake.library")) == KeepAwakeLibraryOpen)
	_TACO_Command(Built, Auto).Call()
	AssertEqual(1, Doc["presets"][1]["auto_click"])
	_TACO_Command(Built, Keep).Call()
	AssertEqual(0, Doc["presets"][1]["keep_awake"])
	AssertContains(_MMFX_Native(_MI_BuildKeepAwakeMenu()), Keep . "|" . Auto . "/c|")
}
Test("anti-sleep owner: the submenu lists the presets, both switches, the status and the library",
	() => _TACO_With(_TACO_Menu))
