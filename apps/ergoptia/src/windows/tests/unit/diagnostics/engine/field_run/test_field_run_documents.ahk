; tests/unit/diagnostics/engine/field_run/test_field_run_documents.ahk

; ==============================================================================
; MODULE: Developer Field Run Document Tests (Windows)
; DESCRIPTION:
; What the field run writes: closed codes, JSON, times, verdicts of its own
; checks and the files it replaces.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRV_Spec() {
	global _SharedDir
	return FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
}

_FRV_Code() {
	Spec := _FRV_Spec()
	Long := ""
	Loop 64
		Long .= "a"
	for Good in ["a", "A9_.:+-", Long]
		AssertEqual(Good, FieldRun_Code(Spec, Good))
	for Hidden in ["", Long . "a", "C:\Users\me", "a b", "me@host", "a/b", "%USERPROFILE%", "é"]
		AssertEqual("redacted", FieldRun_Code(Spec, Hidden), Hidden)
	AssertEqual("redacted", FieldRun_Code(Spec, 12), "only text is a code")
}
Test("field run documents: a code that could carry a path or a name is redacted", _FRV_Code)

_FRV_ReportCodes() {
	Report := ComposerCheck_NewReport()
	ComposerCheck_Step(Report, "tls", "pass", "trusted")
	ComposerCheck_Step(Report, "digest", "skip")
	ComposerCheck_Step(Report, "path", "info", "C:\Users\me")
	Long := ""
	Loop 60
		Long .= "x"
	ComposerCheck_Step(Report, Long, "info")
	Got := []
	_FieldRun_ReportOutcome(_FRV_Spec(), Report, (Verdict, Codes, Full) => Got.Push(Verdict, Codes, Full))
	AssertEqual("pass", Got[1])
	AssertEqual("tls_pass:trusted", Got[2][1])
	AssertEqual("digest_skip", Got[2][2])
	AssertEqual("path_info:redacted", Got[2][3], "a path never reaches a result file")
	AssertEqual("redacted", Got[2][4], "a code past the bound is redacted whole")
	AssertTrue(Got[3] == Report, "the observer gets the report itself")
	Failed := ComposerCheck_NewReport()
	ComposerCheck_Step(Failed, "tls", "fail")
	_FieldRun_ReportOutcome(_FRV_Spec(), Failed, (Verdict, *) => Got.Push(Verdict))
	AssertEqual("fail", Got[4])
}
Test("field run documents: a check report becomes a verdict and closed codes", _FRV_ReportCodes)

