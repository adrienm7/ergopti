; tests/unit/diagnostics/ui/healthcheck/test_collection_rules.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Rules
; DESCRIPTION:
; Which progress rows and archive receipts are believed, which actions a
; session still accepts and what the guided check records.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on a session in its own synthetic folder, without a worker.
_HCCO_With(Body) {
	D := DiagnosticCollectionWindows()
	Root := A_Temp . "\hc-collection-rules-" . D.Id
	D.Directory := Root . "\" . D.Id
	D.Archive := D.Directory . ".zip"
	DirCreate(D.Directory)
	try Body.Call(D)
	finally {
		D.Terminal := true
		D.RetireCallbacks()
		try DirDelete(Root, true)
	}
}

_HCCO_Progress(D, Rows := 0) {
	return Map("schema_version", 1, "session_id", D.Id, "phase", "guided", "completed",
		Rows is Array ? Rows.Length : 0, "total", D.Contract["checks"].Length, "results", Rows is Array ? Rows : [])
}

_HCCO_Row(D, Status := "UNRUN", Evidence := "unexecuted", Index := 1) {
	return Map("id", D.Contract["checks"][Index], "status", Status, "evidence_class", Evidence)
}

_HCCO_Accept(D, Row) {
	D.AcceptProgress(_HCCO_Progress(D, [Row]))
}

_HCCO_Census(D) {
	Refuse(Key, Value) {
		Value_ := _HCCO_Progress(D)
		Value_[Key] := Value
		AssertThrows(() => D.AcceptProgress(Value_), Key)
	}
	Refuse("schema_version", 2)
	Refuse("schema_version", "1")
	Refuse("session_id", StrUpper(D.Id))
	Refuse("phase", "retiring")
	Refuse("results", "x")
	Refuse("completed", "0")
	Refuse("total", D.Contract["checks"].Length + 1)
	for Bad in [_HCCO_Row(D, "nope"), _HCCO_Row(D, "UNRUN", "nope"), Map("id", "nope"), "row"]
		AssertThrows(_HCCO_Accept.Bind(D, Bad))
	AssertThrows(() => D.AcceptProgress(_HCCO_Progress(D, [_HCCO_Row(D), _HCCO_Row(D)])), "duplicate id")
	AssertThrows(() => D.AcceptProgress("x"))
	AssertEqual("collecting", D.Result["phase"], "a refused progress changes nothing")
	AssertTrue(D.AcceptProgress(_HCCO_Progress(D, [_HCCO_Row(D), _HCCO_Row(D, , , 2)])))
	AssertEqual(2, D.Result["completed"])
	AssertEqual("guided", D.Result["phase"])
	AssertFalse(D.Result["folder_available"])
	D.ProgressFault := true
	AssertTrue(D.AcceptProgress(_HCCO_Progress(D)))
	AssertEqual(2, D.Result["completed"], "a faulted session keeps its own result")
}
Test("diagnostics collection: only an exact progress census is shown (healthcheck-collection-census)",
	(*) => _HCCO_With(_HCCO_Census))

_HCCO_Ack(D) {
	FileAppend("bytes", D.Archive, "UTF-8-RAW")
	return Map("schema_version", 1, "session_id", D.Id, "archive_committed", true, "bytes", FileGetSize(D.Archive),
		"sha256", CryptoSha256Bytes(FileRead(D.Archive, "RAW")))
}

_HCCO_Acknowledge(Key, Value, D) {
	Ack := _HCCO_Ack(D)
	if Key == "extra"
		Ack["extra"] := 1
	else
		Ack[Key] := Value
	D.Completed(0, _HC_ValueToJson(Ack), "")
	AssertEqual("failed", D.Result["phase"], Key)
	AssertEqual(0, D.Result["archive_created"], Key)
}
for _HCCO_Case in [["schema_version", 2], ["session_id", "foreign"], ["archive_committed", false],
	["bytes", 4], ["bytes", "5"], ["sha256", "0"], ["extra", 1]]
	Test("diagnostics collection: an inexact archive receipt is refused, " . _HCCO_Case[1] . " " . A_Index
		. " (healthcheck-collection-ack)", _HCCO_With.Bind(_HCCO_Acknowledge.Bind(
		_HCCO_Case[1], _HCCO_Case[2])))

