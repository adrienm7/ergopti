; tests/unit/layouts/test_layout_manager_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager Refusals Behavior Tests
; DESCRIPTION:
; What the catalogue, the layout manager's page and the layout editor answer when
; the disk, git, the network or Windows refuses, when the page closes in the
; middle of a request, and which part of the app their default ports reach.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Catalogue =======
; ============================
; ============================

_LMR_InstallRefusals(Dir) {
	Calls := []
	LayoutCatalogue_Install("Not An Id", Dir, _CRB_Recorder(Calls))
	AssertEqual("unknown_layout", Calls[1][2])
	AssertEqual("'Not An Id' is not a registry layout id", Calls[1][3])
	AssertTrue(_LayoutCatalogueAcquire("bepo", "install"), "PRECONDITION: another layout is being installed")
	LayoutCatalogue_Install("ergol", Dir, _CRB_Recorder(Calls))
	AssertEqual("busy", Calls[2][2])
	AssertFalse(Calls[1][1] || Calls[2][1])
	_LayoutCatalogueRelease()
	; Without an index of its own, an installation is decided on the shipped one.
	_LMDB_Watching(Map("LayoutCatalogue_Refresh", (LocalDir, OnIndex, Transport, Bundled, *) => Calls.Push(Bundled)), (Log) => (
		LayoutCatalogue_Install("ergol", Dir, _CRB_Recorder(Calls)),
		AssertTrue(LayoutCatalogue_Entry(Calls[3], "ergol") is Map, "the shipped index lists the layout")))
}
Test("layout manager refusals: an installation says why it did not start", () => _CRB_WithDir(_LMR_InstallRefusals))

_LMR_LayoutResponses(Dir) {
	Entry := _CRB_Entry("a"), Calls := []
	Deliver(Response) => _LayoutCatalogueOnLayout("a", Dir, Entry, "https://site.test/a", _CRB_Recorder(Calls), 0, Dir, 200, "", "", Response)
	Deliver({ReadText: (*) => false})
	Deliver({ReadText: (*) => "<keyboard/>", Remove: (*) => false})
	AssertEqual("download_failed", Calls[1][2])
	AssertEqual("Cannot read the owned registry layout response.", Calls[1][3])
	AssertEqual("Cannot retire the owned registry layout response.", Calls[2][3])
	AssertFalse(FileExist(Dir . "a.keylayout"), "neither is installed")
}
Test("layout manager refusals: a downloaded layout that cannot be read or released is not installed", () => _CRB_WithDir(_LMR_LayoutResponses))

_LMR_ExtensionRefusals(Dir) {
	Calls := []
	State := Map("finished", false, "position", 1, "done", _CRB_Recorder(Calls), "content", Map())
	_LayoutExtensionDownloaded(State, _CRB_File("LICENCE", "l"), 1, 200, "", "", {ReadText: (*) => "l", Remove: (*) => false})
	AssertFalse(Calls[1][1])
	AssertEqual("Cannot retire the owned registry extension response.", Calls[1][2])
	Damaged := _CRB_Extended()
	Damaged["extension"]["sha256"] := "short"
	_LMDB_Watching(Map("LayoutCatalogue_ReadInstalled", (*) => Map("a", Damaged)), (Log) =>
		AssertEqual("invalid layout extension inventory", _EKT_Thrown(() => LayoutExtension_Roots(Dir)).Message))
}
Test("layout manager refusals: a damaged extension is never scanned nor completed", () => _CRB_WithDir(_LMR_ExtensionRefusals))

_LMR_GitAnswers() {
	global _LayoutCatalogueRegistryChangesFn
	Saved := _LayoutCatalogueRegistryChangesFn
	Answers := [], Exit := 0
	Spawn(Program, Args, OnDone, *) {
		if Exit < 0
			throw Error("refused by the system")
		return {start: (*) => (OnDone.Call(Exit, " M index.json", ""), true)}
	}
	Keep(Changes, GitError) => Answers.Push(Changes . "|" . GitError)
	try {
		_LayoutCatalogueRegistryChangesFn := 0
		_LMDB_Watching(Map("ShellRunner_FindOnPath", (*) => "C:\git.exe", "ShellRunner_SpawnTreeOwned", Spawn), Body)
	} finally _LayoutCatalogueRegistryChangesFn := Saved
	Body(Log) {
		_LayoutCatalogueRegistryChanges(Keep)
		Exit := 128
		_LayoutCatalogueRegistryChanges(Keep)
		Exit := -1
		_LayoutCatalogueRegistryChanges(Keep)
	}
	AssertEqual(" M index.json|", Answers[1])
	AssertEqual(" M index.json|git status exited with 128", Answers[2])
	AssertEqual("|git status could not start: refused by the system", Answers[3])
}
Test("layout manager refusals: a clone's changes come with git's own failure", _LMR_GitAnswers)

