; tests/unit/shortcuts/engine/workflows/test_editor_host_messages.ahk

; ==============================================================================
; MODULE: User Workflows Editor Messages (Windows)
; DESCRIPTION:
; Drives every message of workflows/engine/editor_host.ahk over recording
; ports: what the page is told, what is written and what is refused when a
; file, a picked path, an image or a message is wrong or the user cancels.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; The runner harness's owner behind recording window ports; Given holds the
; answers of the pickers and readers.
_A5H_Host(Files := 0, Given := 0) {
	H := _TWFR_Harness(Files is Map ? Files : Map())
	World := H.World
	World.Pushed := [], World.Written := Map(), World.Closed := 0, World.Asked := [], World.WriteOk := true
	Given := Given is Map ? Given : Map()
	Ports := Map("owner", H.Owner,
		"push", (Name, Json) => World.Pushed.Push({ Name: Name, Json: Json }),
		"strings", () => Map("k", "v"), "actions", () => [], "menu_items", () => [],
		"pick_parameter", (Action, Value, Done) => (World.Asked.Push(Action), Done.Call("picked")),
		"catalogue_json", () => "{}", "vocabulary_json", () => "[]",
		"pick_save_file", (Name) => (World.Asked.Push("save:" . Name), Given.Get("save", "")),
		"pick_open_file", (Kind) => (World.Asked.Push("open:" . Kind), Given.Get("path", "")),
		"read_text", (Path) => (World.Asked.Push("text:" . Path), Given.Get("text", 0)),
		"read_bytes", (Path) => (World.Asked.Push("bytes:" . Path), Given.Get("bytes", 0)),
		"write_text", (Path, Text) => (World.Written[Path] := Text, World.WriteOk),
		"close", () => World.Closed += 1)
	return { Host: WorkflowEditorHost(Ports), World: World, Owner: H.Owner, Ports: Ports }
}

_A5H_Send(T, Json) {
	return T.Host.OnMessage(JsonParseLossless(Json))
}

; The decoded payloads pushed to one page function.
_A5H_Pushes(T, Name) {
	Found := []
	for Push in T.World.Pushed
		if Push.Name == Name
			Found.Push(JsonParseLossless(Push.Json))
	return Found
}

; The single thing the page was told, checked by name.
_A5H_Only(T, Name) {
	AssertEqual(1, T.World.Pushed.Length, "the page is told once")
	AssertEqual(Name, T.World.Pushed[1].Name)
	return JsonParseLossless(T.World.Pushed[1].Json)
}

; A document holding wf_1 with these steps, as JSON.
_A5H_Doc(StepsJson, Origin := "local") {
	return _TWFR_File(StepsJson, Origin)["C:\cfg\workflows.json"]
}

_A5H_AssertRefusal(Payload, Reason, Path) {
	global JSON_FALSE
	AssertTrue(Payload["ok"] == JSON_FALSE)
	AssertEqual(Reason, Payload["reason"])
	AssertEqual(Path, Payload["path"])
}




; ============================================
; ============================================
; ======= 2/ Ready and save ==================
; ============================================
; ============================================

_A5H_Ready() {
	global JSON_TRUE, JSON_FALSE
	Doc := '{"schema_version":1,"workflows":[{"id":"sh","name":"S","origin":"import","steps":[{"kind":"shell","command":"ver"}]},'
		. '{"id":"plain","name":"P","origin":"local","steps":[{"kind":"notify","text":"a"}]}]}'
	T := _A5H_Host(Map("C:\cfg\workflows.json", Doc))
	T.Owner.Store.Approve("sh", WorkflowShellDigest(T.Owner.Store.Find("sh"), WorkflowCatalogue()))
	_A5H_Send(T, '{"action":"ready"}')
	Data := _A5H_Only(T, "initData")
	AssertTrue(Data["approved"]["sh"] == JSON_TRUE, "an approved workflow shows as approved")
	AssertTrue(Data["approved"]["plain"] == JSON_FALSE, "one without a command is not")
	AssertEqual(2, Data["doc"]["workflows"].Length)
	AssertEqual("v", Data["strings"]["k"])
	AssertEqual(0, Data["actions"].Length)
	AssertEqual(0, Data["menu_items"].Length)
	AssertEqual(0, Data["vocabulary"].Length)
	AssertEqual(0, Data["catalogue"].Count)
	T := _A5H_Host(Map("C:\cfg\workflows.json", '{"schema_version":1,"workflows":[{"id":"a"}]}'))
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"ready"}'))
	AssertContains(Log, "workflows.json is invalid (missing_field at /workflows/0/name): the editor opens empty.")
	Data := _A5H_Pushes(T, "initData")[1]
	AssertEqual(0, Data["doc"]["workflows"].Length, "an invalid file opens empty")
	AssertEqual(0, Data["approved"].Count)
	_A5H_AssertRefusal(_A5H_Pushes(T, "onSaved")[1], "missing_field", "/workflows/0/name")
}
Test("workflows editor: ready tells the approvals and an invalid file (a5-editor)", _A5H_Ready)

