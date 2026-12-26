; tests/unit/layouts/engine/registry/test_manager_host.ahk

; ==============================================================================
; MODULE: Layout Manager Host Tests (Windows)
; DESCRIPTION:
; The layout manager page may only ask for the allowlisted actions, each
; checked against the catalogue or the installed layouts, and every refresh or
; operation pushes the page the state every driver sends
; (layout-manager-bridge). These tests drive LayoutManager_HandleMessage with
; injected collaborators and a scratch local folder, and pin which layout the
; Windows selection writes: the Ergopti layouts select the built-in emulation.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LMH_Index() => JsonParse(FileRead(RepoPaths.Abs("layouts.registry") . "\index.json", "UTF-8-RAW"))

_LMH_ReadyOncePerEpoch() {
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_ReadyEpoch, _LayoutCatalogueLast
	SavedEpoch := _LayMgrWeb_SessionEpoch
	SavedReady := _LayMgrWeb_ReadyEpoch
	SavedCatalogue := _LayoutCatalogueLast
	Dir := _LMH_TempDir()
	try {
		_LayoutCatalogueLast := Map("index", _LMH_Index(), "source", "network", "error", 0)
		_LayMgrWeb_SessionEpoch := 9876
		_LayMgrWeb_ReadyEpoch := 0
		Log := []
		Deps := _LMH_Deps(Dir, Log)
		AssertTrue(_LayMgrWeb_SessionCall(9876, LayoutManager_HandleMessage, Map("action", "ready"), Deps))
		AssertFalse(_LayMgrWeb_SessionCall(9876, LayoutManager_HandleMessage, Map("action", "ready"), Deps))
		AssertEqual(1, _LMH_Calls(Log).Length, "page and native ready refresh only once")
		_LayMgrWeb_SessionCall(9876, LayoutManager_HandleMessage, Map("action", "refresh"), Deps)
		AssertEqual(2, _LMH_Calls(Log).Length, "explicit refresh remains available")
		_LayMgrWeb_SessionEpoch += 1
		AssertFalse(_LayMgrWeb_SessionCall(9876, LayoutManager_HandleMessage, Map("action", "ready"), Deps))
		AssertTrue(_LayMgrWeb_SessionCall(9877, LayoutManager_HandleMessage, Map("action", "ready"), Deps))
		AssertEqual(3, _LMH_Calls(Log).Length, "replacement window receives its own initial refresh")
	} finally {
		_LayMgrWeb_SessionEpoch := SavedEpoch
		_LayMgrWeb_ReadyEpoch := SavedReady
		_LayoutCatalogueLast := SavedCatalogue
		DirDelete(Dir, true)
	}
}
Test("layout manager: dual ready signals refresh once per epoch (layout-ready-once)", _LMH_ReadyOncePerEpoch)

