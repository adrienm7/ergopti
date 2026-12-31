; tests/unit/layouts/test_layout_manager_requests_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager Request Custody Tests (Windows)
; DESCRIPTION:
; The requests of a page that may close at any moment: what starts, which page
; an operation finishing late reaches, how a selection and a runtime refresh
; settle, and what the layout editor is answered while one is pending.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ A page closing meanwhile =======
; ===========================================
; ===========================================

_LMI_ClosedMeanwhile() {
	_LMI_WithPage(_LMI_ClosedMeanwhileCase)
}
_LMI_ClosedMeanwhileCase(Dir, Log, Deps) {
	global _LayMgrWeb_Result, _LayMgrWeb_SessionEpoch, _LayMgrWeb_PresentationDeps
	LayoutCatalogue_WriteInstalled(Dir, Map("ergol", Map("id", "ergol", "name", "Ergo-L", "version", "1.0.0",
		"sha256", _LSB_Repeat("a", 64))))
	Message(Ports, Action, Fields*) {
		Log.Length := 0
		return LayoutManager_HandleMessage(Map("action", Action, Fields*), Ports)
	}
	Quiet := Deps["registry"]
	Closing := Map("reg_read", Quiet["reg_read"], "reg_subkeys", _LMI_NextSession)
	; The page closed while its state was being read: nothing runs for it.
	Reading := Deps.Clone(), Reading["registry"] := Closing
	for Action in ["ready", "open_homepage", "install", "update", "uninstall", "select", "install_system"] {
		AssertFalse(Message(Reading, Action, "id", "ergol"), Action)
		AssertEqual(0, Log.Length, Action . " reached something for a closed page")
	}
	AssertFalse(Message(Reading, "select", "id", "ergopti"))
	AssertEqual(0, Log.Length)
	; Closed while it receives its first state: its catalogue is not refreshed.
	First := Deps.Clone()
	First["push"] := (Name, Payload) => (Log.Push(Map("push", Name)), _LMI_NextSession())
	AssertFalse(Message(First, "ready"))
	AssertEqual(1, Log.Length)
	; Closed as the operation starts: the operation stands, the page is told nothing.
	Starting := Deps.Clone()
	Starting["install"] := (Id, OnDone) => (Log.Push(Map("call", "install")), _LMI_NextSession())
	AssertTrue(Message(Starting, "install", "id", "ergol"))
	AssertEqual(1, Log.Length)
	Starting["uninstall"] := (Id) => (_LMI_NextSession(), Map("ok", true))
	AssertTrue(Message(Starting, "uninstall", "id", "ergol"))
	AssertEqual(0, Log.Length)
	AssertEqual(0, _LayMgrWeb_Result, "its result is not shown to the next page")
	; Closed under the removal's question: nothing is removed.
	State := _KBR_Machine()
	_LRB_Own(State, "kbdabc", "a004040c", "Mine")
	Asking := Deps.Clone()
	Asking["registry"] := State.Ports
	Asking["confirm"] := (Text) => (_LMI_NextSession(), true)
	Asking["uninstall_native"] := (Dll) => (Log.Push(Map("call", "native")), Map("code", "", "detail", ""))
	AssertFalse(Message(Asking, "uninstall", "dll", "kbdabc"))
	AssertEqual(0, Log.Length)
	; The collaborators handed over are kept for the session, not changed.
	AssertTrue(Message(Deps, "refresh"))
	AssertFalse(Deps.Has("session_epoch"))
	AssertEqual(_LayMgrWeb_SessionEpoch, _LayMgrWeb_PresentationDeps["session_epoch"])
}
Test("layout manager messages: a page closed during its request starts and learns nothing more", _LMI_ClosedMeanwhile)

