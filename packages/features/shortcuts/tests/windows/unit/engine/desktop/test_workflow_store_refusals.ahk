; tests/unit/shortcuts/engine/desktop/test_workflow_store_refusals.ahk

; ==============================================================================
; MODULE: Workflow Store Refusals
; DESCRIPTION:
; What shortcuts/engine/workflows/runner.ahk answers around workflows.json and
; the approvals file: a file that is too long, not JSON or invalid is refused
; by reason and path, a broken approvals file raises instead of approving, and
; nothing is written for a refused approval or save. Also the notice texts'
; placeholders and the readable step path.
; ==============================================================================

#Requires AutoHotkey v2.0




_TWST_Store(Files, Catalogue := 0) {
	Written := []
	Store := WorkflowStore(Map("path", (Name) => "C:\cfg\" . Name, "read", (Path) => Files.Get(Path, 0),
		"write", (Path, Text) => (Written.Push(Path), Files[Path] := Text),
		"catalogue", IsObject(Catalogue) ? Catalogue : WorkflowCatalogue(), "timings", Map("wait_max_ms", 600000)))
	return { Store: Store, Written: Written, Files: Files }
}

; The error Fn raises, with its class, message and the function it names.
_TWST_Raises(Fn, Class, Message, What) {
	try Fn.Call()
	catch Any as Err {
		AssertEqual(Class, Type(Err), Message)
		AssertEqual(Message, Err.Message)
		AssertContains(Err.What, What, "the error names the function that refused")
		return
	}
	Assert(false, "nothing was raised: " . Message)
}

_TWST_Build(Ports) {
	return WorkflowStore(Ports)
}

_TWST_Construction() {
	Full := Map("path", (*) => 0, "read", (*) => 0, "write", (*) => 0,
		"catalogue", WorkflowCatalogue(), "timings", Map())
	_TWST_Raises(_TWST_Build.Bind(0), "TypeError", "A workflow store needs its ports.", "__New")
	Partial := Full.Clone()
	Partial.Delete("write")
	_TWST_Raises(_TWST_Build.Bind(Partial), "ValueError", "A workflow store needs the port write.", "__New")
	for Name in ["catalogue", "timings"] {
		Partial := Full.Clone()
		Partial.Delete(Name)
		_TWST_Raises(_TWST_Build.Bind(Partial), "ValueError",
			"A workflow store needs the catalogue and the check timings.", "__New")
	}
}
Test("workflow store: a store without a port or its rules is refused (workflow-store)", _TWST_Construction)

_TWST_Absent() {
	World := _TWST_Store(Map())
	AssertEqual("C:\cfg\workflows.json", World.Store.WorkflowsPath())
	AssertEqual("C:\cfg\workflow_approvals.json", World.Store.ApprovalsPath())
	Refusal := "stale"
	Doc := World.Store.Load(&Refusal)
	AssertEqual(0, Refusal, "an absent file is no refusal")
	AssertEqual(1, Doc["schema_version"])
	AssertEqual(0, Doc["workflows"].Length)
	Approvals := World.Store.LoadApprovals()
	AssertEqual(1, Approvals["schema_version"])
	AssertEqual(0, Approvals["approvals"].Count)
	AssertEqual("", World.Store.Approval("none"), "nothing is approved")
}
Test("workflow store: absent files are an empty list and no approval (workflow-store)", _TWST_Absent)

_TWST_Refused(Text, Catalogue, Reason) {
	World := _TWST_Store(Map("C:\cfg\workflows.json", Text), Catalogue)
	for Read in [(&R) => World.Store.Load(&R), (&R) => World.Store.Find("x", &R), (&R) => World.Store.Choices(&R)] {
		Refusal := 0
		Answer := Read.Call(&Refusal)
		AssertTrue((Answer is Integer) && Answer == 0, Reason . ": no document")
		AssertEqual(Reason, Refusal["reason"])
		AssertEqual("", Refusal["path"], Reason)
	}
}

_TWST_LoadRefusals() {
	Text := '{"schema_version":1,"workflows":[]}'
	Catalogue := WorkflowCatalogue().Clone()
	Catalogue["limits"] := Catalogue["limits"].Clone()
	Catalogue["limits"]["file_bytes"] := StrLen(Text)
	Doc := _TWST_Store(Map("C:\cfg\workflows.json", Text), Catalogue).Store.Load()
	AssertTrue(Doc is Map, "a file of exactly the bound is read")
	_TWST_Refused(Text . " ", Catalogue, "too_long")
	_TWST_Refused("{broken", 0, "not_object")
	World := _TWST_Store(Map("C:\cfg\workflows.json", Text))
	Found := World.Store.Find("absent")
	AssertTrue((Found is Integer) && Found == 0, "an unknown id is nothing")
}
Test("workflow store: a file too long or not JSON is refused by its reason (workflow-store)", _TWST_LoadRefusals)

