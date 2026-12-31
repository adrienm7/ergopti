; tests/unit/diagnostics/ui/healthcheck/test_collection_start.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Start And Exit
; DESCRIPTION:
; What one collection asks its worker for, who may start the next one, what an
; application exit records and how the guided check window answers.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on a session in its own synthetic folder, then retires whatever it started.
_HCST_With(Body) {
	global _HC_Collection, _HC_CollectionCreating
	Saved := _HC_Collection
	D := DiagnosticCollectionWindows()
	Root := A_Temp . "\hc-collection-start-" . D.Id
	D.Directory := Root . "\missing-parent\" . D.Id
	D.Archive := D.Directory . ".zip"
	try Body.Call(D)
	finally {
		for Session in [D, _HC_Collection] {
			if !IsObject(Session)
				continue
			if IsObject(Session.Task)
				try Session.Task.requestTerminate()
			Session.Terminal := true
			Session.CloseGuided()
			try Session.RetireCallbacks()
		}
		_HC_Collection := Saved, _HC_CollectionCreating := false
		try DirDelete(Root, true)
	}
}

_HCST_Json(Path) {
	return JsonParse(FileRead(Path, "UTF-8"))
}

_HCST_Start(D) {
	Assert(RegExMatch(D.Id, "-diagnostic-[0-9a-f]{32}$"), "the session is named by 16 random bytes: " . D.Id)
	AssertTrue(D.Start())
	Request := _HCST_Json(D.Directory . "\request.json")
	AssertEqual(1, Request["schema_version"])
	AssertEqual(D.ContractPath, Request["contract_path"])
	Listed := ""
	Paths := Map()
	for Component in Request["components"] {
		Listed .= Component["id"] . " "
		Paths[Component["id"]] := Component["path"]
	}
	AssertEqual("driver runtime native_owner native_manifest collector contract ", Listed)
	AssertEqual(A_ScriptFullPath, Paths["driver"])
	AssertEqual(A_AhkPath, Paths["runtime"])
	AssertEqual(D.Worker, Paths["collector"])
}
Test("diagnostics collection: the worker is told what to measure (healthcheck-collection-start)",
	(*) => _HCST_With(_HCST_Start))

_HCST_Refused(D) {
	DirCreate(D.Directory)
	AssertFalse(D.Start(), "a session never adopts a folder it did not create")
	AssertEqual("failed", D.Result["phase"])
	AssertEqual(0, D.Result["archive_created"])
	AssertEqual(0, D.Result["owner_pending"])
	AssertEqual(0, D.ExitCallback, "the exit veto is withdrawn")
}
Test("diagnostics collection: a refused start keeps nothing (healthcheck-collection-start-refused)",
	(*) => _HCST_With(_HCST_Refused))

_HCST_Owner(D) {
	global _HC_Collection, _HC_CollectionCreating
	_HC_Collection := D
	AssertFalse(HealthCheck_CollectWindows(), "a live session is not replaced")
	AssertTrue(_HC_Collection == D)
	D.Terminal := true
	_HC_CollectionCreating := true
	AssertFalse(HealthCheck_CollectWindows(), "nor while one is being created")
	_HC_CollectionCreating := false
	D.DefineProp("RetireCallbacks", {Call: (*) => false})
	AssertFalse(HealthCheck_CollectWindows(), "an unretired session keeps its place")
	AssertTrue(_HC_Collection == D)
	AssertFalse(_HC_CollectionCreating)
	D.DefineProp("RetireCallbacks", {Call: _HCST_Throws})
	AssertFalse(HealthCheck_CollectWindows())
	AssertTrue(_HC_Collection == D)
	AssertFalse(_HC_CollectionCreating)
	D.DefineProp("RetireCallbacks", {Call: (*) => true})
	AssertTrue(HealthCheck_CollectWindows())
	AssertTrue(_HC_Collection != D, "a retired session is replaced")
	Assert(FileExist(_HC_Collection.Directory . "\request.json"))
	Made := _HC_Collection.Directory
	_HC_Collection.Task.requestTerminate()
	try DirDelete(Made, true)
}
_HCST_Throws(*) {
	throw Error("synthetic retirement refusal")
}
Test("diagnostics collection: only a retired session is replaced (healthcheck-collection-owner)",
	(*) => _HCST_With(_HCST_Owner))

; A failure nobody could log is raised, the first one.
_HCST_Unlogged(D) {
	global _HC_Collection, _HC_CollectionCreating
	Unlogged := (Ask) => _LXO_Message(() => _LXO_With(LoggerError, _CWRU_Throw.Bind("no log"), Ask))
	D.DefineProp("RetireCallbacks", {Call: _HCST_Throws})
	_HC_Collection := D, D.Terminal := true
	AssertEqual("synthetic retirement refusal", Unlogged(HealthCheck_CollectWindows))
	AssertTrue(_HC_Collection == D)
	AssertFalse(_HC_CollectionCreating)
	D.Terminal := false
	DirCreate(D.Directory)
	Refusal := _LXO_Message(FSCreateDirectoryExclusiveStrict.Bind(D.Directory))
	AssertTrue(Refusal != "")
	AssertEqual(Refusal, Unlogged(() => D.Start()))
	AssertTrue(D.Terminal)
}
Test("diagnostics collection: a failure the log refuses is raised (healthcheck-collection-unlogged)",
	(*) => _HCST_With(_HCST_Unlogged))