_LMI_WhilePending() {
	_LMI_WithPage(_LMI_WhilePendingCase)
}
_LMI_WhilePendingCase(Dir, Log, Deps) {
	global _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_Result, JSON_NULL
	LayoutCatalogue_WriteInstalled(Dir, Map("ergol", Map("id", "ergol", "name", "Ergo-L", "version", "1.0.0",
		"sha256", _LSB_Repeat("a", 64))))
	Editor := true
	Deps["open_editor"] := () => Editor
	Message(Action, Id := "ergol") => LayoutManager_HandleMessage(Map("action", Action, "id", Id), Deps)
	_LayMgrWeb_RuntimeRefresh := Map("id", "ergol", "action", "update")
	for Action in ["install", "update", "uninstall", "select"]
		AssertFalse(Message(Action), Action . " would change a layout still being applied")
	AssertFalse(LayoutManager_HandleMessage(Map("action", "uninstall", "dll", "kbdabc"), Deps))
	AssertEqual(0, Log.Length)
	; What changes no layout stays available.
	for Action in ["refresh", "open_homepage", "close", "open_editor"]
		AssertTrue(Message(Action), Action)
	Editor := false
	AssertFalse(Message("open_editor"), "an editor that did not open is not said to be open")
	_LayMgrWeb_Result := Map("id", "old")
	Log.Length := 0
	AssertTrue(Message("ready"))
	State := Log[1]["payload"]["state"]
	AssertEqual("update", State["busy"]["action"])
	AssertTrue(State["result"] == JSON_NULL, "a new page does not repeat the last page's result")
	AssertEqual("initData|refresh|updateState", Log[1]["push"] . "|" . Log[2]["call"] . "|" . Log[3]["push"])
	; Refusals of the names themselves, whatever is pending.
	_LayMgrWeb_RuntimeRefresh := 0, Log.Length := 0
	AssertFalse(Message("Refresh"), "an action is named exactly")
	for Id in [5, "", "Ergol", "a/b"]
		AssertFalse(Message("install", Id))
	AssertEqual(0, Log.Length)
}
Test("layout manager messages: a pending refresh refuses the layout changes and nothing else", _LMI_WhilePending)

_LMI_Settlements() {
	_LMI_WithPage(_LMI_SettlementsCase)
}
_LMI_SettlementsCase(Dir, Log, Deps) {
	global _LayMgrWeb_Result
	LayoutCatalogue_WriteInstalled(Dir, Map("ergol", Map("id", "ergol", "name", "Ergo-L", "version", "1.0.0",
		"sha256", _LSB_Repeat("a", 64))))
	Told() => _LayMgrWeb_Result["id"] . "|" . _LayMgrWeb_Result["action"] . "|" . _LayMgrWeb_Result["ok"] . "|"
		. _LayMgrWeb_Result["code"] . "|" . _LayMgrWeb_Result["detail"]
	AssertTrue(LayoutManager_HandleMessage(Map("action", "update", "id", "ergol"), Deps))
	AssertEqual("install ergol", Log[1]["call"], "an update installs the published version")
	AssertEqual(2, Log.Length, "the page shows the operation as soon as it starts")
	Deps["pending"][1].Call(false, "download_failed", "HTTP 500")
	AssertEqual("ergol|update|0|download_failed|HTTP 500", Told())
	AssertEqual(3, Log.Length)
	Deps["uninstall"] := (Id) => Map("ok", false, "code", "write_failed", "detail", "locked")
	AssertTrue(LayoutManager_HandleMessage(Map("action", "uninstall", "id", "ergol"), Deps))
	AssertEqual("ergol|uninstall|0|write_failed|locked", Told())
	Deps["uninstall"] := (Id) => Map("ok", false)
	LayoutManager_HandleMessage(Map("action", "uninstall", "id", "ergol"), Deps)
	AssertEqual("ergol|uninstall|0||", Told())
	; The two failures of « Install for all users » reach the page in their own words.
	Capable := LayoutManager_Capabilities()["install_system"]["ids"]
	AssertTrue(Capable.Length > 0)
	Deps["system_source"] := (Id) => _LWB_Raise("unreadable")
	LayoutManager_HandleMessage(Map("action", "install_system", "id", Capable[1]), Deps)
	AssertEqual(Capable[1] . "|install_system|0|" . LAYOUT_COMPOSER_FAILURE_INVALID . "|unreadable", Told())
	Deps["system_source"] := LayoutManager_SystemSource
	Deps["install_system"] := (Native) => Map("ok", false, "code", "install_failed", "detail", "exit 3")
	Images := _LMSI_Images()
	AssertTrue(LayoutManager_HandleMessage(Images, Deps))
	AssertEqual(Images["id"] . "|install_system|0|install_failed|exit 3", Told())
}
Test("layout manager messages: a failed operation tells the page its code and its detail", _LMI_Settlements)

