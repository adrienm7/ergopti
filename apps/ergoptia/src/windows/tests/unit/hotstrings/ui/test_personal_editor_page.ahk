; tests/unit/hotstrings/ui/test_personal_editor_page.ahk

; ==============================================================================
; MODULE: Personal Hotstrings Editor Page Tests
; DESCRIPTION:
; What the personal hotstrings editor receives and what it asks: the exact
; document it draws, a save and what the user is told when it fails, the
; preferences, the export, the drafts, and the requests that open it on an
; import or on one hotstring.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Document =======
; ===========================
; ===========================

; Runs Body with a real editor window known, and what its page is told noted.
_PEP_WithEditor(Told, Body, Extra := 0) {
	Run() {
		global _HsEdWeb_Gui, _HsEdWeb_WebView, _HsEdWeb_SessionEpoch, _HsEdWeb_ResetDone, _HsEdWeb_OpeningSource
		Window := Gui()
		_HsEdWeb_Gui := Window, _HsEdWeb_WebView := { Name: "page" }, _HsEdWeb_SessionEpoch := 7, _HsEdWeb_ResetDone := false
		_HsEdWeb_OpeningSource := false
		Fakes := [[WebView_RunScriptAsync, (View, Script, Context, Args*) => (Told.Push(Script), true)], [t, (Key) => "[" . Key . "]"],
			[LoggerError, (*) => Told.Push("error")], [LoggerWarn, (*) => Told.Push("warned")], [LoggerSuccess, (*) => Told.Push("good")]]
		if IsObject(Extra)
			Fakes.Push(Extra*)
		try _HUI_With(Fakes, Body)
		finally Window.Destroy()
	}
	_HEM_WithState(Run)
}

_PEP_Preferences(Values) => [_EditorPrefGet, (Key, Default) => Values.Get(Key, Default)]

