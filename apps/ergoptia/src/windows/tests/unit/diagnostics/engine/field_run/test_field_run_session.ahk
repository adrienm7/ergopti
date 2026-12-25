; tests/unit/diagnostics/engine/field_run/test_field_run_session.ahk

; ==============================================================================
; MODULE: Developer Field Run Session Tests (Windows)
; DESCRIPTION:
; A real session over a temporary folder: readiness, refusals, the files of a
; run, deadlines, late answers and teardown.
; ==============================================================================

#Requires AutoHotkey v2.0

; Two passing runners and one that holds its answer.
_FRS_Make(Box, Steps := unset, Deadline := 600) {
	global _SharedDir
	Folder := A_Temp . "\field_run_session_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	Spec := FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	Text := IsSet(Steps) ? Steps : '[{"id":"one","kind":"field_check","check":"ok","deadline_seconds":5},'
		. '{"id":"two","kind":"field_check","check":"hold","deadline_seconds":7}]'
	FileAppend('{"deadline_seconds":{"default":' . Deadline . ',"min":1,"max":600},"steps":' . Text . '}',
		Folder . "\steps.json", "UTF-8-RAW")
	Runners := Map("ok", (S, Done) => Done.Call("pass", ["fine", "C:\Users\me"]),
		"hold", (S, Done) => Box.Held.Push(Done),
		"raise", _FRS_Raise,
		"odd", (S, Done) => Done.Call("great", ["x"]),
		"none", (S, Done) => Done.Call("skip", "not a list"))
	Box.Folder := Folder
	Box.Spec := Spec
	return FieldRunSession(Spec, FieldRun_LoadSteps(Folder . "\steps.json", Spec, Runners), Folder . "\run", 77,
		Map("poll_ms", 3600000, "runners", Runners, "reload", () => false, "reload_ms", () => ""))
}

_FRS_Raise(*) {
	throw Error("private detail")
}

_FRS_Box() {
	return {Held: [], Folder: "", Spec: 0}
}

_FRS_Wait(Condition) {
	Started := A_TickCount
	while !Condition.Call() && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	return Condition.Call()
}

_FRS_Read(Path) {
	return JsonParse(FSReadUtf8Exact(Path))
}

_FRS_Request(Session, Text) {
	FileAppend(Text, Session.Path("request"), "UTF-8-RAW")
	Session.Handle()
}

_FRS_Done(Session, Box) {
	if Session != 0
		try Session.Stop()
	try DirDelete(Box.Folder, true)
}

