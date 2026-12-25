; tests/unit/layouts/engine/registry/test_manager_system_install.ahk

; ==============================================================================
; MODULE: Layout Manager System Install Tests (Windows)
; DESCRIPTION:
; « Install for all users » in the layout manager registers the layout's
; Windows keyboard DLLs (maintainer decision 2026-12-20): it replaced the
; download of the release's zip package. The host offers it for the Windows
; layouts of the shipped catalogue whose source it ships, hands the page that
; source (compileSystemLayout), checks the four images the page built against
; the same source, then stages and registers them through the composer's
; elevated registration (LayoutComposer_InstallDll), which also adds the layout
; to the input sources. These tests drive LayoutManager_HandleMessage with the
; fake machine of test_kbd_register.ahk: a registration that succeeds, a
; cancelled UAC prompt, a failed registration and an undeclared layout.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The shipped layout whose source the page builds; its DLL is kbdergop.
_LMSI_Id() => "ergopti"

; The message of the second step: the four images, as the page sends them.
_LMSI_Images(Dll := "kbdergop") {
	return Map("action", "install_system", "id", _LMSI_Id(), "dll_name", Dll, "dlls", _LCS_Dlls())
}

; The manager's collaborators over the fake machine; install_system records its
; call, then registers through the composer's elevated path (Composer) or
; answers Options["install_system"].
_LMSI_Deps(LocalDir, Log, Composer := 0, Options := 0) {
	Options := (Options is Map) ? Options : Map()
	Deps := _LMH_Deps(LocalDir, Log)
	Deps["system_source"] := Options.Get("system_source", LayoutManager_SystemSource)
	Install(Native) {
		Log.Push(Map("call", "install_system " . Native["dll"]))
		if Options.Has("install_system")
			return Options["install_system"].Call(Native)
		return LayoutComposer_InstallDll(Composer, Native)
	}
	Deps["install_system"] := Install
	if (Composer is Map)
		Deps["registry"] := Composer["registry"]
	return Deps
}

_LMSI_Count(Log, Kind) {
	Count := 0
	for Item in Log
		if Item.Has(Kind)
			Count += 1
	return Count
}

; Runs Body(Dir) with the shipped catalogue and a clean page result.
_LMSI_WithCatalogue(Body) {
	global _LayoutCatalogueLast, _LayMgrWeb_Result
	SavedCatalogue := _LayoutCatalogueLast
	SavedResult := _LayMgrWeb_Result
	Dir := _LCH_TempDir()
	try {
		_LayoutCatalogueLast := Map("index", LayoutCatalogue_BundledIndex(), "source", "bundled", "error", 0)
		_LayMgrWeb_Result := 0
		Body.Call(Dir)
	} finally {
		_LayoutCatalogueLast := SavedCatalogue
		_LayMgrWeb_Result := SavedResult
		DirDelete(Dir, true)
	}
}

; Sends the images of the shipped source and returns what the page was told:
; the published result, the calls and the machine after the registration.
_LMSI_Register(Dir, Options := 0, Machine := 0) {
	global _LayMgrWeb_Result
	Log := []
	Machine := Machine ? Machine : _KBR_Machine()
	Composer := _LCS_Deps(Dir, Log, Machine, Options)
	Deps := _LMSI_Deps(Composer["local_dir"], Log, Composer, Options)
	AssertTrue(LayoutManager_HandleMessage(_LMSI_Images(), Deps), "the images of a declared layout are accepted")
	AssertEqual(1, _LMSI_Count(Log, "push"), "the page receives one new state")
	AssertEqual("updateState", _LMH_LastPush(Log)["push"])
	AssertTrue(_LMH_LastPush(Log)["payload"]["result"] == _LayMgrWeb_Result, "the pushed state carries the result")
	return Map("result", _LayMgrWeb_Result, "calls", _LCH_Calls(Log), "machine", Machine,
		"state", _LMH_LastPush(Log)["payload"])
}





; ======================================
; ======================================
; ======= 2/ Declared capability =======
; ======================================
; ======================================