_LMH_TempDir() {
	Dir := A_Temp . "\ergopti_layout_manager_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

; Collaborators that record every call; install settles when the test says so.
_LMH_Deps(Dir, Log) {
	Pending := []
	return Map(
		"local_dir", Dir,
		"push", (Name, Payload) => Log.Push(Map("push", Name, "payload", Payload)),
		"refresh", (OnDone) => (Log.Push(Map("call", "refresh")), OnDone.Call(LayoutCatalogue_Last())),
		"install", (Id, OnDone) => (Log.Push(Map("call", "install " . Id)), Pending.Push(OnDone)),
		"uninstall", (Id) => (Log.Push(Map("call", "uninstall " . Id)), Map("ok", true)),
		"select", (Id) => Log.Push(Map("call", "select " . Id)),
		"open_url", (Url) => (Log.Push(Map("call", "open " . Url)), true),
		"close", () => Log.Push(Map("call", "close")),
		; No keyboard layout DLL is registered: the page state never reads the machine.
		"registry", Map("reg_read", (*) => "", "reg_subkeys", (*) => []),
		"pending", Pending
	)
}

_LMH_Calls(Log) {
	Calls := []
	for Item in Log
		if Item.Has("call")
			Calls.Push(Item["call"])
	return Calls
}

_LMH_LastPush(Log) {
	Index := Log.Length
	while (Index > 0) {
		if Log[Index].Has("push")
			return Log[Index]
		Index -= 1
	}
	return 0
}





; ====================================
; ====================================
; ======= 2/ Allowlist and ids =======
; ====================================
; ====================================

Test("layout manager host: only allowlisted actions on known layouts reach the catalogue (layout-manager-bridge)",
	_LMH_AllowlistCase)

_LMH_AllowlistCase() {
	global _LayoutCatalogueLast
	Dir := _LMH_TempDir()
	Saved := _LayoutCatalogueLast
	try {
		_LayoutCatalogueLast := Map("index", _LMH_Index(), "source", "network", "error", 0)
		Log := []
		Deps := _LMH_Deps(Dir, Log)
		for Payload in ["install", Map(), Map("action", "rm -rf"), Map("action", "install"),
				Map("action", "install", "id", "..\evil"), Map("action", "install", "id", "absent"),
				Map("action", "uninstall", "id", "ergol"), Map("action", "select", "id", "ergol")]
			AssertFalse(LayoutManager_HandleMessage(Payload, Deps), "a message outside the allowlist was accepted")
		AssertEqual(0, _LMH_Calls(Log).Length, "no refused message reaches the catalogue")

		AssertTrue(LayoutManager_HandleMessage(Map("action", "install", "id", "ergol"), Deps))
		AssertEqual("install ergol", _LMH_Calls(Log)[1])
		Deps["pending"][1].Call(true, Map("entry", Map("id", "ergol", "version", "1.0.2"), "source", "network"))
		Last := _LMH_LastPush(Log)
		AssertEqual("updateState", Last["push"])
		AssertEqual("ergol", Last["payload"]["result"]["id"])
		AssertTrue(Last["payload"]["result"]["ok"])

		AssertTrue(LayoutManager_HandleMessage(Map("action", "select", "id", "ergopti"), Deps),
			"the built-in Ergopti emulation can be selected without an installation")
		AssertEqual("select ergopti", _LMH_Calls(Log)[2])
		AssertTrue(LayoutManager_HandleMessage(Map("action", "open_homepage", "id", "ergol", "url", "https://evil.test"), Deps))
		AssertEqual("open https://ergol.org", _LMH_Calls(Log)[3], "the page never chooses the URL")
		Deps["open_url"] := (*) => false
		AssertFalse(LayoutManager_HandleMessage(Map("action", "open_homepage", "id", "ergol"), Deps),
			"a refused native URL launch must not report success")
		AssertTrue(LayoutManager_HandleMessage(Map("action", "close"), Deps))
		AssertEqual("close", _LMH_Calls(Log)[4])
	} finally {
		_LayoutCatalogueLast := Saved
		DirDelete(Dir, true)
	}
}

Test("layout manager host: ready sends the strings and the state every driver sends (layout-manager-bridge)",
	_LMH_ReadyCase)

_LMH_ReadyCase() {
	Dir := _LMH_TempDir()
	try {
		Log := []
		AssertTrue(LayoutManager_HandleMessage(Map("action", "ready"), _LMH_Deps(Dir, Log)))
		AssertEqual("initData", Log[1]["push"])
		State := Log[1]["payload"]["state"]
		for Key in ["platform", "shortcut_menu_path", "index", "source", "error", "installed", "provided", "builtin",
				"active", "busy", "result", "record_error"]
			Assert(State.Has(Key), "the page state lacks " . Key)
		AssertEqual("windows", State["platform"])
		AssertEqual("shortcuts/menu.ahk", State["shortcut_menu_path"], "the page counts the menu file this driver loads")
		Assert(State["builtin"].Has(ERGOPTI_LAYOUT_ID), "the built-in Ergopti emulation is listed as such")
		Strings := Log[1]["payload"]["strings"]
		Assert(Strings.Count >= 35, "the page receives every string it shows")
		AssertEqual(t("layout_manager.window_title"), Strings["layout_manager.window_title"])
		Json := _LayMgrWeb_Json(Log[1]["payload"])
		Assert(InStr(Json, '"platform":"windows"'), "the state serializes to the page's JSON")
		Assert(InStr(Json, '"busy":null'), "none serializes to null")
	} finally DirDelete(Dir, true)
}

Test("layout manager host: before any refresh the page shows the shipped catalogue as such (layout-manager-shipped-first)",
	_LMH_ShippedFirstCase)

_LMH_ShippedFirstCase() {
	global _LayoutCatalogueLast
	Dir := _LMH_TempDir()
	Saved := _LayoutCatalogueLast
	try {
		_LayoutCatalogueLast := Map("index", 0, "source", "none", "error", 0)
		State := LayoutManager_PageState(Dir)
		Assert(State["index"] is Map, "the index shipped with the driver is listed before the first refresh")
		AssertEqual("bundled", State["source"], "the page must not call the shipped catalogue no catalogue")
	} finally {
		_LayoutCatalogueLast := Saved
		DirDelete(Dir, true)
	}
}

Test("layout manager host: the active layout follows the emulation settings (layout-manager-bridge)", () => (
	AssertEqual("ergol", LayoutManager_ActiveId(Map("layout", Map("emulated_layout", "ergol", "ergopti_base", true)))),
	AssertEqual(ERGOPTI_PLUS_LAYOUT_ID, LayoutManager_ActiveId(Map("layout",
		Map("emulated_layout", "", "ergopti_base", true, "ergopti_variant", "ergopti_plus")))),
	AssertEqual(ERGOPTI_LAYOUT_ID, LayoutManager_ActiveId(Map("layout",
		Map("emulated_layout", "", "ergopti_base", true, "ergopti_variant", "ergopti")))),
	AssertEqual("", LayoutManager_ActiveId(Map("layout", Map("emulated_layout", "", "ergopti_base", false))),
		"without the Ergopti emulation Windows types its own layout"),
	; The selection is the one gate (maintainer decision of 2026-11-23): a layer
	; switch selects no layout, and unchecking one keeps the layout selected
	; (layout-selection-is-the-gate).
	AssertEqual("", LayoutManager_ActiveId(Map("layout",
		Map("emulated_layout", "", "ergopti_base", true, "ergopti_alt_gr", true, "ergopti_variant", "none"))),
		"« None » selects nothing whatever the layer switches say"),
	AssertEqual(ERGOPTI_LAYOUT_ID, LayoutManager_ActiveId(Map("layout",
		Map("emulated_layout", "", "ergopti_base", false, "ergopti_variant", "ergopti"))),
		"a selected layout stays selected with its base layer unchecked")
))

; Keep the emulated layout (decided on 2026-11-12, as macOS and Linux): the menu
; choice installs a layout that is not installed before selecting it, the boot
; never does, and a chosen layout the boot could not emulate stays ticked and
; named « cannot be emulated »; choosing it again installs it and reloads.
_LMH_EmulationChoiceInstallsFirst() {
	Index := Map("layouts", [Map("id", "ergol", "name", "Ergo-L")])
	Chosen := Map("layout", Map("emulated_layout", "ergol", "ergopti_base", false))
	Log := []
	Select := (Id) => (Log.Push("select " . Id), true)
	Install := (Id, OnDone) => (Log.Push("install " . Id), OnDone.Call(true))
	After := (Id, Action, OnDone) => (Log.Push(Action . " " . Id), OnDone.Call(true))
	Refuse := (Message) => Log.Push("error")
	Item(Rows, Name) {
		for Row in Rows[1]["items"]
			if Row["label"] == Name
				return Row
		Assert(false, "the menu lists " . Name)
	}
	Rows := _LAY_EmulationChoiceRows(Chosen, Select, Index, Map(), Refuse, Install, "ergol", After)
	AssertTrue(InStr(Rows[1]["label"], t("menu.layout.emulation_failed")) > 0,
		"a chosen layout the boot could not emulate is named as such")
	Ergol := Item(Rows, "Ergo-L")
	AssertTrue(Ergol["checked"], "and stays ticked")
	Ergol["action"].Call()
	AssertEqual("install ergol; install ergol", _LMH_JoinLog(Log),
		"choosing it again installs it and reloads the emulation, never a second selection")
	Log := []
	; Chosen before, Ergo-L is a quick choice of the menu (emulation-quick-picker).
	Other := Map("layout", Map("emulated_layout", "", "ergopti_base", false, "emulated_layout_recents", ["ergol"]))
	Rows := _LAY_EmulationChoiceRows(Other, Select, Index, Map(), Refuse, Install, "", After)
	AssertFalse(InStr(Rows[1]["label"], t("menu.layout.emulation_failed")) > 0, "nothing failed, nothing named")
	Item(Rows, "Ergo-L")["action"].Call()
	AssertEqual("install ergol; select ergol", _LMH_JoinLog(Log), "a layout not installed is installed, then selected")
	Log := []
	Rows := _LAY_EmulationChoiceRows(Other, Select, Index, Map("ergol", Map("name", "Ergo-L")), Refuse, Install, "", After)
	Item(Rows, "Ergo-L")["action"].Call()
	AssertEqual("select ergol", _LMH_JoinLog(Log), "an installed layout is selected without an install")
	Log := []
	Failing := (Id, OnDone) => (Log.Push("install " . Id), OnDone.Call(false, "offline"))
	Rows := _LAY_EmulationChoiceRows(Other, Select, Index, Map(), Refuse, Failing, "", After)
	Item(Rows, "Ergo-L")["action"].Call()
	AssertEqual("install ergol; error", _LMH_JoinLog(Log), "a failed install is told and selects nothing")
}
Test("layout menu: a choice installs a missing layout first and names a failed one (keep-emulated-layout)",
	_LMH_EmulationChoiceInstallsFirst)

_LMH_JoinLog(Log) {
	Joined := ""
	for Line in Log
		Joined .= (Joined == "" ? "" : "; ") . Line
	return Joined
}

; An uninstall of the chosen layout keeps the stored choice and reloads its
; emulation in place when the extension packs on disk did not change, so the
; layout manager stays open; the tray follows (layout-change-in-place).
_LMH_UninstallKeepsChoice() {
	Directory := _LMH_TempDir()
	try {
		LocalDir := LayoutRegistry_LocalDir(Directory)
		DirCreate(LocalDir)
		Reloads := 0, Emulations := [], Rebuilds := 0, Result := "pending"
		Reload(Success, Owner, Refused) {
			Reloads += 1
			Success.Call()
			return true
		}
		ReloadEmulation(Id) {
			Emulations.Push(Id)
			return true
		}
		Rebuild(*) {
			Rebuilds += 1
		}
		Options := Map("local_dir", LocalDir, "selected", (*) => "ergol", "packs", (*) => [],
			"scan", (*) => [], "reload", Reload, "reload_emulation", ReloadEmulation, "rebuild", Rebuild)
		AssertTrue(_LayMgrWeb_After("ergol", "uninstall", (Ok) => Result := Ok, Options))
		AssertEqual(0, Reloads, "unchanged packs never reload the driver")
		AssertEqual(1, Emulations.Length, "the emulation reloads without the uninstalled layout")
		AssertEqual("ergol", Emulations[1])
		AssertEqual(1, Rebuilds, "the tray names the layout's new state")
		AssertEqual(true, Result)
		Body := _DriverFuncBody("_LayMgrWeb_After")
		Assert(Body != "", "_LayMgrWeb_After must exist")
		AssertFalse(InStr(Body, "LAYOUT_EMULATED_LAYOUT") > 0, "the uninstall never rewrites the stored choice")
	} finally DirDelete(Directory, true)
}
Test("layout manager: uninstalling the chosen layout keeps the choice and reloads its emulation in place (keep-emulated-layout)",
	_LMH_UninstallKeepsChoice)

; A boot that cannot reload the emulation in place (nothing or another layout
; registered at boot, the composed layout) falls back to the driver reload; a
; changed pack list reloads the driver even for a layout that is not selected.
_LMH_LayoutChangeFallsBackToReload() {
	Directory := _LMH_TempDir()
	try {
		LocalDir := LayoutRegistry_LocalDir(Directory)
		DirCreate(LocalDir)
		Reloads := 0, Emulations := 0, Rebuilds := 0, Scans := 0, Result := "pending"
		Reload(Success, Owner, Refused) {
			Reloads += 1
			Success.Call()
			return true
		}
		Scan(Packs) {
			Scans += 1
			return Packs
		}
		Pack(Dir) => ({id: "ergol", name: "Ergo-L", dir: Dir, toml_files: [{path: Dir . "\hotstrings\a.toml"}], bound_files: []})
		Options := Map("local_dir", LocalDir, "selected", (*) => "ergol", "packs", (*) => [], "scan", (*) => Scan([]),
			"reload", Reload, "reload_emulation", (Id) => (Emulations += 1, false), "rebuild", (*) => Rebuilds += 1,
			"apply_packs", (*) => false)
		AssertTrue(_LayMgrWeb_After("ergol", "install", (Ok) => Result := Ok, Options))
		AssertEqual(0, Scans, "a layout without packs or an extension never scans the packs")
		AssertEqual(1, Emulations)
		AssertEqual(1, Reloads, "a refused in-place reload falls back to the driver reload")
		AssertEqual(0, Rebuilds)
		AssertEqual(true, Result)
		Options["selected"] := (*) => "other"
		Options["packs"] := (*) => [Pack("C:\x\gen1")]
		Options["scan"] := (*) => Scan([Pack("C:\x\gen2")])
		Result := "pending"
		AssertTrue(_LayMgrWeb_After("ergol", "update", (Ok) => Result := Ok, Options))
		AssertEqual(1, Scans, "a layout whose packs were loaded scans them again")
		AssertEqual(2, Reloads, "packs only a boot can apply reload the driver")
		AssertEqual(1, Emulations, "a changed pack list never tries the emulation alone")
		AssertEqual(true, Result)
		Options["scan"] := (*) => Scan([Pack("C:\X\GEN1")])
		Result := "pending"
		AssertTrue(_LayMgrWeb_After("ergol", "install", (Ok) => Result := Ok, Options))
		AssertEqual(2, Reloads, "the same packs, folders and files need no reload")
		AssertEqual(true, Result)
		Options["scan"] := (*) => Scan([Pack("C:\x\gen2")])
		Options["apply_packs"] := (Found) => (Applied := Found, true)
		Applied := [], Result := "pending"
		AssertTrue(_LayMgrWeb_After("ergol", "update", (Ok) => Result := Ok, Options))
		AssertEqual(2, Reloads, "packs applied live keep the driver, and its window")
		AssertEqual("C:\x\gen2", Applied[1].dir, "with the generation found on disk")
		AssertEqual(true, Result)
		Options["apply_packs"] := (*) => _LMH_ThrowScan()
		Result := "pending"
		AssertTrue(_LayMgrWeb_After("ergol", "update", (Ok) => Result := Ok, Options))
		AssertEqual(3, Reloads, "an error while applying them reloads")
		Options["scan"] := (*) => _LMH_ThrowScan()
		Result := "pending"
		AssertTrue(_LayMgrWeb_After("ergol", "install", (Ok) => Result := Ok, Options))
		AssertEqual(4, Reloads, "an unreadable pack catalogue reloads, and the boot reports it")
	} finally DirDelete(Directory, true)
}
Test("layout manager: a layout change the process cannot apply reloads the driver (layout-change-in-place)",
	_LMH_LayoutChangeFallsBackToReload)

_LMH_ThrowScan() {
	throw Error("damaged manifest")
}





; ========================================
; ========================================
; ======= 4/ Selection lifecycle =========
; ========================================
; ========================================

; These cases use the real filesystem, sparse writer and native WAL owner.
; Only the replacement-process launch is controlled: a launch is not completion.
_LMH_SelectionFixture() {
	Source := '[layout]`nemulated_layout = "ergol"`nergopti_base = false`nergopti_variant = "ergopti_plus"`nergopti_alt_gr = false`ndirect_access_digits = "symbols"`nfuture_owner = "retain"`n[category_enabled]`nlayout = false`n[private]`nvalue = "unchanged"`n'
	Fixture := _ScopeOwnerFixture(Source)
	Source := Fixture.source
	AssertTrue(FSWriteDurable(Fixture.path, Source))
	Fixture.options["stamp"] := "layout-selection"
	return Fixture
}

_LMH_SelectionPendingCase(Id, Expected, Base, Plus) {
	global Features
	Fixture := _LMH_SelectionFixture()
	Before := LayoutManager_ActiveId()
	RuntimeLayout := _LayMgrWeb_Json(Features.Get("layout", Map()))
	DesiredLayout := _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map()))
	Cached := ParseTomlFile(Fixture.path)
	Bundle := 0, Refusal := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		Receipt := LayoutManager_SelectTransition(Id, Fixture.options)
		AssertEqual("pending", Receipt["status"], "launch acceptance cannot acknowledge selected input")
		AssertEqual("keyboard_layout", Receipt["scope"])
		AssertEqual("select", Receipt["mode"])
		AssertEqual(Before, LayoutManager_ActiveId(), "the resident layout stays admitted until the successor takes input")
		AssertEqual(RuntimeLayout, _LayMgrWeb_Json(Features.Get("layout", Map())), "pending handoff cannot publish any resident layer gate")
		AssertEqual(DesiredLayout, _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map())), "the old desired generation remains admitted")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertEqual(Expected, Parsed["layout"].Get("emulated_layout", ""))
		AssertEqual(Base, Parsed["layout"].Get("ergopti_base", false))
		AssertEqual(Plus, (Parsed["layout"].Get("ergopti_variant", "ergopti") == "ergopti_plus"))
		AssertEqual(false, Parsed["layout"]["ergopti_alt_gr"], "a selection writes no layer switch")
		AssertEqual("symbols", Parsed["layout"]["direct_access_digits"])
		AssertEqual("retain", Parsed["layout"]["future_owner"])
		AssertEqual(false, Parsed["category_enabled"]["layout"], "picker selection cannot grant a closed category")
		AssertEqual("unchanged", Parsed["private"]["value"])
		Loaded := Map("layout", Map("emulated_layout", "", "ergopti_base", false, "ergopti_variant", "ergopti"))
		SuccessorPath := Fixture.directory . "\successor-config.toml"
		AssertTrue(FSWriteCreateDurable(SuccessorPath, FSReadUtf8Exact(Fixture.path)))
		; The retained parent terminal barrier permits a detached read, not migration.
		SuccessorPreparation := ConfigSchemaPrepareSource(SuccessorPath)
		AssertEqual("current", SuccessorPreparation["status"])
		AssertEqual(1, SuccessorPreparation["read_only"])
		AssertFalse(ConfigSchemaCanPrepareWrite(SuccessorPath), "read-only preparation cannot grant successor write readiness")
		AssertTrue(ApplyConfigToml(Loaded, SuccessorPath) >= 1, "the actual native loader must admit a fresh detached candidate source")
		AssertEqual(Id, LayoutManager_ActiveId(Loaded), "the real detached loader resolves the selected built-in or registry source")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]))
		AssertTrue(_ConfigWriteLeaseSelectOwner(Bundle, Fixture.path) is Object)
		AssertFalse(_ConfigWriteLeaseTryAcquire(Fixture.path, "foreign layout selection"), "pending selection retains exact configuration authority")
		Refusal.Call("native successor refused the layout handoff")
		AssertEqual("refused", Receipt["status"])
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path), "late refusal restores the exact previous selection and unrelated bytes")
		AssertEqual(Before, LayoutManager_ActiveId())
		AssertEqual(RuntimeLayout, _LayMgrWeb_Json(Features.Get("layout", Map())))
		AssertEqual(DesiredLayout, _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map())))
		AssertTrue(ObjPtr(ParseTomlFile(Fixture.path)) == ObjPtr(Cached), "the candidate never replaces the resident cached image")
		AssertFalse(_ConfigWriteLeaseSelectOwner(Bundle, Fixture.path) is Object)
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
; A selection writes no layer switch: the fixture's unchecked base layer stays
; as the user left it (layout-selection-is-the-gate).
Test("layout selection: built-in Ergopti+ owns empty emulation until late refusal (todo96-picker-handoff)",
	_LMH_SelectionPendingCase.Bind("ergopti_plus", "", false, true))
