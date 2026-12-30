; tests/unit/diagnostics/engine/field_run/test_field_run_resume_edges.ahk

; ==============================================================================
; MODULE: Field Run Resume Edge Tests (Windows)
; DESCRIPTION:
; What a resume file must hold to carry a run on, what the resumed run writes and
; counts, and what is said of a run that is not carried on.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The Two Files =======
; ================================
; ================================

_FRX_InFolder(Body) {
	Folder := _FRI_Folder()
	try Body.Call(Folder)
	finally DirDelete(Folder, true)
}

_FRX_Refused(Folder) {
	AssertEqual(0, _FRI_Read(Folder, _FRI_Resume((D) => D.Delete("schema"))).run, "no schema")
	AssertEqual(0, _FRI_Read(Folder, _FRI_Resume((D) => D.Delete("request_id"))).run, "no name")
	Broken := '{"request_id":"rs\n"}'
	AssertEqual(0, _FRI_Read(Folder, _FRI_Resume((D) => D["request_id"] := "rs`n"), Broken).run, "a line break")
	AssertContains(_ENR_Logged(), "An unusable field run resume file was left; the run is closed as interrupted.")
	AssertEqual(0, _FRI_Read(Folder, _FRI_Resume((D) => D["steps"] := ["a", "r", "zz"])).run,
		"a step after the reload that this driver does not know")
	First := _FRI_Read(Folder, _FRI_Resume((D) => (D["steps"] := ["r", "a"], D["index"] := 1))).run
	AssertEqual(1, First.Index, "a run may start with its reload")
}
Test("field run resume: only a complete file is carried on (field-run-resume-members)",
	_LEX_Isolated.Bind(_FRX_InFolder.Bind(_FRX_Refused)))

; A session holding the resumed run "rs", its reload measured as ReloadMs.
_FRX_Resumed(Folder, ReloadMs) {
	Run := _FRI_Read(Folder, _FRI_Resume((D) => D["codes"] := [])).run
	DirCreate(Run.Dir)
	Session := _FRI_Session(Folder, ReloadMs)
	Session.Run := Run
	return Session
}

_FRX_Measured(Folder) {
	Session := _FRX_Resumed(Folder, 1234)
	Start := Session.Run.StartTick, Deadline := Session.Run.DeadlineTick
	; The next step is queued on a timer: hold it while the run is read.
	Previous := Critical("On")
	try {
		Session.Resume()
		Token := Session.Run.ActiveStep, Moved := [Start - Session.Run.StartTick, Deadline - Session.Run.DeadlineTick]
		Session.Resume()
		AssertTrue(Session.Run.ActiveStep == Token, "a second call changes nothing")
		Session.Run := 0
		Session.Resume()
		AssertEqual(0, Session.Run, "no run, nothing to carry on")
	} finally Critical(Previous)
	AssertEqual(1234, Moved[1], "the restart counts in the run's duration")
	AssertEqual(1234, Moved[2], "and against its deadline")
	AssertEqual('{"request_id":"rs","schema":1}' . "`n", FSReadUtf8Exact(Session.Path("running")))
	Reload := _FRS_Read(Folder . "\results\rs\02_r.json")
	AssertEqual("pass", Reload["verdict"])
	AssertEqual(5000, Reload["deadline_ms"])
	AssertContains(_ENR_Logged(), "Field run rs resumed after its timed reload (1234 ms).")
}
Test("field run resume: the reload counts in the run it belongs to (field-run-resume-measured)",
	_LEX_Isolated.Bind(_FRX_InFolder.Bind(_FRX_Measured)))

_FRX_Unmeasured(Folder) {
	Session := _FRX_Resumed(Folder, "")
	Logged := [], Started := []
	Keep := (Self, Args*) => Logged.Push(A_TickCount)
	Age := (Self, Tick) => (Started.Push(Tick), 0)
	_LXO_With(LoggerInfo, Keep, () => _LXO_With(TickElapsed, Age, () => Session.Resume()))
	AssertTrue(Started[1] >= Logged[1], "a reload nobody measured starts now, not before")
	Reload := _FRS_Read(Folder . "\results\rs\02_r.json")
	AssertEqual("fail:reloaded:reload_unmeasured",
		Reload["verdict"] . ":" . Reload["codes"][1] . ":" . Reload["codes"][2])
	Session.Run := 0
}
Test("field run resume: a reload nobody measured fails its step (field-run-resume-unmeasured)",
	_FRX_InFolder.Bind(_FRX_Unmeasured))

