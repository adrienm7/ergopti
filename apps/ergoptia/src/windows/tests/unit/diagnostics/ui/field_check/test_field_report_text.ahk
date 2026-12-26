; tests/unit/diagnostics/ui/field_check/test_field_report_text.ahk

; ==============================================================================
; MODULE: In-App Field Report Text Tests (Windows)
; DESCRIPTION:
; What a field report says once it leaves the machine: the counts, the headings,
; the evidence line, the exact text and the window messages.
; ==============================================================================

#Requires AutoHotkey v2.0

; A translator that shows which key was asked, with the two templates the text fills.
_FRT_Translate(Key) {
	switch Key {
		case "common.label_value":
			return "{1} = {2}"
		case "field_check.all.saved_in":
			return "in <{1}>"
		case "field_report.interrupted.body":
			return "{1}/{2}|{3}|{4}|{5}"
	}
	return "[" . Key . "]"
}

_FRT_Join(Items, Sep := ",") {
	Out := ""
	for Item in Items
		Out .= (A_Index > 1 ? Sep : "") . Item
	return Out
}

_FRT_Result(Step, Verdict, Codes := unset, Report := 0) {
	return Map("step", Step, "verdict", Verdict, "codes", IsSet(Codes) ? Codes : [], "report", Report)
}

_FRT_Summary(Results, NotRun := unset, Steps := unset, Interrupted := false, Points := unset) {
	return FieldReport_Summary(Results, IsSet(NotRun) ? NotRun : [], IsSet(Steps) ? Steps : [],
		Map("request_id", "app-7", "interrupted", Interrupted), "D:\run", IsSet(Points) ? Points : Map())
}

_FRT_Marks() {
	Expected := Map("pass", "[OK]", "fail", "[X]", "timeout", "[T]", "skip", "[-]",
		"needs_person", "[?]", "needs_typing", "[K]")
	for Verdict, Mark in Expected
		AssertEqual(Mark, _FieldReport_Mark(Verdict), Verdict)
	AssertThrows(() => _FieldReport_Mark("maybe"), "an undeclared verdict is refused")
}
Test("field report text: every verdict has its own mark", _FRT_Marks)

_FRT_PointsEdges() {
	Coverage := Map("points", [
		Map("id", "p1", "checks", [Map("step", "b"), "not a map", Map("step", ""), Map("step", 4), Map("step", "a")]),
		Map("id", "p2", "checks", [Map("step", "a"), Map("step", "a")]),
		Map("id", "p3")])
	Points := FieldReport_PointsByStep(Coverage)
	AssertEqual(2, Points.Count, "malformed checks name no step")
	AssertEqual("p1,p2", _FRT_Join(Points["a"]), "once each, in the coverage order")
	AssertEqual("p1", _FRT_Join(Points["b"]))
	AssertThrows(() => FieldReport_PointsByStep("text"), "a coverage that is no object")
	AssertThrows(() => FieldReport_PointsByStep(Map("points", "none")), "points that are no list")
	AssertThrows(() => FieldReport_PointsByStep(Map("points", ["p"])), "a point that is no object")
	AssertThrows(() => FieldReport_PointsByStep(Map("points", [Map("id", "")])), "an empty id")
	AssertThrows(() => FieldReport_PointsByStep(Map("points", [Map("id", 3)])), "a numeric id")
}
Test("field report text: malformed coverage entries are refused or skipped", _FRT_PointsEdges)

_FRT_CoverageUnreadable() {
	global _DriverDir
	Saved := _DriverDir
	try {
		_DriverDir := A_Temp . "\no_such_driver_" . A_TickCount
		AssertThrows(() => FieldReport_LoadCoverage(), "a missing coverage stops the caller")
	} finally
		_DriverDir := Saved
	Assert(FieldReport_LoadCoverage()["points"].Length > 0, "the shipped coverage has points")
}
Test("field report text: an unreadable coverage stops the caller", _FRT_CoverageUnreadable)