_PEP_Document() {
	Full := Map("trigger", 'a"b', "output", "o`n", "is_word", true, "auto_expand", true, "is_case_sensitive", true, "final_result", true,
		"is_case_sensitive_strict", true, "priority", 7, "template", true, "enabled", false, "alternatives", ["x", 'y"'], "pick", "random",
		"action", "run_workflow", "workflow", "w1", "erase_trigger", false)
	Plain := Map("is_word", false, "auto_expand", false, "is_case_sensitive", false, "final_result", false, "is_case_sensitive_strict", false,
		"priority", "", "template", false, "enabled", true, "alternatives", ["z"], "action", "copy", "erase_trigger", true)
	Document := Map("sections_order", ["one", "-", "", "gone", "two"], "sections", Map(
		"one", Map("description", 'First "one"', "entries", [Full, Plain]), "two", Map("entries", [Map()])))
	Off := ",is_word:false,auto_expand:false,is_case_sensitive:false,final_result:false,is_case_sensitive_strict:false"
	Rows := '{name:"one",description:"First \"one\"",entries:[{trigger:"a\"b",output:"o\n"' . StrReplace(Off, "false", "true")
		. ',priority:7,template:true,enabled:false,alternatives:["x","y\""],pick:"random",action:"run_workflow",workflow:"w1",erase_trigger:false},'
		. '{trigger:"",output:""' . Off . ',alternatives:["z"],action:"copy"}]},{name:"gone",description:"gone",entries:[]},'
		. '{name:"two",description:"two",entries:[{trigger:"",output:""' . Off . '}]}'
	Preferences := Map("compact_view", "1", "close_on_add", "1", "default_section", 'se"c')
	Priority := 50, During := 0
	Tail := ',platform:"windows",actions:[{value:"a",label:"A\""},{value:"b",label:"B"}],workflows:[],import_detected:["tool"]})'
	Extra := [_PEP_Preferences(Preferences), [ReadPersonalToml, (Fresh, Source) => (AssertTrue(Fresh == false), During ? During.Call() : 0, Document)], [_GetSharedPersonalDefault, () => Priority],
		[_HsEdWeb_TriggerChar, () => "ù"], [WorkflowsChoices, () => ""], [ImportDetection_PayloadJson, () => '["tool"]'],
		[GestureHotstringActionChoices, () => [Map("value", "a", "label", 'A"'), Map("value", "b", "label", "B")]]]
	Body() {
		global _HsEdWeb_OpenMode, _HsEdWeb_PendingIntentJs, _HsEdWeb_OpeningSource, _HsEdWeb_Gui, _HsEdWeb_SessionEpoch
		_HsEdWeb_OpenMode := "import", _HsEdWeb_PendingIntentJs := '{"kind":"edit"}'
		AssertEqual("window.initData({sections:[" . Rows . '],trigger_char:"ù",star:"★",compact_view:true,auto_close:true,default_section:"se\"c",'
			. 'default_priority:50,open_mode:"import",intent:{"kind":"edit"}' . Tail, _HsEdWeb_InitDataJs())
		Source := _HsEdWeb_OpeningSource
		AssertEqual("webview 7 0", Source["kind"] . " " . Source["epoch"] . " " . Source["ready"], "this window alone may save what it was shown")
		AssertTrue(Source["window"] == _HsEdWeb_Gui)
		Document := Map(), Priority := "none"
		Preferences.Clear()
		AssertEqual('window.initData({sections:[],trigger_char:"ù",star:"★",compact_view:false,auto_close:false,default_section:null,'
			. 'default_priority:null,open_mode:"menu",intent:null' . Tail, _HsEdWeb_InitDataJs(), "one request opens one form")
		Priority := ""
		AssertContains(_HsEdWeb_InitDataJs(), ",default_priority:null,")
		AssertFalse(_HsEdWeb_OpeningSource == Source, "each document shown has its own consent")
		; A window that is gone while the file is read gives no consent.
		Source := _HsEdWeb_OpeningSource, During := () => _HsEdWeb_SessionEpoch += 1
		_HsEdWeb_InitDataJs()
		AssertTrue(_HsEdWeb_OpeningSource == Source, "another session began meanwhile")
		During := 0
		_HsEdWeb_OpeningSource := false, _HsEdWeb_Gui := 0
		_HsEdWeb_InitDataJs()
		AssertTrue(_HsEdWeb_OpeningSource == false)
	}
	_PEP_WithEditor([], Body, Extra)
}
Test("personal editor page: the page receives the whole document and its preferences (personal-editor-page)", _PEP_Document)

_PEP_Choices() {
	global ScriptInformation
	AssertEqual("[]", _HsEdWeb_ChoicesJs([]))
	Rows := [Map("value", "w", "label", "W")]
	_HUI_With([[WorkflowsChoices, () => Rows]], () => AssertTrue(_HsEdWeb_WorkflowChoices() == Rows))
	Saved := ScriptInformation
	try {
		for Row in [[Map("MagicKey", "ù"), "ù"], [Map("MagicKey", ""), "★"], [Map(), "★"]] {
			ScriptInformation := Row[1]
			AssertEqual(Row[2], _HsEdWeb_TriggerChar())
		}
	} finally ScriptInformation := Saved
}
Test("personal editor page: the star stands for the user's magic key (personal-editor-page)", _PEP_Choices)

