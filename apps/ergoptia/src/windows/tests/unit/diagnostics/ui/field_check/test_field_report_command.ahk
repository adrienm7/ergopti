; tests/unit/diagnostics/ui/field_check/test_field_report_command.ahk

; ==============================================================================
; MODULE: In-App Field Report Command Tests (Windows)
; DESCRIPTION:
; The Debug row: why it refuses to start and what the end of a run records.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRC_Fake(Run, Reason := "") {
	Fake := {Observer: 0, Cancels: 0}
	Fake.DefineProp("SubmitInApp", {Call: (Self, Observer, &Why) => (Self.Observer := Observer, Why := Reason, Run)})
	Fake.DefineProp("CancelInApp", {Call: (Self) => (Self.Cancels += 1, true)})
	return Fake
}

_FRC_Deps(Session, Box) {
	return Map("session", () => Session, "busy", (Text) => Box.Busy.Push(Text), "ask", (*) => 0,
		"window", (Progress) => (Box.Progress := Progress, true), "front", () => Box.Front,
		"show", (Title, Text) => Box.Shown.Push(Text), "save", (*) => "",
		"effects", Map("open_folder", (*) => true, "copy", (*) => true, "issue", (*) => true))
}

_FRC_Box() {
	return {Busy: [], Shown: [], Progress: 0, Front: false}
}

_FRC_Refusals() {
	Box := _FRC_Box()
	try {
		Deps := _FRC_Deps(0, Box)
		Deps["session"] := _FRC_Raise
		AssertFalse(FieldReport_Command(Deps))
		AssertEqual(t("field_check.all.unavailable"), Box.Busy[1])
		Deps := _FRC_Deps(_FRC_Fake(0, "busy"), Box)
		Deps["coverage"] := _FRC_Raise
		AssertFalse(FieldReport_Command(Deps))
		AssertEqual(t("field_check.all.unavailable"), Box.Busy[2])
		AssertFalse(FieldReport_Command(_FRC_Deps(_FRC_Fake(0, "busy"), Box)))
		AssertEqual(t("field_check.busy"), Box.Busy[3])
		AssertFalse(FieldReport_Command(_FRC_Deps(_FRC_Fake(0, "duplicate_request"), Box)))
		AssertEqual(t("field_check.all.unavailable"), Box.Busy[4])
		AssertFalse(_FieldReport_Busy(), "a refused start leaves no run behind")
		_FieldReport_SetBusy(true)
		AssertFalse(FieldReport_Command(_FRC_Deps(_FRC_Fake(0), Box)))
		AssertEqual(t("field_check.busy"), Box.Busy[5], "no window to bring back: the person is told")
		Box.Front := true
		AssertFalse(FieldReport_Command(_FRC_Deps(_FRC_Fake(0), Box)))
		AssertEqual(5, Box.Busy.Length, "a window brought back needs no words")
	} finally
		_FieldReport_SetBusy(false)
}
Test("field report command: each refusal says why", _FRC_Refusals)

_FRC_Raise(*) {
	throw Error("not available")
}

_FRC_Finish() {
	Box := _FRC_Box()
	Run := Map("request_id", "app-5", "dir", "D:\k", "steps", [Map("id", "s", "check", "boot_cost")], "not_run", [])
	Session := _FRC_Fake(Run)
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertTrue(FieldReport_Command(_FRC_Deps(Session, Box)))
		AssertTrue(_FieldReport_Busy())
		Session.Observer["step_started"].Call(1, Run["steps"][1])
		Session.Observer["step_recorded"].Call(1, Run["steps"][1], Map("step", "s", "verdict", "fail",
			"codes", ["boot_ms_9"], "report", 0))
		AssertEqual("fail", Box.Progress.States["s"])
		Session.Observer["finished"].Call(Map("request_id", "app-5", "interrupted", false), "D:\k")
		AssertFalse(_FieldReport_Busy())
		AssertEqual("", Box.Progress.Summary["report_file"])
		AssertEqual("boot_ms_9", Box.Progress.Summary["details"]["s"][1])
		AssertEqual(FieldReport_Text(Box.Progress.Summary, t), Box.Progress.Text)
		AssertEqual(0, Box.Shown.Length)
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "Field report result: " . FieldReport_LogLine(Box.Progress.Summary))
		AssertContains(All, "In-app field report finished: fail.")
	} finally {
		LoggerClearTestSink()
		_FieldReport_SetBusy(false)
	}
}
Test("field report command: the end of a run fills the window and logs one evidence line", _FRC_Finish)

_FRC_FinishVerdicts() {
	for Sample in [[false, "pass", "pass"], [true, "pass", "interrupted"]] {
		Box := _FRC_Box()
		Run := Map("request_id", "app-6", "dir", "D:\k", "steps", [], "not_run", [])
		Session := _FRC_Fake(Run)
		Lines := []
		try {
			LoggerSetTestSink((Line) => Lines.Push(Line))
			AssertTrue(FieldReport_Command(_FRC_Deps(Session, Box)))
			Session.Observer["finished"].Call(Map("request_id", "app-6", "interrupted", Sample[1]), "D:\k")
			All := ""
			for Line in Lines
				All .= Line . "`n"
			AssertContains(All, "In-app field report finished: " . Sample[3] . ".")
		} finally {
			LoggerClearTestSink()
			_FieldReport_SetBusy(false)
		}
	}
}
Test("field report command: the closing line names pass or interrupted", _FRC_FinishVerdicts)

_FRC_Defaults() {
	Deps := _FieldReport_DefaultDeps()
	AssertTrue(Deps["session"] == FieldRun_StartInApp)
	AssertTrue(Deps["coverage"] == FieldReport_LoadCoverage)
	AssertTrue(Deps["ask"] == FieldReport_Ask)
	AssertEqual(0, Deps["show"])
	AssertTrue(Deps["effects"]["copy"] == CB_Write)
	AssertTrue(Deps["effects"]["open_folder"] == _FieldReport_OpenFolder)
	Real := FieldReportWindow.GetOwnPropDesc("Open")
	FieldReportWindow.DefineProp("Open", {Call: (Self, Owner) => "opened for " . Owner})
	try AssertEqual("opened for the check", Deps["window"].Call("the check"))
	finally FieldReportWindow.DefineProp("Open", Real)
}
Test("field report command: the real collaborators are the session, clipboard and Explorer", _FRC_Defaults)