_FRT_SummaryVerdicts() {
	Clean := _FRT_Summary([_FRT_Result("a", "pass"), _FRT_Result("b", "skip"), _FRT_Result("c", "pass")])
	AssertTrue(Clean["passed"], "passes and skips make a passed run")
	AssertEqual(2, Clean["counts"]["pass"])
	AssertEqual(1, Clean["counts"]["skip"])
	AssertEqual(2, Clean["counts"].Count)
	for Verdict in ["fail", "timeout", "needs_person", "needs_typing"]
		AssertFalse(_FRT_Summary([_FRT_Result("a", "pass"), _FRT_Result("b", Verdict)])["passed"], Verdict)
	Cut := _FRT_Summary([_FRT_Result("a", "pass")], , , true)
	AssertFalse(Cut["passed"], "an interrupted run never passes")
	AssertTrue(Cut["interrupted"])
	AssertEqual("app-7", Cut["request_id"])
	AssertEqual("D:\run", Cut["dir"])
}
Test("field report text: only passes and skips make a passed run", _FRT_SummaryVerdicts)

_FRT_SummaryRows() {
	Summary := _FRT_Summary([], , [Map("id", "s_net", "check", "network"), Map("id", "s_boot", "check", "boot_cost"),
		Map("id", "s_send", "check", "send_probe")])
	AssertEqual(MenuCommand.FIELD_CHECK_NETWORK, Summary["rows"]["s_net"])
	AssertEqual(MenuCommand.SEND_PROBE, Summary["rows"]["s_send"])
	AssertEqual(2, Summary["rows"].Count, "a check without a Tests row has none")
	AssertEqual(2, Summary["separate"].Length, "the rows the run did not take")
	Both := MenuCommand.COMPOSER_CHECK . "," . MenuCommand.HOOK_PROBE
	for Row in Summary["separate"]
		AssertContains(Both, Row)
}
Test("field report text: taken rows are named by step, the others run separately", _FRT_SummaryRows)

_FRT_LogLine() {
	Summary := _FRT_Summary([_FRT_Result("t", "needs_typing"), _FRT_Result("p", "needs_person"),
		_FRT_Result("s", "skip"), _FRT_Result("o", "timeout"), _FRT_Result("f", "fail"), _FRT_Result("a", "pass")],
		[Map("step", "r", "reason", "needs_collector"), Map("step", "q", "reason", "needs_collector")])
	AssertEqual("check=field_report verdict=fail request=app-7 pass=1 fail=1 timeout=1 skip=1 needs_person=1"
		. " needs_typing=1 not_run=2 t=needs_typing p=needs_person s=skip o=timeout f=fail a=pass",
		FieldReport_LogLine(Summary))
	AssertEqual("check=field_report verdict=pass request=app-7 pass=1 not_run=0 a=pass",
		FieldReport_LogLine(_FRT_Summary([_FRT_Result("a", "pass")])))
	AssertEqual("check=field_report verdict=interrupted request=app-7 not_run=0",
		FieldReport_LogLine(_FRT_Summary([], , , true)))
}
Test("field report text: the evidence line orders counts and names each step", _FRT_LogLine)

_FRT_Heading() {
	AssertEqual("step", _FieldReport_Heading("", "step", []))
	AssertEqual("Title — step", _FieldReport_Heading("Title", "step", []))
	AssertEqual("step — p1, p2", _FieldReport_Heading("", "step", ["p1", "p2"]))
	AssertEqual("Title — step, p1", _FieldReport_Heading("Title", "step", ["p1"]))
}
Test("field report text: a heading names the title, the step and its points", _FRT_Heading)

_FRT_Details() {
	Report := ComposerCheck_NewReport()
	ComposerCheck_Step(Report, "one", "pass")
	ComposerCheck_Step(Report, "two", "fail")
	Summary := _FRT_Summary([
		_FRT_Result("net", "fail", ["hidden_code"], Report),
		_FRT_Result("plain", "pass", ["a", "b"], Report),
		_FRT_Result("nosteps", "pass", ["c"], Map("seen", 1)),
		_FRT_Result("silent", "pass")], ,
		[Map("id", "net", "check", "network"), Map("id", "nosteps", "check", "composer")])
	Details := FieldReport_StepDetails(Summary, _FRT_Translate)
	AssertEqual("[OK] [field_check.step.one]|[X] [field_check.step.two]", _FRT_Join(Details["net"], "|"),
		"a Tests row's step reads as its sentences, without the verdict line and the blank one")
	AssertEqual("a, b", _FRT_Join(Details["plain"], "|"), "a step without a row reads as its codes")
	AssertEqual("c", _FRT_Join(Details["nosteps"], "|"), "a report without steps reads as the codes")
	AssertFalse(Details.Has("silent"), "a step without any line has no entry")
}
Test("field report text: each step's lines come from its report or its codes", _FRT_Details)