_FRV_Json() {
	AssertEqual('{"a":1,"b":["x",true,1.5,{}],"c":[]}', FieldRun_Json(Map("a", 1,
		"b", ["x", FieldRunJsonLiteral("true"), 1.5, Map()], "c", [])))
	AssertEqual('"q\"\\"', FieldRun_Json('q"\'))
	AssertThrows(() => FieldRun_Json({}), "an object JSON cannot carry")
}
Test("field run documents: values encode as JSON", _FRV_Json)

_FRV_Time() {
	AssertEqual("2026-03-04T05:06:07Z", _FieldRun_IsoNow("20260304050607"))
	Before := FormatTime(A_NowUTC, "yyyy-MM-dd")
	Now := _FieldRun_IsoNow()
	After := FormatTime(A_NowUTC, "yyyy-MM-dd")
	AssertTrue(SubStr(Now, 1, 10) == Before || SubStr(Now, 1, 10) == After)
	AssertTrue(RegExMatch(Now, "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$") > 0, Now)
}
Test("field run documents: times are written in UTC", _FRV_Time)

_FRV_ProbeCodes() {
	Rows := [Map("scenario", "paste", "exact", 2, "n", 2), Map("scenario", "paste", "exact", 1, "n", 2)]
	Codes := _FieldRun_SendProbeCodes(Map("rows", Rows))
	AssertEqual("rows_2", Codes[1])
	AssertEqual("exact_rows_1", Codes[2])
	Empty := _FieldRun_SendProbeCodes(Map("rows", []))
	AssertEqual("rows_0|exact_rows_0", Empty[1] . "|" . Empty[2])
	Got := []
	Record := (Verdict, Codes) => Got.Push(Verdict . ":" . Codes[1])
	_FieldRun_InputProbeAfterNotice(() => Map("state", "aborted", "reason", "skipped"), 0, Record)
	_FieldRun_InputProbeAfterNotice(() => Map("state", "done", "reason", "skipped", "pass", true, "rows", []),
		_FieldRun_SendProbeCodes, Record)
	AssertEqual("skip:skipped_by_person", Got[1])
	AssertEqual("pass:rows_0", Got[2], "a finished probe is judged whatever its reason says")
}
Test("field run documents: an input probe step names rows, or why it was skipped", _FRV_ProbeCodes)

_FRV_BootCost() {
	Saved := BootProfile_CompletedBootMs()
	Budget := TimingsGet("budgets", "boot_total_ms")
	Got := []
	Record := (Verdict, Codes) => Got.Push(Verdict . ":" . Codes[1] . (Codes.Length > 1 ? "," . Codes[2] : ""))
	try {
		_BootProfileCompletedStore("reset")
		_FieldRun_RunBootCost(0, Record)
		for Total in [Budget, Budget + 1, 0] {
			_BootProfileCompletedStore("reset")
			BootProfile_CompletedBootMs(Total)
			_FieldRun_RunBootCost(0, Record)
		}
	} finally {
		_BootProfileCompletedStore("reset")
		if Saved >= 0
			BootProfile_CompletedBootMs(Saved)
	}
	AssertEqual("fail:boot_not_complete", Got.RemoveAt(1), "a boot still running has no cost")
	AssertEqual("pass:boot_ms_" . Budget . ",budget_ms_" . Budget, Got[1], "the budget itself passes")
	AssertEqual("fail:boot_ms_" . (Budget + 1) . ",budget_ms_" . Budget, Got[2])
	AssertEqual("pass:boot_ms_0,budget_ms_" . Budget, Got[3])
}
Test("field run documents: the boot cost is judged against its budget", _FRV_BootCost)

_FRV_Cause() {
	for Sample in [["Reload", "reload", "reload"], ["Exit", "exit", "exit"], ["Menu", "exit", "menu"],
			["", "exit", "unknown"], ["a b", "exit", "unknown"], [5, "exit", "unknown"]] {
		Cause := FieldRun_ShutdownCause(Sample[1])
		AssertEqual(Sample[2], Cause["kind"], String(Sample[1]))
		AssertEqual(Sample[3], Cause["reason"], String(Sample[1]))
	}
}
Test("field run documents: an exit is named as a reload or an exit with its closed reason", _FRV_Cause)

_FRV_Publish() {
	Folder := A_Temp . "\field_run_publish_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	try {
		Target := Folder . "\a.json"
		FieldRun_PublishText(Target, "one", 5)
		_FieldRun_Publish(Target, Map("k", "v"), 5)
		AssertEqual('{"k":"v"}' . "`n", FSReadUtf8Exact(Target), "replaced whole")
		AssertFalse(FileExist(Target . ".tmp-5"), "no staged copy stays")
		DirCreate(Folder . "\taken")
		AssertThrows(() => FieldRun_PublishText(Folder . "\taken", "x", 5), "a target that cannot be replaced")
		AssertFalse(FileExist(Folder . "\taken.tmp-5"), "the staged copy is removed")
		AssertThrows(() => FieldRun_PublishText(Folder . "\no\dir.json", "x", 5), "a stage that cannot be written")
	} finally
		DirDelete(Folder, true)
}
Test("field run documents: a file is replaced whole or not at all", _FRV_Publish)

_FRV_InstalledFolder() {
	Base := "FIELD_RUN_TEST_BASE_" . A_TickCount
	Spec := Map("folder", Map("windows", Map("base", Base, "segments", ["one", "two"])))
	try {
		AssertThrows(() => _FieldRun_InstalledFolder(Spec), "an empty base")
		EnvSet(Base, "D:\base")
		AssertEqual("D:\base\one\two", _FieldRun_InstalledFolder(Spec))
	} finally
		EnvSet(Base)
}
Test("field run documents: the installed folder comes from the declared variable", _FRV_InstalledFolder)

_FRV_StartGuards() {
	global _FieldRun
	Saved := _FieldRun
	try {
		_FieldRun := 0
		AssertThrows(() => FieldRun_Start("", (*) => true), "no clone")
		AssertThrows(() => FieldRun_Start(5, (*) => true), "no path")
		Stopped := []
		Owner := {}
		Owner.DefineProp("Stop", {Call: (Self, Cause) => Stopped.Push(Cause)})
		_FieldRun := Owner
		AssertThrows(() => FieldRun_Start("D:\clone", (*) => true), "a second owner")
		AssertTrue(FieldRun_StartInApp() == Owner, "the running session is reused")
		FieldRun_Stop("why")
		AssertEqual("why", Stopped[1])
		AssertEqual(0, _FieldRun)
		FieldRun_Stop()
		AssertEqual(1, Stopped.Length, "stopping twice stops once")
	} finally
		_FieldRun := Saved
}
Test("field run documents: one session owns the field run", _FRV_StartGuards)