_A5H_Save() {
	global JSON_TRUE, JSON_FALSE
	T := _A5H_Host()
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"save","doc":{"schema_version":1,"workflows":[{"id":"a"}]}}'))
	_A5H_AssertRefusal(_A5H_Only(T, "onSaved"), "missing_field", "/workflows/0/name")
	AssertContains(Log, "The editor's workflows were refused (missing_field at /workflows/0/name).")
	AssertFalse(T.World.Files.Has("C:\cfg\workflows.json"))
	T := _A5H_Host()
	Bound := []
	Slot := _WorkflowEditorCreationSlot()
	Saved := Slot.Pending
	try {
		Log := _A5P_Log(() => WorkflowEditorWatchCreation((Id) => Bound.Push(Id), T.Owner.Store))
		AssertFalse(InStr(Log, "replaces the waiting one") && !IsObject(Saved))
		Log := _A5P_Log(() => WorkflowEditorWatchCreation((Id) => Bound.Push("2:" . Id), T.Owner.Store))
		AssertContains(Log, "A newer « New workflow » request replaces the waiting one.")
		Log := _A5P_Log(() => _A5H_Send(T, '{"action":"save","doc":' . _A5H_Doc("[]") . '}'))
		AssertContains(Log, "Saved 1 workflow(s) from the editor.")
		AssertContains(Log, "The new workflow wf_1 is bound where it was asked for.")
		Told := _A5H_Only(T, "onSaved")
		AssertTrue(Told["ok"] == JSON_TRUE)
		AssertTrue(Told["approved"]["wf_1"] == JSON_FALSE)
		AssertEqual(1, Bound.Length, "the latest request only")
		AssertEqual("2:wf_1", Bound[1])
		_A5H_Send(T, '{"action":"save","doc":' . _A5H_Doc("[]") . '}')
		AssertEqual(1, Bound.Length)
	} finally Slot.Pending := Saved
}
Test("workflows editor: a save is written or refused, and binds a new workflow (a5-editor)", _A5H_Save)

_A5H_Watch() {
	Slot := _WorkflowEditorCreationSlot()
	Saved := Slot.Pending
	try {
		AssertThrows(() => WorkflowEditorWatchCreation("nothing", { Load: (*) => 0 }), "a watch needs its callback")
		Bound := []
		; An unreadable list knows no id: the first saved workflow is the new one.
		WorkflowEditorWatchCreation((Id) => Bound.Push(Id), { Load: (*) => 0 })
		WorkflowEditorSettleCreation(Map("workflows", [Map("id", "first"), Map("id", "second")]))
		AssertEqual(1, Bound.Length)
		AssertEqual("first", Bound[1])
		AssertEqual(0, Slot.Pending)
		WorkflowEditorSettleCreation(Map("workflows", [Map("id", "third")]))
		AssertEqual(1, Bound.Length, "nothing waits any more")
	} finally Slot.Pending := Saved
}
Test("workflows editor: a creation watch binds the first new workflow once (a5-editor)", _A5H_Watch)




; ============================================
; ============================================
; ======= 3/ Test run and approval ===========
; ============================================
; ============================================

_A5H_TestRun() {
	for Json in ['{"action":"test_run","id":"wf_1"}', '{"action":"test_run","id":"wf_1","doc":{"workflows":0}}',
			'{"action":"test_run","id":"other","doc":' . _A5H_Doc("[]") . '}',
			'{"action":"test_run","id":"wf_1","doc":{"workflows":[7]}}'] {
		T := _A5H_Host()
		_A5H_Send(T, Json)
		End := _A5H_Only(T, "onRunEnd")
		AssertEqual("failed", End["op"], Json)
		AssertEqual("step_failed", End["reason"])
	}
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"test_run","id":"wf_1","doc":{"workflows":[{"id":"wf_1"}]}}')
	AssertEqual(2, T.World.Pushed.Length)
	_A5H_AssertRefusal(_A5H_Pushes(T, "onSaved")[1], "missing_field", "/name")
	AssertEqual("step_failed", _A5H_Pushes(T, "onRunEnd")[1]["reason"])
	T := _A5H_Host()
	Json := '{"action":"test_run","id":"wf_1","doc":' . _A5H_Doc('[{"kind":"wait","duration_ms":5}]') . '}'
	_A5H_Send(T, Json)
	AssertTrue(T.Owner.IsRunning("wf_1"))
	T.World.Pushed := []
	_A5H_Send(T, Json)
	AssertEqual("already_running", _A5H_Only(T, "onRunEnd")["reason"])
	_A5H_Send(T, '{"action":"close"}')
	AssertFalse(T.Owner.IsRunning(), "closing the window stops the run")
	AssertEqual(1, T.World.Closed)
	_A5H_Send(T, Json)
	_A5H_Send(T, '{"action":"stop"}')
	AssertFalse(T.Owner.IsRunning())
	AssertEqual(1, T.World.Closed, "stop leaves the window open")
}
Test("workflows editor: a test run that cannot start says why (a5-editor)", _A5H_TestRun)