_FRT_FullText() {
	Summary := _FRT_Summary(
		[_FRT_Result("field_network", "pass", ["ok"]), _FRT_Result("boot", "needs_person", ["look"]),
			_FRT_Result("other", "pass")],
		[Map("step", "reload", "reason", "needs_collector"), Map("step", "later", "reason", "off")],
		[Map("id", "field_network", "check", "network")], false,
		Map("boot", ["point_a", "point_b"], "reload", ["point_c"]))
	Separate := ""
	for Row in Summary["separate"]
		Separate .= "`n[-] [menu.debug." . Row . "]"
	Expected := "[field_check.all.verdict_fail]`n[OK] 2 · [?] 1 · [-] 2"
		. "`n`n[OK] [menu.debug.field_check_network] — field_network`n    ok"
		. "`n`n[?] [field_report.step_title.boot] — boot, point_a, point_b`n    look"
		. "`n`n[OK] [field_report.step_title.other] — other"
		. "`n`n[field_check.all.not_run_header]"
		. "`n[-] reload — point_c = [field_check.all.reason.needs_collector]"
		. "`n[-] later = [field_check.all.reason.off]"
		. "`n`n[field_check.all.separate_header]" . Separate
		. "`n`nin <D:\run>`n[field_check.all.attach]"
	AssertEqual(Expected, FieldReport_Text(Summary, _FRT_Translate))
}
Test("field report text: the whole report, in order", _FRT_FullText)

_FRT_MinimalText() {
	Summary := _FRT_Summary([_FRT_Result("a", "pass")])
	Summary["separate"] := []
	AssertEqual("[field_check.all.verdict_pass]`n[OK] 1`n`n[OK] [field_report.step_title.a] — a`n`nin <D:\run>"
		. "`n[field_check.all.attach]", FieldReport_Text(Summary, _FRT_Translate))
	Empty := _FRT_Summary([], [Map("step", "r", "reason", "x")], , true)
	Empty["separate"] := []
	AssertEqual("[field_check.all.interrupted]`n[-] 1`n`n[field_check.all.not_run_header]"
		. "`n[-] r = [field_check.all.reason.x]`n`nin <D:\run>`n[field_check.all.attach]",
		FieldReport_Text(Empty, _FRT_Translate), "no verdict counted: the not-run count stands alone")
}
Test("field report text: a short report carries no empty section", _FRT_MinimalText)

_FRT_Messages() {
	Run := Map("steps", [Map("id", "a"), Map("id", "b")], "not_run", [Map("step", "r", "reason", "why"),
		Map("step", "s", "reason", "no")])
	Json := FieldReport_InitJson(Run, Map("b", "fail"), (Step) => (Step["id"] == "a" || Step["id"] == "r") ? "T " . Step["id"] : "")
	AssertEqual('{"type":"init","steps":[{"id":"a","title":"T a","state":"pending"},{"id":"b","title":"b","state":"fail"}],'
		. '"not_run":[{"id":"r","title":"T r","reason":"why"},{"id":"s","title":"s","reason":"no"}],'
		. '"open_key":"field_report.open_explorer"}', Json)
	AssertEqual('{"type":"step","id":"a","state":"running"}', FieldReport_StepJson("a", "running"))
	AssertEqual('{"type":"action","action":"copy","ok":true}', FieldReport_ActionJson("copy", true))
	AssertEqual('{"type":"action","action":"issue","ok":false}', FieldReport_ActionJson("issue", false))
}
Test("field report text: the init, step and action messages", _FRT_Messages)

_FRT_DoneJson() {
	Summary := Map("passed", true, "interrupted", false, "counts", Map("fail", 2, "pass", 3), "dir", "D:\a",
		"report_file", "D:\a\report.json", "details", Map("s", ["l1", "l2"], "t", ["l3"]))
	AssertEqual('{"type":"done","passed":true,"interrupted":false,"counts":{"fail":2,"pass":3},"folder":"D:\\a",'
		. '"report_file":"D:\\a\\report.json","details":{"s":["l1","l2"],"t":["l3"]}}', FieldReport_DoneJson(Summary))
	AssertEqual('{"type":"done","passed":false,"interrupted":true,"counts":{},"folder":"x","report_file":"","details":{}}',
		FieldReport_DoneJson(Map("passed", false, "interrupted", true, "counts", Map(), "dir", "x")))
}
Test("field report text: the end message", _FRT_DoneJson)
