; unit/layouts/layout_manager/test_layout_manager_pages_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager Page Message Tests (Windows)
; DESCRIPTION:
; Which page session a result belongs to, what each page message needs, what the
; editor's reads answer, and which window each entry opens. The helpers are those
; of test_layout_manager_behaviour.ahk; no window is created.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Page's messages =======
; ==================================
; ==================================

_LWB_Sessions() {
	_LWB_WithPage(_LWB_SessionsCase)
}
_LWB_SessionsCase(Dir, Log, Deps) {
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_ReadyEpoch, _LayMgrWeb_Result, _LayMgrWeb_PresentationDeps
	_LayMgrWeb_SessionEpoch := 500, _LayMgrWeb_ReadyEpoch := 0
	Calls := []
	AssertTrue(_LayMgrWeb_SessionCall(500, (Args*) => Calls.Push(Args.Length), "a", "b"))
	AssertFalse(_LayMgrWeb_SessionCall(499, (Args*) => Calls.Push(Args.Length), "a"), "a closed page's call")
	AssertEqual("2", _LCC_Join(Calls), "another callback receives its own arguments")
	; A ready that failed is not counted: the page's second signal still initialises it.
	Failing := Deps.Clone()
	Failing["push"] := (*) => _LWB_Raise("page gone")
	AssertEqual("page gone", _LWB_Raised(() => _LayMgrWeb_SessionCall(500, LayoutManager_HandleMessage,
		Map("action", "ready"), Failing)).Message)
	AssertEqual(0, _LayMgrWeb_ReadyEpoch)
	AssertTrue(_LayMgrWeb_SessionCall(500, LayoutManager_HandleMessage, Map("action", "ready"), Deps))
	AssertEqual(500, _LayMgrWeb_ReadyEpoch)
	; A message of another session is refused before it reaches anything.
	Log.Length := 0
	AssertFalse(LayoutManager_HandleMessage(Map("action", "refresh"), Deps, 499))
	AssertEqual(0, Log.Length)
	; A result belongs to the page that asked for it.
	Deps["session_epoch"] := 499
	AssertFalse(_LayMgrWeb_PublishResult(Deps, Map("id", "late")))
	AssertEqual(0, _LayMgrWeb_Result)
	AssertFalse(_LayMgrWeb_PushState(Deps))
	AssertFalse(_LayMgrWeb_PushPayload(Deps, "updateState", Map()))
	AssertEqual(0, Log.Length, "a closed page receives nothing")
	Deps["session_epoch"] := 500
	AssertTrue(_LayMgrWeb_PublishResult(Deps, Map("id", "now")))
	AssertEqual("now", _LayMgrWeb_Result["id"])
	AssertTrue(_LayMgrWeb_PushState(Deps))
	AssertEqual(1, Log.Length)
}
Test("layout manager behaviour: a call, a result and a push belong to one page session", _LWB_Sessions)

_LWB_Operations() {
	_LWB_WithPage(_LWB_OperationsCase)
}
_LWB_OperationsCase(Dir, Log, Deps) {
	global _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh
	AssertFalse(_LayMgrWeb_OnDone(Deps, "ergol", "install", false, "download_failed", "HTTP 404"))
	AssertEqual("ergol|install|0|download_failed|HTTP 404", _LayMgrWeb_Result["id"] . "|" . _LayMgrWeb_Result["action"] . "|"
		. _LayMgrWeb_Result["ok"] . "|" . _LayMgrWeb_Result["code"] . "|" . _LayMgrWeb_Result["detail"])
	AssertEqual(1, Log.Length, "the page is refreshed once")
	AssertTrue(_LayMgrWeb_OnDone(Deps, "ergol", "install", true), "without a runtime to refresh the install is final")
	AssertEqual(1, _LayMgrWeb_Result["ok"])
	; The runtime's refusal, by a throw or a refused start, fails the operation once.
	for After in [(*) => _LWB_Raise("locked"), (*) => false, (*) => "started"] {
		Deps["after"] := After
		AssertFalse(_LayMgrWeb_OnDone(Deps, "ergol", "update", true))
		AssertEqual("update|0|other", _LayMgrWeb_Result["action"] . "|" . _LayMgrWeb_Result["ok"] . "|" . _LayMgrWeb_Result["code"])
		AssertEqual(0, _LayMgrWeb_RuntimeRefresh, "nothing is left pending")
	}
	Deps["after"] := (Id, Action, Finish) => (Finish.Call(true), true)
	AssertTrue(_LayMgrWeb_OnDone(Deps, "ergol", "update", true))
	AssertEqual(1, _LayMgrWeb_Result["ok"])
	AssertFalse(_LayMgrWeb_Result.Has("code"))
}
Test("layout manager behaviour: an operation succeeds only once its runtime refresh does", _LWB_Operations)

