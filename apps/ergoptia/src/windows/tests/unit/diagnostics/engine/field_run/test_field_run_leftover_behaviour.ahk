; tests/unit/diagnostics/engine/field_run/test_field_run_leftover_behaviour.ahk

; ==============================================================================
; MODULE: Field Run Left-over And In-app Behaviour Tests (Windows)
; DESCRIPTION:
; The runs a reload or a crash cut short, the resume file, the in-app run and
; the single notice of an interrupted one. The session fixtures come from
; test_field_run_session_behaviour.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Left Over =======
; ============================
; ============================

_FRSB_WriteMarker(Session, Id, Text) {
	DirCreate(Session.Path("results") . "\" . Id)
	FileAppend(Text, Session.Path("running"), "UTF-8-RAW")
}

_FRSB_ClosesCutShortRuns() {
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, _FRSB_Passing())
		DirCreate(Folder . "\run\results")
		_FRSB_WriteMarker(Session, "r-old", '{"schema":1,"request_id":"r-old"}')
		Session.Start()
		Dir := Session.Path("results") . "\r-old"
		Done := _FRSB_Read(Dir . "\done.json")
		AssertEqual("r-old", Done["request_id"])
		AssertEqual(4321, Done["pid"])
		AssertContains(FSReadUtf8Exact(Dir . "\done.json"), '"interrupted":true')
		AssertEqual(0, Done["order"].Length)
		AssertFalse(FileExist(Session.Path("running")), "the marker is removed")
		; An already finished run is left exactly as it was.
		_FRSB_WriteMarker(Session, "r-done", '{"schema":1,"request_id":"r-done"}')
		FileAppend("kept", Session.Path("results") . "\r-done\done.json", "UTF-8-RAW")
		Session.CloseInterrupted()
		AssertEqual("kept", FSReadUtf8Exact(Session.Path("results") . "\r-done\done.json"))
		; A marker naming no folder, or unreadable, is removed and writes nothing.
		FileAppend('{"request_id":"r-ghost"}', Session.Path("running"), "UTF-8-RAW")
		Session.CloseInterrupted()
		AssertFalse(DirExist(Session.Path("results") . "\r-ghost"))
		AssertFalse(FileExist(Session.Path("running")))
		FileAppend("garbage", Session.Path("running"), "UTF-8-RAW")
		Session.CloseInterrupted()
		AssertFalse(FileExist(Session.Path("running")))
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: a run cut short by a crash is closed as interrupted (field-run-session-cut)",
	_FRSB_ClosesCutShortRuns)

_FRSB_ResumeBody(Changes) {
	Data := Map("schema", 1, "request_id", "r-res", "index", 2, "step", "driver_reload",
		"steps", ["first", "driver_reload", "last"], "deadline_seconds", 60, "started_at", "x", "elapsed_ms", 0,
		"verdicts", Map("first", "pass"), "order", ["first"], "codes", [])
	for Key, Value in Changes
		Data[Key] := Value
	return FieldRun_Json(Data)
}

