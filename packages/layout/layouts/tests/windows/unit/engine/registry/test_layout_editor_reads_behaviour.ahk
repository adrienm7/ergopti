; tests/unit/layouts/engine/registry/test_layout_editor_reads_behaviour.ahk

; ==============================================================================
; MODULE: Layout Editor Reads and Ports Behavior Tests (Windows)
; DESCRIPTION:
; What the layout editor window reads for its page and the ports of a real
; window: the hotstrings the Studio replays, the corpus text cache, the export
; step's answers and bounds. Globals are restored and files live in a temporary
; folder. Shared helpers: test_layout_editor_window_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Typed hotstrings =======
; ===================================
; ===================================

_LEW_Priority() {
	Saved := PersonalFileControls.owners.Get("personal", 0)
	try {
		for Row in [[{ Priority: 33 }, 33], [{ Priority: 0 }, 0], [{ Priority: "" }, _HSE_SourcePriority("personal")],
				[{}, _HSE_SourcePriority("personal")]] {
			PersonalFileControls.owners["personal"] := { Resolve: ((Value, Self, Section) => Value).Bind(Row[1]) }
			AssertEqual(Row[2], _LayEdWin_PersonalPriority("mail"))
		}
	} finally {
		if Saved
			PersonalFileControls.owners["personal"] := Saved
		else
			PersonalFileControls.owners.Delete("personal")
	}
}
Test("layout editor window: an entry without a priority inherits its section's, else the personal tier", _LEW_Priority)

_LEW_Terminators() {
	global HSE_Terminators, _HotstringsTerminatorRecords
	SavedDefs := HSE_Terminators, SavedOwner := _HotstringsTerminatorRecords
	Definition(Key, Enabled, Consume, Extra*) => Map("key", Key, "chars", [Key], "default_enabled", Enabled,
		"consume", Consume, Extra*)
	Defs := [Definition("a", true, false), Definition("b", false, true), Definition("star", true, true),
		Definition("sep", true, false, "type", "separator"), Map("chars", ["?"], "default_enabled", true, "consume", true)]
	Render(List) {
		Out := ""
		for Item in List
			Out .= _LayMgrWeb_Json(Item)
		return Out
	}
	try {
		HSE_Terminators := { all: (*) => Defs }
		_HotstringsTerminatorRecords := 0
		AssertEqual('{"chars":["a"],"consume":false}{"chars":["★"],"consume":true}', Render(_LayEdWin_StudioTerminators()),
			"the catalogue's defaults, without separators, keyless slots and disabled ones")
		_HotstringsTerminatorRecords := {
			Builtin: Map("a", { Enabled: false, Consume: false }, "b", { Enabled: true, Consume: false }),
			Records: [{ Char: "%", Consume: true, Enabled: true }, { Char: "&", Consume: false, Enabled: false },
				{ Char: "~", Consume: false, Enabled: true }] }
		AssertEqual('{"chars":["b"],"consume":false}{"chars":["★"],"consume":true}{"chars":["%"],"consume":true}'
			. '{"chars":["~"],"consume":false}', Render(_LayEdWin_StudioTerminators()),
			"the user's states win, then the user's own characters")
	} finally HSE_Terminators := SavedDefs, _HotstringsTerminatorRecords := SavedOwner
}
Test("layout editor window: the Studio receives the enabled end characters, built-in then the user's", _LEW_Terminators)

_LEW_Entry(Trigger, Output, Word, Auto, Sensitive, Strict, Final, Priority) {
	Flag(Value) => Value ? "true" : "false"
	return '{"auto_expand":' . Flag(Auto) . ',"final_result":' . Flag(Final) . ',"is_case_sensitive":' . Flag(Sensitive)
		. ',"is_case_sensitive_strict":' . Flag(Strict) . ',"is_word":' . Flag(Word) . ',"output":"' . Output
		. '","priority":' . Priority . ',"trigger":"' . Trigger . '"}'
}

