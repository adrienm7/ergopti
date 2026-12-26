; tests/unit/shortcuts/engine/workflows/test_effects_owner.ahk

; ==============================================================================
; MODULE: User Workflow Driver Owner (Windows)
; DESCRIPTION:
; Drives the owner of workflows/engine/effects.ahk: the config files it reads
; and writes and the failures it reports, the one owner per driver and its
; ports, Escape over a running wait and command, and the run_workflow action of
; a binding and of a hotstring.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Config files ====================
; ============================================
; ============================================

_A5O_Folder() {
	static Count := 0
	Count += 1
	Folder := A_Temp . "\a5_workflow_cfg_" . ProcessExist() . "_" . Count
	DirCreate(Folder)
	return Folder
}

_A5O_Path() {
	global _ConfigDir
	Saved := _ConfigDir
	try {
		_ConfigDir := "C:\a5\cfg\"
		AssertEqual("C:\a5\cfg\workflows.json", _WorkflowConfigPath("workflows.json"))
		_ConfigDir := "C:\a5\cfg"
		AssertEqual("C:\a5\cfg\workflows.json", _WorkflowConfigPath("workflows.json"))
	} finally _ConfigDir := Saved
}
Test("workflow owner: its files live in the config folder (a5-owner)", _A5O_Path)

_A5O_ReadWrite() {
	Folder := _A5O_Folder()
	try {
		Path := Folder . "\workflows.json"
		AssertEqual(0, _WorkflowReadConfigFile(Path), "an absent file reads as none")
		_WorkflowWriteConfigFile(Path, "one é")
		AssertEqual("one é", _WorkflowReadConfigFile(Path))
		_WorkflowWriteConfigFile(Path, "two")
		AssertEqual("two", _WorkflowReadConfigFile(Path), "a write replaces the file")
		AssertFalse(FileExist(Path . ".partial"), "no stage stays behind")
	} finally DirDelete(Folder, true)
}
Test("workflow owner: a config file is read back as written (a5-owner)", _A5O_ReadWrite)

_A5O_Unwritable() {
	Folder := _A5O_Folder()
	try {
		; The stage cannot be written: its name is a folder.
		Path := Folder . "\stage.json"
		DirCreate(Path . ".partial")
		Message := ""
		try _WorkflowWriteConfigFile(Path, "x")
		catch OSError as Err
			Message := Err.Message
		AssertContains(Message, "stage could not be written: " . Path . ".partial")
		AssertFalse(FileExist(Path))
		; The file cannot be replaced: its name is a folder.
		Path := Folder . "\replace.json"
		DirCreate(Path)
		Message := ""
		try _WorkflowWriteConfigFile(Path, "x")
		catch OSError as Err
			Message := Err.Message
		AssertContains(Message, "could not be replaced (")
		AssertContains(Message, "): " . Path)
		AssertTrue(RegExMatch(Message, "replaced \([1-9]\d*\)"), "with the system's error code")
		AssertFalse(FileExist(Path . ".partial"), "the stage is removed")
		AssertThrows(() => _WorkflowReadConfigFile(Path), "a file that cannot be read raises")
	} finally DirDelete(Folder, true)
}
Test("workflow owner: a config file that cannot be written or read raises (a5-owner)", _A5O_Unwritable)




; ============================================
; ============================================
; ======= 2/ One owner =======================
; ============================================
; ============================================