_A5H_Approve() {
	global JSON_TRUE
	Shell := _A5H_Doc('[{"kind":"shell","command":"ver"}]', "import")
	for Json in ['{"action":"approve_shell","id":"wf_1"}',
			'{"action":"approve_shell","id":"no","doc":' . Shell . '}',
			'{"action":"approve_shell","id":"wf_1","doc":{"workflows":[{"id":"wf_1"}]}}',
			'{"action":"approve_shell","id":"wf_1","doc":' . _A5H_Doc('[{"kind":"notify","text":"a"}]') . '}'] {
		T := _A5H_Host()
		_A5H_Send(T, Json)
		AssertEqual(0, T.World.Pushed.Length, Json)
		AssertFalse(T.World.Files.Has("C:\cfg\workflow_approvals.json"), "nothing is approved: " . Json)
	}
	T := _A5H_Host()
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"approve_shell","id":"wf_1","doc":' . Shell . '}'))
	AssertContains(Log, "The user approved the commands and programs of workflow wf_1.")
	Told := _A5H_Only(T, "onSaved")
	AssertTrue(Told["ok"] == JSON_TRUE && Told["approved"]["wf_1"] == JSON_TRUE)
}
Test("workflows editor: only a valid shell workflow can be approved (a5-editor)", _A5H_Approve)




; ============================================
; ============================================
; ======= 4/ Files and images ================
; ============================================
; ============================================

_A5H_Export() {
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"export","doc":{"schema_version":1,"workflows":[{"id":"a"}]}}')
	_A5H_AssertRefusal(_A5H_Only(T, "onSaved"), "missing_field", "/workflows/0/name")
	AssertEqual(0, T.World.Asked.Length, "no file is asked for an invalid document")
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"export","doc":' . _A5H_Doc("[]") . '}')
	AssertEqual("save:workflows.json", T.World.Asked[1])
	AssertEqual(0, T.World.Written.Count, "a canceled export writes nothing")
	T := _A5H_Host(, Map("save", "C:\out.json"))
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"export","doc":' . _A5H_Doc("[]") . '}'))
	AssertContains(Log, "Exported 1 workflow(s).")
	AssertEqual("wf_1", JsonParseLossless(T.World.Written["C:\out.json"])["workflows"][1]["id"])
	AssertEqual(0, T.World.Pushed.Length)
	T.World.WriteOk := false
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"export","doc":' . _A5H_Doc("[]") . '}'))
	AssertContains(Log, "The workflow export could not be written.")
	AssertFalse(InStr(Log, "Exported"))
	_A5H_AssertRefusal(_A5H_Only(T, "onSaved"), "bad_type", "/")
}
Test("workflows editor: an export is written or refused (a5-editor)", _A5H_Export)

_A5H_Import() {
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"import"}')
	AssertEqual(1, T.World.Asked.Length, "a canceled import reads nothing")
	AssertEqual("open:workflows", T.World.Asked[1])
	AssertEqual(0, T.World.Pushed.Length)
	for Text in [0, "not json"] {
		T := _A5H_Host(, Map("path", "C:\in.json", "text", Text))
		_A5H_Send(T, '{"action":"import"}')
		_A5H_AssertRefusal(_A5H_Only(T, "onImported"), "not_object", "/")
		AssertEqual("text:C:\in.json", T.World.Asked[2])
	}
	T := _A5H_Host(, Map("path", "C:\in.json", "text", '{"schema_version":1,"workflows":[{"id":"a"}]}'))
	_A5H_Send(T, '{"action":"import"}')
	_A5H_AssertRefusal(_A5H_Only(T, "onImported"), "missing_field", "/workflows/0/name")
	T := _A5H_Host(, Map("path", "C:\in.json", "text", _A5H_Doc("[]")))
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"import"}'))
	AssertContains(Log, "Imported 1 workflow(s); their commands and programs wait for an approval.")
	AssertFalse(T.World.Files.Has("C:\cfg\workflows.json"), "an import waits for the user's save")
}
Test("workflows editor: an import that cannot be read is refused (a5-editor)", _A5H_Import)

; A file of Size bytes that starts with the PNG signature.
_A5H_Png(Size) {
	Png := Buffer(Size, 0x41)
	for Index, Byte in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
		if Index <= Size
			NumPut("UChar", Byte, Png, Index - 1)
	return Png
}

