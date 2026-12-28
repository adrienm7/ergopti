; tests/unit/diagnostics/engine/field_run/test_field_run_reload_edges.ahk

; ==============================================================================
; MODULE: Field Run Reload And Failure Edge Tests (Windows)
; DESCRIPTION:
; What a timed reload or a failing step leaves behind: an instant reload still
; counts as measured, a reload that raises or never stops the driver is named,
; a marker that names no run carries nothing on, a raising step is logged with
; its reason, and a value JSON cannot carry is refused. The session fixtures come
; from test_field_run_session_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A session whose reload and reload duration are the case's own.
_FRRE_Session(Folder, ReloadFn, ReloadMsFn := 0) {
	Session := _FRSB_Session(Folder, _FRSB_Passing())
	Session.Deps["reload"] := ReloadFn
	if ReloadMsFn
		Session.Deps["reload_ms"] := ReloadMsFn
	return Session
}

; Runs Body over a fresh folder, then stops every session it opened.
_FRRE_With(Body) {
	Folder := _FRSB_Folder()
	Sessions := []
	try Body.Call(Folder, Sessions)
	finally {
		for Session in Sessions
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}

_FRRE_Logged() {
	Text := ""
	for Line in LoggerRingBufferSnapshot()
		Text .= Line . "`n"
	return Text
}

_FRRE_Raise(Message, *) {
	throw Error(Message)
}





; =============================
; =============================
; ======= 2/ The Reload =======
; =============================
; =============================

_FRRE_Instant(Folder, Sessions) {
	Sessions.Push(First := _FRRE_Session(Folder, () => true))
	First.Start()
	_FRSB_Send(First, _FRSB_Request("r-instant", '["all"]'))
	AssertTrue(_FRSB_WaitFor(First.Path("resume")))
	First.Stop()
	Sessions.Push(Second := _FRRE_Session(Folder, () => false, () => 0))
	Second.Start()
	Dir := Second.Path("results") . "\r-instant"
	AssertTrue(_FRSB_WaitFor(Dir . "\done.json"))
	Reload := _FRSB_Read(Dir . "\02_driver_reload.json")
	AssertEqual("pass", Reload["verdict"], "a reload of zero milliseconds was measured")
	AssertEqual(1, Reload["codes"].Length)
}
Test("field run: a reload measured at zero milliseconds passes (field-run-reload-edges)",
	_FRRE_With.Bind(_FRRE_Instant))

_FRRE_Raising(Folder, Sessions) {
	Sessions.Push(Session := _FRRE_Session(Folder, _FRRE_Raise.Bind("no restart")))
	Session.Start()
	_FRSB_Send(Session, _FRSB_Request("r-raise", '["all"]'))
	Dir := Session.Path("results") . "\r-raise"
	AssertTrue(_FRSB_WaitFor(Dir . "\done.json"), "a raising reload owner does not hang the run")
	Reload := _FRSB_Read(Dir . "\02_driver_reload.json")
	AssertEqual("fail", Reload["verdict"])
	AssertEqual("reload_refused", Reload["codes"][1])
	AssertContains(_FRRE_Logged(), "The timed reload raised: no restart")
}
Test("field run: a reload owner that raises fails its step (field-run-reload-edges)",
	_LEX_Isolated.Bind(_FRRE_With.Bind(_FRRE_Raising)))

_FRRE_NeverStops(Folder, Sessions) {
	Sessions.Push(Session := _FRRE_Session(Folder, () => true))
	Session.Start()
	_FRSB_Send(Session, _FRSB_Request("r-stuck", '["driver_reload"]'))
	AssertTrue(_FRSB_WaitFor(Session.Path("resume")))
	Token := Session.Run.ActiveStep
	; A timer of another step or another run changes nothing.
	Session.ReloadNotStarted({})
	AssertTrue(Session.Run.Reloading)
	AssertTrue(FileExist(Session.Path("resume")), "the resume file is still owed to the successor")
	SetTimer(Token.Timer, 0)
	Session.ReloadNotStarted(Token)
	AssertContains(_FRRE_Logged(), "The timed reload was accepted but never stopped this driver.")
	AssertFalse(FileExist(Session.Path("resume")))
	Dir := Session.Path("results") . "\r-stuck"
	AssertTrue(_FRSB_WaitFor(Dir . "\done.json"))
	Reload := _FRSB_Read(Dir . "\01_driver_reload.json")
	AssertEqual("timeout", Reload["verdict"])
	AssertEqual("reload_not_started", Reload["codes"][1])
	; With no run left, a late timer is ignored.
	Session.ReloadNotStarted(Token)
	AssertEqual(1, _ENR_Count(_FRRE_Logged(), "accepted but never stopped"))
}
Test("field run: a reload that never stops the driver times its step out (field-run-reload-edges)",
	_LEX_Isolated.Bind(_FRRE_With.Bind(_FRRE_NeverStops)))





; ============================
; ============================
; ======= 3/ Left Over =======
; ============================
; ============================

_FRRE_NamelessMarker(Folder, Sessions) {
	Sessions.Push(Session := _FRSB_Session(Folder, _FRSB_Passing()))
	DirCreate(Folder . "\run\results\mutated")
	FileAppend('{"schema":1}', Session.Path("running"), "UTF-8-RAW")
	FileAppend(_FRSB_ResumeBody(Map("request_id", "mutated")), Session.Path("resume"), "UTF-8-RAW")
	AssertEqual(0, Session.ReadResume(), "a marker that names no run matches no resume file")
}
Test("field run: a running marker naming no run carries nothing on (field-run-reload-edges)",
	_FRRE_With.Bind(_FRRE_NamelessMarker))

_FRRE_UnreadableMarker(Folder, Sessions) {
	Sessions.Push(Session := _FRSB_Session(Folder, _FRSB_Passing()))
	DirCreate(Folder . "\run\results")
	FileAppend("[]", Session.Path("running"), "UTF-8-RAW")
	Session.CloseInterrupted()
	AssertContains(_FRRE_Logged(), "An unreadable running marker was left by an earlier field run")
	AssertFalse(FileExist(Session.Path("running")))
}
Test("field run: a running marker that is no object is told as unreadable (field-run-reload-edges)",
	_LEX_Isolated.Bind(_FRRE_With.Bind(_FRRE_UnreadableMarker)))

_FRRE_LostRunIsDated() {
	Run := Map("done", 0, "request_id", "app-1", "kind", "lost", "reason", "no_teardown", "step", "")
	Document := FieldRun_ReportedDone(Run, _FRSB_Spec(), 7)
	AssertTrue(RegExMatch(Document["finished_at"], "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$") > 0)
}
Test("field run: the marker written for a lost run is dated (field-run-reload-edges)", _FRRE_LostRunIsDated)





; ===============================
; ===============================
; ======= 4/ Failed Steps =======
; ===============================
; ===============================

_FRRE_StepRaises(Folder, Sessions) {
	Sessions.Push(Session := _FRSB_Session(Folder, Map("a", _FRRE_Raise.Bind("probe broke"),
		"b", (Spec, Done) => Done.Call("pass", []))))
	Session.Start()
	_FRSB_Send(Session, _FRSB_Request("r-boom"))
	AssertTrue(_FRSB_WaitFor(Session.Path("results") . "\r-boom\done.json"))
	AssertContains(_FRRE_Logged(), "Field run step 'first' raised: probe broke")
}
Test("field run: a raising step is logged with its reason (field-run-reload-edges)",
	_LEX_Isolated.Bind(_FRRE_With.Bind(_FRRE_StepRaises)))

_FRRE_JsonRefusal() {
	Caught := 0
	try FieldRun_Json(Map("x", {}))
	catch as Err
		Caught := Err
	AssertTrue(Caught is TypeError)
	AssertEqual("A field run document holds a value JSON cannot carry.", Caught.Message)
}
Test("field run: a value JSON cannot carry is refused by name (field-run-reload-edges)", _FRRE_JsonRefusal)