_LWB_RefusedMessages() {
	_LWB_WithPage(_LWB_RefusedMessagesCase)
}
_LWB_RefusedMessagesCase(Dir, Log, Deps) {
	Message(Action, Fields*) => LayoutManager_HandleMessage(Map("action", Action, Fields*), Deps)
	AssertFalse(Message("add_source", "id", "ergol"), "Windows does not offer it")
	AssertFalse(Message("open_homepage", "id", "absent_layout"))
	AssertFalse(Message("update", "id", "absent_layout"))
	AssertFalse(LayoutManager_HandleMessage(Map("action", 5), Deps))
	AssertEqual(0, Log.Length)
	; A layout installed from elsewhere keeps its own homepage, opened over https alone.
	for Homepage, Opened in Map("https://site.test/x", true, "http://site.test", false, "https://a b", false, "xhttps://a", false) {
		LayoutCatalogue_WriteInstalled(Dir, Map("mine", Map("id", "mine", "name", "Mine", "version", "1.0.0",
			"sha256", _LSB_Repeat("a", 64), "homepage", Homepage)))
		Log.Length := 0
		AssertEqual(Opened ? 1 : 0, Message("open_homepage", "id", "mine") ? 1 : 0, Homepage)
		AssertEqual(Opened ? "open " . Homepage : "", _LCC_Join(_LMH_Calls(Log)))
	}
	AssertTrue(Message("select", "id", "mine"), "an installed layout is selected by its record")
	AssertEqual("select mine", _LMH_Calls(Log)[_LMH_Calls(Log).Length])
}
Test("layout manager behaviour: a page action outside what Windows offers reaches nothing", _LWB_RefusedMessages)

_LWB_NativeRemoval() {
	_LWB_WithPage(_LWB_NativeRemovalCase)
}
_LWB_NativeRemovalCase(Dir, Log, Deps) {
	global _LayMgrWeb_Result
	State := _KBR_Machine()
	_LRB_Own(State, "kbdabc", "a004040c", "Mine")
	Deps["registry"] := State.Ports
	Deps["confirm"] := (Text) => true
	Deps["uninstall_native"] := (Dll) => (Log.Push(Map("call", "native " . Dll)), Map("code", "elevation_refused", "detail", "cancelled"))
	Remove(Dll) => LayoutManager_HandleMessage(Map("action", "uninstall", "dll", Dll), Deps)
	AssertTrue(Remove("kbdabc"))
	AssertEqual("native kbdabc", _LCC_Join(_LMH_Calls(Log)))
	AssertEqual("native:kbdabc|0|Mine|elevation_refused|cancelled", _LayMgrWeb_Result["id"] . "|" . _LayMgrWeb_Result["ok"] . "|"
		. _LayMgrWeb_Result["name"] . "|" . _LayMgrWeb_Result["code"] . "|" . _LayMgrWeb_Result["detail"])
	Log.Length := 0
	AssertFalse(Remove(5))
	AssertFalse(Remove("KBDABC"), "the page names the DLL as it was listed")
	AssertEqual(0, Log.Length)
}
Test("layout manager behaviour: a refused removal of a DLL is reported under its title", _LWB_NativeRemoval)

_LWB_EditorFiles() {
	_LWB_WithPage(_LWB_EditorFilesCase)
}
_LWB_EditorFilesCase(Dir, Log, Deps) {
	Deps["config_dir"] := Dir
	Handle(Action, Fields*) => LayoutManager_HandleEditorAction(Action, Map("action", Action, Fields*), Deps)
	for Fields in [["filename", "a.toml"], ["text", "x"], ["filename", 5, "text", "x"]]
		AssertFalse(Handle("source_save", Fields*))
	for Fields in [["filename", "a.zip"], ["data", "QQ=="], ["filename", "a.zip", "data", 5]]
		AssertFalse(Handle("source_export", Fields*))
	AssertFalse(Handle("nav_save", "text", 5))
	AssertFalse(Handle("unheard_of"))
	AssertEqual(0, Log.Length, "a malformed message has no answer")
	Deps["apply_nav"] := (Text) => Map("saved", 1, "errors", ["line 3"])
	AssertTrue(Handle("nav_save", "text", "x"))
	AssertEqual('{"applied":false,"errors":["line 3"],"saved":true}', _LayMgrWeb_Json(_LCH_Pushed(Log, "navResult")))
	; The compiled form the page sends is stored with its source.
	AssertTrue(Handle("source_save", "filename", "a.toml", "text", "x", "compiled", Map("refused", 1)))
	AssertTrue(FileExist(Dir . "layout_sources\a.compiled.json") != "")
}
Test("layout manager behaviour: the editor's file messages need every field they use", _LWB_EditorFiles)





