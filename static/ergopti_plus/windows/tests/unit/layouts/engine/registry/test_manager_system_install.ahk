; tests/unit/layouts/engine/registry/test_manager_system_install.ahk

; ==============================================================================
; MODULE: Layout Manager System Install Tests (Windows)
; DESCRIPTION:
; « Install for all users » moved from the tray menu (the removed
; layout_system_install row) to the layout manager. The page offers it for the
; layout windows_system_layout.json names alone, and the host refuses it for
; any other layout even when the page asks. These tests pin the declared
; capabilities and drive LayoutManager_HandleMessage with a stub download whose
; outcome is « opened », « failed » or « declined ».
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LMSI_SpecId() {
	global _SharedDir
	Spec := JsonParse(FileRead(_SharedDir . "\layouts\data\windows_system_layout.json", "UTF-8"))
	return Spec["registry_id"]
}

_LMSI_TempDir() {
	Dir := A_Temp . "\ergopti_layout_manager_system_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

; Collaborators that record every call; the download answers Outcome.
_LMSI_Deps(Dir, Log, Outcome) {
	return Map(
		"local_dir", Dir,
		"push", (Name, Payload) => Log.Push(Map("push", Name, "payload", Payload)),
		"refresh", (OnDone) => Log.Push(Map("call", "refresh")),
		"install", (Id, OnDone) => Log.Push(Map("call", "install " . Id)),
		"uninstall", (Id) => (Log.Push(Map("call", "uninstall " . Id)), Map("ok", true)),
		"select", (Id) => Log.Push(Map("call", "select " . Id)),
		"install_system", () => (Log.Push(Map("call", "install_system")), Outcome),
		"open_url", (Url) => (Log.Push(Map("call", "open " . Url)), true),
		"close", () => Log.Push(Map("call", "close")),
		; No keyboard layout DLL is registered: the page state never reads the machine.
		"registry", Map("reg_read", (*) => "", "reg_subkeys", (*) => [])
	)
}

_LMSI_Count(Log, Kind) {
	Count := 0
	for Item in Log
		if Item.Has(Kind)
			Count += 1
	return Count
}

; Runs Case(Dir) with the shipped catalogue and a clean page result.
_LMSI_WithCatalogue(Case) {
	global _LayoutCatalogueLast, _LayMgrWeb_Result
	SavedCatalogue := _LayoutCatalogueLast
	SavedResult := _LayMgrWeb_Result
	Dir := _LMSI_TempDir()
	try {
		_LayoutCatalogueLast := Map("index",
			JsonParse(FileRead(_StaticDir . "\layouts\registry\index.json", "UTF-8-RAW")),
			"source", "network", "error", 0)
		_LayMgrWeb_Result := 0
		Case.Call(Dir)
	} finally {
		_LayoutCatalogueLast := SavedCatalogue
		_LayMgrWeb_Result := SavedResult
		DirDelete(Dir, true)
	}
}

; The result the last pushed state carried, after one install_system message.
_LMSI_Outcome(Dir, Outcome) {
	global _LayMgrWeb_Result
	Log := []
	AssertTrue(LayoutManager_HandleMessage(Map("action", "install_system", "id", _LMSI_SpecId()),
		_LMSI_Deps(Dir, Log, Outcome)), "the Ergopti layout's « Install for all users » is accepted")
	AssertEqual(1, _LMSI_Count(Log, "call"), "the download runs once")
	AssertEqual("install_system", Log[1]["call"])
	return Map("log", Log, "result", _LayMgrWeb_Result)
}





; ======================================
; ======================================
; ======= 2/ Declared capability =======
; ======================================
; ======================================

Test("layout manager capabilities: install_system lists the Windows system layout alone (layout-system-install-manager)",
	() => _LMSI_WithCatalogue(_LMSI_CapabilitiesCase))

_LMSI_CapabilitiesCase(Dir) {
	Capabilities := LayoutManager_Capabilities()
	AssertEqual(2, Capabilities.Count, "the host declares install_system and add_source")
	Install := Capabilities["install_system"]
	AssertEqual("listed", Install["scope"])
	AssertEqual(1, Install["ids"].Length, "only the layout the Windows package builds is offered")
	AssertEqual(_LMSI_SpecId(), Install["ids"][1])
	AssertTrue(LayoutManager_CapabilityCovers(Install, _LMSI_SpecId()))
	AssertFalse(LayoutManager_CapabilityCovers(Install, "ergol"), "no package exists for another layout")
	AddSource := Capabilities["add_source"]
	AssertEqual("none", AddSource["scope"], "Windows has no separate « add to the input sources »")
	AssertFalse(LayoutManager_CapabilityCovers(AddSource, _LMSI_SpecId()))
	State := LayoutManager_PageState(Dir, _LMSI_Deps(Dir, [], "opened")["registry"])
	AssertEqual(_LMSI_SpecId(), State["capabilities"]["install_system"]["ids"][1],
		"the page state carries the declaration")
}





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

Test("layout manager: install_system is refused for a layout the host does not offer (layout-system-install-manager)",
	() => _LMSI_WithCatalogue(_LMSI_RefusedCase))

_LMSI_RefusedCase(Dir) {
	global _LayMgrWeb_Result
	Log := []
	Deps := _LMSI_Deps(Dir, Log, "opened")
	AssertFalse(LayoutManager_HandleMessage(Map("action", "install_system", "id", "ergol"), Deps),
		"another catalogue layout has no Windows package")
	AssertFalse(LayoutManager_HandleMessage(Map("action", "add_source", "id", _LMSI_SpecId()), Deps),
		"Windows declares no « add to the input sources »")
	AssertEqual(0, _LMSI_Count(Log, "call"), "a refused message never starts the download")
	AssertEqual(0, _LMSI_Count(Log, "push"), "a refused message publishes nothing")
	AssertEqual(0, _LayMgrWeb_Result, "a refused message leaves no result")
}

Test("layout manager: an opened download publishes an ok result (layout-system-install-manager)",
	() => _LMSI_WithCatalogue(_LMSI_OpenedCase))

_LMSI_OpenedCase(Dir) {
	Outcome := _LMSI_Outcome(Dir, "opened")
	Result := Outcome["result"]
	Assert(Result is Map, "the page is told the download opened")
	AssertEqual(_LMSI_SpecId(), Result["id"])
	AssertEqual("install_system", Result["action"])
	AssertTrue(Result["ok"])
	AssertEqual(1, _LMSI_Count(Outcome["log"], "push"), "the page receives the new state")
	AssertEqual("updateState", Outcome["log"][2]["push"])
	AssertTrue(Outcome["log"][2]["payload"]["result"] == Result, "the pushed state carries the result")
}

Test("layout manager: a failed download publishes download_failed (layout-system-install-manager)",
	() => _LMSI_WithCatalogue(_LMSI_FailedCase))

_LMSI_FailedCase(Dir) {
	Outcome := _LMSI_Outcome(Dir, "failed")
	Result := Outcome["result"]
	Assert(Result is Map, "the page is told the download failed")
	AssertEqual(_LMSI_SpecId(), Result["id"])
	AssertEqual("install_system", Result["action"])
	AssertFalse(Result["ok"])
	AssertEqual("download_failed", Result["code"])
	AssertEqual(1, _LMSI_Count(Outcome["log"], "push"), "the page receives the new state")
}

Test("layout manager: a declined download publishes no result (layout-system-install-manager)",
	() => _LMSI_WithCatalogue(_LMSI_DeclinedCase))

_LMSI_DeclinedCase(Dir) {
	Outcome := _LMSI_Outcome(Dir, "declined")
	AssertEqual(0, Outcome["result"], "the user's answer is not a failure to report")
	AssertEqual(0, _LMSI_Count(Outcome["log"], "push"), "a declined download pushes nothing")
}
