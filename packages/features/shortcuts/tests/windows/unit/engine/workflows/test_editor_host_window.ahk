; tests/unit/shortcuts/engine/workflows/test_editor_host_window.ahk

; ==============================================================================
; MODULE: User Workflows Editor Window (Windows)
; DESCRIPTION:
; Drives the window half of workflows/engine/editor_host.ahk: what the page is
; given (strings, actions, tray rows, files), the value of a step's action, the
; native file pickers, and the WebView window behind a recording double.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Page data =======================
; ============================================
; ============================================

_A5W_Strings() {
	global _SharedDir
	Strings := _WorkflowEditorStrings()
	Source := JsonParse(FileRead(_SharedDir . "\core\i18n\data\locales\en.json", "UTF-8"))
	Count := 0
	for Key in Source
		if SubStr(Key, 1, 10) == "workflows."
			Count += 1
	AssertEqual(Count, Strings.Count, "every workflows string and no other")
	AssertEqual(t("workflows.editor.export"), Strings["workflows.editor.export"], "in the active language")
}
Test("workflows window: the page gets every workflows string (a5-window)", _A5W_Strings)

_A5W_Actions() {
	global GESTURE_ACTION_CATALOGUE
	Seen := Map()
	for Choice in _WorkflowEditorActions() {
		Seen[Choice["id"]] := Choice
		Entry := GESTURE_ACTION_CATALOGUE.Actions[Choice["id"]]
		AssertEqual(t(Entry.LabelKey), Choice["label"])
		AssertEqual(Entry.Parameter != "" ? 1 : 0, Choice.Has("parameter") ? 1 : 0, Choice["id"])
	}
	AssertFalse(Seen.Has("none"), "doing nothing is no step")
	AssertEqual(GESTURE_ACTION_CATALOGUE.Actions["open_url"].Parameter, Seen["open_url"]["parameter"])
}
Test("workflows window: the actions a step can run carry their label and value kind (a5-window)", _A5W_Actions)

_A5W_PickValue() {
	global _GesturePickedParameter
	Saved := _GesturePickedParameter
	Picked := []
	try {
		_GesturePickedParameter := Map("action", "open_url", "value", "https://x.invalid")
		_WorkflowEditorPickParameter("open_url", "https://old.invalid", (Value) => Picked.Push(Value))
		AssertEqual(1, Picked.Length)
		AssertEqual("https://x.invalid", Picked[1], "the value the user chose reaches the step")
		_WorkflowEditorPickParameter("select_all", "", (Value) => Picked.Push(Value))
		AssertEqual(1, Picked.Length, "no value is no answer")
	} finally _GesturePickedParameter := Saved
}
Test("workflows window: the value chosen for a step's action is handed back (a5-window)", _A5W_PickValue)