_LMR_RefreshFolder(Dir) {
	global _LayoutCatalogueLast
	Previous := _LayoutCatalogueLast, Outcomes := []
	_CRB_Write(Dir . "taken", "a file")
	try LayoutCatalogue_Refresh(Dir . "taken\layouts\", (Outcome) => Outcomes.Push(Outcome), Map(), _CRB_Index(_CRB_Entry("a")), false)
	finally _LayoutCatalogueLast := Previous
	AssertEqual(1, Outcomes.Length)
	AssertEqual("bundled", Outcomes[1]["source"], "the shipped index is shown")
	AssertContains(Outcomes[1]["error"]["detail"], "cannot prepare " . Dir . "taken\layouts\")
}
Test("layout manager refusals: a catalogue folder that cannot be made shows the shipped index", () => _CRB_WithDir(_LMR_RefreshFolder))

; A page that fails on its answer is told of it once: its error is not another answer.
_LMR_RefreshPageError(Dir) {
	global _LayoutCatalogueLast
	Previous := _LayoutCatalogueLast, Outcomes := []
	Fail(Outcome) {
		Outcomes.Push(Outcome)
		throw Error("the page is gone")
	}
	try _LMDB_Watching(Map("LayoutRegistry_Request", (Url, Partial, Headers, Timeout, Bytes, Transport, OnSettled) =>
		OnSettled.Call(0, "", "no route", 0)), (Log) => AssertEqual("the page is gone", _EKT_Thrown(() =>
			LayoutCatalogue_Refresh(Dir, Fail, 0, _CRB_Index(_CRB_Entry("a")), false)).Message))
	finally _LayoutCatalogueLast := Previous
	AssertEqual(1, Outcomes.Length)
}
Test("layout manager refusals: a page's own error ends its refresh without a second answer", () => _CRB_WithDir(_LMR_RefreshPageError))

_LMR_IndexResponses(Dir) {
	Body := '{"layouts":[]}', Outcomes := []
	Raise(*) {
		throw Error("the file is locked")
	}
	Outcomes := _CRE_Deliver(Dir, {ReadText: Raise, Remove: (*) => 1, Path: ""})
	AssertEqual("cannot consume the owned registry index: the file is locked", Outcomes[1]["error"]["detail"])
	Lines := _CRB_Logged(() => (Outcomes := _CRE_Deliver(Dir, {ReadText: (*) => Body, Publish: (*) => false, Remove: (*) => false, Path: "P:\part"})))
	AssertEqual("network", Outcomes[1]["source"], "the fresh index is shown even when it cannot be kept")
	AssertTrue(_CRB_HasLine(Lines, "[ERROR]", "could not be cached: cannot publish the downloaded index in " . Dir))
	AssertTrue(_CRB_HasLine(Lines, "[ERROR]", "still owns native cleanup: P:\part"))
	; The report of a missing network names it, and is no error of the app's.
	_LMDB_Watching(Map("LayoutRegistry_NetworkKind", (Owner, IsCurrent) => IsCurrent.Call() ? "offline" : "late"), (Log) =>
		Lines := _CRB_Logged(() => (Outcomes := _CRE_Deliver(Dir, {ReadText: (*) => false, Remove: (*) => 1, Path: ""}))))
	AssertEqual("offline", Outcomes[1]["error"]["kind"])
	AssertTrue(_CRB_HasLine(Lines, "[INFO]", "The layout catalogue shows the"))
	AssertFalse(_CRB_HasLine(Lines, "[WARNING]", "The layout catalogue shows the"))
}
Test("layout manager refusals: an index that cannot be read, kept or released is told", () => _CRB_WithDir(_LMR_IndexResponses))





; ===========================
; ===========================
; ======= 2/ The page =======
; ===========================
; ===========================

; Whatever moment the page closes at during a request, the request is refused and
; nothing runs for it; a request that ran to its end met every such moment before.
_LMR_ClosedAnywhere() => _LMI_WithPage(_LMR_ClosedAnywhereCase)
_LMR_ClosedAnywhereCase(Dir, Log, Deps) {
	LayoutCatalogue_WriteInstalled(Dir, Map("ergol", Map("id", "ergol", "name", "Ergo-L", "version", "1.0.0",
		"sha256", _LSB_Repeat("a", 64), "homepage", "https://ergol.org")))
	Ask(Action, Id) {
		Closed := 0, Moments := 0, Left := 0
		loop {
			Moments := A_Index, Left := A_Index, Log.Length := 0, Answer := ""
			_LMDB_Watching(Map("_LayMgrWeb_CommandCurrent", (*) => --Left != 0), (*) =>
				Answer := LayoutManager_HandleMessage(Map("action", Action, "id", Id), Deps))
			if Left > 0
				return Closed
			Done := _LMH_Calls(Log).Length
			if Answer
				AssertTrue(Action == "install" || Action == "update", Action . " claims a closed page at moment " . Moments)
			else
				AssertEqual(0, Done, Action . " ran for a page closed at moment " . Moments)
			Closed += 1
			AssertTrue(Closed < 20, Action . " never ends")
		}
	}
	for Action in ["ready", "open_homepage", "install", "update", "uninstall", "select"]
		AssertTrue(Ask(Action, "ergol") >= 3, Action . " checks its page along the way")
	AssertTrue(Ask("select", "ergopti") >= 3)
}
Test("layout manager refusals: a page closed at any moment of a request starts nothing", _LMR_ClosedAnywhere)

_LMR_PageReads() => _LMI_WithPage(_LMR_PageReadsCase)
_LMR_PageReadsCase(Dir, Log, Deps) {
	global Features, _ConfigDir, _LayMgrWeb_SessionEpoch
	Closing := Deps.Clone(), Closing["session_epoch"] := _LayMgrWeb_SessionEpoch
	Closing["registry"] := Map("reg_read", (*) => "", "reg_subkeys", _LMI_NextSession)
	AssertFalse(_LayMgrWeb_PushState(Closing), "a page closed while its state is read")
	AssertEqual(0, Log.Length, "receives nothing")
	_LMDB_Watching(Map("FSRead", (*) => false), (*) =>
		AssertContains(_EKT_Thrown(_LayMgrWeb_Strings).Message, "\ui\layout_manager\strings.json"))
	_LMDB_Watching(Map("LayoutRegistry_LocalDir", (*) => Dir), (Seen) => (
		AssertTrue(LayoutManager_PageState(, Deps["registry"]) is Map),
		AssertContains(_LMDB_Take(Seen), "LayoutRegistry_LocalDir:" . _ConfigDir, "the driver's own folder by default")))
	Saved := Features
	try {
		Features := unset
		AssertEqual("", LayoutManager_ActiveId(), "nothing is active before the settings are read")
	} finally Features := Saved
}
Test("layout manager refusals: the page's state needs its texts, its folder and its window", _LMR_PageReads)

_LMR_DefaultPorts() => _LMI_WithPage(_LMR_DefaultPortsCase)
_LMR_DefaultPortsCase(Dir, Log, Deps) {
	global _ConfigDir
	Told := []
	_LMDB_Watching(Map("LayoutComposer_UninstallDll", (*) => Map("code", "", "detail", ""), "LayoutComposer_InstallDll", (*) => 1,
		"LayoutComposer_Handle", (*) => true, "ExternalUrl_OpenHttp", (*) => true, "LayoutCatalogue_Install", (*) => 1,
		"LayoutRegistry_LocalDir", (Folder) => Folder . "layouts\", "KbdRegister_Installed", (*) =>
			[Map("dll", "kbdmine", "text", "Mine", "company", "Me", "klid", "a004040c")],
		"HotstringExtensions_Scan", (*) => ["pack"], "HotstringExtensions_ApplyLive", (Packs, Rebuild) => (Rebuild.Call(), true),
		"_HotstringExtensions_CurrentRoots", (*) => [],
		"_HS_InvalidatePersonalCache", (*) => 0, "_HS_InvalidateCaches", (*) => 0, "RebuildHotstringsLive", (*) => 1), Body)
	Body(Seen) {
		Ports := _LayMgrWeb_DefaultDeps()
		_LMDB_Take(Seen)
		Ports["open_url"].Call("https://ergol.org")
		Ports["install_system"].Call("native")
		AssertEqual("ExternalUrl_OpenHttp:https://ergol.org|LayoutComposer_InstallDll:0,native", _LMDB_Take(Seen))
		Ports["install"].Call("ergol", (*) => 0)
		AssertContains(_LMDB_Take(Seen), "LayoutCatalogue_Install:ergol," . _ConfigDir . "layouts\,")
		AssertEqual("pack", _LayMgrWeb_ScanPacks()[1])
		_LMDB_Take(Seen)
		AssertTrue(_LayMgrWeb_ApplyPacks(["pack"]))
		AssertEqual("HotstringExtensions_ApplyLive:Array,Func|_HS_InvalidatePersonalCache:|_HS_InvalidateCaches:|RebuildHotstringsLive:",
			StrReplace(_LMDB_Take(Seen), "Closure", "Func"), "both caches are dropped before the hotstrings are rebuilt")
		; The removal of a registered DLL reads the machine's own registry and elevates.
		Asking := Deps.Clone()
		Asking.Delete("registry"), Asking["confirm"] := (Text) => (Told.Push(Text), true)
		AssertTrue(LayoutManager_HandleMessage(Map("action", "uninstall", "dll", "kbdmine"), Asking))
		AssertContains(_LMDB_Take(Seen), "LayoutComposer_UninstallDll:0,kbdmine")
		AssertContains(Told[1], "Mine")
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "composer_save"), Deps))
		AssertContains(_LMDB_Take(Seen), "LayoutComposer_Handle:composer_save,Map,Map")
	}
}
Test("layout manager refusals: the page's default ports reach the catalogue, the composer and the hotstrings", _LMR_DefaultPorts)

