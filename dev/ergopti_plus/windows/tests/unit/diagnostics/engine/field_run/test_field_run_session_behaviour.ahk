; tests/unit/diagnostics/engine/field_run/test_field_run_session_behaviour.ahk

; ==============================================================================
; MODULE: Field Run Session Behaviour Tests (Windows)
; DESCRIPTION:
; A real session over a temporary folder: the readiness receipt, the refused
; requests, each step's result file, the done marker, the runs a reload or a
; crash cut short, and the one notice of an interrupted in-app run. A collector
; reads only these files, so the tests read them back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_FRSB_Folder() {
	static Serial := 0
	Serial += 1
	Folder := A_Temp . "\lw_frsb_" . A_TickCount . "_" . Serial . "_" . Random(1000, 9999)
	DirCreate(Folder)
	return Folder
}

_FRSB_Spec() {
	global _SharedDir
	return FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
}

; A session of two checks and a reload; the poll is far too slow to fire, so a
; test takes requests itself.
_FRSB_Session(Folder, Runners, Pid := 4321, Deadline := 5) {
	Spec := _FRSB_Spec()
	Path := Folder . "\steps.json"
	try FileDelete(Path)
	FileAppend('{"deadline_seconds":{"default":60,"min":30,"max":600},"steps":['
		. '{"id":"first","kind":"field_check","check":"a","deadline_seconds":' . Deadline . '},'
		. '{"id":"driver_reload","kind":"reload","deadline_seconds":5},'
		. '{"id":"last","kind":"field_check","check":"b","deadline_seconds":' . Deadline . '}]}', Path, "UTF-8-RAW")
	Steps := FieldRun_LoadSteps(Path, Spec, Runners)
	return FieldRunSession(Spec, Steps, Folder . "\run", Pid,
		Map("poll_ms", 3600000, "runners", Runners, "reload", () => false, "reload_ms", () => ""))
}

_FRSB_Passing() {
	return Map("a", (Spec, Done) => Done.Call("pass", ["ok"]), "b", (Spec, Done) => Done.Call("pass", ["ok"]))
}

_FRSB_Read(Path) {
	return JsonParse(FSReadUtf8Exact(Path))
}

_FRSB_WaitFor(Path) {
	Started := A_TickCount
	while !FileExist(Path) && (A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(20) ; host-bound: poll interval while another process writes the file
	return FileExist(Path) != ""
}

_FRSB_Send(Session, Text) {
	FileAppend(Text, Session.Path("request"), "UTF-8-RAW")
	Session.Poll()
}

_FRSB_Request(Id, Names := '["first","last"]') {
	return '{"schema":1,"request_id":"' . Id . '","steps":' . Names . '}'
}

_FRSB_Cleanup(Session, Folder) {
	if IsObject(Session)
		try Session.Stop()
	try DirDelete(Folder, true)
}





; ============================
; ============================
; ======= 2/ Readiness =======
; ============================
; ============================

_FRSB_StartAndStop() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, _FRSB_Passing())
		DirCreate(Folder . "\run")
		FileAppend("{}", Session.Path("request"), "UTF-8-RAW")
		Session.Start()
		AssertFalse(FileExist(Session.Path("request")), "a request left by an earlier driver is removed")
		AssertTrue(DirExist(Session.Path("results")) != "")
		Ready := _FRSB_Read(Session.Path("ready"))
		AssertEqual(1, Ready["schema"])
		AssertEqual("windows", Ready["driver"])
		AssertEqual(4321, Ready["pid"])
		AssertEqual(3, Ready["steps"].Length)
		AssertEqual("driver_reload", Ready["steps"][2])
		AssertThrows(() => Session.Start(), "a session starts once")
		Session.Stop()
		AssertFalse(FileExist(Session.Path("ready")), "our own readiness is withdrawn")
		FileAppend('{"pid":999}', Session.Path("ready"), "UTF-8-RAW")
		Session.Stop()
		AssertTrue(FileExist(Session.Path("ready")) != "", "a successor's readiness is left alone")
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: readiness is published and only its own is withdrawn (field-run-session-ready)",
	_FRSB_StartAndStop)