_HCCO_Terminal(D) {
	AssertFalse(D.OpenFolder(), "nothing opens before retirement")
	AssertFalse(D.RetireCallbacks())
	D.Completed(0, "not json", "")
	AssertEqual("failed", D.Result["phase"])
	AssertEqual(0, D.Result["owner_pending"])
	AssertEqual(1, D.Result["folder_available"])
	AssertFalse(D.SkipGuided())
	AssertFalse(D.Guided())
	AssertFalse(D.SubmitGuided())
	AssertEqual(0, D.Exit("Exit", 0))
	D.Result["folder_available"] := false
	AssertFalse(D.OpenFolder())
	D.Result["archive_created"] := true
	AssertFalse(D.OpenFolder(), "a removed archive is not opened")
	D.Result["partial_retained"] := 0
}
Test("diagnostics collection: a retired session accepts no further action (healthcheck-collection-retired)",
	(*) => _HCCO_With(_HCCO_Terminal))

_HCCO_Failure(Reason, Partial, D) {
	D.Write("archive-error.json", Map("session_id", D.Id, "reason", Reason, "partial_retained", Partial))
	D.Completed(1, "", "")
	if Reason == "archive_creation_failed"
		AssertEqual(Partial, D.Result["partial_retained"])
	else
		AssertFalse(D.Result.Has("partial_retained"))
}
for _HCCO_Case in [["archive_creation_failed", 1], ["archive_creation_failed", 0], ["other", 1]]
	Test("diagnostics collection: the archive failure receipt " . A_Index . " (healthcheck-collection-failure)",
		_HCCO_With.Bind(_HCCO_Failure.Bind(_HCCO_Case[1], _HCCO_Case[2])))

_HCCO_Write(D) {
	D.Contract["max_output_bytes"] := 4
	D.Write("a.json", [1])
	AssertEqual("[1]`n", FileRead(D.Directory . "\a.json", "UTF-8"))
	D.Write("b.json", [11])
	AssertEqual("[11]`n", FileRead(D.Directory . "\b.json", "UTF-8"), "exactly the bound")
	AssertThrows(() => D.Write("c.json", [111]))
	AssertFalse(FileExist(D.Directory . "\c.json"))
	AssertTrue(D.Contains(["a", "b"], "b"))
	AssertFalse(D.Contains(["a"], "b"))
}
Test("diagnostics collection: a control file is bounded by the contract (healthcheck-collection-write)",
	(*) => _HCCO_With(_HCCO_Write))

_HCCO_Guided(D) {
	AssertFalse(D.Guided(), "only the guided phase asks for input")
	AssertFalse(D.SubmitGuided())
	D.Editor := {Value: D.Contract["fixture"]}
	D.Visual := {Value: 1}
	Cases := [[2, 2, "PASS"], [1, 2, "FAIL"], [2, 0, "FAIL"]]
	for Item in Cases {
		D.Holds := Map("Ctrl", Item[1], "Shift", Item[2])
		D.Gui := {Destroy: (*) => 0}
		AssertTrue(D.SubmitGuided())
		Receipt := JsonParse(FileRead(D.Directory . "\physical.json", "UTF-8"))
		AssertEqual(Item[3], Receipt["physical_text"])
		AssertEqual("PASS", Receipt["physical_display"])
		AssertEqual(0, D.Gui)
	}
	D.Holds := Map("Ctrl", 2, "Shift", 2)
	D.Editor.Value := D.Contract["fixture"] . "x"
	D.Visual.Value := 0
	D.Gui := {Destroy: (*) => 0}
	D.SubmitGuided()
	Receipt := JsonParse(FileRead(D.Directory . "\physical.json", "UTF-8"))
	AssertEqual("FAIL", Receipt["physical_text"])
	AssertEqual("SKIP", Receipt["physical_display"])
}
Test("diagnostics collection: the guided check passes only the exact text and modifiers (healthcheck-collection-guided)",
	(*) => _HCCO_With(_HCCO_Guided))