; =====================================
; =====================================
; ======= 2/ The editor's reads =======
; =====================================
; =====================================

_LWB_CorpusRequest() {
	Settings := LayoutEditorWindow_CorpusTextSettings()
	AssertEqual(16777216, Settings["max_bytes"])
	AssertEqual("studio_corpus", Settings["cache_folder"])
	AssertEqual("corpus_text_unavailable", Settings["failure"])
	Sha := _LSB_Repeat("a", 64)
	Check(Overrides*) {
		Payload := Map("path", "corpus/fr/a-b_c.1.tsv", "sha256", Sha, "bytes", 16777216, Overrides*)
		return LayoutEditorWindow_CheckCorpusText(Settings, Payload)
	}
	Text := Check()
	AssertEqual("corpus/fr/a-b_c.1.tsv|" . Sha . "|16777216|tsv|0", Text["path"] . "|" . Text["sha256"] . "|" . Text["bytes"] . "|"
		. Text["ext"] . "|" . Text["refresh"])
	AssertEqual(1, Check("refresh", 1)["refresh"])
	AssertEqual(1, Check("bytes", 1)["bytes"], "one byte is a text")
	for Path in ["xcorpus/a.txt", "corpus/a.txt.exe", "corpus/a", "corpus/a b.txt", "corpus/a/../b.txt", "corpus//b.txt", 5]
		AssertEqual("the path does not name a corpus text", Check("path", Path), String(Path))
	for Digest in [SubStr(Sha, 2), Sha . "a", StrUpper(Sha), 5]
		AssertEqual("the SHA-256 is not 64 lower case hex digits", Check("sha256", Digest))
	for Size in [0, 16777217, 1.5, "9"]
		AssertEqual("the size is not a whole number within the corpus text bound", Check("bytes", Size))
	for Refresh in [2, -1, "1"]
		AssertEqual("refresh is not a boolean", Check("refresh", Refresh))
}
Test("layout editor window behaviour: a corpus text request is refused by the field it breaks", _LWB_CorpusRequest)

; Two readers of one text share its download, and a failure frees the text for a retry.
_LWB_CorpusShared() {
	Dir := _LMH_TempDir()
	try {
		Settled := []
		Ports := Map("cache_dir", () => Dir, "url", (Folder, Path) => "https://site.test/" . Path,
			"request", (Url, Partial, Headers, TimeoutMs, MaxBytes, Transport, OnSettled) => Settled.Push([OnSettled, TimeoutMs]))
		Text := Map("path", "corpus/a.txt", "sha256", _LSB_Repeat("b", 64), "bytes", 9, "ext", "txt", "refresh", false)
		Answers := []
		Read() => LayoutEditorWindow_ReadCorpusText(LayoutEditorWindow_CorpusTextSettings(), Text,
			(Ok, Data, Detail := "") => Answers.Push(Ok . "|" . Data . "|" . Detail), Ports)
		Read(), Read()
		AssertEqual(1, Settled.Length, "one download for both")
		AssertEqual(30000, Settled[1][2], "the registry's own timeout, in milliseconds")
		AssertEqual(0, Answers.Length)
		Settled[1][1].Call(404, "", "", 0)
		AssertEqual(2, Answers.Length, "both are answered")
		AssertEqual("0|corpus_text_unavailable|HTTP 404 (https://site.test/corpus/a.txt)", Answers[1])
		AssertEqual(Answers[1], Answers[2])
		Read()
		AssertEqual(2, Settled.Length, "a later read downloads again")
		Settled[2][1].Call(0, "", "no route", 0)
		AssertEqual("0|corpus_text_unavailable|no route (https://site.test/corpus/a.txt)", Answers[3])
	} finally DirDelete(Dir, true)
}
Test("layout editor window behaviour: readers of one corpus text share its download and its failure", _LWB_CorpusShared)