; What the driver already knew of the reload goes in its result, after the reload itself.
_FRX_Carried(Folder) {
	Session := _FRX_Resumed(Folder, 10)
	Session.Run.ResumeCodes := ["c1", "c2"]
	Session.Resume()
	Session.Run := 0
	AssertEqual("reloaded:c1:c2", _HC_Join(_FRS_Read(Folder . "\results\rs\02_r.json")["codes"], ":"))
}
Test("field run resume: the codes known before the reload are kept (field-run-resume-codes)",
	_FRX_InFolder.Bind(_FRX_Carried))

; Whether a boot still running after Age milliseconds is judged now.
_FRX_JudgedAt(Folder, Age) {
	Session := _FRX_Resumed(Folder, -1)
	_LXO_With(TickElapsed, (*) => Age, () => Session.Resume())
	Judged := IsObject(Session.Run.ActiveStep)
	Session.Run := 0
	return Judged
}

_FRX_BootBound(Folder) {
	AssertFalse(_FRX_JudgedAt(Folder, 4999), "the boot has its whole deadline")
	AssertTrue(_FRX_JudgedAt(Folder, 5000), "and no more")
}
Test("field run resume: a boot is waited for until the step's deadline (field-run-resume-bound)",
	_FRX_InFolder.Bind(_FRX_BootBound))





; ============================
; ============================
; ======= 2/ Left Over =======
; ============================
; ============================

_FRX_Closed(Folder) {
	Session := _FRI_Session(Folder)
	DirCreate(Folder . "\results\x1")
	DirCreate(Folder . "\results\mutated")
	FileAppend('{"request_id":"x1"}', Folder . "\running.json", "UTF-8-RAW")
	Session.CloseInterrupted()
	Done := _FRS_Read(Folder . "\results\x1\done.json")
	AssertEqual(1, Done["schema"])
	AssertTrue(RegExMatch(Done["finished_at"], "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$") > 0)
	AssertContains(_ENR_Logged(), "Field run x1 was cut short by a reload; closed as interrupted.")
	for Marker in ["junk", '{"schema":1}', "[]", '{"request_id":"x1\n"}'] {
		Told := []
		FileAppend(Marker, Folder . "\running.json", "UTF-8-RAW")
		_LXO_With(LoggerWarn, (Self, Tag, Text, Args*) => Told.Push(Text), () => Session.CloseInterrupted())
		AssertEqual("An unreadable running marker was left by an earlier field run; removed.|", _CWL_Join(Told), Marker)
	}
	AssertFalse(FileExist(Folder . "\results\mutated\done.json"), "an unnamed run closes no other one")
}
Test("field run leftover: a cut run is dated and told, an unreadable one is only told (field-run-resume-closed)",
	_LEX_Isolated.Bind(_FRX_InFolder.Bind(_FRX_Closed)))

_FRX_StartLines(Folder) {
	Session := _FRI_Session(Folder)
	Session.Start()
	AssertFalse(InStr(_ENR_Logged(), "[FieldRun]"), "a clean start has nothing to tell")
	AssertEqual("The field run session cannot be started twice.", _LXO_Message(() => Session.Start()))
	Session.Stop()
	FileAppend("{}", Folder . "\request.json", "UTF-8-RAW")
	Next := _FRI_Session(Folder)
	Next.Start()
	Next.Stop()
	AssertContains(_ENR_Logged(), "A stale field run request was left by an earlier session; removed.")
}
Test("field run start: only what was left over is told (field-run-resume-start)",
	_LEX_Isolated.Bind(_FRX_InFolder.Bind(_FRX_StartLines)))

_FRX_AskedWhileStarting(Folder) {
	; A request taken while the session still starts may already ask for a reload.
	Session := _FRI_Session(Folder)
	Session.DefineProp("Publish", {Call: (Self, Target, Document) => FileAppend("kept", Self.Path("resume"), "UTF-8-RAW")})
	Session.Start()
	AssertTrue(FileExist(Session.Path("resume")) != "", "only the resume file that was read is consumed")
	Session.Stop()
}
Test("field run start: a resume file it did not read is left (field-run-resume-unread)",
	_FRX_InFolder.Bind(_FRX_AskedWhileStarting))