_LMR_Selection() => _LMCB_Run(_LMR_SelectionBody)
_LMR_SelectionBody() {
	global ConfigurationFile
	_LMDB_Watching(Map("ConfigScopeCommitOperations", (Scope, Verb, Operations, Options) => [Scope, Verb, Operations.Call(), Options.Count]), Body)
	Body(Seen) {
		Commit := LayoutManager_SelectTransition("ergol")
		AssertEqual("keyboard_layout select 0", Commit[1] . " " . Commit[2] . " " . Commit[4], "no lifecycle of its own")
		AssertEqual(2, Commit[3].Length, "the layout and the recent ones, in one write")
	}
	Snapshot(Text) {
		FSWriteDurable(ConfigurationFile, Text)
		return _LayMgrWeb_BuiltinVariantSnapshot(ConfigurationFile)["valid"]
	}
	AssertTrue(Snapshot("[layout]`n"), "control: a file it can read")
	AssertFalse(Snapshot("category_enabled = 1`n"), "a master switch that is no table")
	AssertTrue(Snapshot("[layout]`n"))
	_LMDB_Watching(Map("FSReadUtf8Exact", (*) => 0), (*) =>
		AssertFalse(_LayMgrWeb_BuiltinVariantSnapshot(ConfigurationFile)["valid"], "a file that cannot be read"))
}
Test("layout manager refusals: a selection reads the configuration it changes, or changes nothing", _LMR_Selection)