_PEP_Shown() {
	Told := [], Current := true, Settled := 0, During := 0
	Extra := [[_HsEdWeb_InitDataJs, () => (IsObject(During) ? During.Call() : 0, "document")],
		[_PersonalTomlOpeningSessionIdentity, (Source) => Current],
		[WebView_RunScriptAsync, (View, Script, Context, Then) => (Told.Push(View.Name . "|" . Script . "|" . Context), Settled := Then, "sent")]]
	Body() {
		global _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_WebView
		Source := Map("ready", false)
		_HsEdWeb_OpeningSource := Source
		AssertEqual("sent", _HsEdWeb_PushInitData())
		AssertEqual("page|document|HsEditor.init", Told[1])
		for Answer in [[true, true], [false, false], ["1", false]] {
			Settled.Call(Answer[1])
			AssertTrue(Source["ready"] == Answer[2], "saving waits until the page has its document")
		}
		Source["ready"] := "kept", Current := false
		Settled.Call(true)
		AssertEqual("kept", Source["ready"], "a window closed since is not touched")
		AssertTrue(_HsEdWeb_PushInitData() == false)
		Current := true
		During := () => _HsEdWeb_SessionEpoch += 1
		AssertTrue(_HsEdWeb_PushInitData() == false, "another session began while the file was read")
		During := () => _HsEdWeb_WebView := { Name: "other" }
		AssertTrue(_HsEdWeb_PushInitData() == false, "another page")
		During := () => _HsEdWeb_WebView := unset
		AssertTrue(_HsEdWeb_PushInitData() == false, "the page is gone")
		AssertTrue(_HsEdWeb_PushInitData() == false, "no page")
		AssertEqual(1, Told.Length)
	}
	_PEP_WithEditor([], Body, Extra)
}
Test("personal editor page: the document goes to the page that asked for it (personal-editor-page)", _PEP_Shown)





; =========================
; =========================
; ======= 2/ Saving =======
; =========================
; =========================

_PEP_TOAST() => '(function(){const e=document.getElementById("save-toast");if(e){e.textContent="[editor.hotstrings.err_write]";e.classList.add("show");}})();'

_PEP_Save() {
	global PERSONAL_TOML_COMMIT_FAILED, PERSONAL_TOML_COMMIT_DEFERRED
	Told := [], State := { Current: true, Result: "done", After: true, Enabled: true }, Calls := []
	Commit(Args*) {
		Calls.Push(Args)
		State.Current := State.After
		return State.Result
	}
	Enable(Names) {
		Told.Push("enable " . _HUI_Join(Names))
		if State.Enabled == "throws"
			throw Error("busy")
		return State.Enabled
	}
	Extra := [[_PersonalTomlOpeningSessionCurrent, (Source) => State.Current], [PersonalTomlCommitAndReload, Commit],
		[ReadPersonalToml, (Fresh) => Map("sections_order", Fresh ? ["old"] : [])], [HS_EnableNewPersonalSections, Enable],
		[NotifierSend, (Text, Options) => Told.Push("notice " . Text . " " . Options["title"] . " " . Options["level"])],
		[LoggerStart, (*) => Told.Push("start")], [LoggerInfo, (*) => Told.Push("later")]]
	Order := ["old", "new"], Sections := Map("old", 1)
	Run(Result := "done", Data := Map("sections_order", Order, "sections", Sections)) {
		Told.Length := 0, Calls.Length := 0
		State.Result := Result, State.Current := true
		_HsEdWeb_Save(Data)
		return _HUI_Join(Told, ";")
	}
	Notice := "notice [editor.hotstrings.err_write] [editor.hotstrings.save_error] error"
	Body() {
		global _HsEdWeb_OpeningSource := Map()
		AssertEqual("start;good;enable new;good", Run(), "the section just created is on")
		Written := Calls[1]
		AssertEqual("[editor.hotstrings.meta_desc]", Written[1]["meta_description"])
		AssertTrue(Written[1]["sections_order"] == Order && Written[1]["sections"] == Sections && Written[1].Count == 3)
		AssertEqual("0|0|0|0|0", _HUI_Join([Written[2], Written[3], Written[4], Written[5], Written[6]]))
		AssertTrue(Written[8] == _HsEdWeb_OpeningSource, "for the document this window showed")
		AssertEqual("start;error;" . _PEP_TOAST() . ";" . Notice, Run(PERSONAL_TOML_COMMIT_FAILED), "the page and the user are told")
		AssertEqual("start;later", Run(PERSONAL_TOML_COMMIT_DEFERRED), "a save that waits says nothing yet")
		Then := Calls[1][7]
		Told.Length := 0
		Then.Call("done")
		AssertEqual("good;enable new;good", _HUI_Join(Told, ";"), "its end does")
		Told.Length := 0
		Then.Call(PERSONAL_TOML_COMMIT_FAILED)
		AssertEqual("error;" . _PEP_TOAST() . ";" . Notice, _HUI_Join(Told, ";"))
		Told.Length := 0, State.Current := false
		Then.Call("done")
		_HsEdWeb_Save(Map("sections_order", Order, "sections", Sections))
		AssertEqual(_PEP_TOAST(), _HUI_Join(Told, ";"), "an older window saves nothing and its page says so")
		State.After := false
		AssertEqual("start", Run(), "closed during the save")
		State.After := true
		for Data in [5, Map("sections_order", Order), Map("sections", Sections), Map("sections_order", 1, "sections", Sections), Map("sections_order", Order, "sections", 1)]
			AssertEqual("0", Run("done", Data) . Calls.Length, "a document without its parts is not written")
		for Row in [["throws", "enable new;error;" . Notice], [false, "enable new;error;" . Notice]] {
			State.Enabled := Row[1]
			Told.Length := 0
			AssertTrue(_HsEdWeb_EnableAdded(["new"]) == false)
			AssertEqual(Row[2], _HUI_Join(Told, ";"))
			Logged := []
			_HUI_With([[LoggerError, (Tag, Message, Args*) => Logged.Push(_HUI_Join(Args))]], () => _HsEdWeb_EnableAdded(["new"]))
			AssertEqual("1|" . (Row[1] == "throws" ? "busy" : "refused"), _HUI_Join(Logged, ";"), "the log says why")
		}
		State.Enabled := true
		Told.Length := 0
		AssertTrue(_HsEdWeb_EnableAdded(["new"]) == true && _HsEdWeb_EnableAdded([]) == true)
		AssertEqual("enable new;good", _HUI_Join(Told, ";"), "nothing to enable, nothing asked")
	}
	_PEP_WithEditor(Told, Body, Extra)
}
Test("personal editor page: a save says how it ended and turns new sections on (personal-editor-page)", _PEP_Save)