_LWB_ExportOutcomes() {
	Dir := _LMH_TempDir()
	Vendor := RTrim(Dir, "\")
	try {
		AssertContains(LayoutEditorWindow_LuaExportHost(Vendor), "is absent")
		Identity := Dir . "ergopti_lua_export.json"
		for Text, Reason in Map("{broken", "the export step host identity is not JSON: ", "[1]", "names no executable digest",
				'{"exe_sha256":"abc"}', "names no executable digest",
				'{"exe_sha256":"' . _LSB_Repeat("a", 64) . '"}', "executable is missing") {
			_LCB_Write(Identity, Text)
			AssertContains(LayoutEditorWindow_LuaExportHost(Vendor), Reason)
		}
		FileDelete(Identity)
		_KLRSource_LuaExportVendor(Vendor)
		AssertEqual(Vendor . "\ergopti_lua_export.exe", LayoutEditorWindow_LuaExportHost(Vendor)["exe"])
		Log := Map()
		Deps := _KLRSource_LuaExportDeps(Vendor, Log)
		Run(Fields*) => LayoutEditorWindow_LuaExport(Map("request", 1, "step", "xkb", "input", "{}", Fields*), Deps)
		for Bad in [["request", 0], ["request", "1"], ["step", 5], ["input", 5]]
			AssertFalse(Run(Bad*))
		AssertEqual(0, Log["inputs"].Count, "a malformed step stages nothing")
		; A host that ended without its refusal line is told by its exit code.
		AssertTrue(Run())
		Log["spawned"]["done"].Call(5, "crash", "")
		AssertEqual('luaExportResult {"code":"target_export_refused","detail":"the export step host exited 5","ok":false,"request":1}',
			Log["pushed"][1])
		Deps["write_input"] := (Text) => _LWB_Raise("disk full")
		Run()
		AssertEqual('luaExportResult {"code":"target_export_refused","detail":"the step`'s input cannot be staged","ok":false,"request":1}',
			Log["pushed"][2])
	} finally DirDelete(Dir, true)
	Bounds := LayoutEditorWindow_ExportSettings()
	AssertEqual("30000|target_export_refused", Bounds["timeout_ms"] . "|" . Bounds["failure"])
}
Test("layout editor window behaviour: an export step is refused, staged or ended with one exact answer", _LWB_ExportOutcomes)

_LWB_StagedInput() {
	Dir := _LMH_TempDir()
	try {
		_LCB_Write(Dir . "step\input.json", "{}")
		_LCB_Write(Dir . "shared\input.json", "{}")
		_LCB_Write(Dir . "shared\other.json", "{}")
		_LayEdWin_RemoveExportInput(Dir . "step\input.json")
		AssertFalse(DirExist(Dir . "step"), "the step's private folder goes with its input")
		_LayEdWin_RemoveExportInput(Dir . "shared\input.json")
		AssertFalse(FileExist(Dir . "shared\input.json"))
		AssertTrue(FileExist(Dir . "shared\other.json") != "", "a folder holding something else is left alone")
	} finally DirDelete(Dir, true)
}
Test("layout editor window behaviour: a staged export input is removed with its own folder only", _LWB_StagedInput)

_LWB_HotstringSections() {
	Pushed := [], Asked := []
	Deps := Map("push", (Name, Payload) => (Pushed.Push(_LayMgrWeb_Json(Payload)), true),
		"read_hotstrings", (Sections) => (Asked.Push(Sections.Length), Map()))
	Ask(Sections) => LayoutEditorWindow_StudioHotstrings(Map("request", 1, "sections", Sections), Deps)
	Most := _LayEdWin_StudioMaxSections()
	Many := []
	loop Most
		Many.Push("a.b")
	AssertTrue(Ask(Many))
	AssertEqual(Most, Asked[1], "the most a read may name")
	Many.Push("a.b")
	for Bad in [Many, ["a"], ["a.b.c"], ["A.b"], ["a.b", 5], "a.b"] {
		Ask(Bad)
		AssertEqual('{"code":"hotstrings_request_invalid","detail":"the section ids are invalid","ok":false,"request":1}',
			Pushed[Pushed.Length])
	}
	AssertEqual(1, Asked.Length)
	Ask([])
	AssertEqual(0, Asked[2], "no section is still a read of the personal hotstrings")
	Raised := _LWB_Raised(() => _LayEdWin_StudioEntry("a", "b", true, true, true, true, true, "high"))
	AssertEqual("a personal hotstring has no numeric priority", Raised.Message)
	AssertEqual('{"auto_expand":false,"final_result":true,"is_case_sensitive":false,"is_case_sensitive_strict":true,'
		. '"is_word":true,"output":"o","priority":7,"trigger":"t"}',
		_LayMgrWeb_Json(_LayEdWin_StudioEntry("t", "o", true, false, false, true, true, 7)))
}
Test("layout editor window behaviour: a hotstrings read names at most its bound of catalogue sections", _LWB_HotstringSections)





; ==============================
; ==============================
; ======= 3/ The windows =======
; ==============================
; ==============================

_LWB_EditorOpens() {
	global _LayEdWin_TabWanted, _LayEdWin_NavWanted
	SavedTab := _LayEdWin_TabWanted, SavedNav := _LayEdWin_NavWanted
	try {
		_LayEdWin_TabWanted := "", _LayEdWin_NavWanted := false
		Results := []
		Opened := _LWB_WithOpener("", () => Results.Push(LayoutEditorWindow_Open(), LayoutEditorWindow_OpenOnEdit(),
			TypingTrainer_Open()))
		AssertEqual("0|0|0", _LCC_Join(Results), "a refused window is not shown")
		AssertEqual("layout_editor_window|layout_editor_window|ergotype", Opened[1][1] . "|" . Opened[2][1] . "|" . Opened[3][1])
		AssertEqual(t("layout_editor.title"), Opened[1][2]["Title"])
		AssertEqual(t("typing_trainer.title"), Opened[3][2]["Title"])
		for Call in Opened
			AssertTrue(Call[2]["RunsWhilePaused"], "a pause stops typing, not configuration")
		; The tab asked for waits for the page's ready, then is sent once.
		Loading := _LWB_Host(false), Host := _LWB_Host()
		_LWB_WithOpener(Loading, () => AssertEqual(1, LayoutEditorWindow_OpenOnEdit()))
		AssertEqual(0, Loading.Scripts.Length)
		AssertEqual("edit", _LayEdWin_TabWanted)
		_LWB_WithOpener(Host, () => AssertEqual(1, LayoutEditorWindow_OpenOnEdit()))
		AssertEqual('if(window.studioTab)window.studioTab("edit")', Host.Scripts[1])
		_LayEdWin_PushTab(Host)
		AssertEqual(1, Host.Scripts.Length)
		_LWB_WithOpener(Host, () => AssertEqual(1, LayoutEditorWindow_Open()))
		AssertEqual(1, Host.Scripts.Length, "the plain opener asks for no tab")
		_LWB_WithOpener(Host, () => AssertEqual(1, LayoutEditorWindow_OpenOnNav()))
		AssertEqual(2, Host.Scripts.Length)
		AssertEqual("if(window.studioNav)window.studioNav(", SubStr(Host.Scripts[2], 1, 37))
		_LayEdWin_PushNav(Host)
		AssertEqual(2, Host.Scripts.Length, "the navigation layer is sent once")
		_LWB_WithOpener("", () => AssertEqual(0, LayoutEditorWindow_OpenOnNav()))
	} finally _LayEdWin_TabWanted := SavedTab, _LayEdWin_NavWanted := SavedNav
}
Test("layout editor window behaviour: each entry opens its window and its page shows what was asked once", _LWB_EditorOpens)

_LWB_HostPorts() {
	Host := _LWB_Host()
	_LayEdWin_OnMessage(Host, Map("action", "ready"))
	AssertEqual(0, Host.Scripts.Length, "the ready is answered by its own callback")
	_LayEdWin_OnMessage(Host, Map("action", "close"))
	AssertEqual(1, Host.Closed)
	AssertTrue(_LayEdWin_PushRaw(Host, "keystatsNgrams", '{"a":1}'))
	AssertEqual('if(window.keystatsNgrams)window.keystatsNgrams({"a":1})', Host.Scripts[1])
	; The trainer's window answers its own host, and closes nothing for the page.
	Trainer := _LWB_Host()
	_TypingTrainer_OnMessage(Trainer, Map("action", "close"))
	AssertEqual(0, Trainer.Closed)
	_TypingTrainer_OnMessage(Trainer, Map("action", "studio_corpus", "request", 3, "id", "not-an-id"))
	AssertEqual(1, Trainer.Scripts.Length)
	AssertContains(Trainer.Scripts[1], 'if(window.studioCorpus)window.studioCorpus({"code":"studio_corpus_unavailable"')
	Ports := _TypingTrainer_Deps(Trainer)
	AssertEqual(_SharedDir, Ports["shared_dir"])
	Answers := []
	Ports["run_script"].Call("tables", (Ok, Value) => Answers.Push(Ok . Value))
	AssertEqual("result tables", Trainer.Scripts[2])
	AssertEqual("1true", _LCC_Join(Answers))
	AssertTrue(_TypingTrainer_Push(Trainer, "initData", Map()))
	AssertEqual("if(window.initData)window.initData({})", Trainer.Scripts[3])
}
Test("layout editor window behaviour: each window's ports reach its own page only", _LWB_HostPorts)
