; tests/unit/diagnostics/engine/field_run/test_field_run_step_edges.ahk

; ==============================================================================
; MODULE: Field Run Step Edge Tests (Windows)
; DESCRIPTION:
; The timers of a session: each fires once and none outlives its step or its run;
; the members of the files a run writes, and what is said of a refused request or
; a failed reload.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Timers =======
; =========================
; =========================

; Lets every timer due within Ms fire.
_FRZ_Later(Ms := 200) {
	Passed := []
	SetTimer(() => Passed.Push(1), -Ms)
	Assert(_FRS_Wait(() => Passed.Length), "the later timer fires")
}

_FRZ_With(Body, Steps := unset) {
	Box := _FRS_Box(), Session := 0
	try {
		Session := IsSet(Steps) ? _FRS_Make(Box, Steps) : _FRS_Make(Box)
		Body.Call(Session, Box)
	} finally
		_FRS_Done(Session, Box)
}

_FRZ_NeverStarted(Session, Box) {
	; A start that failed is stopped too.
	Session.Stop()
	AssertFalse(FileExist(Session.Path("ready")))
}
Test("field run session: one that never started can be stopped (field-run-steps-never-started)",
	_FRZ_With.Bind(_FRZ_NeverStarted))

_FRZ_Polls(Session, Box) {
	Session.Deps["poll_ms"] := 15
	Session.Start()
	FileAppend('{"schema":1,"request_id":"polled","steps":["two"]}', Session.Path("request"), "UTF-8-RAW")
	Assert(_FRS_Wait(() => Box.Held.Length), "a waiting request is taken without being asked")
}
Test("field run session: it takes a request by itself (field-run-steps-polls)", _FRZ_With.Bind(_FRZ_Polls))

_FRZ_ResumeOnce(Folder) {
	Asked := []
	Text := _FRI_Resume()
	_FRI_Read(Folder, Text)
	Session := _FRI_Session(Folder)
	Session.Deps["reload_ms"] := () => (Asked.Push(1), -1)
	try {
		Session.Start()
		Assert(_FRS_Wait(() => Asked.Length), "the resumed run asks for the boot")
		_FRZ_Later()
		AssertEqual(1, Asked.Length, "and asks again after the poll period only")
		Again := []
		Session.Deps["poll_ms"] := 10
		Session.DefineProp("Resume", {Call: (*) => Again.Push(1)})
		FieldRunSession.Prototype.Resume.Call(Session)
		_FRZ_Later()
		AssertEqual(1, Again.Length, "one wait, one more look")
	} finally {
		Session.Run := 0
		Session.Stop()
	}
}
Test("field run resume: each look at a running boot is scheduled once (field-run-steps-resume-once)",
	_FRX_InFolder.Bind(_FRZ_ResumeOnce))

; A run whose step holds the timer Fn, due soon.
_FRZ_Timed(Session, Fn, Reloading := false) {
	if !Session.Started
		Session.Start()
	Dir := Session.Path("results") . "\timed"
	DirCreate(Dir)
	Token := {Step: Session.Steps["by_id"]["one"], Settled: false, StartTick: A_TickCount, StartedAt: "S",
		DeadlineMs: 5000, Timer: Fn}
	Session.Run := {Request: Map("request_id", "timed", "steps", Session.Steps["steps"]), Dir: Dir, Index: 1,
		Verdicts: Map(), Order: [], StartedAt: "S", StartTick: A_TickCount, DeadlineTick: A_TickCount + 60000,
		ActiveStep: Token, Reloading: Reloading, Observer: 0}
	SetTimer(Fn, 40)
	return Token
}

_FRZ_StopEndsTimers(Reloading, Session, Box) {
	Fired := [], Fn := (*) => Fired.Push(1)
	try {
		_FRZ_Timed(Session, Fn, Reloading)
		Session.Stop()
		AssertFalse(IsObject(Session.Run), "the run is let go")
		_FRZ_Later()
		AssertEqual(0, Fired.Length, "no deadline outlives the run")
		AssertEqual(!Reloading, FileExist(Session.Path("results") . "\timed\done.json") != "")
		if Reloading
			AssertContains(_ENR_Logged(), "Field run timed suspended for its timed reload.")
	} finally SetTimer(Fn, 0)
}
Test("field run session: stopping a run ends its step's deadline (field-run-steps-stop-timer)",
	_FRZ_With.Bind(_FRZ_StopEndsTimers.Bind(false)))