; ===========================
; ===========================
; ======= 3/ Requests =======
; ===========================
; ===========================

_FRSB_Refusals() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, _FRSB_Passing())
		Session.Start()
		_FRSB_Send(Session, "not json")
		Refused := _FRSB_Read(Session.Path("refused"))
		AssertEqual("malformed", Refused["reason"])
		AssertFalse(Refused.Has("request_id"), "a request without a valid id is refused without one")
		AssertFalse(FileExist(Session.Path("request")), "the request is consumed")
		_FRSB_Send(Session, _FRSB_Request("r-unknown", '["nope"]'))
		Refused := _FRSB_Read(Session.Path("refused"))
		AssertEqual("unknown_step", Refused["reason"])
		AssertEqual("r-unknown", Refused["request_id"])
		; A request over the byte bound is never parsed.
		Padding := ""
		loop _FRSB_Spec()["max_request_bytes"]
			Padding .= " "
		_FRSB_Send(Session, _FRSB_Request("r-large") . Padding)
		Refused := _FRSB_Read(Session.Path("refused"))
		AssertEqual("malformed", Refused["reason"])
		AssertFalse(Refused.Has("request_id"))
		DirCreate(Session.Path("results") . "\r-taken")
		_FRSB_Send(Session, _FRSB_Request("r-taken"))
		Refused := _FRSB_Read(Session.Path("refused"))
		AssertEqual("duplicate_request", Refused["reason"])
		AssertEqual("r-taken", Refused["request_id"])
		AssertFalse(IsObject(Session.Run), "no refused request starts a run")
		AssertFalse(FileExist(Session.Path("running")))
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: a refused request is consumed and told why (field-run-session-refused)", _FRSB_Refusals)

_FRSB_RunsSteps() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, Map(
			"a", (Spec, Done) => Done.Call("pass", ["fine", "C:\Users\me"]),
			"b", (Spec, Done) => Done.Call("fail", ["broke"])))
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-run"))
		Dir := Session.Path("results") . "\r-run"
		Accepted := _FRSB_Read(Dir . "\accepted.json")
		AssertEqual(4321, Accepted["pid"])
		AssertEqual(60, Accepted["deadline_seconds"])
		AssertEqual(2, Accepted["steps"].Length)
		AssertEqual("last", Accepted["steps"][2])
		AssertTrue(_FRSB_WaitFor(Dir . "\done.json"), "the run finishes")
		First := _FRSB_Read(Dir . "\01_first.json")
		AssertEqual("pass", First["verdict"])
		AssertEqual(1, First["index"])
		AssertEqual("field_check", First["kind"])
		AssertEqual(5000, First["deadline_ms"])
		AssertEqual("fine", First["codes"][1])
		AssertEqual("redacted", First["codes"][2], "a path never reaches the result file")
		AssertEqual("fail", _FRSB_Read(Dir . "\02_last.json")["verdict"])
		Done := _FRSB_Read(Dir . "\done.json")
		AssertEqual(1, Done["counts"]["pass"])
		AssertEqual(1, Done["counts"]["fail"])
		AssertEqual("first", Done["order"][1])
		AssertEqual("fail", Done["verdicts"]["last"])
		AssertContains(FSReadUtf8Exact(Dir . "\done.json"), '"interrupted":false')
		AssertFalse(Done.Has("cause"))
		AssertFalse(FileExist(Session.Path("running")), "the running marker is removed")
		AssertFalse(IsObject(Session.Run), "the session is free for the next request")
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: each step writes its result and the run its done marker (field-run-session-run)",
	_FRSB_RunsSteps)