Test("layout selection: built-in Ergopti restores its exact source on refusal (todo96-picker-handoff)",
	_LMH_SelectionPendingCase.Bind("ergopti", "", false, false))
Test("layout selection: a registry source preserves built-in gates on refusal (todo96-picker-handoff)",
	_LMH_SelectionPendingCase.Bind("ergol", "ergol", false, true))

_LMH_SelectionRefusedLaunchCase(Mode) {
	Fixture := _LMH_SelectionFixture()
	Launch(*) {
		if Mode == "throw"
			throw Error("controlled replacement launch failure")
		return Mode == "malformed" ? "1" : false
	}
	Fixture.options["reload"] := Launch
	try {
		AssertFalse(LayoutManager_Select("ergopti_plus", Fixture.options), "a refused or malformed native launch must not accept the selection")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		AssertEqual(Fixture.source, FSReadUtf8Exact(ConfigUnusedKeysBackupPath(Fixture.path, "layout-selection")))
		AssertFalse(_ConfigWriteLeaseState().terminal is Object, "refused launch releases its owned lifecycle barrier")
	} finally _ScopeOwnerCleanup(Fixture)
}
Test("layout selection: a false launch restores the previous source (todo96-picker-handoff)",
	_LMH_SelectionRefusedLaunchCase.Bind("false"))