_LMR_Subscribed() {
	Run := 0
	_LMDB_Watching(Map("_LayMgrWeb_BeginSubscriptions", (*) => 0), (Log) => (Run := _LMI_Open(),
		AssertContains(_LMDB_Take(Log), "_LayMgrWeb_BeginSubscriptions:", "PRECONDITION: the opening reached its subscriptions")))
	AssertFalse(Run.Result, "an opening whose page went to another window is refused")
	AssertFalse(InStr(_LCC_Join(Run.Log), "navigate"), "and never loads the page")
}
Test("layout manager refusals: an opening that lost its window loads nothing", _LMR_Subscribed)





; =============================
; =============================
; ======= 3/ The editor =======
; =============================
; =============================

_LMR_CorpusText() {
	Dir := _LMH_TempDir()
	try _LMR_CorpusTextCase(Dir)
	finally DirDelete(Dir, true)
}
_LMR_CorpusTextCase(Dir) {
	Settings := LayoutEditorWindow_CorpusTextSettings()
	Path := Dir . Settings["cache_folder"] . "\" . _LSB_Repeat("c", 64) . ".txt"
	Held := [], Answers := []
	Ports := Map("cache_dir", () => Dir, "url", (*) => "https://site.test/a",
		"request", (Url, Partial, Headers, Timeout, Bytes, Transport, OnSettled) => Held.Push(OnSettled))
	Read() => LayoutEditorWindow_ReadCorpusText(Settings, Map("path", "corpus/a.txt", "sha256", _LSB_Repeat("c", 64), "bytes", 3,
		"ext", "txt", "refresh", false), (Ok, Data, Detail := "") => Answers.Push(Ok . "|" . Data . "|" . Detail), Ports)
	Locked(*) {
		throw Error("locked by another program")
	}
	_LCB_Write(Path, "abc")
	Read()
	AssertEqual("1|YWJj|", Answers[1], "control: a cached text is given at once")
	_LMDB_Watching(Map("FSReadBytesStrict", Locked), (*) => (
		AssertEqual(1, _LSR_Logged("is unreadable: locked by another program", Read).Length, "a cached text that cannot be read is reported"),
		AssertEqual(1, Held.Length, "and downloaded again"),
		Held[1].Call(200, "", "", {Path: _LMR_Downloaded(Path), Publish: (*) => true}),
		AssertEqual("0|corpus_text_unavailable|" . Path . " could not be read: locked by another program", Answers[2])))
	_LCB_Write(Path, "stale")
	_LMDB_Watching(Map("FSDelete", (*) => false), (*) => Read())
	AssertEqual("0|corpus_text_unavailable|cannot clear the previous copy of " . Path, Answers[3])
	AssertEqual(1, Held.Length, "nothing is downloaded over a copy that stays")
	Read()
	AssertEqual(2, Held.Length, "the text can be asked for again")
	Held[2].Call(404, "", "", 0)
}
; A finished download of three bytes beside Path.
_LMR_Downloaded(Path) {
	_LCB_Write(Path . ".download", "abc")
	return Path . ".download"
}
Test("layout manager refusals: a corpus text that cannot be read or cleared says which file", _LMR_CorpusText)