_A5W_MenuRows() {
	_MRR_Run(_A5W_MenuRowsBody)
}
_A5W_MenuRowsBody(Fixture) {
	global _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		_TMIR_Tray(Fixture)
		Choices := MenuItemRef_TrayChoices()
		Rows := _WorkflowEditorMenuItems()
		AssertTrue(Choices.Length >= 2)
		AssertEqual(Choices.Length, Rows.Length, "every row of the tray")
		for Index, Row in Rows {
			AssertEqual(3, Row.Count)
			for Key in ["value", "label", "type"]
				AssertEqual(Choices[Index][Key], Row[Key])
		}
		AssertEqual(1, _A5P_Ok(_WorkflowMenuCommand, "debug_menu/open_logs"), "a menu step runs its row")
		AssertEqual("logs", Fixture.Runs[1].Who)
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("workflows window: a menu step is offered and runs the tray rows (a5-window)", _A5W_MenuRows)

_A5W_Files() {
	Folder := A_Temp . "\a5_workflow_window_" . ProcessExist()
	DirCreate(Folder)
	try {
		FileAppend("é text", Folder . "\a.json", "UTF-8-RAW")
		AssertEqual("é text", _WorkflowEditorReadText(Folder . "\a.json"))
		AssertEqual(7, _WorkflowEditorReadBytes(Folder . "\a.json").Size)
		Answers := []
		Log := _A5P_Log(() => Answers.Push(_WorkflowEditorReadText(Folder . "\none"), _WorkflowEditorReadBytes(Folder . "\none")))
		AssertEqual(0, Answers[1], "an unreadable file is none")
		AssertEqual(0, Answers[2])
		AssertContains(Log, "A workflow file could not be read (")
		AssertContains(Log, "A picked image could not be read (")
	} finally DirDelete(Folder, true)
}
Test("workflows window: a file that cannot be read is reported (a5-window)", _A5W_Files)




; ============================================
; ============================================
; ======= 2/ File pickers ====================
; ============================================
; ============================================

; Reads the native dialog a picker opened, then cancels it.
_A5W_Close(Seen) {
	Hwnd := WinExist("ahk_class #32770 ahk_pid " . ProcessExist())
	if !Hwnd || Seen.Title != ""
		return
	Seen.Title := WinGetTitle(Hwnd)
	for Name in ["Edit1", "ComboBox1", "Button1"]
		try Seen.%Name% := ControlGetText(Name, Hwnd)
	WinClose(Hwnd)
}

; Runs a picker call and answers what its dialog showed.
_A5W_Dialog(Pick) {
	Seen := { Title: "", Edit1: "", ComboBox1: "", Button1: "" }
	Watch := _A5W_Close.Bind(Seen)
	SetTimer(Watch, 50)
	try Seen.Answer := Pick.Call()
	finally SetTimer(Watch, 0)
	return Seen
}

_A5W_Pickers() {
	Seen := _A5W_Dialog(_WorkflowEditorPickPath.Bind(true, "workflows.json"))
	AssertContains(Seen.Title, t("workflows.editor.export"))
	AssertEqual("workflows.json", Seen.Edit1, "the export proposes its file name")
	AssertContains(Seen.ComboBox1, "JSON")
	AssertContains(Seen.Button1, "Save")
	AssertEqual("", Seen.Answer, "a canceled dialog picks nothing")
	for Row in [["png", "workflows.editor.add_image", "PNG"], ["workflows", "workflows.editor.import", "JSON"]] {
		Seen := _A5W_Dialog(_WorkflowEditorPickPath.Bind(false, Row[1]))
		AssertContains(Seen.Title, t(Row[2]))
		AssertContains(Seen.ComboBox1, Row[3])
		AssertContains(Seen.Button1, "Open")
		AssertEqual("", Seen.Edit1, "an existing file is to be chosen")
		AssertEqual("", Seen.Answer)
	}
}
Test("workflows window: each picker asks for its own file (a5-window)", _A5W_Pickers)




; ============================================
; ============================================
; ======= 3/ The window ======================
; ============================================
; ============================================

; A WebView double that records the scripts it runs and its closing.
_A5W_Window(Seen) {
	return { Eval: (This, Script) => Seen.Push(Script), Close: (This) => Seen.Push("closed") }
}

; Runs Body with the driver owner over recording ports and WebViewHost doubled.
_A5W_WithHost(Body, Opens := true) {
	Opened := []
	Saved := WebViewHost.GetOwnPropDesc("TryOpen")
	Slot := _WorkflowEditorCreationSlot()
	Pending := Slot.Pending
	WebViewHost.DefineProp("TryOpen", { Call: (This, AppId, Opts) => (Opened.Push({ App: AppId, Opts: Opts }),
		Opens ? {} : 0) })
	try _A5O_WithOwner(_TWFR_File("[]"), (Owner, World, *) => Body.Call(Owner, World, Opened))
	finally {
		WebViewHost.DefineProp("TryOpen", Saved)
		Slot.Pending := Pending
	}
}

_A5W_Open() {
	_A5W_WithHost(_A5W_OpenBody)
	_A5W_WithHost(_A5W_ClosedBody, false)
}
_A5W_OpenBody(Owner, World, Opened) {
	Log := _A5P_Log(() => AssertTrue(WorkflowsEditorOpen(), "a window is open"))
	AssertContains(Log, "Opening the workflow editor.")
	AssertEqual("user_workflows", Opened[1].App)
	Opts := Opened[1].Opts
	AssertTrue(Opts["RunsWhilePaused"], "it is configuration, so it works while paused")
	AssertTrue(Opts["LosslessJson"])
	Seen := []
	Window := _A5W_Window(Seen)
	Opts["OnMessage"].Call(Window, Map("action", "ready"))
	AssertEqual(1, Seen.Length, "the answer goes to the window that asked")
	AssertEqual(1, InStr(Seen[1], "if(window.initData) window.initData({"), "as a call of the page's function")
	AssertEqual(")", SubStr(Seen[1], -1))
	Opts["OnMessage"].Call(Window, Map("action", "close"))
	AssertEqual("closed", Seen[2])
}
_A5W_ClosedBody(Owner, World, Opened) {
	AssertFalse(WorkflowsEditorOpen(), "no window could open")
}
Test("workflows window: it opens the shared page and answers it (a5-window)", _A5W_Open)

_A5W_HostPorts() {
	_A5W_WithHost(_A5W_HostPortsBody)
}
_A5W_HostPortsBody(Owner, World, Opened) {
	global _SharedDir
	Seen := []
	Ports := _WorkflowEditorPorts(() => _A5W_Window(Seen))
	AssertTrue(Ports["owner"] == Owner, "the driver's owner")
	Ports["push"].Call("onSaved", '{"a":1}')
	AssertEqual('if(window.onSaved) window.onSaved({"a":1})', Seen[1])
	Ports["close"].Call()
	AssertEqual("closed", Seen[2])
	AssertEqual(FileRead(_SharedDir . "\" . WorkflowCataloguePath(), "UTF-8"), Ports["catalogue_json"].Call())
	AssertEqual(SendKeysVocabularyJson(), Ports["vocabulary_json"].Call())
	Expected := Map("strings", _WorkflowEditorStrings, "actions", _WorkflowEditorActions,
		"pick_parameter", _WorkflowEditorPickParameter, "menu_items", _WorkflowEditorMenuItems,
		"read_text", _WorkflowEditorReadText, "read_bytes", _WorkflowEditorReadBytes, "write_text", FSWrite)
	for Name, Port in Expected
		AssertTrue(Ports[Name] == Port, "the port " . Name)
	_A5W_PickerPorts(Ports)
}
; The two picker ports open the save dialog and the open dialog.
_A5W_PickerPorts(Ports) {
	Seen := _A5W_Dialog(Ports["pick_save_file"].Bind("workflows.json"))
	AssertContains(Seen.Title, t("workflows.editor.export"))
	Seen := _A5W_Dialog(Ports["pick_open_file"].Bind("png"))
	AssertContains(Seen.Title, t("workflows.editor.add_image"))
}
Test("workflows window: its ports reach the window and the files (a5-window)", _A5W_HostPorts)

_A5W_ForBinding() {
	_A5W_WithHost(_A5W_ForBindingBody)
}
_A5W_ForBindingBody(Owner, World, Opened) {
	Bound := []
	AssertTrue(WorkflowsEditorOpenForBinding((Id) => Bound.Push(Id)))
	AssertEqual(1, Opened.Length)
	WorkflowEditorSettleCreation(Map("workflows", [Map("id", "wf_1")]))
	AssertEqual(0, Bound.Length, "an existing workflow binds nothing")
	WorkflowEditorSettleCreation(Map("workflows", [Map("id", "wf_1"), Map("id", "wf_new")]))
	AssertEqual("wf_new", Bound[1])
}
Test("workflows window: « New workflow » opens the editor and binds what is created (a5-window)", _A5W_ForBinding)