_FRSB_Undeclared() {
	Folder := _FRSB_Folder()
	Session := 0
	Held := Map()
	try {
		Session := _FRSB_Session(Folder, Map(
			"a", (Spec, Done) => (Held["a"] := Done, Done.Call("maybe", ["x"])),
			"b", _FRSB_RaisingRunner))
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-bad"))
		Dir := Session.Path("results") . "\r-bad"
		AssertTrue(_FRSB_WaitFor(Dir . "\done.json"))
		First := _FRSB_Read(Dir . "\01_first.json")
		AssertEqual("fail", First["verdict"], "an undeclared verdict is a failure")
		AssertEqual("undeclared_verdict", First["codes"][1])
		Last := _FRSB_Read(Dir . "\02_last.json")
		AssertEqual("fail", Last["verdict"])
		AssertEqual("raised", Last["codes"][1])
		Before := FSReadUtf8Exact(Dir . "\01_first.json")
		Held["a"].Call("pass", ["late"])
		AssertEqual(Before, FSReadUtf8Exact(Dir . "\01_first.json"), "a late answer is dropped")
	} finally _FRSB_Cleanup(Session, Folder)
}
_FRSB_RaisingRunner(*) {
	throw Error("runner exploded")
}
Test("field run session: a bad verdict, a raise and a late answer are contained (field-run-session-settle)",
	_FRSB_Undeclared)

_FRSB_Deadlines() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		; One step never answers: its own one-second deadline settles it.
		Session := _FRSB_Session(Folder, Map("a", (*) => 0, "b", (Spec, Done) => Done.Call("pass", [])), 4321, 1)
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-slow"))
		Dir := Session.Path("results") . "\r-slow"
		AssertTrue(_FRSB_WaitFor(Dir . "\done.json"))
		First := _FRSB_Read(Dir . "\01_first.json")
		AssertEqual("timeout", First["verdict"])
		AssertEqual("deadline_1s", First["codes"][1])
		AssertEqual("pass", _FRSB_Read(Dir . "\02_last.json")["verdict"])
		Session.Stop(), Session := 0
		; A request deadline already spent times the next step out without running it.
		Ran := Map("b", 0)
		Holder := Map()
		Session := _FRSB_Session(Folder, Map(
			"a", (Spec, Done) => (Holder["session"].Run.DeadlineTick := A_TickCount - 1, Done.Call("pass", [])),
			"b", (Spec, Done) => (Ran["b"] := 1, Done.Call("pass", []))))
		Holder["session"] := Session
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-spent"))
		Dir := Session.Path("results") . "\r-spent"
		AssertTrue(_FRSB_WaitFor(Dir . "\done.json"))
		Last := _FRSB_Read(Dir . "\02_last.json")
		AssertEqual("timeout", Last["verdict"])
		AssertEqual("request_deadline", Last["codes"][1])
		AssertEqual(0, Ran["b"], "the runner of an expired step is never called")
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: a step deadline and a spent request deadline time out (field-run-session-deadline)",
	_FRSB_Deadlines)

_FRSB_StopMidRun() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, Map("a", (*) => 0, "b", (*) => 0))
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-cut"))
		; A second request while a run is going stays for later.
		FileAppend(_FRSB_Request("r-next"), Session.Path("request"), "UTF-8-RAW")
		Session.Poll()
		AssertTrue(FileExist(Session.Path("request")) != "", "a busy session takes no request")
		AssertEqual(0, Session.CancelInApp(), "a collector's run cannot be cancelled from the menu")
		Session.Stop(FieldRun_ShutdownCause("Reload"))
		Dir := Session.Path("results") . "\r-cut"
		Done := _FRSB_Read(Dir . "\done.json")
		AssertContains(FSReadUtf8Exact(Dir . "\done.json"), '"interrupted":true')
		AssertEqual("reload", Done["cause"]["kind"])
		AssertEqual("reload", Done["cause"]["reason"])
		AssertEqual("first", Done["cause"]["step"], "the step it stopped in")
		AssertEqual(0, Done["order"].Length)
		AssertFalse(FileExist(Session.Path("running")))
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: stopping a run closes it with its cause and step (field-run-session-stop)",
	_FRSB_StopMidRun)

_FRSB_StopUnknownCause() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, Map("a", (*) => 0, "b", (*) => 0))
		Session.Start()
		_FRSB_Send(Session, _FRSB_Request("r-unknown-cause"))
		Session.Stop()
		Done := _FRSB_Read(Session.Path("results") . "\r-unknown-cause\done.json")
		AssertEqual("unknown", Done["cause"]["kind"])
		AssertEqual("unknown", Done["cause"]["reason"])
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: a stop without a cause says unknown (field-run-session-stop-unknown)",
	_FRSB_StopUnknownCause)