_HCST_Grace(D) {
	DirCreate(D.Directory)
	D.Task := {requestTerminate: (*) => false}
	D.Cancel()
	D.CancelTick := A_TickCount - D.Contract["retirement_grace_ms"] - 1
	D.Tick()
	AssertEqual("cleanup_pending", D.Result["phase"])
	AssertFalse(D.Terminal)
}
Test("diagnostics collection: a worker that will not stop stays pending (healthcheck-collection-grace)",
	(*) => _HCST_With(_HCST_Grace))

_HCST_Utf8Bound(D) {
	DirCreate(D.Directory)
	D.Contract["max_output_bytes"] := 6
	Accented := Chr(233)
	D.Write("a.json", [Accented])
	AssertEqual(6, FileGetSize(D.Directory . "\a.json") - 1, "the bound counts bytes")
	AssertThrows(() => D.Write("b.json", [Accented . "x"]))
}
Test("diagnostics collection: the control bound counts UTF-8 bytes (healthcheck-collection-utf8)",
	(*) => _HCST_With(_HCST_Utf8Bound))

_HCST_Fields(D) {
	Base := Map("schema_version", 1, "session_id", D.Id, "phase", "guided", "completed", 0,
		"total", D.Contract["checks"].Length, "results", [])
	for Key in ["schema_version", "session_id", "phase", "completed", "total", "results"] {
		Partial := Base.Clone()
		Partial.Delete(Key)
		AssertThrows(_HCST_Accept.Bind(D, Partial), Key)
	}
	AssertEqual("collecting", D.Result["phase"])
}
_HCST_Accept(D, Value) {
	D.AcceptProgress(Value)
}
Test("diagnostics collection: a progress with a missing field is refused (healthcheck-collection-fields)",
	(*) => _HCST_With(_HCST_Fields))

_HCST_Digest(Change, D) {
	DirCreate(D.Directory)
	FileAppend("bytes", D.Archive, "UTF-8-RAW")
	Ack := Map("schema_version", 1, "session_id", D.Id, "archive_committed", 1, "bytes", 5,
		"sha256", CryptoSha256Bytes(FileRead(D.Archive, "RAW")))
	if Change == "digest"
		Ack["sha256"] := CryptoSha256Bytes(FileRead(A_AhkPath, "RAW"))
	else if Change == "text"
		Ack["archive_committed"] := "1"
	D.Completed(0, _HC_ValueToJson(Ack), "")
	AssertEqual(Change == "" ? "completed" : "failed", D.Result["phase"])
	AssertEqual(Change == "" ? 1 : 0, D.Result["archive_created"])
}
for _HCST_Case in ["", "digest", "text"]
	Test("diagnostics collection: the archive receipt must match its bytes " . A_Index
		. " (healthcheck-collection-digest)", _HCST_With.Bind(_HCST_Digest.Bind(_HCST_Case)))

_HCST_Exit(D) {
	DirCreate(D.Directory)
	D.Task := {requestTerminate: (*) => true}
	AssertEqual(0, D.Exit("Exit", 0))
	Receipt := _HCST_Json(D.Directory . "\host-exit.json")
	AssertEqual(1, Receipt["schema_version"])
	AssertEqual(D.Id, Receipt["session_id"])
	AssertEqual("SKIP", Receipt["status"])
	AssertEqual("application_exit", Receipt["reason"])
	AssertEqual(1, Receipt["tree_retired"])
	AssertEqual(0, Receipt["archive_acknowledged"])
	FileDelete(D.Directory . "\host-exit.json")
	D.Terminal := true
	AssertEqual(0, D.Exit("Exit", 0))
	AssertFalse(FileExist(D.Directory . "\host-exit.json"), "a retired session records no exit")
}
Test("diagnostics collection: an exit records the retired worker (healthcheck-collection-exit)",
	(*) => _HCST_With(_HCST_Exit))

_HCST_Retire(D) {
	D.Terminal := true
	D.ExitCallback := {}
	AssertThrows(() => D.RetireCallbacks(), "a registration that cannot be removed is reported")
	AssertEqual(0, D.CollectionTimer, "the other one is still removed")
	D.ExitCallback := 0
}
Test("diagnostics collection: a failed callback removal is reported (healthcheck-collection-retire)",
	(*) => _HCST_With(_HCST_Retire))

_HCST_Window(D) {
	DirCreate(D.Directory)
	D.Result["phase"] := "guided"
	AssertTrue(D.Guided())
	Shown := D.Gui
	AssertFalse(D.Guided(), "one guided window at a time")
	Assert(D.Gui == Shown)
	Texts := ""
	Accept := 0
	for Ctrl in Shown {
		if Ctrl.Type == "Text"
			Texts .= Ctrl.Text
		if Ctrl.Type == "Button" && Ctrl.Text == t("common.ok")
			Accept := Ctrl
	}
	AssertContains(Texts, t("healthcheck.collection.guide") . "`n`n" . D.Contract["fixture"])
	D.Editor.Value := D.Contract["fixture"]
	; What the button tells its window once pressed: a click at a place of the screen
	; needs the window in front, which no hosted desktop promises.
	SendMessage(0x111, DllCall("GetDlgCtrlID", "Ptr", Accept.Hwnd, "Int"), Accept.Hwnd, , Shown.Hwnd)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while IsObject(D.Gui) && A_TickCount < Deadline
		Sleep(20) ; host-bound: AutoHotkey runs the button's event after the message
	AssertEqual(0, D.Gui, "the OK button submits and closes")
	AssertEqual("FAIL", _HCST_Json(D.Directory . "\physical.json")["physical_text"],
		"typed text without the two modifiers fails")
}
Test("diagnostics collection: the guided window states the text to type (healthcheck-collection-window)",
	(*) => _HCST_With(_HCST_Window))