_FRS_Readiness() {
	Box := _FRS_Box(), Session := 0
	try {
		Session := _FRS_Make(Box)
		DirCreate(Session.Folder)
		FileAppend("{}", Session.Path("request"), "UTF-8-RAW")
		Session.Start()
		AssertThrows(() => Session.Start(), "one start")
		AssertFalse(FileExist(Session.Path("request")), "a stale request is removed")
		AssertEqual('{"driver":"windows","pid":77,"schema":1,"steps":["one","two"]}' . "`n",
			FSReadUtf8Exact(Session.Path("ready")))
		Session.Stop()
		AssertFalse(FileExist(Session.Path("ready")), "its readiness is withdrawn")
		FileAppend('{"pid":78}', Session.Path("ready"), "UTF-8-RAW")
		Session.Stop()
		AssertTrue(FileExist(Session.Path("ready")) != "", "a successor's readiness stays")
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: it publishes its readiness and withdraws only its own", _FRS_Readiness)

_FRS_Refusals() {
	Box := _FRS_Box(), Session := 0
	try {
		Session := _FRS_Make(Box)
		Session.Start()
		_FRS_Request(Session, "garbage")
		AssertEqual('{"reason":"malformed","schema":1}' . "`n", FSReadUtf8Exact(Session.Path("refused")))
		AssertFalse(FileExist(Session.Path("request")), "the request is consumed")
		_FRS_Request(Session, '{"schema":1,"request_id":"dup","steps":["zz"]}')
		AssertEqual('{"reason":"unknown_step","request_id":"dup","schema":1}' . "`n",
			FSReadUtf8Exact(Session.Path("refused")))
		DirCreate(Session.Path("results") . "\dup")
		_FRS_Request(Session, '{"schema":1,"request_id":"dup","steps":["all"]}')
		AssertEqual("duplicate_request", _FRS_Read(Session.Path("refused"))["reason"])
		AssertFalse(IsObject(Session.Run))
		Big := '{"schema":1,"request_id":"big","steps":["all"],"pad":"'
		Loop 5000
			Big .= "p"
		_FRS_Request(Session, Big . '"}')
		AssertEqual("malformed", _FRS_Read(Session.Path("refused"))["reason"], "an oversized request")
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: a refused request names its reason", _FRS_Refusals)

_FRS_FullRun() {
	Box := _FRS_Box(), Session := 0, Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Session := _FRS_Make(Box)
		Session.Start()
		_FRS_Request(Session, '{"schema":1,"request_id":"full","steps":["all"],"deadline_seconds":500}')
		Dir := Session.Path("results") . "\full"
		Accepted := _FRS_Read(Dir . "\accepted.json")
		AssertEqual(77, Accepted["pid"])
		AssertEqual(500, Accepted["deadline_seconds"])
		AssertEqual("two", Accepted["steps"][2])
		AssertEqual("full", _FRS_Read(Session.Path("running"))["request_id"])
		Assert(_FRS_Wait(() => Box.Held.Length), "the second step starts")
		Result := _FRS_Read(Dir . "\01_one.json")
		AssertEqual(1, Result["index"])
		AssertEqual("one", Result["step"])
		AssertEqual("field_check", Result["kind"])
		AssertEqual("pass", Result["verdict"])
		AssertEqual("fine", Result["codes"][1])
		AssertEqual("redacted", Result["codes"][2])
		AssertEqual(5000, Result["deadline_ms"])
		AssertEqual("full", Result["request_id"])
		Session.Poll()
		Box.Held[1].Call("fail", ["boom"])
		Box.Held[1].Call("pass", ["late"])
		Assert(_FRS_Wait(() => FileExist(Dir . "\done.json") != ""), "the run ends")
		Done := _FRS_Read(Dir . "\done.json")
		AssertEqual("pass", Done["verdicts"]["one"])
		AssertEqual("fail", Done["verdicts"]["two"])
		AssertEqual(1, Done["counts"]["pass"])
		AssertEqual(1, Done["counts"]["fail"])
		AssertEqual("two", Done["order"][2])
		AssertContains(FSReadUtf8Exact(Dir . "\done.json"), '"interrupted":false')
		AssertFalse(Done.Has("cause"))
		AssertEqual("fail", _FRS_Read(Dir . "\02_two.json")["verdict"], "a late answer changes nothing")
		AssertFalse(FileExist(Session.Path("running")))
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "step=one verdict=pass codes=fine,redacted")
		AssertContains(All, "Field run step 'two' answered pass after it was settled; dropped.")
		AssertContains(All, "Field run full started: 2 step(s) within 500 s.")
		AssertContains(All, "Field run full finished.")
		AssertFalse(InStr(All, "Users\me"), "the redacted text reaches no log line")
	} finally {
		LoggerClearTestSink()
		_FRS_Done(Session, Box)
	}
}
Test("field run session: a run writes each step once and closes with its counts", _FRS_FullRun)

_FRS_OddSteps() {
	Box := _FRS_Box(), Session := 0
	try {
		Session := _FRS_Make(Box, '[{"id":"odd","kind":"field_check","check":"odd","deadline_seconds":5},'
			. '{"id":"raise","kind":"field_check","check":"raise","deadline_seconds":5},'
			. '{"id":"none","kind":"field_check","check":"none","deadline_seconds":5},'
			. '{"id":"slow","kind":"field_check","check":"hold","deadline_seconds":1}]')
		Session.Start()
		_FRS_Request(Session, '{"schema":1,"request_id":"odd","steps":["all"]}')
		Dir := Session.Path("results") . "\odd"
		Assert(_FRS_Wait(() => FileExist(Dir . "\done.json") != ""), "every step settles")
		Odd := _FRS_Read(Dir . "\01_odd.json")
		AssertEqual("fail", Odd["verdict"])
		AssertEqual("undeclared_verdict", Odd["codes"][1])
		Raised := _FRS_Read(Dir . "\02_raise.json")
		AssertEqual("fail:raised", Raised["verdict"] . ":" . Raised["codes"][1])
		AssertEqual(0, _FRS_Read(Dir . "\03_none.json")["codes"].Length)
		Slow := _FRS_Read(Dir . "\04_slow.json")
		AssertEqual("timeout:deadline_1s", Slow["verdict"] . ":" . Slow["codes"][1])
		AssertEqual(1000, Slow["deadline_ms"])
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: an odd, raising or silent step still settles", _FRS_OddSteps)

_FRS_RequestDeadline() {
	Box := _FRS_Box(), Session := 0
	try {
		Session := _FRS_Make(Box, , 600)
		Session.Start()
		_FRS_Request(Session, '{"schema":1,"request_id":"late","steps":["two"],"deadline_seconds":2}')
		Token := Session.Run.ActiveStep
		AssertTrue(Token.DeadlineMs <= 2000 && Token.DeadlineMs > 1000, "a step never outlives the request: " . Token.DeadlineMs)
		Box.Held[1].Call("pass", [])
		Session.Run.DeadlineTick := A_TickCount - 1
		Session.Run.Index := 0, Session.Run.ActiveStep := 0
		Session.Next()
		Result := _FRS_Read(Session.Path("results") . "\late\01_two.json")
		AssertEqual("timeout", Result["verdict"])
		AssertEqual("request_deadline", Result["codes"][1])
		AssertEqual(1, Result["deadline_ms"])
		AssertEqual(1, Box.Held.Length, "an expired request starts no runner")
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: the request's deadline bounds every step", _FRS_RequestDeadline)

_FRS_Stops() {
	Box := _FRS_Box(), Session := 0, Events := []
	try {
		Session := _FRS_Make(Box)
		Session.Start()
		Observer := Map("finished", (Done, Dir) => Events.Push(Done["interrupted"]), "step_started", _FRS_Raise)
		Run := Session.SubmitInApp(Observer, &Reason)
		AssertEqual("", Reason)
		AssertTrue(RegExMatch(Run["request_id"], "^app-\d{8}T\d{6}Z$") > 0, Run["request_id"])
		AssertEqual(Session.Path("results") . "\" . Run["request_id"], Run["dir"])
		Assert(_FRS_Wait(() => Box.Held.Length), "a raising observer never stops the run")
		Session.Stop()
		Done := _FRS_Read(Run["dir"] . "\done.json")
		AssertEqual("unknown", Done["cause"]["kind"])
		AssertEqual("unknown", Done["cause"]["reason"])
		AssertEqual("two", Done["cause"]["step"])
		AssertTrue(Events[1])
		AssertFalse(Session.CancelInApp(), "no run left")
		Session.Run := {ActiveStep: 0, Verdicts: Map(), Order: [], Request: Map("request_id", "x"),
			StartedAt: "", StartTick: 0}
		Refusal := ""
		try Session.Finish(true)
		catch ValueError as Failure
			Refusal := Failure.Message
		Session.Run := 0
		AssertContains(Refusal, "needs its cause", "an interrupted run needs its cause")
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: stopping closes a running run as interrupted", _FRS_Stops)

_FRS_SubmitRefused() {
	Box := _FRS_Box(), Session := 0
	try {
		Session := _FRS_Make(Box)
		Session.Start()
		FileAppend("{}", Session.Path("request"), "UTF-8-RAW")
		AssertEqual(0, Session.SubmitInApp(Map(), &Reason))
		AssertEqual("busy", Reason, "a waiting collector request comes first")
		FileDelete(Session.Path("request"))
		Now := A_NowUTC
		Loop 3 {
			At := DateAdd(Now, A_Index - 1, "Seconds")
			DirCreate(Session.Path("results") . "\app-" . FormatTime(At, "yyyyMMdd") . "T" . FormatTime(At, "HHmmss") . "Z")
		}
		AssertEqual(0, Session.SubmitInApp(Map(), &Reason))
		AssertEqual("duplicate_request", Reason)
		_FRS_Request(Session, '{"schema":1,"request_id":"busy","steps":["two"]}')
		AssertFalse(Session.CancelInApp(), "a collector's run is not the person's to cancel")
		AssertTrue(IsObject(Session.Run))
	} finally
		_FRS_Done(Session, Box)
}
Test("field run session: an in-app run is refused while anything is pending", _FRS_SubmitRefused)