_LMI_LateRefresh() {
	_LMI_WithPage(_LMI_LateRefreshCase)
}
_LMI_LateRefreshCase(Dir, Log, Deps) {
	global _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_PresentationDeps, JSON_NULL
	Finish := 0, Asked := []
	Deps["after"] := (Id, Action, OnDone) => (Asked.Push(Id, Action), Finish := OnDone, true)
	AssertTrue(_LayMgrWeb_OnDone(Deps, "ergol", "uninstall", true))
	AssertFalse(Deps.Has("session_epoch"), "the caller's collaborators are not changed")
	AssertEqual("ergol|uninstall", _LCC_Join(Asked))
	AssertEqual(1, Log.Length)
	AssertEqual("uninstall", Log[1]["payload"]["busy"]["action"])
	AssertTrue(Log[1]["payload"]["result"] == JSON_NULL, "no success before the runtime follows")
	; The page was replaced: the new one is freed from the operation, and keeps its own result.
	_LMI_NextSession()
	NextLog := []
	_LayMgrWeb_PresentationDeps := _LMH_Deps(Dir, NextLog)
	_LayMgrWeb_Result := Map("id", "its own")
	AssertTrue(Finish.Call(true))
	AssertEqual(1, Log.Length, "the closed page receives nothing")
	AssertEqual(1, NextLog.Length)
	AssertTrue(NextLog[1]["payload"]["busy"] == JSON_NULL)
	AssertEqual("its own", NextLog[1]["payload"]["result"]["id"])
	; Settled once, and only for the operation still pending.
	AssertFalse(Finish.Call(true))
	AssertEqual(1, NextLog.Length)
	AssertTrue(_LayMgrWeb_OnDone(Deps, "ergol", "update", true))
	Other := Map("id", "bepo")
	_LayMgrWeb_RuntimeRefresh := Other
	AssertFalse(Finish.Call(true))
	AssertTrue(_LayMgrWeb_RuntimeRefresh == Other)
	; Only an explicit success is one.
	for Ready in [2, "1", 0] {
		_LayMgrWeb_OnDone(Deps, "ergol", "update", true)
		AssertTrue(Finish.Call(Ready))
		AssertEqual("0|other", _LayMgrWeb_Result["ok"] . "|" . _LayMgrWeb_Result["code"])
	}
	_LayMgrWeb_OnDone(Deps, "ergol", "update", true)
	Finish.Call(1)
	AssertEqual(1, _LayMgrWeb_Result["ok"])
}
Test("layout manager messages: a late runtime refresh frees the page open now and keeps its result", _LMI_LateRefresh)

_LMI_BusyCatalogue() {
	_LMI_WithPage(_LMI_BusyCatalogueCase)
}
_LMI_BusyCatalogueCase(Dir, Log, Deps) {
	global _LayMgrWeb_RuntimeRefresh, _LayoutCatalogueBusyId, _LayoutCatalogueBusyAction
	Saved := [_LayoutCatalogueBusyId, _LayoutCatalogueBusyAction]
	Busy() {
		State := LayoutManager_PageState(Dir, Deps["registry"])["busy"]
		return State["id"] . "|" . State["action"]
	}
	try {
		_LayoutCatalogueBusyId := "ergol", _LayoutCatalogueBusyAction := "install"
		AssertEqual("ergol|install", Busy(), "a download in progress")
		_LayMgrWeb_RuntimeRefresh := Map("id", "bepo", "action", "update")
		AssertEqual("bepo|update", Busy(), "a layout being applied is shown first")
	} finally _LayoutCatalogueBusyId := Saved[1], _LayoutCatalogueBusyAction := Saved[2]
}
Test("layout manager messages: the page shows the download or the refresh in progress", _LMI_BusyCatalogue)





; ========================================
; ========================================
; ======= 2/ Selection and refresh =======
; ========================================
; ========================================

