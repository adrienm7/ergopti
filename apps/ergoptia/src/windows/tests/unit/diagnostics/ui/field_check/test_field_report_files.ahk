; tests/unit/diagnostics/ui/field_check/test_field_report_files.ahk

; ==============================================================================
; MODULE: In-App Field Report File Tests (Windows)
; DESCRIPTION:
; The aggregate a run leaves behind, its report files, the notice of a run its
; driver died under and the stop question.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRA_Folder() {
	Folder := A_Temp . "\field_report_files_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	return Folder
}

_FRA_Spec() {
	global _SharedDir
	return FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
}

_FRA_Summary(Dir, Passed := false, Interrupted := false) {
	return Map("dir", Dir, "request_id", "app-9", "passed", Passed, "interrupted", Interrupted,
		"counts", Map("pass", 1), "points", Map("two", ["pt"], "gone", ["pn"]),
		"not_run", [Map("step", "gone", "reason", "needs_collector")], "separate", ["row_a"])
}

_FRA_ReadRunFile() {
	Folder := _FRA_Folder()
	try {
		AssertThrows(() => _FieldReport_ReadRunFile(Folder, "none.json", true), "a required file")
		AssertEqual(0, _FieldReport_ReadRunFile(Folder, "none.json", false), "an optional absent one")
		FileAppend('[1]', Folder . "\list.json", "UTF-8-RAW")
		AssertThrows(() => _FieldReport_ReadRunFile(Folder, "list.json", false), "a list is no document")
		FileAppend('{"a":"b"}', Folder . "\ok.json", "UTF-8-RAW")
		AssertEqual("b", _FieldReport_ReadRunFile(Folder, "ok.json", true)["a"])
		AssertEqual("T", _FieldReport_TitleOr((Step) => (Step["id"] == "x" ? "T" : ""), "x"))
		AssertEqual("y", _FieldReport_TitleOr((Step) => "", "y"), "an untitled step reads as its id")
	} finally
		DirDelete(Folder, true)
}
Test("field report files: a run file is read, refused or reported absent", _FRA_ReadRunFile)

_FRA_Document() {
	Folder := _FRA_Folder()
	try {
		Spec := _FRA_Spec()
		FileAppend('{"steps":["one","two","three"],"started_at":"S"}', Folder . "\accepted.json", "UTF-8-RAW")
		FileAppend('{"finished_at":"F","cause":{"kind":"reload"}}', Folder . "\done.json", "UTF-8-RAW")
		FileAppend('{"verdict":"pass"}', Folder . "\02_two.json", "UTF-8-RAW")
		Doc := FieldReport_Aggregate(_FRA_Summary(Folder), Map("two", ["line"]), Spec,
			(Step) => (Step["id"] == "gone" ? "Gone" : ""))
		AssertEqual(Spec["report"]["schema"], Doc["schema"])
		AssertEqual("app-9", Doc["request_id"])
		AssertEqual("windows", Doc["driver"])
		AssertEqual("fail", Doc["verdict"])
		AssertEqual("false", Doc["interrupted"].Text)
		AssertEqual("S", Doc["started_at"])
		AssertEqual("F", Doc["finished_at"])
		AssertEqual(1, Doc["counts"]["pass"])
		AssertEqual(1, Doc["steps"].Length)
		Step := Doc["steps"][1]
		AssertEqual("02_two.json", Step["file"])
		AssertEqual("two", Step["title"])
		AssertEqual("pt", Step["points"][1])
		AssertEqual("line", Step["details"][1])
		AssertEqual("pass", Step["result"]["verdict"])
		AssertEqual(2, Doc["unfinished"].Length)
		AssertEqual("one", Doc["unfinished"][1])
		AssertEqual("three", Doc["unfinished"][2])
		AssertEqual("gone", Doc["not_run"][1]["step"])
		AssertEqual("Gone", Doc["not_run"][1]["title"])
		AssertEqual("needs_collector", Doc["not_run"][1]["reason"])
		AssertEqual("pn", Doc["not_run"][1]["points"][1])
		AssertEqual("row_a", Doc["separate"][1])
		AssertEqual(Spec["report"]["text"], Doc["text_file"])
		AssertEqual("reload", Doc["cause"]["kind"])
	} finally
		DirDelete(Folder, true)
}
Test("field report files: the aggregate carries the run's documents and nothing else", _FRA_Document)

_FRA_VerdictsAndRefusals() {
	Folder := _FRA_Folder()
	try {
		Spec := _FRA_Spec()
		FileAppend('{"steps":[]}', Folder . "\accepted.json", "UTF-8-RAW")
		AssertThrows(() => FieldReport_Aggregate(_FRA_Summary(Folder), Map(), Spec, (S) => ""), "no done file")
		FileAppend('{"cause":"text"}', Folder . "\done.json", "UTF-8-RAW")
		Passed := FieldReport_Aggregate(_FRA_Summary(Folder, true), Map(), Spec, (S) => "")
		AssertEqual("pass", Passed["verdict"])
		AssertFalse(Passed.Has("cause"), "only an object is a cause")
		AssertEqual("", Passed["started_at"])
		AssertEqual("", Passed["finished_at"])
		Cut := FieldReport_Aggregate(_FRA_Summary(Folder, false, true), Map(), Spec, (S) => "")
		AssertEqual("interrupted", Cut["verdict"])
		AssertEqual("true", Cut["interrupted"].Text)
		FileDelete(Folder . "\accepted.json")
		FileAppend('{"steps":"all"}', Folder . "\accepted.json", "UTF-8-RAW")
		AssertThrows(() => FieldReport_Aggregate(_FRA_Summary(Folder), Map(), Spec, (S) => ""), "steps that are no list")
	} finally
		DirDelete(Folder, true)
}
Test("field report files: the aggregate's verdict follows the run and bad files are refused", _FRA_VerdictsAndRefusals)