Test("layout selection: a throwing launch restores the previous source (todo96-picker-handoff)",
	_LMH_SelectionRefusedLaunchCase.Bind("throw"))
Test("layout selection: a malformed launch cannot acknowledge selection (todo96-picker-handoff)",
	_LMH_SelectionRefusedLaunchCase.Bind("malformed"))

_LMH_SelectionBusyCase() {
	Fixture := _LMH_SelectionFixture()
	Bundle := _ConfigWriteTerminalTryAcquire([Fixture.path])
	AssertTrue(Bundle is Object)
	Launches := 0
	Launch(*) {
		Launches += 1
		return false
	}
	Fixture.options["reload"] := Launch
	try {
		AssertFalse(LayoutManager_Select("ergopti_plus", Fixture.options))
		AssertEqual(0, Launches, "an occupied lifecycle owner refuses before replacement launch")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path))
		AssertFalse(FileExist(ConfigUnusedKeysBackupPath(Fixture.path, "layout-selection")), "refused admission cannot create a backup")
		AssertTrue(_ConfigWriteLeaseSelectOwner(Bundle, Fixture.path) is Object, "foreign lifecycle authority remains owned")
	} finally {
		_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("layout selection: an occupied native owner refuses before publication (todo96-picker-handoff)", _LMH_SelectionBusyCase)


_LMH_SelectionPreconditionCase(Mode) {
	Fixture := _LMH_SelectionFixture()
	Launches := 0
	Launch(*) {
		Launches += 1
		return false
	}
	Fixture.options["reload"] := Launch
	Backup := ConfigUnusedKeysBackupPath(Fixture.path, "layout-selection")
	Changed := Fixture.source . '`n[external]`nvalue = "new generation"`n'
	if Mode == "backup"
		AssertTrue(FSWriteCreateDurable(Backup, "foreign backup"))
	else {
		BackupAndDrift(Path, Content) {
			AssertTrue(FSWriteCreateDurable(Path, Content))
			AssertTrue(FSWriteDurable(Fixture.path, Changed))
			return true
		}
		Fixture.options["backup"] := BackupAndDrift
	}
	try {
		AssertFalse(LayoutManager_Select("ergopti_plus", Fixture.options))
		AssertEqual(0, Launches, "the exact layout source must be admitted before replacement launch")
		AssertEqual(Mode == "backup" ? Fixture.source : Changed, FSReadUtf8Exact(Fixture.path))
		AssertEqual(Mode == "backup" ? "foreign backup" : Fixture.source, FSReadUtf8Exact(Backup))
		AssertFalse(_ConfigWriteLeaseState().terminal is Object)
	} finally _ScopeOwnerCleanup(Fixture)
}
Test("layout selection: a foreign backup refuses without overwriting its owner (todo96-picker-handoff)",
	_LMH_SelectionPreconditionCase.Bind("backup"))
Test("layout selection: source drift refuses without overwriting the new generation (todo96-picker-handoff)",
	_LMH_SelectionPreconditionCase.Bind("drift"))


_LMH_VariantSourceRefusalCase() {
	for Fault in ["legacy", "unknown", "casealias", "base", "altgr", "source", "namespace"] {
		Fixture := _ScopeOwnerFixture()
		Calls := {Launch: 0}
		Launch(*) {
			Calls.Launch += 1
			return true
		}
		Fixture.options["reload"] := Launch
		Source := '[layout]`nergopti_variant = "ergopti_plus"`nergopti_base = false`nergopti_alt_gr = false`nemulated_layout = ""`n'
		if Fault == "legacy"
			Source .= 'ergopti_plus = true`n'
		else if Fault == "unknown"
			Source := StrReplace(Source, 'ergopti_variant = "ergopti_plus"', 'ergopti_variant = "future"')
		else if Fault == "casealias"
			Source := StrReplace(Source, 'ergopti_variant = "ergopti_plus"', 'ergopti_variant = "ERGOPTI_PLUS"')
		else if Fault == "base"
			Source := StrReplace(Source, "ergopti_base = false", "ergopti_base = 0")
		else if Fault == "altgr"
			Source := StrReplace(Source, "ergopti_alt_gr = false", 'ergopti_alt_gr = "false"')
		else if Fault == "source"
			Source := StrReplace(Source, 'emulated_layout = ""', "emulated_layout = false")
		else
			Source := '[layout]`nergopti_variant = "ergopti_plus"`n[layout.ergopti_base]`nfuture = "retain"`n'
		try {
			AssertTrue(FSWriteDurable(Fixture.path, Source))
			AssertFalse(_LayMgrWeb_BuiltinVariantSnapshot(Fixture.path)["valid"], "all joint source types must be admitted before selection")
			AssertFalse(LayoutManager_Select("ergopti_plus", Fixture.options), "the real transition refuses ambiguous old or current intent")
			AssertEqual(0, Calls.Launch, "invalid source intent never starts a successor")
			AssertTrue(FSUtf8ExactMatches(Fixture.path, Source), "refused picker selection preserves every source byte")
		} finally _ScopeOwnerCleanup(Fixture)
	}
}
Test("layout selection: typed joint source refusal precedes picker publication or successor launch (todo96-helper-variant)",
	_LMH_VariantSourceRefusalCase)


; The genuine scope callback acknowledges completion; accepting launch alone cannot.
_LMH_SelectionCommittedCase() {
	global Features
	Fixture := _LMH_SelectionFixture()
	Before := LayoutManager_ActiveId()
	RuntimeLayout := _LayMgrWeb_Json(Features.Get("layout", Map()))
	DesiredLayout := _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map()))
	Cached := ParseTomlFile(Fixture.path)
	Bundle := 0, Succeeded := 0, Launches := 0
	Launch(Complete, Borrowed, _Refused) {
		Launches += 1
		Succeeded := Complete
		Bundle := Borrowed
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		Receipt := LayoutManager_SelectTransition("ergopti_plus", Fixture.options)
		AssertEqual(1, Launches)
		AssertEqual("pending", Receipt["status"], "accepted launch alone cannot commit the selection")
		AssertEqual("keyboard_layout", Receipt["scope"])
		AssertEqual("select", Receipt["mode"])
		AssertTrue(Succeeded is Func, "the real scope supplies its completion callback")
		AssertTrue(_ConfigWriteLeaseSelectOwner(Bundle, Fixture.path) is Object)
		Candidate := FSReadUtf8Exact(Fixture.path)
		Parsed := TOML_ParseFreshFile(Fixture.path)
		AssertFalse(Parsed["layout"].Has("emulated_layout"), "the neutral empty source is omitted by the real sparse writer")
		AssertEqual("", Parsed["layout"].Get("emulated_layout", ""))
		AssertEqual(false, Parsed["layout"]["ergopti_base"], "a selection writes no layer switch")
		AssertEqual("ergopti_plus", Parsed["layout"]["ergopti_variant"])
		AssertEqual(false, Parsed["layout"]["ergopti_alt_gr"])
		AssertEqual("symbols", Parsed["layout"]["direct_access_digits"])
		AssertEqual("retain", Parsed["layout"]["future_owner"])
		AssertEqual(false, Parsed["category_enabled"]["layout"])
		AssertEqual("unchanged", Parsed["private"]["value"])
		Loaded := Map("layout", Map("emulated_layout", "", "ergopti_base", false, "ergopti_variant", "ergopti"))
		SuccessorPath := Fixture.directory . "\successor-config.toml"
		AssertTrue(FSWriteCreateDurable(SuccessorPath, Candidate))
		SuccessorPreparation := ConfigSchemaPrepareSource(SuccessorPath)
		AssertEqual("current", SuccessorPreparation["status"])
		AssertEqual(1, SuccessorPreparation["read_only"])
		AssertFalse(ConfigSchemaCanPrepareWrite(SuccessorPath))
		AssertTrue(ApplyConfigToml(Loaded, SuccessorPath) >= 1, "the real detached native loader admits the selected source")
		AssertEqual("ergopti_plus", LayoutManager_ActiveId(Loaded))
		AssertEqual("pending", Receipt["status"], "loading detached bytes cannot acknowledge replacement completion")
		AssertEqual(Before, LayoutManager_ActiveId())
		AssertEqual(RuntimeLayout, _LayMgrWeb_Json(Features.Get("layout", Map())))
		AssertEqual(DesiredLayout, _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map())))
		Succeeded.Call()
		AssertEqual("committed", Receipt["status"], "the supplied success callback commits the pending receipt")
		AssertEqual(1, Launches, "completion does not launch a second successor")
		AssertTrue(FSUtf8ExactMatches(Fixture.path, Candidate), "successful completion retains the exact candidate source")
		AssertEqual(Fixture.source, FSReadUtf8Exact(Receipt["backup"]), "completion preserves the exclusive original backup")
		AssertEqual(Before, LayoutManager_ActiveId(), "a controlled completion cannot mutate the old resident runtime")
		AssertEqual(RuntimeLayout, _LayMgrWeb_Json(Features.Get("layout", Map())))
		AssertEqual(DesiredLayout, _LayMgrWeb_Json(MasterGateDesiredFeatures(Features).Get("layout", Map())))
		AssertTrue(ObjPtr(ParseTomlFile(Fixture.path)) == ObjPtr(Cached), "detached successor loading never replaces the resident cache")
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("layout selection: genuine scope completion commits the selected Ergopti+ source (todo96-picker-handoff)",
	_LMH_SelectionCommittedCase)

