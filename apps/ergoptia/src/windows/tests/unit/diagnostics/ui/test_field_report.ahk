; tests/unit/diagnostics/ui/test_field_report.ahk

; ==============================================================================
; MODULE: In-App Field Report Tests (Windows)
; DESCRIPTION:
; Débogage's « Lancer le field report (tous les tests) » over a real field run
; session in a temporary folder (diagnostics/engine/field_run/field_run.ahk) and the
; report (diagnostics/ui/field_check/field_report.ahk):
; 1. the menu routes the row, which stands just before Tests;
; 2. the session runs its field check steps in-process, writes the same result
;    files, leaves the timed reload out by name and tells its observer each
;    step and the end; a second run is refused while one goes on;
; 3. a cancelled run is closed as interrupted and its observer told once;
; 4. the report names the counts, each verdict with its title and the
;    TODO-tests field points of the shipped coverage, the steps not run with
;    their reason and points, the rows to run separately and the folder; its
;    evidence line follows the macOS and Linux grammar;
; 5. the progress window: a page that loads late gets the step states so far,
;    each change and the end reach the page, and its buttons open the run's
;    folder, copy its report and file its issue with the evidence line; the
;    command opens it, a second click brings it back;
; 6. the run never goes on unseen (field report 2026-12-09): Close and the
;    close box during the run ask first, continuing keeps the window or opens
;    it again, a window that cannot open stops the run and its report opens in
;    the one-click dialog, and each step but the input probes raises it;
; 7. a run its driver died under is told once at the next start, with its
;    step, its cause and its folder; the input probes' window can be skipped;
; 8. the run's aggregate (maintainer, 2026-12-21): report.json holds every
;    result document the session wrote, in order, with its title, points and
;    report lines, and report.txt the text « Copier le rapport » copies; the
;    window's end names report.json and each step's lines, and « Afficher dans
;    l'Explorateur » selects report.json.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A fresh field run folder.
_TFR_Folder() {
	Folder := A_Temp . "\ergopti_field_report_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder)
	return Folder
}

; A session over a three-step declaration: two checks and the timed reload.
_TFR_Session(Folder, Runners) {
	global _SharedDir
	Spec := FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	Path := Folder . "\steps.json"
	FileAppend('{"deadline_seconds":{"default":60,"min":30,"max":600},"steps":['
		. '{"id":"field_network","kind":"field_check","check":"network","deadline_seconds":5,"proves":"x"},'
		. '{"id":"driver_reload","kind":"reload","deadline_seconds":5,"proves":"x"},'
		. '{"id":"field_composer","kind":"field_check","check":"composer","deadline_seconds":5,"proves":"x"}]}',
		Path, "UTF-8-RAW")
	Steps := FieldRun_LoadSteps(Path, Spec, Runners)
	Session := FieldRunSession(Spec, Steps, Folder . "\run", 4242,
		Map("poll_ms", 50, "runners", Runners, "reload", () => false, "reload_ms", () => ""))
	Session.Start()
	return Session
}

; A passing tray check report.
_TFR_Report() {
	Report := ComposerCheck_NewReport()
	ComposerCheck_Step(Report, "probe", "pass")
	return Report
}

; Waits up to TimeoutMs for a condition, letting the session's timers run.
_TFR_WaitUntil(Condition, TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS) {
	Started := A_TickCount
	while !Condition.Call() && (A_TickCount - Started < TimeoutMs)
		Sleep(20)
	return Condition.Call()
}

_TFR_Translate(Key) {
	if Key == "common.label_value"
		return "{1} : {2}"
	if Key == "field_check.all.saved_in"
		return "saved {1}"
	return "[" . Key . "]"
}





; ===========================
; ===========================
; ======= 2/ The row ========
; ===========================
; ===========================

_TFR_RowIsRouted() {
	Body := _DriverFuncBody("_MI_BuildDebuggingMenu")
	Assert(Body != "", "the Debug builder must exist before checking its commands")
	; The driver source reads each generated constant as the string it stands for.
	AssertTrue(InStr(Body, _DriverResolveConstants("MenuCommand.FIELD_REPORT") . ", (*) => FieldReport_Command(),") > 0,
		"the Debug menu routes the field report row")
	Debug := _MM_GetManifestRoot()["debug_menu"]
	At := 0
	for Index, Row in Debug
		if Row.Get("id", "") == "field_report"
			At := Index
	AssertTrue(At > 0, "the Debug menu declares the field report row")
	AssertEqual("debug_tests", Debug[At + 1].Get("id", ""), "the field report row stands just before Tests")
}
Test("field report: the Debug menu routes the row just before Tests (field-report-in-app)", _TFR_RowIsRouted)





; ===========================
; ===========================
; ======= 3/ The run ========
; ===========================
; ===========================