_PEP_SavePreference() {
	Calls := []
	Save(Data) {
		Calls.Length := 0
		_HUI_With([[_EditorPrefSet, _HUI_Note(Calls, "set")]], () => _HsEdWeb_SavePref(Data))
		return _HUI_Join(Calls)
	}
	for Row in [["compact_view", true, "compact_view|1"], ["compact_view", 0, "compact_view|0"], ["auto_close", "true", "close_on_add|1"],
			["auto_close", "false", "close_on_add|0"], ["default_section", "main", "default_section|main"], ["default_section", "", "default_section|"]]
		AssertEqual("set:" . Row[3], Save(Map("key", Row[1], "value", Row[2])))
	AssertEqual("set:default_section|", Save(Map("key", "default_section")))
	for Data in [Map("key", "other", "value", 1), Map("value", 1), 5]
		AssertEqual("", Save(Data))
	for Value, Expected in Map(1, true, "1", true, "true", true, 0, false, "0", false, "", false, "yes", false, 2, false)
		AssertTrue(_HsEdWeb_Truthy(Value) == Expected, "the page's " . Value)
}
Test("personal editor page: the page's preferences go under the tray's own keys (personal-editor-page)", _PEP_SavePreference)

_PEP_StoredPreference() {
	global ConfigurationFile
	Saved := ConfigurationFile
	Calls := []
	Commit(Path, Updates, What, Writer, Notify) {
		Calls.Push(Path . "|" . Updates[1].Section . "|" . Updates[1].Key . "|" . Updates[1].Value . "|" . What . "|" . Writer . "|" . Notify . "|" . Updates.Length)
		return "saved"
	}
	Body() {
		global ConfigurationFile
		ConfigurationFile := "c.toml"
		AssertEqual("saved", _EditorPrefSet("compact_view", "1"))
		AssertEqual("c.toml|personal_editor|compact_view|1|the personal-editor preference 'compact_view'|0|0|1", Calls[1])
		AssertEqual("absent", _EditorPrefGet("compact_view", "absent"), "a configuration not written yet")
		ConfigurationFile := unset
		AssertEqual("told", _EditorPrefSet("compact_view", "1", 0, "notify"))
		AssertEqual("report:the personal-editor preference|notify|ConfigurationFile is not initialized", Calls[2])
		AssertEqual("absent", _EditorPrefGet("compact_view", "absent"))
	}
	try _HUI_With([[ConfigCommitUpdates, Commit], [ConfigReportPersistenceFailure, _HUI_Note(Calls, "report", "told")]], Body)
	finally ConfigurationFile := Saved
}
Test("personal editor page: a preference is written in the user's configuration (personal-editor-page)", _PEP_StoredPreference)