#Include test_refresh_completion.ahk


_LMOC_Source(Root) {
	global _DriverDir
	Source := _EDOT_Source(Root)
	Footer := "#Include " . _DriverDir . "\tests\fixtures\error_dialog_startup_owner_body.ahk`n"
	AssertTrue(SubStr(Source, StrLen(Source) - StrLen(Footer) + 1) == Footer,
		"The shared native diagnostics source must expose its exact fixture footer.")
	Source := SubStr(Source, 1, StrLen(Source) - StrLen(Footer))
	Source := StrReplace(Source, "_EDOS_", "_LMOC_")
	return Source . "#Include " . _DriverDir . "\layouts\ui\layout_manager\init.ahk`n"
		. "#Include " . _DriverDir . "\tests\fixtures\layouts\manager_open_generation_body.ahk`n"
}

_LMOC_Assets(Root) {
	global _DriverDir
	_EDOT_Assets(Root)
	Loader := Root . "\vendor\64bit\WebView2Loader.dll"
	FSDeleteStrict(Loader)
	FileCopy(_DriverDir . "\vendor\64bit\WebView2Loader.dll", Loader, false)
	AssertEqual(CryptoSha256Bytes(FSReadBytesStrict(_DriverDir . "\vendor\64bit\WebView2Loader.dll")),
		CryptoSha256Bytes(FSReadBytesStrict(Loader)), "The private availability input is the actual shipped SDK loader.")
}