_FRA_Saves() {
	Folder := _FRA_Folder()
	Lines := []
	try {
		Spec := _FRA_Spec()
		FileAppend('{"steps":[]}', Folder . "\accepted.json", "UTF-8-RAW")
		FileAppend('{}', Folder . "\done.json", "UTF-8-RAW")
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Session := {Spec: Spec}
		Path := _FieldReport_SaveRun(Session, _FRA_Summary(Folder), "the text", Map())
		AssertEqual(Folder . "\report.json", Path)
		AssertEqual("the text`n", FSReadUtf8Exact(Folder . "\report.txt"))
		Raw := FSReadUtf8Exact(Path)
		AssertEqual("`n", SubStr(Raw, -1), "one trailing line break")
		AssertEqual("app-9", JsonParse(Raw)["request_id"])
		AssertEqual("", _FieldReport_SaveRun(Session, _FRA_Summary(Folder . "\absent"), "t", Map()),
			"an aggregate that cannot be built names no file")
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "Field report aggregate saved: " . Path)
		AssertContains(All, "The field report aggregate could not be saved:")
	} finally {
		LoggerClearTestSink()
		DirDelete(Folder, true)
	}
}
Test("field report files: report.txt and report.json are written, a failure names no file", _FRA_Saves)

_FRA_Interrupted() {
	Run := Map("step", "s1", "kind", "reload", "reason", "why", "index", 2, "total", 5, "dir", "D:\p")
	AssertEqual("2/5|[field_report.step_title.s1]|[field_report.interrupted.cause.reload] (why)|D:\p|{5}",
		FieldReport_InterruptedText(Run, _FRT_Translate) . "|{5}")
	for Kind in ["exit", "lost"] {
		Run["kind"] := Kind
		AssertContains(FieldReport_InterruptedText(Run, _FRT_Translate), "[field_report.interrupted.cause." . Kind . "]")
	}
	Run["kind"] := "cancelled", Run["step"] := "", Run["index"] := 0
	AssertEqual("?/5|[field_report.interrupted.no_step]|[field_report.interrupted.cause.unknown] (why)|D:\p",
		FieldReport_InterruptedText(Run, _FRT_Translate))
	Run["index"] := 1
	AssertEqual("1/5", SubStr(FieldReport_InterruptedText(Run, _FRT_Translate), 1, 3), "the first step is numbered")
}
Test("field report files: the interrupted run's notice names step, cause and folder", _FRA_Interrupted)

_FRA_ShowInterrupted() {
	Asked := [], Opened := [], Lines := []
	Run := Map("step", "", "kind", "exit", "reason", "menu", "index", 0, "total", 2, "dir", "D:\q",
		"request_id", "app-3")
	Ask := (Title, Text, First, Second, Done) => Asked.Push([Title, Text, First, Second, Done])
	Ok := Map("interrupted", () => Run, "ask", Ask, "open_folder", (Dir) => (Opened.Push(Dir), false))
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertFalse(FieldReport_ShowInterruptedRun(Map("interrupted", () => 0, "ask", Ask)))
		AssertFalse(FieldReport_ShowInterruptedRun(Map("interrupted", _FRA_Raise, "ask", Ask)))
		AssertEqual(0, Asked.Length, "nothing to tell, nothing asked")
		AssertTrue(FieldReport_ShowInterruptedRun(Ok))
		AssertEqual(t("field_report.interrupted.title"), Asked[1][1])
		AssertEqual(FieldReport_InterruptedText(Run, t), Asked[1][2])
		AssertEqual(t("field_report.open_explorer"), Asked[1][3])
		AssertEqual(t("field_check.close"), Asked[1][4])
		Asked[1][5].Call("")
		Asked[1][5].Call(t("field_check.close"))
		AssertEqual(0, Opened.Length, "only the open button opens")
		Asked[1][5].Call(t("field_report.open_explorer"))
		AssertEqual("D:\q", Opened[1])
		All := ""
		for Line in Lines
			All .= Line . "`n"
		AssertContains(All, "The interrupted field report could not be read: unreadable run")
		AssertContains(All, "The interrupted field report app-3 is told.")
		AssertContains(All, "The interrupted field report folder could not be shown.")
	} finally
		LoggerClearTestSink()
}
Test("field report files: an interrupted run is told once with a button that shows its folder", _FRA_ShowInterrupted)

_FRA_Raise(*) {
	throw Error("unreadable run")
}

_FRA_ConfirmStop() {
	Asked := [], Answers := []
	_FieldReport_ConfirmStop((Title, Text, First, Second, Done) => Asked.Push([Title, Text, First, Second, Done]),
		(Stop) => Answers.Push(Stop))
	AssertEqual(t("menu.debug.field_report"), Asked[1][1])
	AssertEqual(t("field_report.confirm_stop.body"), Asked[1][2])
	AssertEqual(t("field_report.confirm_stop.continue"), Asked[1][3], "continuing is the default button")
	AssertEqual(t("field_report.confirm_stop.stop"), Asked[1][4])
	Asked[1][5].Call(t("field_report.confirm_stop.stop"))
	Asked[1][5].Call(t("field_report.confirm_stop.continue"))
	Asked[1][5].Call("")
	AssertTrue(Answers[1], "the stop button stops")
	AssertFalse(Answers[2])
	AssertFalse(Answers[3], "Escape keeps the run going")
	AssertEqual(t("field_report.step_title.field_network"), _FieldReport_StepTitle(Map("id", "field_network")))
}
Test("field report files: stopping asks with Continue as the default", _FRA_ConfirmStop)