; Builds the driver owner over recording ports, runs Body, releases it.
_A5O_WithOwner(Files, Body) {
	WorkflowsStop()
	World := { Calls: [], Notices: [], Watched: [], Files: Files, Cancels: 0 }
	Effects := Map("screen", {}, "notify", (Text, Done) => (World.Calls.Push("notify:" . Text), Done.Call(true)),
		"after", (Ms, Fn) => _A5O_Never(World),
		"shell", (Command, Env, Deadline, Done) => (World.Calls.Push("shell:" . Command), _A5O_Never(World)))
	Overrides := Map("effects", Effects,
		"store", Map("path", (Name) => "C:\cfg\" . Name, "read", (Path) => World.Files.Get(Path, 0),
			"write", (Path, Text) => World.Files[Path] := Text),
		"translate", (Key) => "<" . Key . ">{1}",
		"notify", (Text) => World.Notices.Push(Text),
		"watch_escape", (Callback) => World.Watched.Push(Callback),
		"timeouts", Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30,
			"wait_max_ms", 600000, "wait_for_poll_ms", 5))
	try Body.Call(WorkflowsInit(Overrides), World, Overrides)
	finally WorkflowsStop()
}
_A5O_Never(World) {
	return () => World.Cancels += 1
}

_A5O_Overrides() {
	_A5O_WithOwner(_TWFR_File('[{"kind":"notify","text":"hello"}]'), _A5O_OverridesBody)
}
_A5O_OverridesBody(Owner, World, Overrides) {
	AssertTrue(WorkflowsInit(Overrides) == Owner, "the same ports again are the same owner")
	AssertThrows(() => WorkflowsInit(Map()), "other ports raise")
	AssertTrue(WorkflowsInit() == Owner)
	AssertEqual(1, World.Watched.Length)
	Choices := WorkflowsChoices()
	AssertEqual("wf_1", Choices[1]["value"])
	AssertTrue(WorkflowsRun(Map("id", "wf_1")), "run_workflow runs through the owner")
	AssertEqual("notify:hello", World.Calls[1], "over the given effect port")
	AssertFalse(WorkflowsRun(Map("id", "none")))
	AssertContains(World.Notices[1], "<workflows.notice.missing>none")
	AssertEqual(600000, Owner.Store.Timings["wait_max_ms"])
	AssertEqual(WorkflowCatalogue()["schema_version"], Owner.Store.Catalogue["schema_version"])
}
Test("workflow owner: the driver owner is built over the given ports (a5-owner)", _A5O_Overrides)

_A5O_Escape() {
	_A5O_WithOwner(_TWFR_Files('[{"kind":"wait","duration_ms":5000}]', '[{"kind":"shell","command":"ver"}]'),
		_A5O_EscapeBody)
}
_A5O_EscapeBody(Owner, World, Overrides) {
	OnKey := World.Watched[1]
	AssertFalse(WorkflowsOnEscape(), "nothing runs yet")
	AssertTrue(WorkflowsRun(Map("id", "wf_1")))
	AssertTrue(WorkflowsRun(Map("id", "wf_2")))
	AssertEqual("shell:ver", World.Calls[1])
	OnKey.Call(0, 0x41, 0)
	Sleep(10)
	AssertTrue(Owner.IsRunning("wf_1"), "another key stops nothing")
	OnKey.Call(0, 0x1B, 1)
	AssertTrue(_A5P_Wait(() => !Owner.IsRunning()), "Escape stops every run")
	AssertTrue(World.Cancels >= 3, "the wait, the command and their deadlines are canceled")
	AssertEqual(2, World.Notices.Length, "each stopped workflow is told")
	WorkflowsRun(Map("id", "wf_1"))
	AssertTrue(WorkflowsOnEscape(), "a run was stopped")
	AssertFalse(WorkflowsOnEscape())
	WorkflowsRun(Map("id", "wf_1"))
	AssertEqual(1, WorkflowsAbortAll(), "the pause stops and counts the runs")
	WorkflowsRun(Map("id", "wf_1"))
	WorkflowsStop()
	AssertFalse(Owner.IsRunning(), "stopping the module stops its runs")
	AssertEqual(0, WorkflowsAbortAll())
	OnKey.Call(0, 0x1B, 1)
	AssertFalse(WorkflowsOnEscape(), "without an owner Escape does nothing")
}
Test("workflow owner: Escape stops a running wait and command (a5-owner)", _A5O_Escape)