_LMOC_Done(State, Code, Output, ErrorText) {
	State.Calls += 1, State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
}

_LMOC_Case(Mode) {
	static Serial := 0, Debt := 0
	AssertFalse(IsObject(Debt), "A previous unretired child prevents another component")
	Root := A_Temp . "\ergopti_layout_open_" . A_ScriptHwnd . "_" . ++Serial
	FSCreateDirectoryExclusiveStrict(Root)
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}, Handle := 0, Primary := 0
	Retired := false, AtDeadline := 0, ExportFailure := 0, PreviousCritical := Critical("Off")
	try {
		_LMOC_Assets(Root)
		Script := Root . "\subject.ahk"
		AssertTrue(FSWriteCreateDurable(Script, _LMOC_Source(Root)))
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8", Script, Mode, Root], _LMOC_Done.Bind(State))
		AssertTrue(Handle.start(), "The exact layout opening component must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed64(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		AtDeadline := {Calls: State.Calls, Code: State.Code, Output: State.Output, ErrorText: State.ErrorText}
		if State.Calls == 0
			Primary := Error("The layout opening child did not settle within 15000 ms.")
	} catch Any as Failure {
		Primary := Failure
	} finally {
		try {
			if IsObject(Handle) && State.Calls == 0
				Handle.requestTerminate()
			Ack := IsObject(Handle) ? Handle.terminate() : 1
			Retired := Ack is Integer && Ack == 1
			if Retired
				DirDelete(Root, true)
		} catch Any as Failure {
			if !IsObject(Primary)
				Primary := Failure
		} finally {
			if IsObject(Handle) && !Retired
				Debt := {Handle: Handle, Root: Root}
			Critical(PreviousCritical)
		}
	}
	try {
		if Retired {
			_TestPrint("# layout-opening terminal calls=" . State.Calls . " code=" . State.Code
				. " capture_delivered=" . (State.Calls == 1) . " deadline_calls=" . (IsObject(AtDeadline) ? AtDeadline.Calls : -1))
			if State.Calls == 1 {
				for Line in StrSplit(State.Output, "`n", "`r")
					if Line != ""
						_TestPrint("# layout-opening combined_native_capture " . Line)
			} else
				_TestPrint("# layout-opening combined_native_capture UNKNOWN")
		}
	} catch Any as Failure {
		ExportFailure := Failure
	}
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired)
	AssertEqual(1, AtDeadline.Calls, "The component must settle once: " . State.Output)
	AssertEqual("", AtDeadline.ErrorText, "The completion diagnostic must be empty: " . State.Output)
	AssertEqual(0, AtDeadline.Code, "The layout opening violated startup ownership: " . State.Output)
	AssertContains(AtDeadline.Output, "PASS layout-open-generation " . Mode)
	if IsObject(ExportFailure)
		throw ExportFailure
}