_TWST_InvalidDocument() {
	World := _TWST_Store(Map("C:\cfg\workflows.json", '{"schema_version":1,"workflows":5}'))
	Refusal := 0
	Doc := World.Store.Load(&Refusal)
	AssertTrue((Doc is Integer) && Doc == 0, "an invalid file is no document")
	AssertEqual("bad_type", Refusal["reason"])
	AssertEqual("/workflows", Refusal["path"])
}
Test("workflow store: an invalid document is refused at its pointer (workflow-store)", _TWST_InvalidDocument)

_TWST_SaveClearsTheRefusal() {
	World := _TWST_Store(Map())
	Refusal := "stale"
	AssertEqual(true, World.Store.Save(JsonParseLossless('{"schema_version":1,"workflows":[]}'), &Refusal))
	AssertEqual(0, Refusal)
	AssertEqual(1, World.Written.Length)
}
Test("workflow store: a saved document carries no refusal (workflow-store)", _TWST_SaveClearsTheRefusal)

_TWST_Digest() {
	Digest := ""
	loop 64
		Digest .= "a"
	return Digest
}

_TWST_BrokenApprovals() {
	Digest := _TWST_Digest()
	for Text in ["{broken", "[]", '{"schema_version":1}', '{"schema_version":1,"approvals":{},"x":1}',
			'{"x":1,"approvals":{}}', '{"schema_version":"1","approvals":{}}', '{"schema_version":2,"approvals":{}}',
			'{"schema_version":1,"approvals":[]}', '{"schema_version":1,"other":{}}',
			'{"schema_version":1,"approvals":{"a b":"' . Digest . '"}}', '{"schema_version":1,"approvals":{"a":5}}',
			'{"schema_version":1,"approvals":{"a":"short"}}'] {
		World := _TWST_Store(Map("C:\cfg\workflow_approvals.json", Text))
		_TWST_Raises(ObjBindMethod(World.Store, "LoadApprovals"), "Error",
			"The workflow approvals file is not a valid approvals file.", "LoadApprovals")
	}
	World := _TWST_Store(Map("C:\cfg\workflow_approvals.json",
		'{"schema_version":1,"approvals":{"a":"' . Digest . '"}}'))
	AssertEqual(Digest, World.Store.Approval("a"))
	AssertEqual("", World.Store.Approval("b"))
}
Test("workflow store: a broken approvals file raises and approves nothing (workflow-store)", _TWST_BrokenApprovals)

_TWST_RefusedApproval() {
	Digest := _TWST_Digest()
	World := _TWST_Store(Map())
	for Pair in [["a", 5], ["a", "short"], ["a b", Digest]]
		_TWST_Raises(ObjBindMethod(World.Store, "Approve", Pair[1], Pair[2]), "ValueError",
			"A workflow approval needs a workflow id and its shell digest.", "Approve")
	AssertEqual(0, World.Written.Length, "a refused approval writes nothing")
	World.Store.Approve("a", Digest)
	AssertEqual(Digest, World.Store.Approval("a"))
}
Test("workflow store: only an id and a digest are approved (workflow-store)", _TWST_RefusedApproval)

_TWST_Texts() {
	AssertEqual("plain", WorkflowFill("plain", []))
	AssertEqual("a {3} {0} {2} end", WorkflowFill("{1} {3} {0} {2} end", ["a"]), "an unknown slot stays text")
	AssertEqual("{2} b", WorkflowFill("{1} {2}", ["{2}", "b"]), "an inserted value is not filled again")
	for Path in ["", 0]
		AssertEqual("?", WorkflowReadablePath(Path))
	AssertEqual("3 › ✓ 2", WorkflowReadablePath("3.then.2"))
	AssertEqual("3 › ✗ 1", WorkflowReadablePath("3.else.1"))
	AssertEqual("2 › 4", WorkflowReadablePath("2.4"))
}
Test("workflow store: notice texts fill their slots once and name a step (workflow-store)", _TWST_Texts)