_A5O_WatchEscape() {
	Event := HookDispatcherConst.EVT_KB_DOWN
	Callback := (*) => 0
	Log := _A5P_Log(() => _WorkflowWatchEscape(Callback))
	try {
		Count := 0
		for Subscriber in HookDispatcher._subscribers[Event]
			Count += Subscriber == Callback
		AssertEqual(1, Count, "the keyboard hook's key-down is watched")
		AssertEqual("Workflows", HookDispatcher._subscriber_names[Event . ":" . ObjPtr(Callback)])
	} finally HookDispatcher.Unregister(Event, Callback)
}
Test("workflow owner: Escape is watched on the keyboard hook (a5-owner)", _A5O_WatchEscape)

; The real Windows ports, without touching the disk or running anything.
_A5O_RealPorts() {
	global _ConfigDir
	WorkflowsStop()
	Saved := _ConfigDir
	Folder := _A5O_Folder()
	Watched := []
	Log := ""
	try {
		_ConfigDir := Folder
		Log := _A5P_Log(() => WorkflowsInit(Map("watch_escape", (Callback) => Watched.Push(Callback))))
		Owner := WorkflowsInit()
		AssertContains(Log, "Workflow owner initialized.")
		AssertEqual(1, Watched.Length)
		Ports := Owner.Effects.Ports
		Expected := Map("send_shortcut", _WorkflowSendShortcut, "type_text", _WorkflowTypeText, "after", _WorkflowAfter,
			"open", _WorkflowOpen, "focus_app", _WorkflowFocusApp, "clipboard_get", _WorkflowClipboardGet,
			"clipboard_set", _WorkflowClipboardSet, "mouse_move", _WorkflowMouseMove, "mouse_click", _WorkflowMouseClick,
			"run_action", _WorkflowRunAction, "menu_command", _WorkflowMenuCommand, "notify", _WorkflowNotify,
			"shell", _WorkflowShell, "app_front", _WorkflowAppFront)
		for Name, Port in Expected
			AssertTrue(Ports[Name] == Port, "the Windows port " . Name)
		Screen := Ports["screen"]
		AssertTrue(Screen is WorkflowScreen, "with the screen services")
		Timeouts := WorkflowRegistryTimeouts()
		AssertEqual(Timeouts["wait_for_poll_ms"], Screen.Options["poll_ms"])
		AssertEqual(WorkflowsModule.Matcher["threshold"], Screen.Options["threshold"])
		AssertEqual(WorkflowsModule.Matcher["text_max_distance"], Screen.Options["text_max_distance"])
		AssertEqual(Timeouts["wait_max_ms"], Owner.Store.Timings["wait_max_ms"])
		AssertEqual(Folder . "\workflows.json", Owner.Store.WorkflowsPath())
		AssertEqual(0, Owner.Choices().Length, "no file is an empty list")
		Owner.Store.Save(JsonParseLossless(_TWFR_File("[]")["C:\cfg\workflows.json"]))
		AssertEqual("Mine", Owner.Choices()[1]["label"], "saved to the config folder and read back")
	} finally {
		WorkflowsStop()
		_ConfigDir := Saved
		DirDelete(Folder, true)
	}
}
Test("workflow owner: the driver builds it over the Windows ports (a5-owner)", _A5O_RealPorts)

_A5O_Timeouts() {
	Timeouts := WorkflowRegistryTimeouts()
	AssertEqual(5, Timeouts.Count)
	for Key in ["step_timeout_ms", "screen_step_timeout_ms", "shell_timeout_ms", "wait_max_ms", "wait_for_poll_ms"]
		AssertEqual(TimingsGet("workflows", Key), Timeouts[Key], Key)
	Saved := WorkflowsModule.Catalogue
	try {
		WorkflowsModule.Catalogue := 0
		Catalogue := WorkflowCatalogue()
		AssertTrue(Catalogue["limits"]["file_bytes"] > 0, "steps.json is read")
		AssertTrue(WorkflowCatalogue() == Catalogue, "once")
	} finally WorkflowsModule.Catalogue := Saved
}
Test("workflow owner: its deadlines and catalogue come from the registry (a5-owner)", _A5O_Timeouts)