_LMR_ExportHost() {
	Dir := _LMH_TempDir(), Vendor := RTrim(Dir, "\")
	Locked(*) {
		throw Error("locked by another program")
	}
	try {
		_KLRSource_LuaExportVendor(Vendor)
		_LMDB_Watching(Map("FSRead", (*) => false), (*) =>
			AssertEqual(Identifiers.WindowsVendor.LUA_HOST_IDENTITY . " cannot be read", LayoutEditorWindow_LuaExportHost(Vendor)))
		_LMDB_Watching(Map("FSReadBytesStrict", Locked), (*) => AssertEqual(
			Identifiers.WindowsVendor.LUA_HOST_EXE . " cannot be read: locked by another program", LayoutEditorWindow_LuaExportHost(Vendor)))
		_LCB_Write(Dir . "step\input.json", "{}")
		_LMDB_Watching(Map("FSDelete", (*) => false), (*) =>
			AssertEqual(1, _LSR_Logged("could not be removed", () => _LayEdWin_RemoveExportInput(Dir . "step\input.json")).Length))
		AssertTrue(DirExist(Dir . "step") != "", "the folder of an input that stays is kept")
	} finally DirDelete(Dir, true)
}
Test("layout manager refusals: an export step whose files are locked names the one it needs", _LMR_ExportHost)

_LMR_EditorPorts() {
	_LMDB_Watching(Map("ExternalUrl_OpenHttp", (*) => true, "ShellRunner_Spawn", (*) => 1, "GetKnownFolderDownloads", (*) => "D:\Down",
		"CryptoBase64Decode", (*) => Buffer(0)), Body)
	Body(Log) {
		Ports := _LayEdWin_Deps(_LWB_Host())
		Ports["open_url"].Call("https://ergopti.fr")
		Ports["spawn"].Call("host.exe", ["step"], (*) => 0)
		AssertEqual("ExternalUrl_OpenHttp:https://ergopti.fr|ShellRunner_Spawn:host.exe,Array,Func", _LMDB_Take(Log))
		AssertEqual("D:\Down", _SourceStore_ExportPorts(0)["downloads_dir"].Call(), "a download goes to the user's own folder")
		Settings := SourceStore_SharedSettings()
		for Extension in Settings["export_extensions"]
			AssertEqual("the download is not base64", SourceStore_CheckExport(Settings,
				Map("filename", "a." . Extension, "data", "AAAA"), &Bytes), "a text Windows cannot decode")
	}
}
Test("layout manager refusals: the editor's default ports reach the browser, the export step and the downloads", _LMR_EditorPorts)

_LMR_PickerOpens() {
	Opened := _LWB_WithOpener(_LWB_Host(), () => AssertTrue(EmulationPicker_Open(() => [], (Id) => true)))
	AssertEqual("emulation_picker", Opened[1][1])
	AssertTrue(Opened[1][2]["RunsWhilePaused"], "a layout is chosen while the driver is paused too")
	_LWB_WithOpener(0, () => AssertFalse(EmulationPicker_Open(() => [], (Id) => true), "a window that did not open"))
}
Test("layout manager refusals: the emulation picker opens its own page", _LMR_PickerOpens)
