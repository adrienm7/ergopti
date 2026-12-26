; tests/unit/layouts/engine/registry/test_layout_editor_window_behaviour.ahk

; ==============================================================================
; MODULE: Layout Editor Window Behaviour Tests (Windows)
; DESCRIPTION:
; What the layout editor window answers its page: the allowlist, the initData
; flags, the refused and failed Studio reads and the keystats projection cache.
; Pages are recorded and globals are restored. The helpers of section 1 serve
; test_layout_editor_reads_behaviour.ahk too.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The page's ports: every push is kept as « name json ».
_LEW_Deps(Pushed, Extra*) {
	Deps := Map("push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	Index := 1
	while Index < Extra.Length {
		Deps[Extra[Index]] := Extra[Index + 1]
		Index += 2
	}
	return Deps
}

; Studio store ports over a Map of files; a Map value of false cannot be read.
_LEW_Ports(Files, WriteOk := true) {
	return Map("exists", (Path) => Files.Has(Path),
		"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false,
		"write", (Path, Text) => WriteOk ? (Files[Path] := Text, true) : _LWB_Raise("disk full"))
}

; Runs Fn while _SharedDir names another folder.
_LEW_WithShared(Dir, Fn) {
	global _SharedDir
	Saved := _SharedDir
	_SharedDir := Dir
	try Fn.Call()
	finally _SharedDir := Saved
}

; The message of the error Fn raises, or "" when it raises none.
_LEW_Error(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err.Message
	return ""
}

; The warnings and errors logged while Fn runs.
_LEW_Logged(Fn) {
	global _LOGGER_REPEAT_ENABLED
	Captured := []
	; A repeated warning is folded by the logger: each call must show its own.
	Previous := _LOGGER_REPEAT_ENABLED
	_LOGGER_REPEAT_ENABLED := false
	LoggerSetTestSink((Line) => Captured.Push(Line))
	try Fn.Call()
	finally {
		LoggerClearTestSink()
		_LOGGER_REPEAT_ENABLED := Previous
	}
	Out := ""
	for Line in Captured
		Out .= Line . "`n"
	return Out
}





; ==========================================
; ==========================================
; ======= 2/ Messages and their page =======
; ==========================================
; ==========================================

_LEW_Strings() {
	global _SharedDir
	Keys := JsonParse(FileRead(_SharedDir . "\ui\layout_editor_window\strings.json", "UTF-8"))["keys"]
	Strings := LayoutEditorWindow_Strings()
	Assert(Keys.Length > 0, "the page declares strings")
	for Key in Keys
		AssertEqual(t(Key), Strings.Get(Key, ""), Key)
	Dir := _LMH_TempDir()
	try _LEW_WithShared(RTrim(Dir, "\"), () => AssertContains(_LEW_Error(LayoutEditorWindow_Strings),
		"Cannot read " . RTrim(Dir, "\") . "\ui\layout_editor_window\strings.json"))
	finally DirDelete(Dir, true)
}
Test("layout editor window: the page's own strings are translated, a missing list is an error", _LEW_Strings)

_LEW_Refused() {
	Pushed := []
	Deps := _LEW_Deps(Pushed, "open_url", (Url) => (Pushed.Push("opened " . Url), false))
	for Payload in ["ready", Map(), Map("action", 1), Map("action", "install"), Map("action", "Nope")]
		AssertFalse(LayoutEditorWindow_HandleMessage(Payload, Deps))
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", 5), Deps))
	AssertEqual(0, Pushed.Length, "nothing refused reaches the page or the browser")
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", "https://a.test/?q=1"), Deps),
		"the browser's own refusal is passed on")
	AssertEqual("opened https://a.test/?q=1", Pushed[1])
}
Test("layout editor window: a message outside the allowlist does nothing, a link answers as the browser did", _LEW_Refused)

_LEW_InitFlags() {
	_LWB_WithPage(_LEW_InitFlagsCase)
}
_LEW_InitFlagsCase(Dir, Log, Deps) {
	Deps["config_dir"] := Dir
	Deps["editor_strings"] := () => Map()
	Deps["vendor_dir"] := RTrim(Dir, "\")
	Init() {
		Log.Length := 0
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "ready"), Deps))
		return _LCH_Pushed(Log, "initData")
	}
	Data := Init()
	Flags := Map("source_editor", 1, "source_pick", 0, "nav_apply", 1, "emulate", 1, "source_export", 1,
		"keystats", 1, "studio_store", 1, "studio_workspace", 1, "lua_export", 0, "setup_stub", 1,
		"studio_hotstrings", 1, "studio_corpus_text", 1, "source_saved", 1)
	for Name, Value in Flags
		AssertEqual(Value ? "true" : "false", _LayMgrWeb_Json(Data[Name]), Name)
	AssertEqual(Flags.Count + 2, Data.Count, "the flags, the strings and the state")
	AssertEqual(LayoutEditorWindow_Strings().Count, Data["strings"].Count)
	AssertTrue(Data["state"] is Map)
	AssertTrue(_LCH_Pushed(Log, "sourceData") is Map, "the last source follows")
	_KLRSource_LuaExportVendor(Deps["vendor_dir"])
	AssertEqual("true", _LayMgrWeb_Json(Init()["lua_export"]), "a matching export host is offered")
}
Test("layout editor window: initData states exactly what this host can do", _LEW_InitFlags)





; =================================
; =================================
; ======= 3/ Studio answers =======
; =================================
; =================================

_LEW_LayoutStore() {
	Files := Map()
	Pushed := []
	Deps := _LEW_Deps(Pushed, "config_dir", "C:\cfg\", "studio_ports", _LEW_Ports(Files))
	Send(Action, Fields*) => LayoutEditorWindow_HandleMessage(Map("action", Action, Fields*), Deps)
	for Request in [0, -1, "1", 1.5] {
		AssertFalse(Send("studio_layouts", "request", Request), String(Request))
		AssertFalse(Send("studio_layout_remove", "request", Request, "id", "user_a"), String(Request))
	}
	AssertEqual(0, Pushed.Length)
	AssertTrue(Send("studio_layout_save", "request", 1, "id", "user_a", "text", '{"id":"user_a"}'))
	AssertEqual('studioLayoutResult {"detail":"user_a","ok":true,"request":1}', Pushed[1])
	AssertTrue(Send("studio_layout_remove", "request", 2, "id", "user_a"))
	AssertEqual('studioLayoutResult {"detail":"user_a","ok":true,"request":2}', Pushed[2])
	Send("studio_layouts", "request", 3)
	AssertEqual('studioLayouts {"layouts":[],"ok":true,"request":3}', Pushed[3], "the removed layout is gone")
	Send("studio_layout_remove", "request", 4, "id", "../x")
	AssertContains(Pushed[4], '"code":"studio_invalid_layout"')
	AssertContains(Pushed[4], '"ok":false,"request":4')
	Path := StudioStore_Path(StudioStore_SharedSettings(), "C:\cfg\")
	Files[Path] := "{broken"
	Send("studio_layouts", "request", 5)
	AssertContains(Pushed[5], 'studioLayouts {"code":"studio_unreadable","detail":')
	AssertContains(Pushed[5], '"ok":false,"request":5}')
}
Test("layout editor window: the Studio's layouts are listed, saved and removed with their refusal", _LEW_LayoutStore)

_LEW_SavedSources() {
	Folder := SourceStore_Folder(SourceStore_SharedSettings(), "C:\cfg\")
	Named := '[layout]`nname = "Mine"`n'
	Disk := Map(Folder . "mine.toml", Named, Folder . "layers.toml", Named)
	Pushed := []
	Deps := _LEW_Deps(Pushed, "config_dir", "C:\cfg\", "source_ports", _LSB_Ports(Disk))
	Send(Fields*) => LayoutEditorWindow_HandleMessage(Map("action", "source_saved", Fields*), Deps)
	for Request in [0, -1, "1", 1.5]
		AssertFalse(Send("request", Request), String(Request))
	AssertFalse(Send("request", 1, "filename", 5))
	AssertEqual(0, Pushed.Length)
	AssertTrue(Send("request", 1))
	AssertEqual('sourceSaved {"ok":true,"request":1,"sources":[{"file":"mine.toml","name":"Mine"}]}', Pushed[1])
	AssertTrue(Send("request", 2, "filename", "mine.toml"))
	AssertContains(Pushed[2], '"filename":"mine.toml","ok":true,"request":2,"text":"[layout]')
	for Name in ["gone.toml", "..\mine.toml", "layers.toml"] {
		AssertTrue(Send("request", 3, "filename", Name), Name)
		AssertContains(Pushed[Pushed.Length], 'sourceSaved {"code":"saved_layout_unreadable","detail":', Name)
		AssertContains(Pushed[Pushed.Length], '"ok":false,"request":3}', Name)
	}
}
Test("layout editor window: the sources saved by the editor are listed and opened again (saved-in-start-from)", _LEW_SavedSources)

_LEW_Documents() {
	Settings := StudioStore_SharedSettings()
	for Row in [["profile", "studioProfile", StudioStore_ProfilePath], ["workspace", "studioWorkspace", StudioStore_WorkspacePath]] {
		Kind := Row[1], Name := Row[2], Path := Row[3].Call(Settings, "C:\cfg\")
		Files := Map()
		Pushed := []
		Deps := _LEW_Deps(Pushed, "config_dir", "C:\cfg\", "studio_ports", _LEW_Ports(Files, false))
		Send(Verb, Fields*) => LayoutEditorWindow_HandleMessage(Map("action", "studio_" . Kind . "_" . Verb, Fields*), Deps)
		for Request in [0, "1", 1.5] {
			AssertFalse(Send("load", "request", Request), Kind)
			AssertFalse(Send("save", "request", Request, "text", "{}"), Kind)
		}
		AssertEqual(0, Pushed.Length)
		AssertTrue(Send("load", "request", 1))
		AssertEqual(Name . ' {"ok":true,"request":1}', Pushed[1], "nothing saved carries no " . Kind)
		AssertTrue(Send("save", "request", 2, "text", "{}"))
		AssertContains(Pushed[2], Name . 'Result {"code":"studio_write_failed","detail":')
		AssertContains(Pushed[2], '"ok":false,"request":2}')
		Files[Path] := false
		AssertTrue(Send("load", "request", 3))
		AssertContains(Pushed[3], Name . ' {"code":"studio_unreadable","detail":')
		AssertContains(Pushed[3], '"ok":false,"request":3}')
	}
}
Test("layout editor window: a profile or workspace that cannot be read or written is answered with its code", _LEW_Documents)

_LEW_SetupStub() {
	Pushed := []
	Exists := Map("value", true)
	Deps := _LEW_Deps(Pushed, "shared_dir", "C:\shared", "studio_ports", Map(
		"exists", (Path) => Exists["value"], "size", (Path) => 2, "read_bytes", (Path) => _LSS_Bytes(0x4D, 0x5A)))
	Send(Fields*) => LayoutEditorWindow_HandleMessage(Map("action", "kbd_setup_stub", Fields*), Deps)
	AssertFalse(Send())
	for Request in [0, "1", 1.5]
		AssertFalse(Send("request", Request))
	AssertEqual(0, Pushed.Length)
	AssertTrue(Send("request", 1))
	AssertEqual('kbdSetupStub {"data":"TVo=","ok":true,"request":1}', Pushed[1])
	Exists["value"] := false
	AssertTrue(Send("request", 2))
	AssertContains(Pushed[2], 'kbdSetupStub {"code":"kbd_setup_stub_unavailable","detail":')
	AssertContains(Pushed[2], 'does not exist","ok":false,"request":2}')
}
Test("layout editor window: the Windows installer is answered with its bytes or why it is missing", _LEW_SetupStub)

_LEW_RequestNumbers() {
	Pushed := []
	Deps := _LEW_Deps(Pushed)
	for Action in ["studio_corpus", "studio_corpus_text", "studio_hotstrings"]
		for Request in [0, "1", 1.5]
			AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", Action, "request", Request, "sections", []), Deps),
				Action . " " . String(Request))
	AssertEqual(0, Pushed.Length)
}
Test("layout editor window: a Studio read without a positive request number is not answered", _LEW_RequestNumbers)

_LEW_CorpusNotTrue() {
	Script := Map("C:\shared\ui\layout_analysis\_generated\corpus_fr_swann.js", "var a = 1;")
	for Outcome in [[false, "true"], [true, "false"], [true, ""]] {
		Pushed := []
		Deps := _LEW_Deps(Pushed, "shared_dir", "C:\shared", "studio_ports", _LEW_Ports(Script),
			"run_script", ((Ran, Value, Text, OnResult) => OnResult.Call(Ran, Value)).Bind(Outcome[1], Outcome[2]))
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus", "request", 1, "id", "fr_swann"), Deps))
		AssertEqual('studioCorpus {"code":"studio_corpus_unavailable","detail":"the page refused the corpus script",'
			. '"ok":false,"request":1}', Pushed[1], Outcome[1] . " " . Outcome[2])
	}
}
Test("layout editor window: corpus tables count only when the page ran them and said true", _LEW_CorpusNotTrue)





; =================================
; =================================
; ======= 4/ Keystats reads =======
; =================================
; =================================

; Ports of one keystats read; the worker's terminals are held by the test.
_LEW_KeystatsDeps(State) {
	State["pushed"] := [], State["terminals"] := [], State["written"] := [], State["snapshot_reads"] := 0
	State["stamp"] := "s1", State["saved"] := 0, State["stage"] := "{}", State["write"] := true, State["stamped"] := []
	State["request"] := true
	ReadSnapshot(Dir) {
		State["snapshot_reads"] += 1
		return State["saved"]
	}
	Write(Dir, Stamp, Json) {
		State["written"].Push(Stamp . " " . Json)
		if State["write"] == "throw"
			throw Error("disk full")
		return State["write"]
	}
	return Map(
		"metrics_dir", A_Temp,
		"stamp", (Dir) => (State["stamped"].Push(Dir), State["stamp"]),
		"request_studio", (Dir, OnTerminal) => (State["terminals"].Push(OnTerminal), State["request"]),
		"push_raw", (Name, Json) => (State["pushed"].Push(Name . " " . Json), true),
		"read_stage", (Path) => State["stage"],
		"read_snapshot", ReadSnapshot,
		"write_snapshot", Write,
		"purge_generation", () => 0)
}

_LEW_Keystats(Body) {
	global _LayEdWin_StudioCache
	Saved := _LayEdWin_StudioCache
	_LayEdWin_StudioCache := 0
	try {
		State := Map()
		Deps := _LEW_KeystatsDeps(State)
	Body.Call(State, Deps)
	} finally _LayEdWin_StudioCache := Saved
}

_LEW_KeystatsRefusals(State, Deps) {
	global _LayEdWin_StudioCache
	Unreadable := 'keystatsNgrams {"ok":false,"code":"' . KLR_StudioContract()["codes"]["unreadable"] . '"}'
	Absent := 'keystatsNgrams {"ok":false,"code":"' . KLR_StudioContract()["codes"]["absent"] . '"}'
	_LayEdWin_StudioCache := Map("stamp", "s1", "json", "{}")
	Deps["metrics_dir"] := ""
	AssertTrue(LayoutEditorWindow_ReadKeystats(Deps))
	AssertEqual(Absent, State["pushed"][1])
	AssertEqual(0, _LayEdWin_StudioCache, "an absent store drops the projection")
	Deps["metrics_dir"] := A_Temp
	State["request"] := false
	AssertFalse(LayoutEditorWindow_ReadKeystats(Deps), "a worker that did not start is not an accepted read")
	for Row in [["failed", "x.json", "{}"], ["ok", "", "{}"], ["ok", "x.json", "[1]"], ["ok", "x.json", ""],
			["ok", "x.json", false]] {
		State["pushed"].Length := 0
		State["stage"] := Row[3]
		State["terminals"][1].Call(Row[1], Row[2])
		AssertEqual(1, State["pushed"].Length)
		AssertEqual(Unreadable, State["pushed"][1], Row[1] . "|" . Row[2] . "|" . String(Row[3]))
	}
	AssertEqual(0, State["written"].Length, "an unreadable projection is not saved")
	AssertEqual(0, _LayEdWin_StudioCache)
}
Test("layout editor window: an absent store and an unreadable projection are refused and not kept",
	_LEW_Keystats.Bind(_LEW_KeystatsRefusals))

_LEW_KeystatsSaving(State, Deps) {
	global _LayEdWin_StudioCache
	Json := 'keystatsNgrams {"ok":true,"ngrams":{"n":1}}'
	AssertTrue(LayoutEditorWindow_ReadKeystats(Deps))
	AssertEqual(A_Temp, State["stamped"][1])
	State["stage"] := '{"n":1}', State["write"] := false
	Logged := _LEW_Logged(() => State["terminals"][1].Call("ok", "x.json"))
	AssertEqual(Json, State["pushed"][1], "a read that cannot be saved is still shown")
	AssertEqual('s1 {"n":1}', State["written"][1])
	AssertContains(Logged, "could not be saved in the keystats cache folder")
	_LayEdWin_StudioCache := 0, State["write"] := "throw"
	LayoutEditorWindow_ReadKeystats(Deps)
	Logged := _LEW_Logged(() => State["terminals"][2].Call("ok", "x.json"))
	AssertContains(Logged, "could not be saved: disk full")
	AssertEqual(Json, State["pushed"][2])
}
Test("layout editor window: a Studio read that cannot be saved is shown and logged",
	_LEW_Keystats.Bind(_LEW_KeystatsSaving))

_LEW_KeystatsUnstamped(State, Deps) {
	global _LayEdWin_StudioCache
	State["stamp"] := "", State["stage"] := '{"n":2}'
	State["saved"] := Map("stamp", "", "json", '{"n":1}')
	AssertTrue(LayoutEditorWindow_ReadKeystats(Deps))
	AssertEqual(1, State["terminals"].Length, "a store without a stamp is never taken as unchanged")
	State["terminals"][1].Call("ok", "x.json")
	AssertEqual('keystatsNgrams {"ok":true,"ngrams":{"n":2}}', State["pushed"][2])
	AssertEqual(0, State["written"].Length, "an unstamped read is not saved")
	AssertEqual(0, _LayEdWin_StudioCache, "nor kept")
	_LayEdWin_StudioCache := Map("stamp", "", "json", '{"n":9}')
	LayoutEditorWindow_ReadKeystats(Deps)
	AssertEqual(2, State["terminals"].Length, "an empty stamp matches no projection")
}
Test("layout editor window: a keystats store without a stamp is read again every time",
	_LEW_Keystats.Bind(_LEW_KeystatsUnstamped))

_LEW_KeystatsSaved(State, Deps) {
	State["saved"] := Map("stamp", "s1", "json", '{"n":1}')
	AssertTrue(LayoutEditorWindow_ReadKeystats(Deps))
	AssertTrue(LayoutEditorWindow_ReadKeystats(Deps))
	AssertEqual(1, State["snapshot_reads"], "the saved read is kept in memory after the first answer")
	AssertEqual(2, State["pushed"].Length)
	AssertEqual(0, State["terminals"].Length)
}
Test("layout editor window: a current saved Studio read is kept for the next window",
	_LEW_Keystats.Bind(_LEW_KeystatsSaved))