; ============================================
; ============================================
; ======= 3/ Bindings and hotstrings =========
; ============================================
; ============================================

_A5O_Binding() {
	global GestureActionParameters
	_A5O_WithOwner(_TWFR_File('[{"kind":"notify","text":"bound"}]'), _A5O_BindingBody)
}
_A5O_BindingBody(Owner, World, Overrides) {
	global GestureActionParameters
	Key := GestureActionParameterKey("a5_binding", "run_workflow")
	Log := _A5P_Log(() => AssertFalse(WorkflowsRunBinding("a5_binding"), "nothing is stored"))
	AssertContains(Log, "run_workflow ignored for binding 'a5_binding'")
	try {
		GestureActionParameters[Key] := "wf_1"
		AssertTrue(WorkflowsRunBinding("a5_binding"), "a stored workflow is scheduled")
		AssertEqual(0, World.Calls.Length, "on the next timer turn")
		AssertTrue(_A5P_Wait(() => World.Calls.Length > 0))
		AssertEqual("notify:bound", World.Calls[1])
	} finally GestureActionParameters.Delete(Key)
	AssertTrue(WorkflowParameterIsValid("wf_1"))
	AssertFalse(WorkflowParameterIsValid(""))
	AssertFalse(WorkflowParameterIsValid("no such id"))
}
Test("workflow owner: a binding runs its stored workflow (a5-owner)", _A5O_Binding)

_A5O_EntryAction() {
	Ran := []
	Ports := Map("run_workflow", (Fields) => (Ran.Push("workflow:" . Fields["id"]), true),
		"execute", (Action) => (Ran.Push("action:" . Action), true),
		"parameter_spec", (Action) => Action == "open_url" ? "url" : "")
	AssertTrue(WorkflowsRunEntryAction(Map("action", "run_workflow", "workflow", "wf_1"), Ports))
	AssertTrue(WorkflowsRunEntryAction(Map("action", "select_all"), Ports))
	AssertEqual("workflow:wf_1", Ran[1])
	AssertEqual("action:select_all", Ran[2])
	Log := _A5P_Log(() => AssertFalse(WorkflowsRunEntryAction(Map("action", "open_url"), Ports)))
	AssertContains(Log, "The action 'open_url' of a hotstring did not run: ")
	AssertEqual(2, Ran.Length, "an action that needs a value is not run")
	Log := _A5P_Log(() => AssertFalse(WorkflowsRunEntryAction(Map("action", "select_all"),
		Map("execute", (Action) => false))))
	AssertContains(Log, "The action 'select_all' of a hotstring did not run: refused.")
	_A5O_DefaultExecutor()
	_A5O_WithOwner(_TWFR_File('[{"kind":"notify","text":"entry"}]'), _A5O_EntryBody)
}
; select_all through the real gesture executor, its keys recorded.
_A5O_DefaultExecutor() {
	global _AHK_SendBatch, _AHK_SendEvent
	Saved := [_AHK_SendBatch, _AHK_SendEvent]
	Sent := []
	try {
		_AHK_SendBatch := (Keys) => (Sent.Push(Keys), 0)
		_AHK_SendEvent := (Keys) => (Sent.Push(Keys), 0)
		AssertTrue(WorkflowsRunEntryAction(Map("action", "select_all")), "the gesture executor by default")
		AssertTrue(_A5P_Wait(() => Sent.Length > 0), "it pressed its keys")
	} finally {
		_AHK_SendBatch := Saved[1], _AHK_SendEvent := Saved[2]
	}
}
_A5O_EntryBody(Owner, World, Overrides) {
	AssertTrue(WorkflowsRunEntryAction(Map("action", "run_workflow", "workflow", "wf_1")), "the owner by default")
	AssertEqual("notify:entry", World.Calls[1])
}
Test("workflow owner: a hotstring's action runs a workflow or a plain action (a5-owner)", _A5O_EntryAction)