_LEW_ReadHotstrings() {
	global Features, HSE_CascadeMaxArrows, HSE_Terminators, _HotstringsTerminatorRecords, ScriptInformation
	global _ReadPersonalTomlCache
	Saved := [Features, HSE_CascadeMaxArrows, HSE_Terminators, _HotstringsTerminatorRecords,
		ScriptInformation["PersonalTomlPath"], _ReadPersonalTomlCache, PersonalFileControls.owners]
	Dir := _LMH_TempDir()
	try {
		On := Map("enabled", true), Off := Map("enabled", false)
		Features := Map("hotstrings", Map("magic_key", Map("base", On, "off", Off),
			"personal", Map("mail", On, "muted", Off)))
		HSE_CascadeMaxArrows := 4
		HSE_Terminators := { all: (*) => [Map("key", "a", "chars", [";"], "default_enabled", true, "consume", true)] }
		_HotstringsTerminatorRecords := 0
		Q := '"'
		Entry(Trigger, Output, Extra := "") => Q . Trigger . Q . " = { output = " . Q . Output . Q
			. ", is_word = true, auto_expand = false, is_case_sensitive = true, final_result = false, "
			. "is_case_sensitive_strict = false" . Extra . " }`n"
		File := Dir . "personal_hotstrings.toml"
		FileAppend("[[mail]]`n" . Entry("gm", "gmail", ", priority = 12") . Entry("ad", "address")
			. "[[muted]]`n" . Entry("no", "never"), File, "UTF-8-RAW")
		ScriptInformation["PersonalTomlPath"] := File
		_ReadPersonalTomlCache := false
		Adopted := '[[snips]]`n"in" = { output = "inline", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = true, is_case_sensitive_strict = true, priority = 9 }`n'
			. '"sh" = "short"`n'
			. '"ac" = { output = "x", action = "open" }`n'
			. '"tp" = { output = "x", template = true }`n'
			. '"tf" = { output = "kept", is_word = true, auto_expand = true, is_case_sensitive = true, '
			. 'final_result = false, template = false }`n'
			. '[[closed]]`n"zz" = "never"`n'
		Owner := { counts: Map("snips", 1, "closed", 1), parsedContent: Adopted }
		Owner.DefineProp("Enabled", { Call: (Self, Section) => Section == "snips" })
		Owner.DefineProp("Resolve", { Call: (Self, Section) => { Priority: 71 } })
		Defaults := { counts: Map() }
		Defaults.DefineProp("Resolve", { Call: (Self, Section) => { Priority: 33 } })
		PersonalFileControls.owners := Map("ext:pack", Owner, "personal", Defaults)
		Result := LayoutEditorWindow_ReadHotstrings(["magic_key.base", "magic_key.off", "rolls.base"])
		AssertEqual("magic_key.base", _LCC_Join(Result["sections"]), "only the enabled sections")
		Expected := [_LEW_Entry("gm", "gmail", true, false, true, false, false, 12),
			_LEW_Entry("ad", "address", true, false, true, false, false, 33),
			_LEW_Entry("in", "inline", false, true, false, true, true, 9),
			_LEW_Entry("sh", "short", true, false, false, false, true, 71),
			_LEW_Entry("tf", "kept", true, true, true, false, false, 71)]
		AssertEqual(Expected.Length, Result["personal"].Length)
		for Index, Json in Expected
			AssertEqual(Json, _LayMgrWeb_Json(Result["personal"][Index]))
		AssertEqual(4, Result["cascade_max_arrows"])
		AssertEqual(1, Result["terminators"].Length)
		AssertEqual(";", Result["terminators"][1]["chars"][1])
		HSE_CascadeMaxArrows := ""
		AssertEqual("the cascade bound is not a whole number",
			_LEW_Error(() => LayoutEditorWindow_ReadHotstrings([])))
	} finally {
		Features := Saved[1], HSE_CascadeMaxArrows := Saved[2], HSE_Terminators := Saved[3]
		_HotstringsTerminatorRecords := Saved[4], ScriptInformation["PersonalTomlPath"] := Saved[5]
		_ReadPersonalTomlCache := Saved[6], PersonalFileControls.owners := Saved[7]
		DirDelete(Dir, true)
	}
}
Test("layout editor window: the Studio replays the enabled sections and every literal personal entry", _LEW_ReadHotstrings)

