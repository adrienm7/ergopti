; tests/unit/diagnostics/engine/field_run/test_field_run_interrupted.ahk

; ==============================================================================
; MODULE: Developer Field Run Interrupted Tests (Windows)
; DESCRIPTION:
; The runs a driver died under: which is told, at which step, once, and which
; resume file may carry a run on.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRI_Spec() {
	global _SharedDir
	return FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
}

_FRI_Folder() {
	Folder := A_Temp . "\field_run_cut_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder . "\results")
	return Folder
}

; One in-app results folder with its accepted file and the given result files.
_FRI_Run(Folder, Name, Done := "", Results*) {
	Dir := Folder . "\results\" . Name
	DirCreate(Dir)
	FileAppend('{"steps":["a","b","c"]}', Dir . "\accepted.json", "UTF-8-RAW")
	if Done != ""
		FileAppend(Done, Dir . "\done.json", "UTF-8-RAW")
	for File in Results
		FileAppend("{}", Dir . "\" . File, "UTF-8-RAW")
	return Dir
}

_FRI_Find(Folder) {
	return FieldRun_InterruptedRun(Folder . "\results", _FRI_Spec())
}

_FRI_Lost() {
	Folder := _FRI_Folder()
	try {
		AssertEqual(0, FieldRun_InterruptedRun(Folder . "\nothing", _FRI_Spec()))
		AssertEqual(0, _FRI_Find(Folder), "no run")
		_FRI_Run(Folder, "collector-9")
		AssertEqual(0, _FRI_Find(Folder), "a collector's run is not told")
		_FRI_Run(Folder, "app-1", , "01_a.json")
		Dir := _FRI_Run(Folder, "app-2", , "01_a.json")
		Run := _FRI_Find(Folder)
		AssertEqual("app-2", Run["request_id"], "the latest")
		AssertEqual(Dir, Run["dir"])
		AssertEqual(2, Run["index"])
		AssertEqual("b", Run["step"], "the first step without a result")
		AssertEqual(3, Run["total"])
		AssertEqual("lost", Run["kind"])
		AssertEqual("no_teardown", Run["reason"])
		AssertEqual(0, Run["done"])
		_FRI_Run(Folder, "app-3", , "01_a.json", "02_b.json", "03_c.json")
		Full := _FRI_Find(Folder)
		AssertEqual(0, Full["index"])
		AssertEqual("", Full["step"])
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: a run lost without a teardown names its first unfinished step", _FRI_Lost)

_FRI_DoneMarkers() {
	Folder := _FRI_Folder()
	try {
		Cause := '"cause":{"kind":"reload","reason":"r","step":"c"}'
		Dir := _FRI_Run(Folder, "app-4", '{"interrupted":true,' . Cause . '}')
		Run := _FRI_Find(Folder)
		AssertEqual("reload", Run["kind"])
		AssertEqual("r", Run["reason"])
		AssertEqual(3, Run["index"], "the step the marker names")
		AssertEqual("c", Run["step"])
		AssertTrue(Run["done"] is Map)
		for Index, Done in ['{"interrupted":false}', '{}', '{"interrupted":true,"reported":true}', 'garbage', '[1]',
				'{"interrupted":true,"cause":{"kind":"cancelled"}}'] {
			_FRI_Run(Folder, "app-5" . Index, Done)
			AssertEqual(0, _FRI_Find(Folder), Done)
		}
		_FRI_Run(Folder, "app-6", '{"interrupted":true,"cause":{"step":"none"}}', "01_a.json")
		Named := _FRI_Find(Folder)
		AssertEqual("b", Named["step"], "none names no step")
		AssertEqual("lost", Named["kind"])
		AssertEqual("no_teardown", Named["reason"])
		_FRI_Run(Folder, "app-7", '{"interrupted":true,"cause":{"step":"zz"}}')
		AssertEqual("a", _FRI_Find(Folder)["step"], "an unknown name keeps the computed step")
		Bare := Folder . "\results\app-8"
		DirCreate(Bare)
		AssertEqual(0, _FRI_Find(Folder), "no accepted file")
		FileAppend('{"steps":"a"}', Bare . "\accepted.json", "UTF-8-RAW")
		AssertEqual(0, _FRI_Find(Folder), "no step list")
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: only an untold interrupted run is told", _FRI_DoneMarkers)

; A damaged accepted file can hold an empty step name, or a number. The answers are
; those of the shared finder (field_run_in_app_behaviour_contract.lua, same cases).
_FRI_DamagedSteps() {
	Folder := _FRI_Folder()
	try {
		for Row in [["", 1, "a"], ['"cause":{"kind":"quit"}', 1, "a"], ['"cause":{"kind":"quit","step":3}', 1, "a"],
				['"cause":{"kind":"quit","step":"3"}', 1, "a"], ['"cause":{"kind":"quit","step":""}', 2, ""]] {
			Dir := _FRI_Run(Folder, "app-" . A_Index, Row[1] == "" ? "" : '{"interrupted":true,' . Row[1] . '}')
			FileDelete(Dir . "\accepted.json")
			FileAppend('{"steps":["a","",3]}', Dir . "\accepted.json", "UTF-8-RAW")
			Run := _FRI_Find(Folder)
			AssertEqual(Row[2] . "|" . Row[3], Run["index"] . "|" . Run["step"], "<" . Row[1] . ">")
		}
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: a marker that names no step points at none (interrupted-empty-step)", _FRI_DamagedSteps)

_FRI_Reported() {
	Spec := _FRI_Spec()
	Old := Map("request_id", "app-1", "interrupted", 1, "verdicts", [], "counts", [], "order", Map(), "extra", "kept")
	Marked := FieldRun_ReportedDone(Map("done", Old), Spec, 9)
	AssertEqual("true", Marked["interrupted"].Text)
	AssertEqual("true", Marked["reported"].Text)
	AssertEqual("{}", FieldRun_Json(Marked["verdicts"]))
	AssertEqual("{}", FieldRun_Json(Marked["counts"]))
	AssertEqual("[]", FieldRun_Json(Marked["order"]))
	AssertEqual("kept", Marked["extra"])
	Kept := FieldRun_ReportedDone(Map("done", Map("verdicts", Map("a", "pass"), "order", ["a"])), Spec, 9)
	AssertEqual("pass", Kept["verdicts"]["a"])
	AssertEqual("a", Kept["order"][1])
	New := FieldRun_ReportedDone(Map("done", 0, "request_id", "app-2", "kind", "lost", "reason", "no_teardown",
		"step", ""), Spec, 9)
	AssertEqual(1, New["schema"])
	AssertEqual("app-2", New["request_id"])
	AssertEqual(9, New["pid"])
	AssertEqual("true", New["interrupted"].Text)
	AssertEqual("true", New["reported"].Text)
	AssertEqual("lost|no_teardown|none", New["cause"]["kind"] . "|" . New["cause"]["reason"] . "|" . New["cause"]["step"])
	AssertEqual("b", FieldRun_ReportedDone(Map("done", 0, "request_id", "a", "kind", "lost", "reason", "r",
		"step", "b"), Spec, 9)["cause"]["step"])
}
Test("field run interrupted: the reported marker keeps the run's own record", _FRI_Reported)

_FRI_Takes() {
	global _FieldRun
	Folder := _FRI_Folder()
	Saved := _FieldRun, Lines := []
	try {
		_FieldRun := 0
		AssertEqual(0, FieldRun_TakeInterruptedInApp(Folder))
		Dir := _FRI_Run(Folder, "app-1")
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_FieldRun := {Spec: _FRI_Spec(), Folder: Folder}
		Run := FieldRun_TakeInterruptedInApp()
		AssertEqual("app-1", Run["request_id"])
		AssertContains(FSReadUtf8Exact(Dir . "\done.json"), '"reported":true')
		AssertEqual(0, FieldRun_TakeInterruptedInApp(), "told once")
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "In-app field run app-1 was cut short at step a (lost: no_teardown).")
	} finally {
		_FieldRun := Saved
		LoggerClearTestSink()
		DirDelete(Folder, true)
	}
}
Test("field run interrupted: it is taken once and marked reported", _FRI_Takes)

_FRI_Session(Folder, ReloadMs := "") {
	Spec := _FRI_Spec()
	One := Map("id", "a", "kind", "field_check", "check", "ok", "deadline_seconds", 5)
	Two := Map("id", "r", "kind", "reload", "deadline_seconds", 5)
	Steps := Map("steps", [One, Two], "by_id", Map("a", One, "r", Two),
		"deadline", Map("default", 60, "min", 30, "max", 600))
	return FieldRunSession(Spec, Steps, Folder, 77, Map("poll_ms", 3600000, "runners", Map("ok", (*) => 0),
		"reload", () => false, "reload_ms", () => ReloadMs))
}

_FRI_Closes() {
	Folder := _FRI_Folder()
	try {
		Session := _FRI_Session(Folder)
		Session.CloseInterrupted()
		AssertFalse(FileExist(Folder . "\running.json"))
		DirCreate(Folder . "\results\x1")
		FileAppend('{"request_id":"x1"}', Folder . "\running.json", "UTF-8-RAW")
		Session.CloseInterrupted()
		Done := FSReadUtf8Exact(Folder . "\results\x1\done.json")
		AssertContains(Done, '"interrupted":true')
		AssertContains(Done, '"pid":77,"request_id":"x1"')
		AssertContains(Done, '"order":[],')
		AssertContains(Done, '"verdicts":{}')
		AssertFalse(FileExist(Folder . "\running.json"), "the marker is removed")
		FileAppend('{"request_id":"x2"}', Folder . "\running.json", "UTF-8-RAW")
		Session.CloseInterrupted()
		AssertFalse(FileExist(Folder . "\results\x2"), "no folder is invented")
		for Bad in ['{"request_id":"../x"}', 'junk'] {
			FileAppend(Bad, Folder . "\running.json", "UTF-8-RAW")
			Session.CloseInterrupted()
			AssertFalse(FileExist(Folder . "\running.json"), Bad)
		}
		FileDelete(Folder . "\results\x1\done.json")
		FileAppend("kept", Folder . "\results\x1\done.json", "UTF-8-RAW")
		FileAppend('{"request_id":"x1"}', Folder . "\running.json", "UTF-8-RAW")
		Session.CloseInterrupted()
		AssertEqual("kept", FSReadUtf8Exact(Folder . "\results\x1\done.json"), "a closed run is left alone")
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: a run left open by a gone session is closed", _FRI_Closes)

; A usable resume document, as an ordered list of its members.
_FRI_Resume(Change := 0) {
	Doc := Map("schema", 1, "request_id", "rs", "index", 2, "step", "r", "steps", ["a", "r"],
		"deadline_seconds", 60, "started_at", "S", "elapsed_ms", 1000, "verdicts", Map("a", "pass"),
		"order", ["a"], "codes", ["c1"])
	if Change
		Change.Call(Doc)
	return FieldRun_Json(Doc)
}

_FRI_Read(Folder, Text, Running := '{"request_id":"rs"}') {
	for Name, Content in Map("resume.json", Text, "running.json", Running) {
		try FileDelete(Folder . "\" . Name)
		if Content != ""
			FileAppend(Content, Folder . "\" . Name, "UTF-8-RAW")
	}
	Session := _FRI_Session(Folder)
	Run := Session.ReadResume()
	return {run: Run, read: Session.ResumeRead}
}

_FRI_ResumeUsable() {
	Folder := _FRI_Folder()
	try {
		Absent := _FRI_Read(Folder, "")
		AssertEqual(0, Absent.run)
		AssertFalse(Absent.read)
		Before := A_TickCount
		Got := _FRI_Read(Folder, _FRI_Resume())
		AssertTrue(Got.read)
		Run := Got.run
		AssertEqual("rs", Run.Request["request_id"])
		AssertEqual(2, Run.Index)
		AssertEqual("r", Run.Request["steps"][2]["id"])
		AssertEqual(Folder . "\results\rs", Run.Dir)
		AssertEqual("pass", Run.Verdicts["a"])
		AssertEqual("a", Run.Order[1])
		AssertEqual("c1", Run.ResumeCodes[1])
		AssertEqual("S", Run.StartedAt)
		AssertEqual(60000, Run.DeadlineTick - Run.StartTick)
		AssertTrue(Run.StartTick >= Before - 1000 && Run.StartTick <= A_TickCount - 1000, "started 1000 ms ago")
		AssertFalse(Run.Reloading)
		AssertEqual(0, Run.Observer)
		AssertTrue(IsObject(_FRI_Read(Folder, _FRI_Resume((D) => D["elapsed_ms"] := 0)).run), "zero elapsed")
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: a usable resume file restores the run", _FRI_ResumeUsable)

_FRI_ResumeRefused() {
	Folder := _FRI_Folder()
	try {
		Changes := [(D) => D["schema"] := 2, (D) => D["request_id"] := "b d", (D) => D["steps"] := "a",
			(D) => D["index"] := "2", (D) => D["deadline_seconds"] := "60", (D) => D["elapsed_ms"] := -1,
			(D) => D["elapsed_ms"] := "1", (D) => D["started_at"] := 0, (D) => D["verdicts"] := [],
			(D) => D["order"] := "a", (D) => D["codes"] := "c", (D) => D["steps"] := ["a", "zz"],
			(D) => D["steps"] := [1, "r"], (D) => D["index"] := 0, (D) => D["index"] := 3, (D) => D["index"] := 1,
			(D) => D["step"] := "a", (D) => D["verdicts"] := Map("zz", "pass"),
			(D) => D["verdicts"] := Map("a", "great")]
		for Index, Change in Changes {
			Got := _FRI_Read(Folder, _FRI_Resume(Change))
			AssertEqual(0, Got.run, "change " . Index)
			AssertTrue(Got.read, "it is still consumed")
		}
		AssertEqual(0, _FRI_Read(Folder, _FRI_Resume(), "").run, "no running marker")
		AssertEqual(0, _FRI_Read(Folder, _FRI_Resume(), '{"request_id":"other"}').run, "another run's marker")
		AssertEqual(0, _FRI_Read(Folder, "junk").run)
	} finally
		DirDelete(Folder, true)
}
Test("field run interrupted: an unusable resume file is refused", _FRI_ResumeRefused)