Test("field run session: stopping for the reload ends its step's deadline (field-run-steps-reload-timer)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_StopEndsTimers.Bind(true))))

_FRZ_SettleEndsTimer(Session, Box) {
	Fired := [], Fn := (*) => Fired.Push(1)
	try {
		Token := _FRZ_Timed(Session, Fn)
		Session.Run := 0
		Session.Settle(Token, "pass", [])
		_FRZ_Later()
		AssertEqual(0, Fired.Length, "an answered step has no deadline left")
		AssertFalse(FileExist(Session.Path("results") . "\timed\01_one.json"), "a run that is gone records nothing")
		Other := _FRZ_Timed(Session, Fn)
		Session.Run.ActiveStep := {Settled: true, Timer: 0}
		Session.Settle(Other, "pass", [])
		AssertFalse(FileExist(Session.Path("results") . "\timed\01_one.json"), "nor does another step's answer")
	} finally SetTimer(Fn, 0)
}
Test("field run step: an answer ends the step's deadline (field-run-steps-settle-timer)",
	_FRZ_With.Bind(_FRZ_SettleEndsTimer))

_FRZ_LastMillisecond(Session, Box) {
	Session.Start()
	_FRS_Request(Session, '{"schema":1,"request_id":"last","steps":["two"]}')
	; The clock may move between the two lines: one try in many meets the exact millisecond.
	Try1(LeftMs) {
		Box.Held := []
		Loop 50 {
			Session.Run.Index := 0
			Session.Run.DeadlineTick := A_TickCount + LeftMs
			Session.Next()
			SetTimer(Session.Run.ActiveStep.Timer || (() => 0), 0)
		} until Box.Held.Length
		return Box.Held.Length
	}
	Previous := Critical("On")
	try {
		AssertEqual(0, Try1(0), "no time left starts no check")
		AssertEqual(1, Try1(1), "one millisecond left does")
	} finally {
		Critical(Previous)
		Session.Run := 0
	}
}
Test("field run step: a check starts while the request has any time left (field-run-steps-last-ms)",
	_FRZ_With.Bind(_FRZ_LastMillisecond))





; ============================
; ============================
; ======= 2/ Reloading =======
; ============================
; ============================

global _FRZ_RELOAD := '[{"id":"one","kind":"reload","deadline_seconds":5},'
	. '{"id":"two","kind":"field_check","check":"hold","deadline_seconds":7}]'

_FRZ_StoppedInside(Session, Box) {
	; The reload owner may stop this driver before it answers.
	Session.Deps["reload"] := () => (Session.Stop(), true)
	Session.Start()
	_FRS_Request(Session, '{"schema":1,"request_id":"inside","steps":["all"]}')
	Text := _ENR_Logged()
	AssertContains(Text, "Field run step 1/2 'one' started.")
	AssertContains(Text, "Field run step 1/2 'one': asking for the timed reload.")
	AssertTrue(FileExist(Session.Path("resume")) != "", "the successor finds its run")
	AssertFalse(InStr(Text, "raised"))
}
Test("field run reload: a driver stopped while it asks keeps its resume file (field-run-steps-inside)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_StoppedInside, _FRZ_RELOAD)))

_FRZ_Refused(Session, Box) {
	Session.Start()
	_FRS_Request(Session, '{"schema":1,"request_id":"refused","steps":["all"]}')
	AssertContains(_ENR_Logged(), "The timed reload was refused.")
	Session.Stop()
	Dir := Session.Path("results") . "\refused"
	AssertEqual("reload_refused", _FRS_Read(Dir . "\01_one.json")["codes"][1])
	AssertEqual("none", _FRS_Read(Dir . "\done.json")["cause"]["step"], "a later stop closes the run")
}
Test("field run reload: after a refusal the run is an ordinary one (field-run-steps-refused)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_Refused, _FRZ_RELOAD)))

_FRZ_NotStarted(Session, Box) {
	Session.Deps["reload"] := () => true
	Session.Start()
	_FRS_Request(Session, '{"schema":1,"request_id":"stuck","steps":["all"]}')
	Token := Session.Run.ActiveStep
	SetTimer(Token.Timer, 0)
	Session.ReloadNotStarted(Token)
	Session.Stop()
	Dir := Session.Path("results") . "\stuck"
	AssertEqual("reload_not_started", _FRS_Read(Dir . "\01_one.json")["codes"][1])
	AssertTrue(FileExist(Dir . "\done.json") != "", "a later stop closes the run")
}
Test("field run reload: after one that never came the run is an ordinary one (field-run-steps-stuck)",
	_FRZ_With.Bind(_FRZ_NotStarted, _FRZ_RELOAD))

_FRZ_DeadlineOnce(Session, Box) {
	Fired := []
	Session.Deps["reload"] := () => true
	Session.Start()
	_FRS_Request(Session, '{"schema":1,"request_id":"wait","steps":["all"]}')
	SetTimer(Session.Run.ActiveStep.Timer, 0)
	Session.DefineProp("ReloadNotStarted", {Call: (*) => Fired.Push(1)})
	Session.Run.ActiveStep.DeadlineMs := 20
	Session.ReloadStep(Session.Run.ActiveStep)
	Assert(_FRS_Wait(() => Fired.Length), "a reload that never comes meets its deadline")
	_FRZ_Later()
	AssertEqual(1, Fired.Length, "once")
	Session.Run := 0
}
Test("field run reload: its deadline comes once (field-run-steps-deadline-once)",
	_FRZ_With.Bind(_FRZ_DeadlineOnce, _FRZ_RELOAD))

_FRZ_Unwritten(Session, Box) {
	Asked := []
	Session.Deps["reload"] := () => (Asked.Push(1), true)
	Session.Start()
	DirCreate(Session.Path("resume"))
	_FRS_Request(Session, '{"schema":1,"request_id":"full","steps":["all"]}')
	Reload := _FRS_Read(Session.Path("results") . "\full\01_one.json")
	AssertEqual("fail:resume_unwritten", Reload["verdict"] . ":" . Reload["codes"][1])
	AssertEqual(0, Asked.Length, "a run that cannot be carried on is not reloaded")
	AssertContains(_ENR_Logged(), "The field run resume file could not be written: (")
}
Test("field run reload: no resume file, no reload (field-run-steps-unwritten)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_Unwritten, _FRZ_RELOAD)))





; ======================================
; ======================================
; ======= 3/ Files And Log Lines =======
; ======================================
; ======================================

_FRZ_Files(Session, Box) {
	Session.Start()
	_FRS_Request(Session, "junk")
	_FRS_Request(Session, '{"schema":1,"request_id":"named","steps":["zz"]}')
	AssertContains(_ENR_Logged(), "Field run request without an identifier refused: malformed.")
	AssertContains(_ENR_Logged(), "Field run request named refused: unknown_step.")
	_FRS_Request(Session, '{"schema":1,"request_id":"files","steps":["two","one"],"deadline_seconds":600}')
	Left := Session.Run.DeadlineTick - Session.Run.StartTick
	AssertTrue(Left >= 600000 && Left < 600500, "ten minutes: " . Left)
	AssertEqual('{"request_id":"files","schema":1}' . "`n", FSReadUtf8Exact(Session.Path("running")))
	Accepted := _FRS_Read(Session.Path("results") . "\files\accepted.json")
	AssertEqual(1, Accepted["schema"])
	AssertEqual("files", Accepted["request_id"])
	AssertEqual(Session.Run.StartedAt, Accepted["started_at"])
	Started := Session.Run.ActiveStep.StartedAt
	Box.Held[1].Call("great", ["x"])
	Result := _FRS_Read(Session.Path("results") . "\files\01_two.json")
	AssertEqual(1, Result["schema"])
	AssertEqual(Started, Result["started_at"])
	AssertContains(_ENR_Logged(), "Field run step 'two' gave an undeclared verdict great.")
}
Test("field run: each file carries its declared members (field-run-steps-files)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_Files)))

_FRZ_NoReport(Session, Box) {
	Recorded := []
	Session.Start()
	Session.SubmitInApp(Map("step_recorded", (Index, Step, Result) => Recorded.Push(Result["report"])), &Reason)
	AssertEqual(0, Recorded[1], "a check without a report gives the window none")
	Session.CancelInApp()
}
Test("field run in-app: a step without a report says so (field-run-steps-no-report)", _FRZ_With.Bind(_FRZ_NoReport))

_FRZ_Unpublished(Session, Box) {
	Session.Start()
	DirCreate(Session.Path("running"))
	FileAppend('{"schema":1,"request_id":"half","steps":["one"]}', Session.Path("request"), "UTF-8-RAW")
	Session.Poll()
	AssertContains(_ENR_Logged(), "The field run request could not be handled: ")
	Session.Stop()
	AssertEqual("none", _FRS_Read(Session.Path("results") . "\half\done.json")["cause"]["step"],
		"a run that failed before its first step is closed without one")
}
Test("field run: a run that cannot be announced is still closed (field-run-steps-unpublished)",
	_LEX_Isolated.Bind(_FRZ_With.Bind(_FRZ_Unpublished)))