; A hotstring turned off in the editor stays in its file and is never registered:
; the Studio must not type a corpus with it.
_LEW_DisabledEntries() {
	global Features, HSE_CascadeMaxArrows, ScriptInformation, _ReadPersonalTomlCache
	Saved := [Features, HSE_CascadeMaxArrows, ScriptInformation["PersonalTomlPath"], _ReadPersonalTomlCache,
		PersonalFileControls.owners]
	Dir := _LMH_TempDir()
	try {
		Features := Map("hotstrings", Map("personal", Map("mail", Map("enabled", true))))
		HSE_CascadeMaxArrows := 4
		Entry(Trigger, Output, Extra := "") => '"' . Trigger . '" = { output = "' . Output . '", is_word = true, '
			. "auto_expand = false, is_case_sensitive = false, final_result = false" . Extra . " }`n"
		Entries := Entry("a", "one") . Entry("b", "two", ", enabled = false") . Entry("c", "three", ", enabled = true")
			. Entry("d", "enabled = false")
		File := Dir . "personal_hotstrings.toml"
		FileAppend("[[mail]]`n" . Entries, File, "UTF-8-RAW")
		ScriptInformation["PersonalTomlPath"] := File
		_ReadPersonalTomlCache := false
		Owner := { counts: Map("snips", 1), parsedContent: "[[snips]]`n" . Entries }
		Owner.DefineProp("Enabled", { Call: (Self, Section) => true })
		Owner.DefineProp("Resolve", { Call: (Self, Section) => { Priority: 71 } })
		PersonalFileControls.owners := Map("ext:pack", Owner)
		Typed := []
		for Row in LayoutEditorWindow_ReadHotstrings([])["personal"]
			Typed.Push(Row["trigger"] . "=" . Row["output"])
		AssertEqual("a=one|c=three|d=enabled = false|a=one|c=three|d=enabled = false", _GCVB_Join(Typed),
			"the main file, then the adopted one")
	} finally {
		Features := Saved[1], HSE_CascadeMaxArrows := Saved[2], ScriptInformation["PersonalTomlPath"] := Saved[3]
		_ReadPersonalTomlCache := Saved[4], PersonalFileControls.owners := Saved[5]
		DirDelete(Dir, true)
	}
}
Test("layout editor window: a hotstring turned off is not typed in the Studio (studio-disabled-entry-2026-12-24)", _LEW_DisabledEntries)

_LEW_MaxSections() {
	Dir := _LMH_TempDir()
	Shared := RTrim(Dir, "\")
	Path := Shared . "\hotstrings\data\studio_hotstrings.json"
	try {
		_LEW_WithShared(Shared, () => AssertContains(_LEW_Error(_LayEdWin_StudioMaxSections), "Cannot read " . Path))
		for Text in ['{"max_sections":0}', '{"max_sections":-3}', '{"max_sections":1.5}', '{"max_sections":"3"}'] {
			_LCB_Write(Path, Text)
			Raised := ""
			_LEW_WithShared(Shared, () => Raised := _LEW_Error(_LayEdWin_StudioMaxSections))
			AssertContains(Raised, "is not a positive whole number", Text)
		}
		_LCB_Write(Path, '{"max_sections":1}')
		_LEW_WithShared(Shared, () => AssertEqual(1, _LayEdWin_StudioMaxSections()))
	} finally DirDelete(Dir, true)
}
Test("layout editor window: the hotstrings read's bound must be a positive whole number", _LEW_MaxSections)





; ====================================
; ====================================
; ======= 2/ Corpus and export =======
; ====================================
; ====================================

_LEW_CorpusDownloads() {
	Dir := _LMH_TempDir()
	try {
		Settings := LayoutEditorWindow_CorpusTextSettings()
		Sha := Format("{:064}", 0)
		Folder := Dir . Settings["cache_folder"] . "\"
		File := Folder . Sha . ".tsv"
		Held := []
		Ports := Map("cache_dir", () => Dir, "url", (Base, Path) => "https://site.test/" . Path,
			"request", (Url, Partial, Headers, TimeoutMs, MaxBytes, Transport, OnSettled) =>
				Held.Push(Map("done", OnSettled, "partial", Partial, "headers", Headers)))
		Text := Map("path", "corpus/a.tsv", "sha256", Sha, "bytes", 3, "ext", "tsv", "refresh", false)
		Answers := []
		OnDone(Ok, Data, Detail := "") => Answers.Push(Ok . "|" . Data . "|" . Detail)
		Read() => LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		; A cached file of another size is not the text: it is cleared and downloaded.
		_LCB_Write(File, "stale!")
		_LCB_Write(File . ".download", "half")
		Read(), Read()
		AssertEqual(1, Held.Length)
		AssertFalse(FileExist(File), "the previous copy is cleared first")
		AssertFalse(FileExist(File . ".download"))
		AssertEqual(Identifiers.App.NAME . "-Layouts/1.0", Held[1]["headers"]["User-Agent"])
		_LCB_Write(File . ".download", "abc")
		Owner := { Path: File . ".download" }
		Owner.DefineProp("Publish", { Call: (Self, To) => (FileMove(Self.Path, To, 1), true) })
		Held[1]["done"].Call(200, "", "", Owner)
		AssertEqual(2, Answers.Length, "both readers receive the text")
		AssertEqual("1|YWJj|", Answers[1])
		AssertEqual(Answers[1], Answers[2])
		; A rename that fails, or a file that changed under it, is no text.
		Text["refresh"] := true
		for Row in [[false, "abc", "cannot rename the download into " . File],
				[true, "abcd", File . " changed after its download"]] {
			Read()
			_LCB_Write(File . ".download", "abc")
			Owner := { Path: File . ".download" }
			Owner.DefineProp("Publish", { Call: ((Ok, Content, Self, To) => (_LCB_Write(To, Content), Ok)).Bind(Row[1], Row[2]) })
			Held[Held.Length]["done"].Call(200, "", "", Owner)
			AssertEqual("0|corpus_text_unavailable|" . Row[3], Answers[Answers.Length])
		}
		; A cache folder that cannot be made answers without asking the network.
		_LCB_Write(Dir . "blocked", "a file")
		Ports["cache_dir"] := () => Dir . "blocked\"
		Count := Held.Length
		Before := Answers.Length
		Read()
		AssertEqual(Count, Held.Length)
		AssertEqual(Before + 1, Answers.Length)
		AssertEqual("0|corpus_text_unavailable|", SubStr(Answers[Answers.Length], 1, 26))
	} finally DirDelete(Dir, true)
}
Test("layout editor window: a corpus text is answered only once its file is complete in the cache", _LEW_CorpusDownloads)

_LEW_CorpusPorts() {
	Asked := []
	Pushed := []
	Dir := _LMH_TempDir()
	try {
		Ports := Map("cache_dir", () => Dir, "url", (Base, Path) => "https://site.test/" . Base . "|" . Path,
			"request", (Url, Partial, Headers, TimeoutMs, MaxBytes, Transport, OnSettled) =>
				(Asked.Push(Url), OnSettled.Call(500, "", "", 0)))
		Deps := _LEW_Deps(Pushed, "corpus_ports", Ports)
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus_text", "request", 8,
			"path", "corpus/a.txt", "sha256", Format("{:064}", 0), "bytes", 1), Deps))
		AssertEqual("https://site.test/" . LayoutEditorWindow_CorpusTextSettings()["folder"] . "|corpus/a.txt", Asked[1])
		AssertContains(Pushed[1], 'studioCorpusText {"code":"corpus_text_unavailable","detail":"HTTP 500 (')
		AssertContains(Pushed[1], '"ok":false,"request":8}')
	} finally DirDelete(Dir, true)
}
Test("layout editor window: the page's corpus text request is downloaded through the window's ports", _LEW_CorpusPorts)