; Runs Body(Folder) with a folder of its own, and the configuration put back.
_PEP_WithFolder(Body) {
	global ConfigurationFile, _SharedDir
	Saved := [ConfigurationFile, _SharedDir]
	Folder := A_Temp . "\personal_editor_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder . "\hotstrings\data\catalogue")
	try Body.Call(Folder)
	finally {
		ConfigurationFile := Saved[1], _SharedDir := Saved[2]
		DirDelete(Folder, true)
	}
}

_PEP_ReadPreference() {
	_PEP_WithFolder(Body)
	Body(Folder) {
		global ConfigurationFile
		ConfigurationFile := Folder . "\config.toml"
		AssertFalse(_EditorCloseOnAddEnabled(), "off until the user turns it on")
		FileAppend('[other]`ndefault_section = "x"`n[personal_editor]`nclose_on_add = "1"`ndefault_section = "mine"`n', ConfigurationFile, "UTF-8-RAW")
		AssertEqual("mine", _EditorPrefGet("default_section", "none"))
		AssertEqual("none", _EditorPrefGet("compact_view", "none"), "a preference never chosen")
		AssertTrue(_EditorCloseOnAddEnabled())
	}
}
Test("personal editor page: a preference is read back from the user's configuration (personal-editor-page)", _PEP_ReadPreference)

; The priority the page shows for the user's hotstrings.
_PEP_DefaultPriority() {
	_PEP_WithFolder(Body)
	Body(Folder) {
		global _SharedDir
		_SharedDir := Folder
		File := Folder . "\hotstrings\data\catalogue\priority.json"
		AssertEqual(HSE_PRIORITY_PERSONAL, _GetSharedPersonalDefault(), "without the shared file, the driver's own")
		for Text, Expected in Map('{"common":3,"personal":61}', 61, '{"common":3}', HSE_PRIORITY_PERSONAL, "[1]", HSE_PRIORITY_PERSONAL,
				"{", HSE_PRIORITY_PERSONAL) {
			FileOpen(File, "w", "UTF-8-RAW").Write(Text)
			AssertEqual(Expected, _GetSharedPersonalDefault(), Text)
		}
	}
}
Test("personal editor page: the priority shown is the one every driver shares (personal-editor-page)", _PEP_DefaultPriority)





; ===========================
; ===========================
; ======= 3/ Requests =======
; ===========================
; ===========================

_PEP_Clipboard() {
	Saved := CB_SaveAll()
	try {
		A_Clipboard := "abc"
		Refused(Reason) => 'window.newEntryClipboard({"ok":false,"reason":"' . Reason . '"})'
		AssertEqual('window.newEntryClipboard({ok:true,text:"abc"})', _HsEdWeb_NewClipboardJs(Map("max_chars", 3)))
		AssertEqual(Refused("too_long"), _HsEdWeb_NewClipboardJs(Map("max_chars", 2)))
		A_Clipboard := "a"
		AssertEqual('window.newEntryClipboard({ok:true,text:"a"})', _HsEdWeb_NewClipboardJs(Map("max_chars", 1)))
		for Data in [Map("max_chars", 0), Map("max_chars", "3"), Map(), 5]
			AssertEqual(Refused("invalid_request"), _HsEdWeb_NewClipboardJs(Data))
		A_Clipboard := "secret", Logged := []
		_HUI_With([[LoggerDebug, (Tag, Message, Args*) => Logged.Push(_HUI_Join(Args))]],
			() => (_HsEdWeb_NewClipboardJs(Map()), _HsEdWeb_NewClipboardJs(Map("max_chars", 2)), _HsEdWeb_NewClipboardJs(Map("max_chars", 9))))
		AssertEqual("invalid_request|too_long", _HUI_Join(Logged), "the log says why a form starts empty, never the text")
		Told := []
		_PEP_WithEditor(Told, () => _HsEdWeb_NewClipboard(Map()))
		AssertEqual(Refused("invalid_request"), _HUI_Join(Told))
	} finally CB_RestoreAll(Saved)
}
Test("personal editor page: a new hotstring gets a clipboard text up to the page's limit (personal-editor-page)", _PEP_Clipboard)