; Selects Id through Select over a real configuration; Launch(Success, Refused) is the successor's start.
_LMI_Selection(Select, Id, Launch) {
	Fixture := _LMH_SelectionFixture()
	Run := {Answers: [], Bundle: 0, Success: 0, Refused: 0, Result: "", Source: Fixture.source}
	OnLaunch(Success, Bundle, Refused) {
		Run.Bundle := Bundle, Run.Success := Success, Run.Refused := Refused
		return Launch.Call(Run)
	}
	Fixture.options["reload"] := OnLaunch
	try {
		Run.Result := Select.Call(Id, (Ok, Detail) => Run.Answers.Push(Ok . "|" . Detail), Fixture.options)
		AssertTrue(Fixture.options["reload"] == OnLaunch, "the caller's options are not changed")
		Run.Early := Run.Answers.Length
		Run.Layout := TOML_ParseFreshFile(Fixture.path)["layout"].Get("emulated_layout", "")
		if Run.HasOwnProp("Then")
			Run.Then.Call()
		Run.Unchanged := FSUtf8ExactMatches(Fixture.path, Fixture.source)
	} finally {
		if Run.Bundle is Object
			_ConfigWriteTerminalRelease(Run.Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
	return Run
}

_LMI_SettledSelections() {
	for Select in [LayoutManager_SelectSettled, LayoutManager_EmulateSettled] {
		; The successor took over: told once, and only then.
		Run := _LMI_Selection(Select, "bepo", (Run) => (Run.Then := () => (Run.Success.Call(), Run.Success.Call()), true))
		AssertEqual("1|0|bepo|1||0", Run.Result . "|" . Run.Early . "|" . Run.Layout . "|" . Run.Answers[1] . "|" . Run.Unchanged)
		AssertEqual(1, Run.Answers.Length)
		; It refused later: the configuration is the previous one again.
		Run := _LMI_Selection(Select, "bepo", (Run) => (Run.Then := () => Run.Refused.Call("closing"), true))
		AssertEqual("1|0|bepo", Run.Result . "|" . Run.Early . "|" . Run.Layout)
		AssertEqual("0|the driver refused the layout handoff", _LCC_Join(Run.Answers))
		AssertTrue(Run.Unchanged)
		; It never started.
		Run := _LMI_Selection(Select, "bepo", (Run) => false)
		AssertEqual("0|1", Run.Result . "|" . Run.Early)
		AssertEqual("0|the layout could not be selected", _LCC_Join(Run.Answers))
		AssertTrue(Run.Unchanged)
		; It took over at once.
		Run := _LMI_Selection(Select, "bepo", (Run) => (Run.Success.Call(), true))
		AssertEqual("1|1|bepo", Run.Result . "|" . Run.Early . "|" . Run.Layout)
		AssertEqual(1, Run.Answers.Length)
	}
}
Test("layout manager selection: its outcome is told once, when the successor took over or refused", _LMI_SettledSelections)

_LMI_SelectionRequests() {
	Fixture := _LMH_SelectionFixture()
	Launches := [], Bundle := 0, Finish := false
	Launch(Success, Borrowed, Refused) {
		Launches.Push(1), Bundle := Borrowed
		if Finish
			Success.Call()
		return true
	}
	Fixture.options["reload"] := Launch
	try {
		Assert(_LWB_Raised(() => LayoutManager_SelectTransition("Bad Id", Fixture.options)) is ValueError)
		Assert(_LWB_Raised(() => LayoutManager_SelectTransition("ergol", "path")) is TypeError)
		Broken := Fixture.options.Clone(), Broken["snapshot_fn"] := 5
		Assert(_LWB_Raised(() => LayoutManager_SelectTransition("ergol", Broken)) is TypeError)
		; The intent the user chose on is compared with the file, not read again from it.
		Drifted := Fixture.options.Clone()
		Drifted["expected"] := _LayMgrWeb_BuiltinVariantSnapshot(Fixture.path)
		Drifted["expected"]["content"] := "another"
		AssertFalse(LayoutManager_Select("bepo", Drifted))
		AssertEqual(0, Launches.Length)
		AssertTrue(FSUtf8ExactMatches(Fixture.path, Fixture.source))
		Fixture.options["stamp"] := "layout-selection-pending"
		AssertTrue(LayoutManager_Select("bepo", Fixture.options), "a successor that started is an accepted selection")
		_ConfigWriteTerminalRelease(Bundle)
		Bundle := 0
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
	Fixture := _LMH_SelectionFixture()
	Fixture.options["reload"] := Launch
	Finish := true
	try AssertTrue(LayoutManager_Select("", Fixture.options), "« None » is a selection, and a finished one is accepted")
	finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
	AssertEqual(2, Launches.Length)
}
Test("layout manager selection: a malformed or outdated request launches nothing", _LMI_SelectionRequests)

_LMI_Refreshes() {
	Dir := _LMH_TempDir()
	try {
		Pack(Folder) => {id: "ergol", dir: Folder, toml_files: []}
		Run(Overrides, Action := "update") {
			Log := []
			Options := Map("local_dir", Dir, "selected", () => "ergol", "packs", () => [Pack("C:\a")],
				"scan", () => (Log.Push("scan"), [Pack("C:\b")]), "apply_packs", (Found) => (Log.Push("apply " . Found[1].dir), true),
				"reload_emulation", (Id) => (Log.Push("emulate " . Id), true), "rebuild", () => Log.Push("rebuild"),
				"reload", (Success, Owner, Refused) => (Log.Push("reload " . Owner), Success.Call(), true))
			for Key, Value in Overrides
				Options[Key] := Value
			Result := _LayMgrWeb_After("ergol", Action, (Ok) => Log.Push("done " . Ok), Options)
			return _LCC_Join(Log) . "|" . Result
		}
		AssertEqual("scan|apply C:\b|emulate ergol|rebuild|done 1|1", Run(Map()), "the menu is rebuilt before the page is told")
		AssertEqual("scan|apply C:\b|done 1|1", Run(Map("selected", () => "bepo")), "another layout's emulation is left alone")
		AssertEqual("emulate ergol|rebuild|done 1|1", Run(Map("scan", () => [Pack("C:\a")])), "the same packs are not applied again")
		AssertEqual("scan|apply C:\b|reload 0|done 1|1", Run(Map("reload_emulation", (Id) => false)))
		AssertEqual("scan|reload 0|done 1|1", Run(Map("apply_packs", (Found) => "yes")), "only an explicit acceptance is one")
		AssertEqual("emulate ergol|rebuild|done 1|1", Run(Map("packs", () => [])), "a layout without packs reads none")
		AssertEqual("scan|done 0|0", Run(Map("apply_packs", (Found) => false, "reload", (*) => "1")), "a reload that did not start fails once")
		Refusing := Map("apply_packs", (Found) => false, "reload", (Success, Owner, Refused) => (Refused.Call("closing"), true))
		Text := _LMI_Logged(() => AssertEqual("scan|done 0|1", Run(Refusing)))
		AssertContains(Text, "Runtime refresh refused after catalogue publication: closing.")
		; The record of an installed layout says whether it brings an extension.
		for Extension, Scanned in Map(false, "", true, "scan|apply C:\b|") {
			Entry := Map("id", "ergol", "name", "Ergo-L", "version", "1.0.0", "sha256", _LSB_Repeat("a", 64))
			if Extension
				Entry["extension"] := Map("id", "ergol", "sha256", _LSB_Repeat("b", 64), "files", [
					Map("path", "manifest.toml", "file", "ergol/manifest.toml", "size", 1, "sha256", _LSB_Repeat("c", 64)),
					Map("path", "ergol.keylayout", "file", "ergol/ergol.keylayout", "size", 1, "sha256", _LSB_Repeat("d", 64))])
			LayoutCatalogue_WriteInstalled(Dir, Map("ergol", Entry))
			AssertEqual(Scanned . "emulate ergol|rebuild|done 1|1", Run(Map("packs", () => [])))
		}
	} finally DirDelete(Dir, true)
}
Test("layout manager refresh: a layout change is applied in place, in order, or handed to one reload", _LMI_Refreshes)





; =====================================
; =====================================
; ======= 3/ The editor's files =======
; =====================================
; =====================================

_LMI_EditorWhilePending() {
	_LMI_WithPage(_LMI_EditorWhilePendingCase)
}
_LMI_EditorWhilePendingCase(Dir, Log, Deps) {
	global _LayMgrWeb_RuntimeRefresh, _ConfigDir
	Deps["editor_strings"] := () => Map("k", "v")
	SavedDir := _ConfigDir
	Handle(Action, Fields*) {
		Log.Length := 0
		Accepted := LayoutManager_HandleEditorAction(Action, Map("action", Action, Fields*), Deps)
		return Accepted . "|" . (Log.Length ? Log[1]["push"] . " " . _LayMgrWeb_Json(Log[1]["payload"]) : "")
	}
	try {
		_ConfigDir := Dir
		_LayMgrWeb_RuntimeRefresh := Map("id", "ergol", "action", "install")
		for Action in ["composer_save", "composer_emulate"]
			AssertEqual('0|composerResult {"action":"' . Action . '","code":"busy","detail":"a layout change is still being applied","ok":false}',
				Handle(Action))
		AssertEqual('0|navResult {"applied":false,"errors":[{"code":"busy","detail":"a layout change is still being applied"}],"saved":false}',
			Handle("nav_save", "text", "x"))
		AssertEqual("0|", Handle("composer_remove"), "an action whose page waits for no answer gets none")
		; Reading and storing a source changes no layout: both stay available, in the configuration folder.
		AssertEqual("1|sourceResult ", SubStr(Handle("source_save", "filename", "a.toml", "text", "x"), 1, 15))
		AssertEqual("true|a.toml", _LayMgrWeb_Json(Log[1]["payload"]["ok"]) . "|" . Log[1]["payload"]["filename"])
		AssertEqual("x", FileRead(Dir . "layout_sources\a.toml", "UTF-8-RAW"))
		AssertEqual("1|sourceData ", SubStr(Handle("source_open"), 1, 13))
		Opened := Log[1]["payload"]
		AssertEqual("a.toml|x|v", Opened["filename"] . "|" . Opened["text"] . "|" . Opened["strings"]["k"])
	} finally _ConfigDir := SavedDir
}
Test("layout manager editor: a pending refresh answers each change as busy and leaves the sources available",
	_LMI_EditorWhilePending)

_LMI_EditorStrings() {
	global _I18nCache, _I18nCacheEn
	_I18nEnsureLoaded()
	Saved := [_I18nCache, _I18nCacheEn]
	try {
		_I18nCache := Map("only.active", "A", "both", "active", "empty", "")
		_I18nCacheEn := Map("both", "english", "only.english", "E", "empty", "fallback")
		AssertEqual('{"both":"active","empty":"fallback","only.active":"A","only.english":"E"}',
			_LayMgrWeb_Json(LayoutManager_EditorStrings()))
	} finally _I18nCache := Saved[1], _I18nCacheEn := Saved[2]
}
Test("layout manager editor: it receives every string, the active language first, then English", _LMI_EditorStrings)

_LMI_NavigationLayer() {
	global _ConfigDir
	Dir := _LMH_TempDir(), SavedDir := _ConfigDir
	try {
		_ConfigDir := Dir
		ResetStubRecorders()
		Refused := _LayMgrWeb_ApplyNav("[broken")
		AssertFalse(Refused["saved"])
		AssertTrue(Refused["errors"].Length > 0)
		AssertEqual(0, _Stub_SentText.Length, "a refused layer reloads nothing")
		Text := _NLS_FixtureText()
		Saved := _LayMgrWeb_ApplyNav(Text)
		AssertTrue(Saved["saved"] && Saved["applied"])
		AssertEqual(1, InStr(Saved["path"], Dir), "the layer is the configuration folder's")
		AssertEqual(Text, FileRead(Saved["path"], "UTF-8-RAW"))
		AssertEqual(1, _Stub_SentText.Length)
		AssertEqual("reload_preserving_suspend", _Stub_SentText[1].kind, "the reload that applies it keeps a pause")
	} finally {
		_ConfigDir := SavedDir
		ResetStubRecorders()
		DirDelete(Dir, true)
	}
}
Test("layout manager editor: an applied navigation layer is stored, then reloads keeping the pause", _LMI_NavigationLayer)

; The page closes while its « Install for all users » is still being checked.
_LMI_ClosedInstall() {
	_LMI_WithPage(_LMI_ClosedInstallCase)
}
_LMI_ClosedInstallCase(Dir, Log, Deps) {
	Capable := LayoutManager_Capabilities()["install_system"]["ids"][1], Installed := []
	Deps["system_source"] := (Id) => _LWB_Raise("unreadable")
	Deps["install_system"] := (Native) => Installed.Push(Native)
	Closes(*) {
		global _LayMgrWeb_SessionEpoch
		_LayMgrWeb_SessionEpoch += 1
		return true
	}
	_LMDB_Watching(Map("LayoutManager_CapabilityCovers", Closes), (Watched) =>
		AssertFalse(LayoutManager_HandleMessage(Map("action", "install_system", "id", Capable), Deps)))
	AssertEqual(0, Installed.Length, "nothing is installed for a page that is gone")
	AssertEqual(0, Log.Length, "and no answer is sent to the next page")
}
Test("layout manager messages: a page closed during the check installs nothing", _LMI_ClosedInstall)
