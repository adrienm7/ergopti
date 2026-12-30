; tests/unit/diagnostics/engine/field_run/test_field_run_edges.ahk

; ==============================================================================
; MODULE: Developer Field Run Edge Tests (Windows)
; DESCRIPTION:
; What the sessions of the other field run tests never reach: the two real
; entry points, a stop between two steps, a boot still running when the run
; resumes, and the inputs that must be refused or ignored.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRG_Declaration() {
	Folder := _FRD_Folder()
	try {
		AssertThrows(() => _FRD_Load(Folder, (S) => S.Delete("schema")), "a protocol without a schema")
		Message := ""
		try _FRD_Steps(Folder, _FRD_StepsText('["a"]'))
		catch as Failure
			Message := Failure.Message
		AssertContains(Message, "step identity", "a step that is no object is refused by name")
	} finally
		DirDelete(Folder, true)
}
Test("field run edges: a missing schema and a step that is no object are refused", _FRG_Declaration)

_FRG_StopEndsThePolling() {
	Box := _FRS_Box(), Session := 0, Passed := []
	try {
		Session := _FRS_Make(Box)
		Session.Deps["poll_ms"] := 15
		Session.Start()
		Session.Stop()
		FileAppend('{"schema":1,"request_id":"after","steps":["two"]}', Session.Path("request"), "UTF-8-RAW")
		; A later one-shot timer proves that many poll periods have come due.
		SetTimer(() => Passed.Push(1), -200)
		Assert(_FRS_Wait(() => Passed.Length), "the later timer fires")
		AssertTrue(FileExist(Session.Path("request")) != "", "a stopped session takes no request")
		AssertEqual(0, Box.Held.Length)
	} finally
		_FRS_Done(Session, Box)
}
Test("field run edges: a stopped session no longer polls", _FRG_StopEndsThePolling)

_FRG_StopBetweenSteps() {
	Box := _FRS_Box(), Session := 0, Previous := A_IsCritical
	try {
		Session := _FRS_Make(Box)
		Session.Start()
		; The next step is queued on a timer: hold it until the stop.
		Critical("On")
		_FRS_Request(Session, '{"schema":1,"request_id":"between","steps":["two","one"]}')
		Box.Held[1].Call("pass", [])
		Session.Stop()
		Critical(Previous)
		Done := _FRS_Read(Session.Path("results") . "\between\done.json")
		AssertEqual("none", Done["cause"]["step"], "a settled step is not the one cut short")
	} finally {
		Critical(Previous)
		_FRS_Done(Session, Box)
	}
}
Test("field run edges: a stop between two steps names none", _FRG_StopBetweenSteps)

_FRG_ResumeWaitsForTheBoot() {
	Folder := _FRR_Folder(), First := 0, Second := 0, Asked := []
	Runners := Map("ok", (Spec, Done) => Done.Call("pass", ["ok"]))
	try {
		_FRR_Declaration(Folder, &Spec, &Steps, Runners)
		First := _FRR_Session(Spec, Steps, Folder, 111, Runners, () => true, () => "")
		First.Start()
		_FRR_Request(First, Spec, "frg-boot")
		Assert(_FRR_WaitFor(First.Path("resume")))
		First.Stop()
		; The boot is still running the first two times the duration is asked.
		Second := _FRR_Session(Spec, Steps, Folder, 222, Runners, () => false,
			() => (Asked.Push(1), Asked.Length < 3 ? -1 : 1234))
		Began := A_TickCount
		Second.Start()
		Dir := Second.Path("results") . "\frg-boot"
		Assert(_FRR_WaitFor(Dir . "\" . Spec["files"]["done"]))
		Reload := JsonParse(FSReadUtf8Exact(Dir . "\02_driver_reload.json"))
		AssertEqual("pass", Reload["verdict"], "the reload is judged once the boot is complete")
		; The clock may tick between the step's start and its verdict: a hosted run read 1250.
		Longest := 1234 + A_TickCount - Began
		AssertTrue(Reload["elapsed_ms"] >= 1234 && Reload["elapsed_ms"] <= Longest,
			"the boot's own duration, not " . Reload["elapsed_ms"])
	} finally {
		if IsObject(First)
			try First.Stop()
		if IsObject(Second)
			try Second.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field run edges: the resumed run waits for the boot to end", _FRG_ResumeWaitsForTheBoot)

_FRG_DeveloperStart() {
	global _FieldRun, _DriverDir
	Spec := _FRI_Spec()
	Root := _FRD_Folder()
	Previous := _FieldRun
	try {
		_FieldRun := 0
		Refused := ""
		try FieldRun_Start("", () => false)
		catch ValueError
			Refused := "refused"
		AssertEqual("refused", Refused, "no clone, no developer field run")
		Steps := Root . "\" . StrReplace(RepoPaths.Ids["ergoptia.windows"] . "/"
			. Spec["steps_file"]["windows"], "/", "\")
		SplitPath(Steps, , &StepsDir)
		DirCreate(StepsDir)
		FileCopy(_DriverDir . "\diagnostics\data\field_run_steps.json", Steps)
		FieldRun_Start(Root, () => false)
		Folder := Root . "\" . StrReplace(Spec["folder"]["clone"], "/", "\")
		AssertEqual(Folder, _FieldRun.Folder)
		AssertTrue(FileExist(_FieldRun.Path("ready")) != "", "the collector's readiness is published")
	} finally {
		if IsObject(_FieldRun)
			FieldRun_Stop()
		_FieldRun := Previous
		try DirDelete(Root, true)
	}
}
Test("field run edges: the developer field run starts in the clone's folder", _FRG_DeveloperStart)

_FRG_InAppStart() {
	global _FieldRun
	Spec := _FRI_Spec()
	Base := Spec["folder"]["windows"]["base"]
	Saved := EnvGet(Base), Root := _FRD_Folder()
	Previous := _FieldRun, Lines := []
	try {
		_FieldRun := 0
		EnvSet(Base, Root)
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Session := FieldRun_StartInApp()
		AssertTrue(Session == _FieldRun && InStr(Session.Folder, Root . "\") == 1)
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "Starting the in-app field run session")
		AssertContains(All, "In-app field run session ready (" . Session.Steps["steps"].Length . " step(s)).")
	} finally {
		LoggerClearTestSink()
		if IsObject(_FieldRun)
			FieldRun_Stop()
		_FieldRun := Previous
		EnvSet(Base, Saved)
		try DirDelete(Root, true)
	}
}
Test("field run edges: the menu starts a session on the installed folder and logs it", _FRG_InAppStart)

_FRG_StrayDocument() {
	Folder := _FRI_Folder()
	try {
		FileAppend('{"steps":["a"]}', Folder . "\results\accepted.json", "UTF-8-RAW")
		AssertEqual(0, _FRI_Find(Folder), "a file beside the run folders is no run")
		Dir := _FRI_Run(Folder, "app-1", '{"interrupted":true,"cause":{"kind":"exit","reason":"exit","step":"none"}}')
		AssertEqual("a", _FRI_Find(Folder)["step"], "a cause that names no step falls back to the first unanswered")
	} finally
		DirDelete(Folder, true)
}
Test("field run edges: only a run folder is told as interrupted", _FRG_StrayDocument)