_PEP_Files() {
	Told := [], Written := [], Source := Map("status", "ok", "content", 'te"xt'), Stored := true, Exported := true
	Extra := [[Ui_FileSelect, (Args*) => (Written.Push(_HUI_Join(Args)), "D:\out.json")], [FSWrite, (Path, Text) => (Written.Push(Path . "=" . Text), Exported)],
		[PersonalTomlPath, () => "D:\mine.TOML"], [FSReadWithStatus, (Path) => (Written.Push("read " . Path), Source)],
		[FSWriteIfUnchanged, (Path, Text, Before) => (Written.Push(Path . "=" . Text . (Before == Source ? "" : " other")), Map("committed", Stored))]]
	Body() {
		_HsEdWeb_ExportFile(Map("name", ".hidden.json", "content", "{}"))
		AssertEqual("S16|" . A_MyDocuments . "\_hidden.json|[editor.hotstrings.export]|JSON (*.json)", Written[1], "in the user's documents, asking before overwriting")
		AssertEqual("D:\out.json={}", Written[2])
		AssertEqual('good;window.exportResult({ok:true,path:"D:\\out.json"})', _HUI_Join(Told, ";"))
		Named := []
		_HsEdWeb_ExportFile(Map("name", "a/b:c", "content", "{}"), (Name) => (Named.Push(Name), "D:\out.json"))
		AssertEqual("a_b_c", Named[1], "a name is never a folder")
		Told.Length := 0, Written.Length := 0
		_HsEdWeb_ExportFile(Map("name", "a", "content", "{}"), (Name) => "")
		AssertEqual('window.exportResult({"ok":false,"reason":"cancelled"})', _HUI_Join(Told, ";"), "the user gave up")
		AssertEqual(0, Written.Length)
		Told.Length := 0, Exported := false
		_HsEdWeb_ExportFile(Map("name", "a", "content", "{}"))
		AssertEqual('error;window.exportResult({"ok":false,"reason":"save_failed"})', _HUI_Join(Told, ";"))
		Exported := true
		for Data in [Map("name", "", "content", "x"), Map("name", 5, "content", "x"), Map("name", "a", "content", 5), Map("content", "x"),
				Map("name", "a"), Map("name", "a", "content", ""), 5] {
			Told.Length := 0
			_HsEdWeb_ExportFile(Data)
			AssertEqual('warned;window.exportResult({"ok":false,"reason":"invalid_request"})', _HUI_Join(Told, ";"))
		}
		Told.Length := 0, Written.Length := 0
		_HsEdWeb_StoreRead()
		AssertEqual("read D:\mine.editor.json", Written[1])
		AssertEqual('window.editorStore({ok:true,content:"te\"xt"})', _HUI_Join(Told))
		Source := Map("status", FS_STATUS_ERROR, "content", ""), Told.Length := 0
		_HsEdWeb_StoreRead()
		AssertEqual('error;window.editorStore({"ok":false,"reason":"unreadable"})', _HUI_Join(Told, ";"))
		Told.Length := 0, Written.Length := 0
		AssertTrue(_HsEdWeb_StoreWrite(Map("content", "drafts")) == true)
		AssertEqual("read D:\mine.editor.json|D:\mine.editor.json=drafts", _HUI_Join(Written))
		AssertTrue(_HsEdWeb_StoreWrite(Map("content", "drafts"), "E:\x") == true)
		AssertEqual("E:\x=drafts", Written[4])
		Stored := false
		AssertTrue(_HsEdWeb_StoreWrite(Map("content", "drafts")) == false, "a write that failed says so")
		for Data in [5, Map("content", 5), Map("content", ""), Map("text", "x")]
			AssertTrue(_HsEdWeb_StoreWrite(Data) == false)
		AssertEqual('error|showAlert("[editor.hotstrings.save_error]")|warned|warned|warned|warned', _HUI_Join(Told))
	}
	_PEP_WithEditor(Told, Body, Extra)
}
Test("personal editor page: exports and drafts reach their own files (personal-editor-page)", _PEP_Files)