for _LMOC_Mode in ["cold-success", "cold-refusal", "close-refusal", "close-reopen-refusal", "close-success", "close-reopen-success"]
	Test("Layout opening generation: " . _LMOC_Mode . " preserves the current window (layout-open-generation)", _LMOC_Case.Bind(_LMOC_Mode))

#Include test_manager_early_show.ahk

_LMH_StaleCompletion(Mode) {
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, _LayoutCatalogueLast
	global _LayMgrWeb_PresentationDeps
	SavedDeps := _LayMgrWeb_PresentationDeps
	SavedEpoch := _LayMgrWeb_SessionEpoch, SavedResult := _LayMgrWeb_Result
	SavedRefresh := _LayMgrWeb_RuntimeRefresh, SavedCatalogue := _LayoutCatalogueLast
	Dir := _LMH_TempDir(), DirB := _LMH_TempDir(), Log := [], LogB := [], Finish := 0, AfterCalls := 0, Refresh := 0
	After(Id, Action, Done) {
		AfterCalls += 1
		Finish := Done
		return true
	}
	RetainRefresh(Done) {
		Refresh := Done
		return true
	}
	try {
		_LayMgrWeb_SessionEpoch := 7001
		_LayMgrWeb_RuntimeRefresh := 0
		_LayoutCatalogueLast := Map("index", _LMH_Index(), "source", "network", "error", 0)
		Deps := _LMH_Deps(Dir, Log)
		if Mode == "runtime"
			Deps["after"] := After
		if Mode == "refresh" {
			Deps["refresh"] := RetainRefresh
			AssertTrue(LayoutManager_HandleMessage(Map("action", "refresh"), Deps))
		} else {
			AssertTrue(LayoutManager_HandleMessage(Map("action", "install", "id", "ergol"), Deps))
			AssertEqual(1, Deps["pending"].Length, "the actual message owner retains one install callback")
		}
		AssertFalse(Deps.Has("session_epoch"), "admission must not mutate shared dependencies")
		; Session B owns a distinct result while A's callback remains retained.
		_LayMgrWeb_SessionEpoch += 1
		DepsB := _LMH_Deps(DirB, LogB)
		AssertTrue(LayoutManager_HandleMessage(Map("action", "ready"), DepsB))
		BeforeB := LogB.Length
		ResultB := Map("id", "session-b", "ok", true)
		_LayMgrWeb_Result := ResultB
		Before := Log.Length
		if Mode == "refresh"
			Refresh.Call(LayoutCatalogue_Last())
		else
			Deps["pending"][1].Call(Mode != "failure", "fixture-failure")
		AssertTrue(_LayMgrWeb_Result == ResultB, "A must preserve B's result")
		AssertEqual(Before, Log.Length, "A must not publish a stale completion or refresh")
		if Mode == "runtime" {
			AssertEqual(1, AfterCalls, "durable completion still refreshes the runtime exactly once")
			AssertTrue(_LayMgrWeb_RuntimeRefresh is Map, "the operation retains its terminal acknowledgment owner")
			AssertTrue(LayoutManager_PageState(Dir)["busy"] is Map, "B may observe the current operation as busy")
			Finish.Call(true)
			AssertFalse(_LayMgrWeb_RuntimeRefresh is Map, "terminal acknowledgment retires the exact operation")
			AssertTrue(_LayMgrWeb_Result == ResultB, "retiring A must preserve B's result")
			AssertEqual(Before, Log.Length, "the old push port must remain unused")
			AssertEqual(BeforeB + 1, LogB.Length, "B receives fresh state to retire its busy projection")
			AssertFalse(_LMH_LastPush(LogB)["payload"]["busy"] is Map, "the published state is no longer busy")
			Finish.Call(false)
			AssertEqual(BeforeB + 1, LogB.Length, "duplicate completion cannot publish again")
		}
	} finally {
		_LayMgrWeb_PresentationDeps := SavedDeps
		_LayMgrWeb_SessionEpoch := SavedEpoch
		_LayMgrWeb_Result := SavedResult
		_LayMgrWeb_RuntimeRefresh := SavedRefresh
		_LayoutCatalogueLast := SavedCatalogue
		DirDelete(Dir, true)
		DirDelete(DirB, true)
	}
}
for _LMH_StaleMode in ["failure", "success", "runtime", "refresh"]
	Test("layout manager: replacement page fences old " . _LMH_StaleMode,
		_LMH_StaleCompletion.Bind(_LMH_StaleMode))