_FRSB_UnusableResume() {
	; Each change makes the resume unusable; the unchanged document is usable.
	Changes := [Map("index", 1), Map("index", 0), Map("index", 4), Map("step", "last"), Map("steps", ["nope"]),
		Map("request_id", "other"), Map("elapsed_ms", -1), Map("schema", 2),
		Map("verdicts", Map("first", "maybe")), Map("verdicts", Map("ghost", "pass"))]
	for Change in Changes {
		Folder := _FRSB_Folder()
		Session := 0
		try {
			Session := _FRSB_Session(Folder, _FRSB_Passing())
			DirCreate(Folder . "\run\results\r-res")
			FileAppend('{"schema":1,"request_id":"r-res"}', Session.Path("running"), "UTF-8-RAW")
			FileAppend(_FRSB_ResumeBody(Change), Session.Path("resume"), "UTF-8-RAW")
			Result := Session.ReadResume()
			AssertEqual(0, Result, "unusable: " . FieldRun_Json(Change))
			AssertTrue(Session.ResumeRead, "the unusable file is still to be consumed")
		} finally _FRSB_Cleanup(Session, Folder)
	}
	Folder := _FRSB_Folder()
	Session := 0
	try {
		Session := _FRSB_Session(Folder, _FRSB_Passing())
		DirCreate(Folder . "\run")
		FileAppend('{"schema":1,"request_id":"r-res"}', Session.Path("running"), "UTF-8-RAW")
		FileAppend(_FRSB_ResumeBody(Map("elapsed_ms", 4000)), Session.Path("resume"), "UTF-8-RAW")
		Before := A_TickCount
		Run := Session.ReadResume()
		AssertEqual(2, Run.Index)
		AssertEqual(3, Run.Request["steps"].Length)
		AssertEqual("pass", Run.Verdicts["first"])
		AssertTrue(Run.StartTick <= Before - 4000 + 100, "the elapsed time is carried over")
		AssertEqual(60000, Run.DeadlineTick - Run.StartTick, "the request deadline counts from the first start")
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: only a consistent resume file carries a run on (field-run-session-resume)",
	_FRSB_UnusableResume)





; ==============================
; ==============================
; ======= 2/ In-app Runs =======
; ==============================
; ==============================

_FRSB_InApp() {
	Folder := _FRSB_Folder()
	Session := 0
	Events := []
	try {
		Session := _FRSB_Session(Folder, _FRSB_Passing())
		Session.Start()
		FileAppend("x", Session.Path("request"), "UTF-8-RAW")
		AssertEqual(0, Session.SubmitInApp(Map(), &Reason))
		AssertEqual("busy", Reason, "a pending request wins")
		FileDelete(Session.Path("request"))
		Observer := Map(
			"step_started", (Index, Step) => Events.Push("start " . Index . " " . Step["id"]),
			"step_recorded", _FRSB_RaisingRunner,
			"finished", (Info, Dir) => Events.Push("finished " . (Info["interrupted"] ? 1 : 0)))
		Started := Session.SubmitInApp(Observer, &Reason)
		AssertEqual("", Reason)
		AssertTrue(RegExMatch(Started["request_id"], "^app-\d{8}T\d{6}Z$") > 0, Started["request_id"])
		AssertEqual(2, Started["steps"].Length, "only the field checks run in the app")
		AssertEqual("driver_reload", Started["not_run"][1]["step"])
		AssertEqual("needs_collector", Started["not_run"][1]["reason"])
		AssertTrue(_FRSB_WaitFor(Started["dir"] . "\done.json"), "a raising observer never stops the run")
		Sleep(50) ; host-bound: the other process writes on its own schedule
		Text := ""
		for Event in Events
			Text .= Event . ";"
		AssertEqual("start 1 first;start 2 last;finished 0;", Text)
		AssertFalse(Session.CancelInApp(), "nothing is left to cancel")
	} finally _FRSB_Cleanup(Session, Folder)
}
Test("field run session: an in-app run lists the reload as not run and tells its observer (field-run-session-in-app)",
	_FRSB_InApp)





; =====================================
; =====================================
; ======= 3/ Interrupted In-app =======
; =====================================
; =====================================

_FRSB_Run(Results, Name, Done := "", Recorded := 0) {
	Dir := Results . "\" . Name
	DirCreate(Dir)
	FileAppend('{"steps":["a","b","c"]}', Dir . "\accepted.json", "UTF-8-RAW")
	if Done != ""
		FileAppend(Done, Dir . "\done.json", "UTF-8-RAW")
	loop Recorded
		FileAppend("{}", Dir . "\0" . A_Index . "_" . ["a", "b", "c"][A_Index] . ".json", "UTF-8-RAW")
	return Dir
}

_FRSB_FindsInterrupted() {
	Spec := _FRSB_Spec()
	Folder := _FRSB_Folder()
	Results := Folder . "\results"
	try {
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "no results folder")
		_FRSB_Run(Results, "r-collector")
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "a collector's run is not told")
		_FRSB_Run(Results, "app-20260101T000000Z", "", 1)
		Lost := FieldRun_InterruptedRun(Results, Spec)
		AssertEqual("app-20260101T000000Z", Lost["request_id"])
		AssertEqual("lost", Lost["kind"])
		AssertEqual("no_teardown", Lost["reason"])
		AssertEqual(2, Lost["index"], "the first step without a result")
		AssertEqual("b", Lost["step"])
		AssertEqual(3, Lost["total"])
		AssertEqual(0, Lost["done"])
		; Only the newest in-app run is considered.
		_FRSB_Run(Results, "app-20260102T000000Z", '{"interrupted":false}')
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "a finished run is not told")
		_FRSB_Run(Results, "app-20260103T000000Z", '{"interrupted":true,"reported":true}')
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "a reported run is told once")
		_FRSB_Run(Results, "app-20260104T000000Z",
			'{"interrupted":true,"cause":{"kind":"cancelled","reason":"user_cancelled","step":"a"}}')
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "a cancelled run is not told")
		_FRSB_Run(Results, "app-20260105T000000Z",
			'{"interrupted":true,"cause":{"kind":"reload","reason":"reload","step":"c"}}', 0)
		Named := FieldRun_InterruptedRun(Results, Spec)
		AssertEqual(3, Named["index"], "the done marker's step wins over the first missing result")
		AssertEqual("c", Named["step"])
		AssertEqual("reload", Named["kind"])
		_FRSB_Run(Results, "app-20260106T000000Z",
			'{"interrupted":true,"cause":{"kind":"exit","reason":"menu","step":"none"}}', 2)
		None := FieldRun_InterruptedRun(Results, Spec)
		AssertEqual(3, None["index"])
		AssertEqual("c", None["step"])
		AssertEqual("menu", None["reason"])
		DirCreate(Results . "\app-20260107T000000Z")
		AssertEqual(0, FieldRun_InterruptedRun(Results, Spec), "a run that was never accepted is not told")
	} finally DirDelete(Folder, true)
}
Test("field run: the latest untold in-app run is found with the step it stopped at (field-run-interrupted)",
	_FRSB_FindsInterrupted)