_PEP_OpenAlready() {
	Told := [], Missing := ""
	Extra := [[WebView_UnavailableReason, () => Missing], [WMPresentWindow, (Window) => Told.Push("presented")],
		[WebView_RefuseUnavailable, (Surface, Reason) => (Told.Push("refused " . Surface . ": " . Reason), false)]]
	Body() {
		global _HsEdWeb_OpenMode := "menu", _HsEdWeb_PendingIntentJs := ""
		AssertTrue(OpenPersonalEditorImport() == true)
		AssertTrue(HsEdWeb_OpenWithIntent('{"a":1}') == true)
		AssertEqual('presented;HotstringImportWizard.open();if(window.openIntent)window.openIntent({"a":1});presented', _HUI_Join(Told, ";"),
			"an open editor shows the form at once")
		Missing := "too old", Told.Length := 0
		AssertTrue(OpenPersonalEditorImport() == false)
		AssertEqual("refused personal hotstrings editor: too old", _HUI_Join(Told, ";"))
		AssertEqual("menu|", _HsEdWeb_OpenMode . "|" . _HsEdWeb_PendingIntentJs, "nothing is kept for its next opening")
	}
	_PEP_WithEditor(Told, Body, Extra)
}
Test("personal editor page: a request reaches the editor already open (personal-editor-page)", _PEP_OpenAlready)

_PEP_OpenNew() {
	Desk := _EDO_Desk(), Missing := ""
	Body() {
		global _HsEdWeb_OpenMode := "menu", _HsEdWeb_PendingIntentJs := ""
		AssertTrue(OpenPersonalEditor("s") == true)
		AssertEqual("menu", _HsEdWeb_OpenMode)
		_HsEdWeb_Close()
		AssertTrue(OpenPersonalEditorImport() == true)
		AssertEqual("import", _HsEdWeb_OpenMode, "the page being loaded opens its import")
		_HsEdWeb_Close()
		_HsEdWeb_OpenMode := "menu"
		AssertTrue(HsEdWeb_OpenWithIntent('{"a":1}') == true)
		AssertEqual('menu|{"a":1}', _HsEdWeb_OpenMode . "|" . _HsEdWeb_PendingIntentJs)
		_HsEdWeb_Close()
		Missing := "too old", Desk.Steps := []
		AssertTrue(OpenPersonalEditorImport() == false && HsEdWeb_OpenWithIntent('{"b":1}') == false && OpenPersonalEditor() == false)
		AssertEqual("menu|", _HsEdWeb_OpenMode . "|" . _HsEdWeb_PendingIntentJs, "a refused request is not kept for later")
		Refusal := "told:personal hotstrings editor|too old"
		AssertEqual(_HUI_Join([Refusal, Refusal, Refusal], "`n"), Desk.Text())
		for Empty in ["", 5] {
			Refusal := ""
			try HsEdWeb_OpenWithIntent(Empty)
			catch ValueError as Err
				Refusal := Err.Message
			AssertEqual("The editor request of the palette is empty.", Refusal)
		}
	}
	; The fakes point the vendor folder elsewhere: built inside, it is put back after.
	Opened() {
		Fakes := _EDO_Personal(Desk).Fakes
		Fakes.Push([WebView_UnavailableReason, () => Missing])
		_HEM_WithState(() => _HUI_With(Fakes, Body))
	}
	_EDO_Closed(Opened)
}
Test("personal editor page: a request opens the editor on its form, once (personal-editor-page)", _PEP_OpenNew)