_TFR_RunsInApp() {
	Folder := _TFR_Folder()
	Session := 0
	Events := [], Held := []
	; The first step answers once the second run was refused: a run that ends before that
	; is no longer busy (red once on a loaded host).
	Runners := Map(
		"network", (Spec, Done) => Held.Push(Done),
		"composer", (Spec, Done) => Done.Call("fail", ["probe_fail"]))
	try {
		Session := _TFR_Session(Folder, Runners)
		Observer := Map(
			"step_started", (Index, Step) => Events.Push("start:" . Step["id"]),
			"step_recorded", (Index, Step, Result) => Events.Push("record:" . Result["step"] . ":" . Result["verdict"]),
			"finished", (Done, Dir) => Events.Push("done:" . (Done["interrupted"] ? "1" : "0")))
		Run := Session.SubmitInApp(Observer, &Reason)
		Assert(IsObject(Run), "the in-app run starts")
		AssertTrue(InStr(Run["request_id"], Session.Spec["in_app_prefix"]) == 1, "an in-app request id")
		AssertEqual(1, Run["not_run"].Length, "the timed reload is left out")
		AssertEqual("driver_reload", Run["not_run"][1]["step"])
		AssertEqual("needs_collector", Run["not_run"][1]["reason"])
		AssertFalse(FileExist(Session.Path("request")), "no request file is written")
		Again := Session.SubmitInApp(Map(), &Busy)
		AssertFalse(IsObject(Again), "a second run is refused while one goes on")
		AssertEqual("busy", Busy)
		Assert(_TFR_WaitUntil(() => Held.Length), "the first step starts")
		Held[1].Call("pass", ["ok"], _TFR_Report())
		Done := Run["dir"] . "\" . Session.Spec["files"]["done"]
		Assert(_TFR_WaitUntil(() => FileExist(Done) != ""), "the run writes its done marker")
		AssertEqual("pass", JsonParse(FSReadUtf8Exact(Run["dir"] . "\01_field_network.json"))["verdict"])
		AssertEqual("fail", JsonParse(FSReadUtf8Exact(Run["dir"] . "\02_field_composer.json"))["verdict"])
		Joined := ""
		for Event in Events
			Joined .= (Joined == "" ? "" : " ") . Event
		AssertEqual("start:field_network record:field_network:pass start:field_composer record:field_composer:fail done:0",
			Joined, "the observer hears each step and the end")
	} finally {
		if IsObject(Session)
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field report: the session runs its field check steps in-app and tells its observer (field-report-in-app)",
	_TFR_RunsInApp)

_TFR_CancelClosesTheRun() {
	Folder := _TFR_Folder()
	Session := 0
	Finished := []
	; The network check never answers: the run waits on it
	Runners := Map("network", (Spec, Done) => true, "composer", (Spec, Done) => Done.Call("pass", []))
	try {
		Session := _TFR_Session(Folder, Runners)
		Run := Session.SubmitInApp(Map("finished", (Done, Dir) => Finished.Push(Done)), &Reason)
		Assert(IsObject(Run), "the in-app run starts")
		AssertTrue(Session.CancelInApp(), "the person cancels the run")
		AssertFalse(Session.CancelInApp(), "nothing is left to cancel")
		DoneText := FSReadUtf8Exact(Run["dir"] . "\" . Session.Spec["files"]["done"])
		AssertContains(DoneText, '"interrupted":true', "a cancelled run is closed as interrupted")
		Done := JsonParse(DoneText)
		AssertEqual("cancelled", Done["cause"]["kind"], "its cause is named as macOS and Linux name it")
		AssertEqual("user_cancelled", Done["cause"]["reason"])
		AssertEqual("field_network", Done["cause"]["step"], "with the step it stopped at")
		AssertEqual(1, Finished.Length, "the observer is told once")
		AssertTrue(Finished[1]["interrupted"])
	} finally {
		if IsObject(Session)
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field report: a cancelled in-app run is closed as interrupted (field-report-in-app)", _TFR_CancelClosesTheRun)





; =============================
; =============================
; ======= 4/ The report =======
; =============================
; =============================

_TFR_Text() {
	Results := [
		Map("step", "field_network", "verdict", "pass", "codes", ["ok"], "report", _TFR_Report()),
		Map("step", "field_boot_cost", "verdict", "fail", "codes", ["boot_ms_3010", "budget_ms_2500"], "report", 0),
		Map("step", "field_composer", "verdict", "timeout", "codes", ["deadline_90s"], "report", 0)]
	Steps := [Map("id", "field_network", "check", "network"), Map("id", "field_boot_cost", "check", "boot_cost"),
		Map("id", "field_composer", "check", "composer")]
	; The shipped coverage: the report named steps only before it (TODO.md, 2026-12-12)
	Points := FieldReport_PointsByStep(FieldReport_LoadCoverage())
	Summary := FieldReport_Summary(Results, [Map("step", "driver_reload", "reason", "needs_collector")], Steps,
		Map("request_id", "app-20261124T120000Z", "interrupted", false), "C:\fr\results\app-20261124T120000Z", Points)
	Text := FieldReport_Text(Summary, _TFR_Translate)
	AssertTrue(InStr(Text, "[field_check.all.verdict_fail]`n[OK] 1 · [X] 1 · [T] 1 · [-] 1") == 1, Text)
	AssertTrue(InStr(Text, "[OK] [menu.debug.field_check_network] — field_network, corporate_network`n"
		. "    [OK] [field_check.step.probe]") > 0, Text)
	AssertTrue(InStr(Text, "[X] [field_report.step_title.field_boot_cost] — field_boot_cost, boot_menu_timings`n"
		. "    boot_ms_3010, budget_ms_2500") > 0, Text)
	AssertTrue(InStr(Text, "[T] [menu.debug.composer_check] — field_composer, composed_layout_keyboard`n"
		. "    deadline_90s") > 0, Text)
	AssertTrue(InStr(Text, "[field_check.all.not_run_header]`n[-] driver_reload — timing_budgets : "
		. "[field_check.all.reason.needs_collector]") > 0, Text)
	AssertTrue(InStr(Text, "[field_check.all.separate_header]") > 0, Text)
	AssertTrue(InStr(Text, "[menu.debug.send_probe]") > 0 && InStr(Text, "[menu.debug.hook_probe]") > 0,
		"the two input probes are run separately")
	AssertTrue(InStr(Text, "saved C:\fr\results\app-20261124T120000Z`n[field_check.all.attach]") > 0, Text)
	AssertEqual("check=field_report verdict=fail request=app-20261124T120000Z pass=1 fail=1 timeout=1 not_run=1"
		. " field_network=pass field_boot_cost=fail field_composer=timeout", FieldReport_LogLine(Summary))
	Cut := FieldReport_Summary([], [], [], Map("request_id", "app-1", "interrupted", true), "C:\fr", Map())
	AssertTrue(InStr(FieldReport_Text(Cut, _TFR_Translate), "[field_check.all.interrupted]") == 1,
		"an interrupted run says so first")
}
Test("field report: the report names each verdict, the steps not run and the folder (field-report-in-app)", _TFR_Text)

; Each step's points come from the coverage once each, in its order; a coverage
; without points or a point without an id stops the caller.
_TFR_PointsByStep() {
	global _DriverDir, _SharedDir
	Coverage := Map("points", [
		Map("id", "pac_real", "checks", [Map("step", "field_network"), Map("step", "field_network", "report", ["x"])]),
		Map("id", "corporate", "checks", [Map("step", "field_network")]),
		Map("id", "timed_reload", "checks", [Map("step", "driver_reload")]),
		Map("id", "untestable", "checks", [], "not_testable", "needs a person")])
	Points := FieldReport_PointsByStep(Coverage)
	AssertEqual("pac_real,corporate", _TFR_JoinCodes(Points["field_network"]))
	AssertEqual("timed_reload", _TFR_JoinCodes(Points["driver_reload"]))
	AssertEqual(2, Points.Count, "a point with no check names no step")
	AssertThrows(() => FieldReport_PointsByStep(Map()), "a coverage without points")
	AssertThrows(() => FieldReport_PointsByStep(Map("points", [Map("checks", [])])), "a point without an id")
	; Every shipped step decides at least one point
	Shipped := FieldReport_PointsByStep(FieldReport_LoadCoverage())
	for Step in FieldRun_LoadSteps(_DriverDir . "\diagnostics\data\field_run_steps.json",
		FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json"), FieldRun_Runners())["steps"]
		AssertTrue(Shipped.Has(Step["id"]) && Shipped[Step["id"]].Length > 0, Step["id"] . " decides no field point")
}
Test("field report: each step's field points come from the coverage (field-report-in-app)", _TFR_PointsByStep)

; The maintainer's choice of 2026-11-24: the two input probes run inside the
; field report row, after a notice asking not to type, instead of being listed
; as rows to run separately.
_TFR_InputProbesAreSteps() {
	global _DriverDir, _SharedDir
	Results := [
		Map("step", "field_send_probe", "verdict", "pass", "codes", ["rows_8", "exact_rows_8"], "report", 0),
		Map("step", "field_hook_probe", "verdict", "skip", "codes", ["not_started_keys_held"], "report", 0)]
	Steps := [Map("id", "field_send_probe", "check", "send_probe"), Map("id", "field_hook_probe", "check", "hook_probe")]
	Summary := FieldReport_Summary(Results, [], Steps, Map("request_id", "app-1", "interrupted", false), "C:\fr", Map())
	for Row in Summary["separate"]
		AssertTrue(Row != MenuCommand.SEND_PROBE && Row != MenuCommand.HOOK_PROBE,
			"an input probe the run takes is not left to run separately: " . Row)
	Text := FieldReport_Text(Summary, _TFR_Translate)
	AssertTrue(InStr(Text, "[OK] [menu.debug.send_probe] — field_send_probe`n    rows_8, exact_rows_8") > 0, Text)
	AssertTrue(InStr(Text, "[-] [menu.debug.hook_probe] — field_hook_probe`n    not_started_keys_held") > 0, Text)
	Checks := ""
	for Step in FieldRun_LoadSteps(_DriverDir . "\diagnostics\data\field_run_steps.json",
		FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json"), FieldRun_Runners())["steps"]
		Checks .= " " . Step.Get("check", "")
	AssertContains(Checks, " send_probe", "the shipped steps run the send comparison")
	AssertContains(Checks, " hook_probe", "the shipped steps run the hook order check")
}
Test("field report: the input probes run inside the report, not separately (field-report-input-probes)",
	_TFR_InputProbesAreSteps)

; A probe that could not start is a skip naming why; a finished one passes or
; fails with its closed codes, and one that raises fails the step.
_TFR_InputProbeOutcome() {
	Settled := []
	Record := (Verdict, Codes) => Settled.Push(Verdict . ":" . _TFR_JoinCodes(Codes))
	_FieldRun_InputProbeAfterNotice(() => Map("state", "aborted", "reason", "paused"), _FieldRun_SendProbeCodes, Record)
	Rows := [Map("scenario", "burst", "exact", 4, "n", 4), Map("scenario", "paste", "exact", 3, "n", 4),
		Map("scenario", "rival", "exact", 0, "n", 4)]
	_FieldRun_InputProbeAfterNotice(() => Map("state", "done", "pass", false, "rows", Rows), _FieldRun_SendProbeCodes,
		Record)
	Hook := Map("state", "done", "pass", false,
		"verdict", Map("before", "test_first", "after", "test_first", "rehook", "no"))
	_FieldRun_InputProbeAfterNotice(() => Hook, _FieldRun_HookProbeCodes, Record)
	_FieldRun_InputProbeAfterNotice(_TFR_RaisingProbe, _FieldRun_SendProbeCodes, Record)
	AssertEqual("skip:not_started_paused", Settled[1], "a probe that did not start is a skip with its reason")
	AssertEqual("fail:rows_3,exact_rows_2", Settled[2], "the send comparison counts its exact rows, the rival one included")
	AssertEqual("fail:before_test_first,after_test_first,rehook_no", Settled[3], "the hook order names both phases")
	AssertEqual("fail:raised", Settled[4], "a probe that raises fails the step")
}
Test("field report: an input probe step settles from the probe's result (field-report-input-probes)",
	_TFR_InputProbeOutcome)

_TFR_RaisingProbe() {
	throw Error("fixture probe failure")
}

_TFR_JoinCodes(Codes) {
	Joined := ""
	for Code in Codes
		Joined .= (Joined == "" ? "" : ",") . Code
	return Joined
}

; A progress over recording effects, bound to a recording window. The stop
; question is held in Box.Asked until the test answers it; a reopen binds a
; fresh recording window unless Box.ReopenOk is false.
_TFR_Progress(Box, CopyOk := true, IssueOk := true) {
	Effects := Map(
		"open_folder", (Dir, File) => (Box.Opened.Push(Dir . (File == "" ? "" : "|" . File)), true),
		"copy", (Text) => (Box.Copies.Push(Text), CopyOk),
		"issue", (Line, Text) => (Box.Issues.Push(Line . "|" . Text), IssueOk))
	Progress := 0
	Ports := Map(
		"confirm_stop", (Done) => Box.Asked.Push(Done),
		"reopen", () => (Box.Reopened += 1, Box.ReopenOk ? (Progress.Bind(_TFR_Window(Box)), true) : false),
		"raise", (Step) => Box.Raised.Push(Step["id"]))
	Progress := FieldReportProgress(Effects, (Step) => (Step.Get("check", "") == "network" ? "Network" : ""),
		() => (Box.Cancelled += 1, true), Ports)
	Progress.Bind(_TFR_Window(Box))
	return Progress
}

; A recording window.
_TFR_Window(Box) {
	Window := {Pushed: Box.Pushed}
	Window.Push := (Self, Json) => (Self.Pushed.Push(Json), true)
	Window.Close := (Self) => (Box.Closed += 1)
	return Window
}

_TFR_Box() {
	return {Pushed: [], Opened: [], Copies: [], Issues: [], Cancelled: 0, Closed: 0, Asked: [], Reopened: 0,
		ReopenOk: true, Raised: []}
}

_TFR_ProgressRun() {
	return Map("request_id", "app-1", "dir", "C:\fr\results\app-1",
		"steps", [Map("id", "field_network", "check", "network"), Map("id", "field_composer", "check", "composer")],
		"not_run", [Map("step", "driver_reload", "reason", "needs_collector")])
}

_TFR_ProgressSummary() {
	return FieldReport_Summary([Map("step", "field_network", "verdict", "pass", "codes", [], "report", 0),
		Map("step", "field_composer", "verdict", "fail", "codes", ["probe_fail"], "report", 0)],
		[Map("step", "driver_reload", "reason", "needs_collector")], _TFR_ProgressRun()["steps"],
		Map("request_id", "app-1", "interrupted", false), "C:\fr\results\app-1", Map())
}

_TFR_ProgressReplaysAndPushes() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Run := _TFR_ProgressRun()
	Progress.Started(Run["steps"][1])
	Progress.Attach(Run)
	AssertEqual(0, Box.Pushed.Length, "nothing reaches a page that has not loaded")
	Progress.OnReady()
	AssertEqual(1, Box.Pushed.Length, "one init message")
	Init := JsonParse(Box.Pushed[1])
	AssertEqual("init", Init["type"])
	AssertEqual("field_report.open_explorer", Init["open_key"])
	AssertEqual("Network", Init["steps"][1]["title"])
	AssertEqual("running", Init["steps"][1]["state"], "the step started before the page loaded")
	AssertEqual("field_composer", Init["steps"][2]["title"], "a step without a Tests row reads as its id")
	AssertEqual("pending", Init["steps"][2]["state"])
	AssertEqual("driver_reload", Init["not_run"][1]["id"])
	AssertEqual("needs_collector", Init["not_run"][1]["reason"])
	Progress.Recorded("field_network", "pass")
	Step := JsonParse(Box.Pushed[2])
	AssertEqual("step", Step["type"])
	AssertEqual("field_network", Step["id"])
	AssertEqual("pass", Step["state"])
	Progress.Finished(_TFR_ProgressSummary(), "the report")
	Done := JsonParse(Box.Pushed[3])
	AssertEqual("done", Done["type"])
	AssertFalse(Done["passed"])
	AssertFalse(Done["interrupted"])
	AssertEqual(1, Done["counts"]["fail"])
	AssertEqual("C:\fr\results\app-1", Done["folder"])
	Late := _TFR_Box()
	LateProgress := _TFR_Progress(Late)
	LateProgress.Attach(Run)
	LateProgress.Recorded("field_network", "pass")
	LateProgress.Finished(_TFR_ProgressSummary(), "the report")
	LateProgress.OnReady()
	AssertEqual(2, Late.Pushed.Length, "a page that loads after the end gets the init and the end")
	AssertEqual("pass", JsonParse(Late.Pushed[1])["steps"][1]["state"])
	AssertEqual("done", JsonParse(Late.Pushed[2])["type"])
}
Test("field report: the progress window gives a late page the states so far (field-report-window)",
	_TFR_ProgressReplaysAndPushes)

_TFR_ProgressCancels() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.OnAction("cancel")
	AssertEqual(1, Box.Cancelled, "Stop cancels the run")
	Ended := _TFR_Box()
	EndedProgress := _TFR_Progress(Ended)
	EndedProgress.Attach(_TFR_ProgressRun())
	EndedProgress.Finished(_TFR_ProgressSummary(), "the report")
	EndedProgress.OnAction("close")
	AssertEqual(0, Ended.Asked.Length, "a finished run closes without a question")
	AssertEqual(0, Ended.Cancelled, "a finished run is not cancelled")
	AssertEqual(1, Ended.Closed)
}
Test("field report: Stop cancels the run and Close after the end closes the window (field-report-window)",
	_TFR_ProgressCancels)

; Field report 2026-12-09: one key on the focused Close button cancelled the
; run and closed its window with nothing said.
_TFR_CloseAsksFirst() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.OnAction("close")
	AssertEqual(1, Box.Asked.Length, "Close during the run asks first")
	AssertEqual(0, Box.Cancelled, "nothing is cancelled before the answer")
	AssertEqual(0, Box.Closed, "the window stays while it asks")
	Progress.OnAction("close")
	AssertEqual(1, Box.Asked.Length, "one question at a time")
	Box.Asked[1].Call(false)
	AssertEqual(0, Box.Cancelled, "« Continuer » keeps the run going")
	AssertEqual(0, Box.Closed)
	AssertTrue(IsObject(Progress.Window), "and its window")
	Progress.OnAction("close")
	Box.Asked[2].Call(true)
	AssertEqual(1, Box.Cancelled, "stopping cancels the run")
	AssertEqual(1, Box.Closed, "and closes its window")
	; The close box (or anything else) closed the window during the run
	Gone := _TFR_Box()
	GoneProgress := _TFR_Progress(Gone)
	GoneProgress.Attach(_TFR_ProgressRun())
	GoneProgress.OnClosed()
	GoneProgress.OnClosed()
	AssertEqual(1, Gone.Asked.Length, "a closed window asks once")
	AssertEqual(0, Gone.Cancelled)
	Gone.Asked[1].Call(false)
	AssertEqual(1, Gone.Reopened, "continuing opens the window again")
	AssertEqual(0, Gone.Cancelled)
	GoneProgress.OnReady()
	AssertEqual("init", JsonParse(Gone.Pushed[Gone.Pushed.Length])["type"], "the page opened again gets every state")
	Lost := _TFR_Box()
	Lost.ReopenOk := false
	LostProgress := _TFR_Progress(Lost)
	LostProgress.Attach(_TFR_ProgressRun())
	LostProgress.OnClosed()
	Lost.Asked[1].Call(false)
	AssertEqual(1, Lost.Cancelled, "a window that cannot open again stops the run: never unseen")
	Late := _TFR_Box()
	LateProgress := _TFR_Progress(Late)
	LateProgress.Attach(_TFR_ProgressRun())
	LateProgress.OnAction("close")
	LateProgress.Finished(_TFR_ProgressSummary(), "the report")
	Late.Asked[1].Call(true)
	AssertEqual(0, Late.Cancelled, "an answer after the end cancels nothing")
}
Test("field report: Close and the close box during the run ask before stopping it (field-report-window)",
	_TFR_CloseAsksFirst)

_TFR_RaisesEachStep() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.Started(Map("id", "field_network", "check", "network"))
	AssertEqual(1, Box.Raised.Length, "a step raises the window")
	Progress.Detach(Progress.Window)
	Progress.Started(Map("id", "field_composer", "check", "composer"))
	AssertEqual(1, Box.Raised.Length, "no window, nothing to raise")
	Fronts := {Count: 0}
	Fake := {Observer: 0}
	Run := Map("request_id", "app-1", "dir", "C:\fr", "steps", [Map("id", "field_network", "check", "network"),
		Map("id", "field_send_probe", "check", "send_probe")], "not_run", [])
	Fake.SubmitInApp := (Self, Observer, &Reason) => (Self.Observer := Observer, Reason := "", Run)
	Fake.CancelInApp := (Self) => true
	Owner := {Value: 0}
	Deps := Map("session", () => Fake, "notify", (Text) => 0, "busy", (Text) => 0,
		"window", (Progress) => (Owner.Value := Progress, Progress.Bind(_TFR_Window(_TFR_Box())), true),
		"front", () => (Fronts.Count += 1, true), "show", (Title, Text) => 0, "ask", (*) => 0,
		"effects", Map("open_folder", (Dir, File) => true, "copy", (Text) => true, "issue", (Line, Text) => true))
	try {
		AssertTrue(FieldReport_Command(Deps))
		Fake.Observer["step_started"].Call(1, Run["steps"][1])
		AssertEqual(1, Fronts.Count, "a step brings the window in front")
		Fake.Observer["step_started"].Call(2, Run["steps"][2])
		AssertEqual(1, Fronts.Count, "an input probe keeps its own window's focus")
	} finally _FieldReport_SetBusy(false)
}
Test("field report: each step but the input probes brings the window in front (field-report-window)",
	_TFR_RaisesEachStep)

_TFR_ProgressActions() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.OnReady()
	Progress.Finished(_TFR_ProgressSummary(), "the report")
	Progress.OnAction("open_folder")
	AssertEqual("C:\fr\results\app-1", Box.Opened[1], "the run's own folder")
	Answer := JsonParse(Box.Pushed[Box.Pushed.Length])
	AssertEqual("open_folder", Answer["action"])
	AssertTrue(Answer["ok"])
	Progress.OnAction("copy")
	AssertEqual("the report", Box.Copies[1])
	AssertTrue(JsonParse(Box.Pushed[Box.Pushed.Length])["ok"])
	Progress.OnAction("issue")
	AssertEqual("check=field_report verdict=fail request=app-1 pass=1 fail=1 not_run=1"
		. " field_network=pass field_composer=fail|the report", Box.Issues[1],
		"the issue carries the run's evidence line and its report")
	AssertEqual("issue", JsonParse(Box.Pushed[Box.Pushed.Length])["action"])
	AssertTrue(JsonParse(Box.Pushed[Box.Pushed.Length])["ok"])
	Before := Box.Pushed.Length
	Progress.OnAction("delete_everything")
	AssertEqual(Before, Box.Pushed.Length, "an unknown action gets no answer")
	Refused := _TFR_Box()
	RefusedProgress := _TFR_Progress(Refused, false, false)
	RefusedProgress.Attach(_TFR_ProgressRun())
	RefusedProgress.OnReady()
	RefusedProgress.OnAction("issue")
	AssertFalse(JsonParse(Refused.Pushed[Refused.Pushed.Length])["ok"], "an issue before the end fails")
	AssertEqual(0, Refused.Issues.Length, "no form before the end")
	RefusedProgress.Finished(_TFR_ProgressSummary(), "the report")
	RefusedProgress.OnAction("copy")
	AssertFalse(JsonParse(Refused.Pushed[Refused.Pushed.Length])["ok"], "a refused clipboard is said")
	RefusedProgress.OnAction("issue")
	AssertFalse(JsonParse(Refused.Pushed[Refused.Pushed.Length])["ok"], "a form that did not open is said")
}
Test("field report: the progress window's buttons act on the run's own folder and report (field-report-window)",
	_TFR_ProgressActions)

_TFR_WindowHost() {
	Body := _DriverFuncBody("_FieldReport_DefaultDeps")
	Assert(Body != "", "the field report's collaborators must exist before checking them")
	AssertTrue(InStr(Body, '"window", (Owner) => FieldReportWindow.Open(Owner)') > 0,
		"the row opens the shared progress window")
	Finish := _DriverFuncBody("_FieldReport_Finish")
	Assert(Finish != "", "the end of the run must exist before checking where its report goes")
	AssertTrue(InStr(Finish, "Progress.Finished(Summary, Text)") > 0, "the report goes to the progress window")
	AssertTrue(InStr(Finish, "if !State.Windowed {") > 0, "the one-click dialog shows it only without a window")
	Deps := _DriverFuncBody("_FieldReport_DefaultDeps")
	AssertTrue(InStr(Deps, '"issue", (Line, Text) => HealthCheck_ReportFieldRun(Line, Text)') > 0,
		"the issue goes through the bug-report link owner")
	Window := FieldReportWindow()
	AssertTrue(Window is WebViewHost, "the window is a WebViewHost: manifest geometry, locale and reading choices")
	Told := {Count: 0}
	Owner := {}
	Owner.OnClosed := (Self) => (Told.Count += 1)
	Window.Owner := Owner
	Window.ResetDone := true
	Window.Opened := true
	Window.Close()
	Window.Close()
	AssertEqual(1, Told.Count, "closing the window tells its owner once")
	Unopened := FieldReportWindow()
	Unopened.Owner := Owner
	Unopened.ResetDone := true
	Unopened.Close()
	AssertEqual(1, Told.Count, "a window that never opened tells nobody: the run goes on")
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.Detach(Progress.Window)
	Progress.OnClosed()
	AssertEqual(0, Box.Cancelled, "a detached window cancels nothing")
	AssertEqual(0, Box.Asked.Length, "nor asks")
	Progress.OnReady()
	AssertEqual(0, Box.Pushed.Length, "a detached window takes no push")
	; The close box during the run asks and keeps the window
	Asked := {Count: 0}
	Running := {}
	Running.Running := (Self) => true
	Running.OnAction := (Self, Name) => (Asked.Count += (Name == "close"))
	Boxed := FieldReportWindow()
	Boxed.Owner := Running
	AssertTrue(Boxed._OnClose(), "the close box during the run is held")
	AssertEqual(1, Asked.Count, "and asks through Close")
	AssertTrue(IsObject(Boxed.Owner), "the window keeps its owner")
}
Test("field report: the progress window is a WebViewHost that tells its owner once (field-report-window)",
	_TFR_WindowHost)

_TFR_Command() {
	Box := {Refusals: [], Notes: [], Shown: [], Windows: 0, Fronts: 0, Owner: 0, RefuseWindow: false, Cancelled: 0,
		Saved: [], Opened: []}
	Fake := {Observer: 0}
	Run := Map("request_id", "app-1", "dir", "C:\fr\results\app-1",
		"steps", [Map("id", "field_network", "check", "network")], "not_run", [])
	Fake.SubmitInApp := (Self, Observer, &Reason) => (Self.Observer := Observer, Reason := "", Run)
	; As the session does: the cancelled run ends at once and tells its observer
	Fake.CancelInApp := (Self) => (Box.Cancelled += 1,
		Self.Observer["finished"].Call(Map("request_id", "app-1", "interrupted", true), Run["dir"]), true)
	Deps := Map("session", () => Fake, "ask", (*) => 0,
		"notify", (Text) => Box.Notes.Push(Text),
		"busy", (Text) => Box.Refusals.Push(Text),
		"window", (Owner) => (Box.Windows += 1, Box.Owner := Owner, !Box.RefuseWindow),
		"front", () => (Box.Fronts += 1, !Box.RefuseWindow),
		"show", (Title, Text) => Box.Shown.Push(Title . "|" . Text),
		"save", (Session, Summary, Text, Details) => (Box.Saved.Push({Session: Session, Text: Text, Details: Details}),
			Summary["dir"] . "\report.json"),
		"effects", Map("open_folder", (Dir, File) => (Box.Opened.Push(File), true), "copy", (Text) => true,
			"issue", (Line, Text) => true))
	try {
		AssertTrue(FieldReport_Command(Deps), "the run starts")
		AssertEqual(1, Box.Windows, "the progress window opens")
		AssertTrue(Box.Owner is FieldReportProgress, "the window follows the run's progress")
		AssertEqual(0, Box.Notes.Length, "the window replaces the start notice")
		AssertFalse(FieldReport_Command(Deps), "a second click starts nothing")
		AssertEqual(1, Box.Fronts, "a second click brings the window back")
		AssertEqual(0, Box.Refusals.Length)
		Fake.Observer["step_recorded"].Call(1, Run["steps"][1], Map("step", "field_network", "verdict", "pass",
			"codes", [], "report", _TFR_Report()))
		Fake.Observer["finished"].Call(Map("request_id", "app-1", "interrupted", false), Run["dir"])
		AssertTrue(InStr(Box.Owner.Text, "C:\fr\results\app-1") > 0, "the report names its folder")
		AssertEqual("C:\fr\results\app-1", Box.Owner.Summary["dir"])
		AssertEqual(1, Box.Saved.Length, "the run's aggregate is saved once at its end")
		AssertTrue(Box.Saved[1].Session == Fake, "through the run's own session")
		AssertEqual(Box.Owner.Text, Box.Saved[1].Text, "report.txt is the text the window copies")
		AssertEqual(1, Box.Saved[1].Details["field_network"].Length, "with each step's report lines")
		AssertEqual("C:\fr\results\app-1\report.json", Box.Owner.Summary["report_file"])
		Box.Owner.OnAction("open_folder")
		AssertEqual("C:\fr\results\app-1\report.json", Box.Opened[1], "Explorer selects report.json")
		AssertEqual(0, Box.Shown.Length, "the report stays in its window")
		AssertEqual(0, Box.Cancelled, "no run was cancelled")
		; Field report 2026-12-09: a run never goes on unseen
		Box.RefuseWindow := true
		AssertTrue(FieldReport_Command(Deps), "the run was handed to the session")
		AssertEqual(1, Box.Cancelled, "without a window the run stops")
		AssertEqual(0, Box.Notes.Length, "it does not go on behind a notice")
		AssertEqual(1, Box.Shown.Length, "its report opens in the one-click dialog")
		AssertTrue(InStr(Box.Shown[1], t("menu.debug.field_report") . "|") == 1, Box.Shown[1])
		AssertFalse(_FieldReport_Busy(), "the next click may start a run")
	} finally _FieldReport_SetBusy(false)
}
Test("field report: the command opens the progress window, and stops the run without one (field-report-window)",
	_TFR_Command)





; The run's aggregate: report.json, built from the files the session wrote,
; holds every result document in order with its title, field points and report
; lines; report.txt is the text the window copies.
_TFR_Aggregate() {
	Folder := _TFR_Folder()
	Session := 0
	Results := []
	Ended := {Done: 0, Dir: ""}
	Runners := Map(
		"network", (Spec, Done) => Done.Call("pass", ["ok"], _TFR_Report()),
		"composer", (Spec, Done) => Done.Call("fail", ["probe_fail"]))
	try {
		Session := _TFR_Session(Folder, Runners)
		Run := Session.SubmitInApp(Map("step_recorded", (Index, Step, Result) => Results.Push(Result),
			"finished", (Done, Dir) => (Ended.Done := Done, Ended.Dir := Dir)), &Reason)
		Assert(IsObject(Run), "the in-app run starts")
		Assert(_TFR_WaitUntil(() => IsObject(Ended.Done)), "the run ends")
		Summary := FieldReport_Summary(Results, Run["not_run"], Run["steps"], Ended.Done, Ended.Dir,
			Map("field_network", ["corporate_network"]))
		Details := FieldReport_StepDetails(Summary, _TFR_Translate)
		Text := FieldReport_Text(Summary, _TFR_Translate)
		Spec := Session.Spec
		Path := FieldReport_SaveAggregate(Summary, Text, Details, Spec, (Step) => "[" . Step["id"] . "]", 4242)
		AssertEqual(Run["dir"] . "\" . Spec["report"]["json"], Path, "report.json lies beside the result files")
		AssertEqual(Text . "`n", FSReadUtf8Exact(Run["dir"] . "\" . Spec["report"]["text"]),
			"report.txt is the text the window copies")
		Raw := FSReadUtf8Exact(Path)
		Report := JsonParse(Raw)
		for Key in Spec["report"]["keys"]
			AssertTrue(Report.Has(Key), "report.json carries " . Key)
		AssertFalse(Report.Has("cause"), "a finished run names no cause")
		AssertContains(Raw, '"interrupted":false', "JSON false stays false")
		AssertContains(Raw, '"unfinished":[]', "an empty list stays a list")
		AssertEqual("windows", Report["driver"])
		AssertEqual("fail", Report["verdict"])
		AssertEqual(Run["request_id"], Report["request_id"])
		AssertEqual(2, Report["steps"].Length, "every step that ran, in order")
		First := Report["steps"][1]
		for Key in Spec["report"]["step_keys"]
			AssertTrue(First.Has(Key), "a step carries " . Key)
		AssertEqual("01_field_network.json", First["file"])
		AssertEqual("[field_network]", First["title"])
		AssertEqual("corporate_network", First["points"][1])
		OnDisk := JsonParse(FSReadUtf8Exact(Run["dir"] . "\01_field_network.json"))
		for Key, Value in OnDisk
			AssertTrue(First["result"].Has(Key), "the whole result document: " . Key)
		AssertEqual(OnDisk["finished_at"], First["result"]["finished_at"])
		AssertEqual("[OK] [field_check.step.probe]", First["details"][1], "the network row's own sentences")
		Second := Report["steps"][2]
		AssertEqual("02_field_composer.json", Second["file"])
		AssertEqual("fail", Second["result"]["verdict"])
		AssertEqual("probe_fail", Second["result"]["codes"][1])
		AssertEqual("probe_fail", Second["details"][1], "a failed step says why")
		AssertEqual("driver_reload", Report["not_run"][1]["step"])
		AssertEqual("needs_collector", Report["not_run"][1]["reason"])
		AssertEqual("[driver_reload]", Report["not_run"][1]["title"])
	} finally {
		if IsObject(Session)
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field report: the run's aggregate holds every step's result, title and lines (field-report-aggregate)",
	_TFR_Aggregate)

; A cancelled run's aggregate names its cause and the steps without a result;
; a folder without its accepted file is refused, never half-written.
_TFR_AggregateInterrupted() {
	Folder := _TFR_Folder()
	Session := 0
	Ended := {Done: 0, Dir: ""}
	; The network check never answers: the run waits on it
	Runners := Map("network", (Spec, Done) => true, "composer", (Spec, Done) => Done.Call("pass", []))
	try {
		Session := _TFR_Session(Folder, Runners)
		Run := Session.SubmitInApp(Map("finished", (Done, Dir) => (Ended.Done := Done, Ended.Dir := Dir)), &Reason)
		AssertTrue(Session.CancelInApp(), "the person cancels the run")
		Summary := FieldReport_Summary([], Run["not_run"], Run["steps"], Ended.Done, Ended.Dir, Map())
		Path := FieldReport_SaveAggregate(Summary, "the report", Map(), Session.Spec, (Step) => "", 4242)
		Report := JsonParse(FSReadUtf8Exact(Path))
		AssertEqual("interrupted", Report["verdict"])
		AssertEqual("cancelled", Report["cause"]["kind"], "the done marker's cause")
		AssertEqual("field_network", Report["cause"]["step"])
		AssertEqual(0, Report["steps"].Length)
		AssertEqual(2, Report["unfinished"].Length, "the accepted steps without a result")
		AssertEqual("field_network", Report["unfinished"][1])
		AssertEqual("field_composer", Report["unfinished"][2])
		AssertEqual("driver_reload", Report["not_run"][1]["title"], "a step without a title reads as its id")
		Missing := FieldReport_Summary([], [], [], Ended.Done, Folder . "\no_run", Map())
		DirCreate(Folder . "\no_run")
		AssertThrows(() => FieldReport_SaveAggregate(Missing, "x", Map(), Session.Spec, (Step) => "", 4242),
			"a folder without its accepted file is refused")
		AssertFalse(FileExist(Folder . "\no_run\" . Session.Spec["report"]["json"]), "and nothing is written")
	} finally {
		if IsObject(Session)
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field report: a cancelled run's aggregate names its cause and unfinished steps (field-report-aggregate)",
	_TFR_AggregateInterrupted)

; The window's end names report.json and each step's lines; « Afficher dans
; l'Explorateur » selects report.json, « Copier le rapport » copies the text
; saved as report.txt.
_TFR_DoneNamesWhy() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Progress.Attach(_TFR_ProgressRun())
	Progress.OnReady()
	Summary := _TFR_ProgressSummary()
	Summary["details"] := Map("field_composer", ["[X] probe : fail", 'a "quoted" line'])
	Summary["report_file"] := "C:\fr\results\app-1\report.json"
	Progress.Finished(Summary, "the report")
	Done := JsonParse(Box.Pushed[Box.Pushed.Length])
	AssertEqual("done", Done["type"])
	AssertEqual("C:\fr\results\app-1\report.json", Done["report_file"])
	AssertEqual(2, Done["details"]["field_composer"].Length, "each step's report lines reach the window")
	AssertEqual('a "quoted" line', Done["details"]["field_composer"][2])
	Progress.OnAction("open_folder")
	AssertEqual("C:\fr\results\app-1|C:\fr\results\app-1\report.json", Box.Opened[1],
		"Explorer selects report.json")
	Progress.OnAction("copy")
	AssertEqual("the report", Box.Copies[1])
	Plain := _TFR_Box()
	PlainProgress := _TFR_Progress(Plain)
	PlainProgress.Attach(_TFR_ProgressRun())
	PlainProgress.OnReady()
	PlainProgress.Finished(_TFR_ProgressSummary(), "the report")
	Bare := JsonParse(Plain.Pushed[Plain.Pushed.Length])
	AssertEqual("", Bare["report_file"], "an aggregate that could not be saved is named as none")
	AssertTrue(Bare["details"] is Map, "and the window still gets the lines it has")
	PlainProgress.OnAction("open_folder")
	AssertEqual("C:\fr\results\app-1", Plain.Opened[1], "then Explorer opens the folder")
	Deps := _FieldReport_DefaultDeps()
	AssertTrue(Deps["save"] == _FieldReport_SaveRun, "the run's end saves its aggregate")
	AssertTrue(Deps["effects"]["open_folder"] == _FieldReport_OpenFolder, "the folder opens through Explorer")
	AssertTrue(Deps["effects"]["copy"] == CB_Write, "the report text goes to the clipboard")
}
Test("field report: the window's end names report.json and each step's lines (field-report-aggregate)",
	_TFR_DoneNamesWhy)





; ================================================
; ================================================
; ======= 5/ The run its driver died under =======
; ================================================
; ================================================

; Writes one field run document under the results folder.
_TFR_Write(Results, Path, Text) {
	Full := Results . "\" . Path
	SplitPath(Full, , &Dir)
	DirCreate(Dir)
	FileAppend(Text, Full, "UTF-8-RAW")
}

_TFR_InterruptedRuns() {
	global _SharedDir
	Spec := FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
	Folder := _TFR_Folder()
	Results := Folder . "\results"
	Accepted := '{"schema":1,"steps":["field_boot_cost","field_network","field_composer"]}'
	try {
		AssertFalse(IsObject(FieldRun_TakeInterruptedInApp(Folder)), "no run, nothing to tell")
		; An older run, finished; a collector's run is never told
		_TFR_Write(Results, "app-20261208T100000Z\accepted.json", Accepted)
		_TFR_Write(Results, "app-20261208T100000Z\done.json", '{"interrupted":false}')
		_TFR_Write(Results, "zz-collector\accepted.json", Accepted)
		AssertFalse(IsObject(FieldRun_TakeInterruptedInApp(Folder)), "a finished run is not told")
		; A crash: no done marker; the step is the first without a result
		_TFR_Write(Results, "app-20261209T095000Z\accepted.json", Accepted)
		_TFR_Write(Results, "app-20261209T095000Z\01_field_boot_cost.json", '{"verdict":"pass"}')
		Run := FieldRun_TakeInterruptedInApp(Folder)
		Assert(IsObject(Run), "the latest run its driver died under is found")
		AssertEqual("app-20261209T095000Z", Run["request_id"])
		AssertEqual(2, Run["index"])
		AssertEqual("field_network", Run["step"])
		AssertEqual(3, Run["total"])
		AssertEqual("lost", Run["kind"])
		AssertEqual("no_teardown", Run["reason"])
		Done := JsonParse(FSReadUtf8Exact(Run["dir"] . "\done.json"))
		AssertTrue(Done["reported"] == true && Done["interrupted"] == true, "it is marked reported")
		AssertEqual("lost", Done["cause"]["kind"])
		AssertFalse(IsObject(FieldRun_TakeInterruptedInApp(Folder)), "and told once")
		; A reload's teardown names its cause and step
		_TFR_Write(Results, "app-20261209T110000Z\accepted.json", Accepted)
		_TFR_Write(Results, "app-20261209T110000Z\done.json", '{"schema":1,"request_id":"app-20261209T110000Z",'
			. '"pid":1,"interrupted":true,"finished_at":"x","verdicts":{},"order":[],'
			. '"cause":{"kind":"reload","reason":"reload","step":"field_composer"}}')
		Run := FieldRun_TakeInterruptedInApp(Folder)
		AssertEqual("reload", Run["kind"])
		AssertEqual(3, Run["index"], "the step its teardown named")
		AssertEqual("field_composer", Run["step"])
		Text := FSReadUtf8Exact(Run["dir"] . "\done.json")
		AssertContains(Text, '"interrupted":true', "JSON true stays true")
		AssertContains(Text, '"reported":true')
		AssertContains(Text, '"order":[]', "an empty order stays a list")
		; The person's own stop is not told
		_TFR_Write(Results, "app-20261209T120000Z\accepted.json", Accepted)
		_TFR_Write(Results, "app-20261209T120000Z\done.json",
			'{"interrupted":true,"cause":{"kind":"cancelled","reason":"user_cancelled","step":"none"}}')
		AssertFalse(IsObject(FieldRun_TakeInterruptedInApp(Folder)), "a cancelled run is not told")
	} finally try DirDelete(Folder, true)
}
Test("field report: the next start finds the in-app run its driver died under, once (field-report-interrupted)",
	_TFR_InterruptedRuns)

; The teardown closes a running in-app run with the reload or exit cause the
; next start tells.
_TFR_TeardownNamesItsCause() {
	Folder := _TFR_Folder()
	Session := 0
	Runners := Map("network", (Spec, Done) => true, "composer", (Spec, Done) => Done.Call("pass", []))
	try {
		Session := _TFR_Session(Folder, Runners)
		Run := Session.SubmitInApp(Map(), &Reason)
		Session.Stop(FieldRun_ShutdownCause("Reload"))
		Session := 0
		Done := JsonParse(FSReadUtf8Exact(Run["dir"] . "\done.json"))
		AssertEqual("reload", Done["cause"]["kind"])
		AssertEqual("reload", Done["cause"]["reason"])
		AssertEqual("field_network", Done["cause"]["step"])
		AssertEqual("exit", FieldRun_ShutdownCause("Logoff")["kind"])
		AssertEqual("logoff", FieldRun_ShutdownCause("Logoff")["reason"])
		AssertEqual("unknown", FieldRun_ShutdownCause("")["reason"])
		Told := FieldRun_TakeInterruptedInApp(Folder . "\run")
		Assert(IsObject(Told), "a run cut short by a reload is told")
		AssertEqual(1, Told["index"])
	} finally {
		if IsObject(Session)
			try Session.Stop()
		try DirDelete(Folder, true)
	}
}
Test("field report: a run cut short by a reload or an exit names its cause (field-report-interrupted)",
	_TFR_TeardownNamesItsCause)

_TFR_InterruptedNotice() {
	Run := Map("request_id", "app-1", "dir", "C:\fr\app-1", "index", 2, "step", "field_network", "total", 6,
		"kind", "reload", "reason", "reload")
	Translate := (Key) => (Key == "field_report.interrupted.body" ? "{1}/{2} {3}: {4} in {5}" : "[" . Key . "]")
	AssertEqual("2/6 [field_report.step_title.field_network]: [field_report.interrupted.cause.reload] (reload)"
		. " in C:\fr\app-1", FieldReport_InterruptedText(Run, Translate))
	Odd := Map("request_id", "app-1", "dir", "C:\fr", "index", 0, "step", "", "total", 6, "kind", "weird",
		"reason", "x")
	AssertEqual("?/6 [field_report.interrupted.no_step]: [field_report.interrupted.cause.unknown] (x) in C:\fr",
		FieldReport_InterruptedText(Odd, Translate))
	Box := {Asked: [], Opened: []}
	Deps := Map("interrupted", () => Run,
		"ask", (Title, Text, First, Second, Done) => Box.Asked.Push({Title: Title, First: First, Done: Done}),
		"open_folder", (Dir) => (Box.Opened.Push(Dir), true))
	AssertTrue(FieldReport_ShowInterruptedRun(Deps), "the run is told")
	AssertEqual(t("field_report.interrupted.title"), Box.Asked[1].Title)
	AssertEqual(t("field_report.open_explorer"), Box.Asked[1].First, "its first button shows the folder")
	Box.Asked[1].Done.Call("")
	AssertEqual(0, Box.Opened.Length, "closing it opens nothing")
	Box.Asked[1].Done.Call(Box.Asked[1].First)
	AssertEqual("C:\fr\app-1", Box.Opened[1], "the partial report's folder")
	Deps["interrupted"] := () => 0
	AssertFalse(FieldReport_ShowInterruptedRun(Deps), "nothing to tell, no notice")
	AssertTrue(InStr(FileRead(_DriverDir . "\Ergoptia.ahk", "UTF-8"), "try FieldReport_ShowInterruptedRun()") > 0,
		"the boot tells it")
	AssertTrue(InStr(_DriverFuncBody("Ergopti_OnShutdown"), "FieldRun_Stop(FieldRun_ShutdownCause(reason))") > 0,
		"the teardown names its cause")
}
Test("field report: the notice tells the step, the cause and the folder (field-report-interrupted)",
	_TFR_InterruptedNotice)

; « Passer ce test » in the input probe window ends the step as skipped.
_TFR_InputProbeSkip() {
	Settled := []
	_FieldRun_InputProbeAfterNotice(() => Map("state", "aborted", "reason", "skipped"), _FieldRun_SendProbeCodes,
		(Verdict, Codes) => Settled.Push(Verdict . ":" . _TFR_JoinCodes(Codes)))
	AssertEqual("skip:skipped_by_person", Settled[1])
	Owner := {Active: true, Retired: false, Skipped: false}
	AssertTrue(_IP_TargetSkip(Owner), "the skip retires the target")
	AssertTrue(Owner.Retired && Owner.Skipped)
	AssertFalse(_IP_TargetSkip(Owner), "once")
	Result := Map("state", "aborted", "reason", "foreground", "pass", false)
	_IP_SkippedReason(Map("owner", Owner), Result)
	AssertEqual("skipped", Result["reason"], "a check stopped by the skip says so")
	Finished := Map("state", "done", "reason", "", "pass", true)
	_IP_SkippedReason(Map("owner", Owner), Finished)
	AssertEqual("", Finished["reason"], "a finished check keeps its result")
	Body := _DriverFuncBody("_IP_OpenTarget")
	AssertTrue(InStr(Body, 't("field_check.scratch.instruction")') > 0, "the window says what it does")
	AssertTrue(InStr(Body, 't("field_check.scratch.skip")') > 0, "and offers « Passer ce test »")
}
Test("field report: an input probe can be skipped from its window (field-report-input-probes)",
	_TFR_InputProbeSkip)