; The person is told of the run even when its folder refuses the mark.
_FRSB_Unmarked() {
	Folder := _FRSB_Folder()
	try {
		_FRSB_Run(Folder . "\results", "app-20260201T000000Z", "", 2)
		Take := FieldRun_TakeInterruptedInApp.Bind(Folder)
		AssertEqual("c", _LXO_With(_FieldRun_Publish, _CWRU_Throw.Bind("folder refused"), Take)["step"])
		AssertContains(_ENR_Logged(),
			"The interrupted field run app-20260201T000000Z could not be marked reported: folder refused")
		AssertEqual("c", Take.Call()["step"], "an unmarked run is told again")
		AssertEqual(0, Take.Call())
		AssertEqual(0, _LXO_With(FSReadUtf8Exact, _CWRU_Throw.Bind("disk"), () => _FieldRun_ReadDocument("x")),
			"a file that cannot be read is no document")
	} finally DirDelete(Folder, true)
}
Test("field run: an interrupted run that cannot be marked is still told (field-run-interrupted-unmarked)",
	_LEX_Isolated.Bind(_FRSB_Unmarked))

_FRSB_TakeOnce() {
	Folder := _FRSB_Folder()
	try {
		Dir := _FRSB_Run(Folder . "\results", "app-20260201T000000Z", "", 2)
		Taken := FieldRun_TakeInterruptedInApp(Folder)
		AssertEqual("c", Taken["step"])
		Text := FSReadUtf8Exact(Dir . "\done.json")
		AssertContains(Text, '"reported":true')
		AssertContains(Text, '"interrupted":true')
		Done := JsonParse(Text)
		AssertEqual("lost", Done["cause"]["kind"])
		AssertEqual("c", Done["cause"]["step"])
		AssertEqual("app-20260201T000000Z", Done["request_id"])
		AssertEqual(0, FieldRun_TakeInterruptedInApp(Folder), "it is told once")
		; A marker written by the driver keeps its own facts.
		Dir := _FRSB_Run(Folder . "\results", "app-20260202T000000Z",
			'{"interrupted":true,"request_id":"app-20260202T000000Z","pid":7,"verdicts":{},"counts":{},"order":[],'
			. '"cause":{"kind":"exit","reason":"menu","step":"b"}}', 1)
		AssertEqual("b", FieldRun_TakeInterruptedInApp(Folder)["step"])
		Text := FSReadUtf8Exact(Dir . "\done.json")
		AssertContains(Text, '"reported":true')
		AssertContains(Text, '"interrupted":true')
		AssertContains(Text, '"order":[]')
		Done := JsonParse(Text)
		AssertEqual(7, Done["pid"])
		AssertEqual("menu", Done["cause"]["reason"])
	} finally DirDelete(Folder, true)
}
Test("field run: an interrupted in-app run is marked reported and told once (field-run-interrupted-take)",
	_FRSB_TakeOnce)

_FRSB_InstalledFolder() {
	Spec := Map("folder", Map("windows", Map("base", "LW_FRSB_BASE", "segments", ["Vendor", "field-run"])))
	Saved := EnvGet("LW_FRSB_BASE")
	try {
		EnvSet("LW_FRSB_BASE", "C:\base")
		AssertEqual("C:\base\Vendor\field-run", _FieldRun_InstalledFolder(Spec))
		EnvSet("LW_FRSB_BASE", "")
		AssertThrows(() => _FieldRun_InstalledFolder(Spec), "an empty base is refused")
	} finally EnvSet("LW_FRSB_BASE", Saved)
}
Test("field run: the installed folder follows the declared base and segments (field-run-installed-folder)",
	_FRSB_InstalledFolder)

_FRSB_StartGuards() {
	global _FieldRun
	Saved := _FieldRun
	try {
		_FieldRun := Map()
		AssertThrows(() => FieldRun_Start("C:\clone", () => true), "a second owner is refused")
		_FieldRun := 0
		AssertThrows(() => FieldRun_Start("", () => true), "an installed driver has no clone")
		AssertThrows(() => FieldRun_Start(1, () => true), "a clone root is a path")
		AssertEqual(0, _FieldRun, "a refused start leaves no owner")
		FieldRun_Stop()
		AssertEqual(0, _FieldRun)
	} finally _FieldRun := Saved
}
Test("field run: a developer run needs a clone and one owner (field-run-start-guard)", _FRSB_StartGuards)