; What the page is told after picking these bytes.
_A5H_Pick(Bytes) {
	T := _A5H_Host(, Map("path", "C:\img\a.b.png", "bytes", Bytes))
	_A5H_Send(T, '{"action":"pick_image"}')
	AssertEqual("open:png", T.World.Asked[1])
	AssertEqual("bytes:C:\img\a.b.png", T.World.Asked[2])
	return _A5H_Only(T, "onImagePicked")
}

_A5H_Images() {
	global JSON_TRUE, JSON_FALSE
	T := _A5H_Host()
	_A5H_Send(T, '{"action":"pick_image"}')
	AssertEqual(1, T.World.Asked.Length, "a canceled pick reads nothing")
	AssertEqual(0, T.World.Pushed.Length)
	Told := _A5H_Pick(_A5H_Png(8))
	AssertTrue(Told["ok"] == JSON_TRUE, "the signature alone is a PNG")
	AssertEqual("a.b", Told["name"])
	Bad := [0, _A5H_Png(7)]
	loop 8 {
		Png := _A5H_Png(9)
		NumPut("UChar", 0x41, Png, A_Index - 1)
		Bad.Push(Png)
	}
	for Bytes in Bad {
		Log := _A5P_Log(_A5H_Pick.Bind(Bytes))
		Told := _A5H_Pick(Bytes)
		AssertTrue(Told["ok"] == JSON_FALSE, "not a PNG: " . A_Index)
		AssertEqual("bad_image", Told["reason"])
		AssertContains(Log, "The picked image is not a PNG file.")
	}
	Limit := WorkflowCatalogue()["limits"]["image_base64_bytes"]
	; Base64 writes 4 characters for 3 bytes.
	Fits := Limit // 4 * 3
	Told := _A5H_Pick(_A5H_Png(Fits))
	AssertTrue(Told["ok"] == JSON_TRUE, "an image at the bound is taken")
	Told := _A5H_Pick(_A5H_Png(Fits + 3))
	AssertTrue(Told["ok"] == JSON_FALSE)
	AssertEqual("too_long", Told["reason"])
}
Test("workflows editor: only a PNG within the bound is taken (a5-editor)", _A5H_Images)




; ============================================
; ============================================
; ======= 5/ Messages and ports ==============
; ============================================
; ============================================

_A5H_Messages() {
	T := _A5H_Host()
	for Message in ["ready", Map(), Map("action", 3)] {
		Log := _A5P_Log(ObjBindMethod(T.Host, "OnMessage", Message))
		AssertContains(Log, "sent a message without an action")
		AssertFalse(InStr(Log, "unknown action"))
	}
	for Action in ["fly", "READY"] {
		Log := _A5P_Log(_A5H_Send.Bind(T, '{"action":"' . Action . '"}'))
		AssertContains(Log, "sent an unknown action '" . Action . "'.")
	}
	Log := _A5P_Log(() => _A5H_Send(T, '{"action":"stop"}'))
	AssertFalse(InStr(Log, "unknown action"))
	AssertEqual(0, T.World.Pushed.Length)
	AssertEqual(0, T.World.Closed)
	for Json in ['{"action":"pick_parameter","target":3,"value":""}',
			'{"action":"pick_parameter","target":"open_url","value":3}',
			'{"action":"pick_parameter","value":""}', '{"action":"pick_parameter","target":"select_all","value":""}'] {
		Log := _A5P_Log(_A5H_Send.Bind(T, Json))
		AssertContains(Log, "asked for a value no action takes", Json)
	}
	AssertEqual(0, T.World.Asked.Length)
	_A5H_Send(T, '{"action":"pick_parameter","target":"open_url","value":""}')
	Told := _A5H_Only(T, "onParameterPicked")
	AssertEqual("open_url", Told["target"])
	AssertEqual("picked", Told["value"])
}
Test("workflows editor: a message it cannot use changes nothing (a5-editor)", _A5H_Messages)

_A5H_Ports() {
	Ports := _A5H_Host().Ports
	for Name in ["push", "strings", "actions", "pick_parameter", "menu_items", "catalogue_json", "vocabulary_json",
			"pick_save_file", "pick_open_file", "read_text", "read_bytes", "write_text", "close"] {
		Short := Ports.Clone()
		Short.Delete(Name)
		Message := ""
		try WorkflowEditorHost(Short)
		catch ValueError as Err
			Message := Err.Message
		AssertContains(Message, "A workflow editor host needs the port " . Name)
	}
	for Owner in [0, {}] {
		Bad := Ports.Clone()
		Bad["owner"] := Owner
		AssertThrows(() => WorkflowEditorHost(Bad), "a host needs the workflow owner")
	}
}
Test("workflows editor: a host needs every port and the owner (a5-editor)", _A5H_Ports)
