; tests/unit/diagnostics/ui/field_check/test_field_report_refusals.ahk

; ==============================================================================
; MODULE: Field Report Refusal Tests
; DESCRIPTION:
; The words the field report uses when it cannot go on: a verdict or a file it does
; not know, a part it was not given, and the lines each refusal leaves in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRR_Error(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message . "|" . Err.What . "|" . Err.Extra
	return "nothing was raised"
}





; =============================
; =============================
; ======= 1/ The Report =======
; =============================
; =============================

_FRR_Text() {
	AssertEqual("Field report: undeclared verdict.|_FieldReport_Mark|odd", _FRR_Error(_FieldReport_Mark.Bind("odd")))
	AssertContains(_FRR_Error(() => FieldReport_PointsByStep(Map("points", ["text"]))), "a coverage point has no id.")
	Points := FieldReport_PointsByStep(Map("points", [Map("id", "p", "checks", [5, Map(), Map("step", "s")])]))
	AssertEqual(1, Points.Count, "a check without a step decides none")
	AssertEqual("p", Points["s"][1])
	_LXO_With(FSReadUtf8Exact, (*) => false, () => AssertContains(_FRR_Error(FieldReport_LoadCoverage),
		"The field report coverage could not be read: "))
	Summary := FieldReport_Summary([], [], [], Map("request_id", "a", "interrupted", false), "D:\z", Map())
	Summary["separate"] := ["only"]
	AssertContains(FieldReport_Text(Summary, (Key) => "<" . Key . ">"),
		"<field_check.all.separate_header>`n[-] <menu.debug.only>", "one row to run separately is listed")
}
Test("field report refusals: a coverage or a verdict it does not know (field-report-refusals-text)", _FRR_Text)

_FRR_Files() {
	Folder := _FRA_Folder()
	Read := (Name, Required) => _FRR_Error(_FieldReport_ReadRunFile.Bind(Folder, Name, Required))
	try {
		AssertContains(Read("none.json", true), "Field report: the run has no none.json.|")
		FileAppend("[1]", Folder . "\list.json", "UTF-8-RAW")
		AssertContains(Read("list.json", true), "Field report: list.json is not a JSON object.|")
		_LXO_With(FSReadUtf8Exact, (*) => false, () => AssertContains(Read("list.json", true),
			"Field report: list.json could not be read.|"))
		Spec := _FRA_Spec(), Names := Spec["files"]
		Aggregate := () => _FRR_Error(FieldReport_Aggregate.Bind(_FRA_Summary(Folder), Map(), Spec, (*) => ""))
		AssertContains(Aggregate(), "Field report: the run has no " . Names["accepted"] . ".|")
		FileAppend('{"steps":[]}', Folder . "\" . Names["accepted"], "UTF-8-RAW")
		AssertContains(Aggregate(), "Field report: the run has no " . Names["done"] . ".|")
	} finally DirDelete(Folder, true)
}
Test("field report refusals: a run folder that lacks or breaks a file (field-report-refusals-files)", _FRR_Files)

_FRR_Parts() {
	Effects := Map("open_folder", 1, "copy", 1, "issue", 1)
	Ports := Map("confirm_stop", 1, "reopen", 1, "raise", 1)
	Less := Effects.Clone(), Less.Delete("copy")
	AssertEqual("Field report window: no effect.|FieldReportProgress.Prototype.__New|copy",
		_FRR_Error(_FRW_Construct.Bind(Less, Ports)))
	Less := Ports.Clone(), Less.Delete("raise")
	AssertEqual("Field report window: no port.|FieldReportProgress.Prototype.__New|raise",
		_FRR_Error(_FRW_Construct.Bind(Effects, Less)))
	Box := _FRW_Box(), Progress := _FRW_New(Box)
	Progress.Attach(_FRW_Run()), Progress.Bind(_FRW_Window(Box))
	AssertContains(_FRR_Error(() => Progress.Attach(_FRW_Run())), "Field report window: a run is already attached.|")
	AssertContains(_FRR_Error(() => Progress.Bind(_FRW_Window(Box))), "Field report window: a window is already bound.|")
}
Test("field report refusals: a missing part is named (field-report-refusals-parts)", _FRR_Parts)





; ===============================
; ===============================
; ======= 2/ The Progress =======
; ===============================
; ===============================

_FRR_Open(Box) {
	Progress := _FRW_New(Box)
	Progress.Attach(_FRW_Run()), Progress.Bind(_FRW_Window(Box)), Progress.OnReady()
	return Progress
}

_FRR_Stop() {
	Box := _FRW_Box(), Progress := _FRR_Open(Box), Window := Progress.Window
	Window.DefineProp("Close", { Call: (Self) => (Box.Closed += 1, Progress.OnClosed()) })
	Progress.OnAction("close")
	AssertEqual(1, Box.Pushed.Length, "Close during the run answers nothing: it asks")
	Box.Asked[1].Call(true)
	AssertEqual(1, Box.Closed)
	AssertEqual(1, Box.Asked.Length, "the window it closes itself asks nothing more")
	Said := _ENR_Logged()
	AssertContains(Said, "[FieldReport] Field report window action: close.")
	AssertFalse(InStr(Said, "could not be canceled"), "a run that stopped")
	Progress.Bind(_FRW_Window(Box))
	Progress.Recorded("s1", "pass")
	AssertEqual(1, Box.Pushed.Length, "a new window's page is not loaded yet")
}
Test("field report refusals: a stop closes the window and says nothing else (field-report-refusals-stop)",
	_LEX_Isolated.Bind(_FRR_Stop))

_FRR_Late() {
	Box := _FRW_Box(), Progress := _FRR_Open(Box)
	Progress.OnAction("close")
	Progress.Finished(_FRW_Summary(), "text")
	Box.Asked[1].Call(true)
	AssertFalse(InStr(_ENR_Logged(), "The person stopped"), "an answer after the end changes nothing")
	AssertEqual(0, Box.Closed)
	Progress.OnAction("close")
	Progress.OnAction("close")
	Said := _ENR_Logged()
	AssertContains(Said, "Field report window closed.")
	AssertFalse(InStr(Said, "failed:"), "a window already gone needs no closing")
}
Test("field report refusals: an answer or a close that comes late (field-report-refusals-late)",
	_LEX_Isolated.Bind(_FRR_Late))

_FRR_Early() {
	Progress := _FRR_Open(_FRW_Box())
	Progress.OnAction("copy"), Progress.OnAction("issue")
	Said := _ENR_Logged()
	AssertContains(Said, "action 'copy' failed: the run has no report yet")
	AssertContains(Said, "action 'issue' failed: the run has no report yet")
}
Test("field report refusals: a report asked before the end (field-report-refusals-early)",
	_LEX_Isolated.Bind(_FRR_Early))