_LEW_Refusal_Lines() {
	Dir := _LMH_TempDir()
	Vendor := RTrim(Dir, "\")
	try {
		_KLRSource_LuaExportVendor(Vendor)
		Log := Map()
		Deps := _KLRSource_LuaExportDeps(Vendor, Log)
		for Row in [["bad_input`tline 2`tcolumn 3`r`nnoise", "line 2`tcolumn 3"], ["oops`n", "the export step host exited 2"]] {
			AssertTrue(LayoutEditorWindow_LuaExport(Map("request", 4, "step", "klc", "input", "{}"), Deps))
			Log["spawned"]["done"].Call(2, Row[1], "")
			AssertEqual('luaExportResult {"code":"target_export_refused","detail":' . JsonStringLiteral(Row[2])
				. ',"ok":false,"request":4}', Log["pushed"][Log["pushed"].Length])
		}
	} finally DirDelete(Dir, true)
}
Test("layout editor window: an export refusal line gives its whole detail", _LEW_Refusal_Lines)

_LEW_Bounds() {
	Dir := _LMH_TempDir()
	Shared := RTrim(Dir, "\")
	try {
		Check(Source) {
			_LCB_Write(Shared . "\layouts\data\defaults.json", '{"source":' . Source . '}')
			Result := ""
			_LEW_WithShared(Shared, () => Result := _LEW_Error(LayoutEditorWindow_ExportSettings))
			return Result
		}
		for Timeout in ['0', '-1', '"5"', '1.5']
			AssertContains(Check('{"export_step_timeout_ms":' . Timeout . ',"failures":{"export":"no"}}'),
				"export_step_timeout_ms is not a positive integer", Timeout)
		for Failures in ['{}', '{"export":""}', '{"export":"Bad code"}', '{"export":5}']
			AssertContains(Check('{"export_step_timeout_ms":1,"failures":' . Failures . '}'),
				"names no refusal code", Failures)
		AssertEqual("", Check('{"export_step_timeout_ms":1,"failures":{"export":"a_b"}}'), "one millisecond is a bound")
	} finally DirDelete(Dir, true)
}
Test("layout editor window: the export step's bounds are refused when the defaults are wrong", _LEW_Bounds)





; ================================
; ================================
; ======= 3/ A real window =======
; ================================
; ================================

_LEW_WindowPorts() {
	global _ConfigDir, _SharedDir, _VendorDir
	Host := _LWB_Host()
	Deps := _LayEdWin_Deps(Host)
	AssertEqual(_ConfigDir, Deps["config_dir"])
	AssertEqual(_SharedDir, Deps["shared_dir"])
	AssertEqual(_VendorDir, Deps["vendor_dir"])
	AssertEqual(LayoutRegistry_LocalDir(_ConfigDir), Deps["local_dir"])
	AssertEqual(RTrim(_ConfigDir, "\") . "\metrics", Deps["metrics_dir"])
	Deps["close"].Call()
	AssertEqual(1, Host.Closed)
	Deps["push"].Call("studioTab", "edit")
	Deps["push_raw"].Call("keystatsNgrams", "{}")
	Answers := []
	Deps["run_script"].Call("tables", (Ok, Value) => Answers.Push(Ok . Value))
	AssertEqual('if(window.studioTab)window.studioTab("edit")|if(window.keystatsNgrams)window.keystatsNgrams({})|result tables',
		_LCC_Join(Host.Scripts))
	AssertEqual("1true", _LCC_Join(Answers))
	Fired := []
	Deps["after"].Call(30, () => Fired.Push(1))
	AssertEqual(0, Fired.Length, "the bound is a delay, not a call")
	Sleep(200) ; host-bound: a second firing can only be observed over a window
	AssertEqual(1, Fired.Length, "and fires once")
}
Test("layout editor window: a window's ports are the driver's folders and its own page", _LEW_WindowPorts)

_LEW_ComposerRefreshesManager() {
	global _LayMgrWeb_PresentationDeps
	_LWB_WithPage(_LEW_ComposerRefreshCase)
}
_LEW_ComposerRefreshCase(Dir, Log, Deps) {
	global _LayMgrWeb_PresentationDeps
	Host := _LWB_Host()
	_LayMgrWeb_PresentationDeps := Deps
	AssertTrue(_LayEdWin_Push(Host, "sourceData", Map()))
	AssertEqual(0, Log.Length, "only a composition changes the manager's list")
	AssertTrue(_LayEdWin_Push(Host, "composerResult", Map()))
	AssertEqual(1, Log.Length)
	AssertEqual("updateState", Log[1]["push"])
	_LayMgrWeb_PresentationDeps := 0
	AssertTrue(_LayEdWin_Push(Host, "composerResult", Map()))
	AssertEqual(1, Log.Length, "no open manager, nothing to refresh")
	AssertEqual("if(window.composerResult)window.composerResult({})", Host.Scripts[3])
}
Test("layout editor window: a composition refreshes an open layout manager", _LEW_ComposerRefreshesManager)

_LEW_OnReady() {
	_LWB_WithPage(_LEW_OnReadyCase)
}
_LEW_OnReadyCase(Dir, Log, Deps) {
	global _ConfigDir, _LayEdWin_TabWanted, _LayEdWin_NavWanted
	Saved := [_ConfigDir, _LayEdWin_TabWanted, _LayEdWin_NavWanted]
	try {
		_ConfigDir := Dir
		_LayEdWin_TabWanted := "edit", _LayEdWin_NavWanted := false
		Host := _LWB_Host()
		_LayEdWin_OnReady(Host)
		AssertEqual(3, Host.Scripts.Length)
		AssertContains(Host.Scripts[1], "if(window.initData)window.initData({")
		AssertContains(Host.Scripts[2], "if(window.sourceData)window.sourceData({")
		AssertEqual('if(window.studioTab)window.studioTab("edit")', Host.Scripts[3], "the asked tab comes last")
		; A page that cannot be initialized is logged, and still gets what was asked.
		_LayEdWin_TabWanted := "edit", _LayEdWin_NavWanted := true
		Host := _LWB_Host()
		Logged := ""
		_LEW_WithShared(RTrim(Dir, "\"), () => Logged := _LEW_Logged(() => _LayEdWin_OnReady(Host)))
		AssertContains(Logged, "could not be initialized")
		AssertEqual(2, Host.Scripts.Length)
		AssertEqual('if(window.studioTab)window.studioTab("edit")', Host.Scripts[1])
		AssertContains(Host.Scripts[2], 'if(window.studioNav)window.studioNav({"error":"',
			"an unreadable navigation layer is told to the page")
		AssertContains(Logged, "navigation layer could not be read")
		AssertFalse(_LayEdWin_NavWanted)
	} finally _ConfigDir := Saved[1], _LayEdWin_TabWanted := Saved[2], _LayEdWin_NavWanted := Saved[3]
}
Test("layout editor window: a ready page receives initData, its source, then what was asked", _LEW_OnReady)