Test("layout manager capabilities: install_system lists the shipped layouts with a source (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_CapabilitiesCase))

_LMSI_CapabilitiesCase(Dir) {
	Capabilities := LayoutManager_Capabilities()
	AssertEqual(2, Capabilities.Count, "the host declares install_system and add_source")
	Install := Capabilities["install_system"]
	AssertEqual("listed", Install["scope"])
	AssertEqual("layout_manager.reason_system_install_windows", Install["reason"])
	AssertTrue(LayoutManager_CapabilityCovers(Install, _LMSI_Id()), _LMSI_Id() . " ships its source")
	AssertFalse(LayoutManager_CapabilityCovers(Install, "ergopti_ansi"), "a layout without a source is greyed")
	for Id in Install["ids"] {
		AssertTrue(FileExist(LayoutManager_SystemSourcePath(Id)) != "", Id . " ships its source")
		AssertTrue(_LayoutComposer_Supports(LayoutCatalogue_Entry(LayoutCatalogue_BundledIndex(), Id)),
			Id . " is a Windows layout of the catalogue")
	}
	; The declaration follows the shipped sources, not a fixed id.
	Only := LayoutManager_Capabilities((Id) => Id == "ergol")["install_system"]
	AssertEqual(1, Only["ids"].Length)
	AssertEqual("ergol", Only["ids"][1])
	AssertEqual(0, LayoutManager_Capabilities((Id) => false)["install_system"]["ids"].Length)
	AddSource := Capabilities["add_source"]
	AssertEqual("none", AddSource["scope"], "the DLL install adds the layout to the input sources itself")
	AssertEqual("layout_manager.reason_add_source_windows", AddSource["reason"])
	State := LayoutManager_PageState(Dir, Map("reg_read", (*) => "", "reg_subkeys", (*) => []))
	AssertTrue(LayoutManager_CapabilityCovers(State["capabilities"]["install_system"], _LMSI_Id()),
		"the page state carries the declaration")
	AssertThrows(() => LayoutManager_SystemSourcePath("..\x"), "a source path is built from a registry id only")
}





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

Test("layout manager: install_system is refused for a layout the host does not declare (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_RefusedCase))

_LMSI_RefusedCase(Dir) {
	global _LayMgrWeb_Result
	Log := []
	Deps := _LMSI_Deps(Dir, Log, 0, Map("install_system", (Native) => Map("ok", true, "code", "", "detail", "")))
	for Id in ["ergopti_ansi", "ergol", "unknown_layout"] {
		Message := _LMSI_Images()
		Message["id"] := Id
		AssertFalse(LayoutManager_HandleMessage(Message, Deps), Id . " has no source this host can install")
		AssertFalse(LayoutManager_HandleMessage(Map("action", "install_system", "id", Id), Deps),
			Id . " gets no source either")
	}
	AssertFalse(LayoutManager_HandleMessage(Map("action", "add_source", "id", _LMSI_Id()), Deps),
		"Windows declares no « add to the input sources »")
	AssertEqual(0, _LMSI_Count(Log, "call"), "a refused message registers nothing")
	AssertEqual(0, _LMSI_Count(Log, "push"), "a refused message publishes nothing")
	AssertEqual(0, _LayMgrWeb_Result, "a refused message leaves no result")
}

Test("layout manager: install_system first hands the page the shipped source to build (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_SourceCase))

_LMSI_SourceCase(Dir) {
	global _LayMgrWeb_Result
	Unreadable(Id) {
		throw Error("Cannot read the layout source")
	}
	Log := []
	Deps := _LMSI_Deps(Dir, Log, 0, Map("install_system", (Native) => Map("ok", true, "code", "", "detail", "")))
	AssertTrue(LayoutManager_HandleMessage(Map("action", "install_system", "id", _LMSI_Id()), Deps))
	AssertEqual(0, _LMSI_Count(Log, "call"), "nothing is registered before the page sends the images")
	AssertEqual(1, _LMSI_Count(Log, "push"))
	Pushed := _LMH_LastPush(Log)
	AssertEqual("compileSystemLayout", Pushed["push"])
	AssertEqual(_LMSI_Id(), Pushed["payload"]["id"])
	AssertEqual(LayoutManager_SystemSource(_LMSI_Id()), Pushed["payload"]["source"])
	AssertContains(Pushed["payload"]["source"], 'dll_name = "kbdergop"', "the source names the DLL the page builds")
	AssertEqual(0, _LayMgrWeb_Result, "the handoff is no result yet")
	; A source the driver cannot read is told, never sent half-read.
	Log.Length := 0
	Broken := _LMSI_Deps(Dir, Log, 0, Map("system_source", Unreadable))
	AssertTrue(LayoutManager_HandleMessage(Map("action", "install_system", "id", _LMSI_Id()), Broken))
	AssertEqual("updateState", _LMH_LastPush(Log)["push"], "no compileSystemLayout without a source")
	AssertFalse(_LayMgrWeb_Result["ok"])
	AssertEqual("invalid", _LayMgrWeb_Result["code"])
}

Test("layout manager: the page's images are registered elevated and the result is ok (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_RegisteredCase))

_LMSI_RegisteredCase(Dir) {
	Outcome := _LMSI_Register(Dir)
	Result := Outcome["result"]
	AssertEqual(_LMSI_Id(), Result["id"])
	AssertEqual("install_system", Result["action"])
	AssertTrue(Result["ok"], "the layout is installed for all users")
	AssertContains(Outcome["calls"], "install_system kbdergop")
	AssertContains(Outcome["calls"], "elevate /force C:\E\kbd_register.ahk install " . Dir . "stage\kbdergop",
		"one elevated registration of the staged images")
	Machine := Outcome["machine"]
	AssertEqual("installed", KbdRegister_Inspect("kbdergop", Machine.Ports)["state"])
	Profile := false
	for Step in Machine.Plan
		if InStr(Step, "input profile 040C:") == 1
			Profile := true
	AssertTrue(Profile, "the registration adds the layout to the input sources")
	Native := Outcome["state"]["native"]
	AssertEqual(1, Native.Length, "the manager then lists the registered DLL")
	AssertEqual("kbdergop", Native[1]["dll"])
}

Test("layout manager: a cancelled UAC prompt is elevation_refused and nothing else runs (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_CancelledCase))

_LMSI_CancelledCase(Dir) {
	Cancelled(Command) {
		throw OSError(1223)
	}
	for Elevate in [Cancelled, (*) => KbdRegister_Constant("elevation_cancelled")] {
		Outcome := _LMSI_Register(Dir . A_Index . "\", Map("elevate", Elevate))
		Result := Outcome["result"]
		AssertFalse(Result["ok"])
		AssertEqual("elevation_refused", Result["code"], "the page words a cancelled prompt as such")
		AssertEqual("new", KbdRegister_Inspect("kbdergop", Outcome["machine"].Ports)["state"], "nothing is installed")
		AssertEqual(1, StrSplit(Outcome["calls"], "elevate ").Length - 1, "the prompt is asked once, never again")
		AssertFalse(InStr(Outcome["calls"], "open "), "no download is opened in its place")
	}
}

Test("layout manager: a failed or refused registration is reported with its code, never as success (system-install-dll)",
	() => _LMSI_WithCatalogue(_LMSI_FailedCase))

_LMSI_FailedCase(Dir) {
	global _LayMgrWeb_Result
	; The elevated helper exited without its result.
	Silent := _LMSI_Register(Dir . "silent\", Map("elevate", (*) => 0))["result"]
	AssertFalse(Silent["ok"])
	AssertEqual("install_failed", Silent["code"])
	; Windows could not add the input profile: no list offers the layout.
	NoProfile := _LMSI_Register(Dir . "profile\", 0, _KBR_Machine(0x8664, 0))["result"]
	AssertFalse(NoProfile["ok"])
	AssertEqual("profile_not_added", NoProfile["code"])
	; Someone else's layout already uses kbdergop.dll (the release's package, say).
	Foreign := _KBR_Machine()
	Foreign.Seed.Call(_KBR_Layouts() . "\a009040c", "Layout File", "kbdergop.dll")
	Owned := _LMSI_Register(Dir . "foreign\", 0, Foreign)
	AssertEqual("foreign_layout", Owned["result"]["code"])
	AssertFalse(InStr(Owned["calls"], "elevate"), "no UAC prompt for a DLL someone else registered")
	; Images of another DLL than the shipped source names are refused before anything is staged.
	Log := []
	Deps := _LMSI_Deps(Dir, Log, 0, Map("install_system", (Native) => Map("ok", true, "code", "", "detail", "")))
	AssertTrue(LayoutManager_HandleMessage(_LMSI_Images("kbdother"), Deps))
	AssertEqual(0, _LMSI_Count(Log, "call"), "images the source does not name are never registered")
	AssertFalse(_LayMgrWeb_Result["ok"])
	AssertEqual("invalid", _LayMgrWeb_Result["code"])
}
