; tests/unit/diagnostics/ui/healthcheck/core/test_report_outcome_edges.ahk

; ==============================================================================
; MODULE: Report Outcome Edge Tests
; DESCRIPTION:
; What each report action says in the log and to the user, for its success and for
; each reason it can fail, with every effect replaced.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

_HROE_Starts() {
	PlatformChildExpect("report_start.ahk", "starts", 'run [explorer.exe] /select,"C:\My logs\a.md"', "1",
		'run [explorer.exe] "' . A_WinDir . '"', "1", 'run "C:\refused.md"',
		'warn HealthCheckReport "C:\refused.md" could not be started: no such program', "0")
}
Test("report effects: a file is selected, a folder opened, a refusal logged (report-starts)", _HROE_Starts)

; The lines of this report owner logged by Fn, without their time.
_HROE_Said(Fn) {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
	Fn.Call()
	Said := ""
	for Line in LoggerRingBufferSnapshot()
		if RegExMatch(Line, "\[(\w+)\] \[HealthCheckReport\] (.*)$", &Part)
			Said .= Part[1] . " " . Part[2] . "`n"
	return Said
}





; ==========================
; ==========================
; ======= 1/ Effects =======
; ==========================
; ==========================

_HROE_Native() {
	Sent := []
	AssertEqual(true, _LXO_With(NotifierSend, (Self, Args*) => Sent.Push(Args), _HCReport_Notify.Bind("T", "B", "info")))
	AssertEqual("B", Sent[1][1])
	AssertEqual("T", Sent[1][2]["title"])
	AssertEqual("info", Sent[1][2]["level"])
	Shown := []
	_LXO_With(Ui_MsgBox, (Self, Args*) => Shown.Push(Args), () => _HCReport_Effects()["alert"].Call("T", "B"))
	AssertEqual("B|T|Icon!|", _CWL_Join(Shown[1]))
}
Test("report effects: the notice and the message box carry their title (report-native)", _HROE_Native)

_HROE_Refusals() {
	Dir := _LEX_Folder("report")
	try {
		AssertEqual("The diagnostics attachment writer must be callable or zero.",
			_LXO_Message(_HCReport_Save.Bind(Dir, "a.md", "x", 5)))
		AssertEqual("No unused diagnostics attachment name remains.",
			_LXO_Message(_HCReport_Save.Bind(Dir, "a.md", "x", (*) => "exists")))
	} finally DirDelete(Dir, true)
	AssertEqual("The profile folder is unknown, so nothing could be redacted.",
		_LXO_Message(HealthCheck_RedactionContext.Bind(Map("identity", () => Map("home", "", "user", "u")))))
	AssertEqual("The diagnostics folder is unknown.",
		_LXO_Message(_HCReport_SaveAndReveal.Bind(_HCRE_Effects([]), Map(), "n.md", "t")))
	global _ConfigDir
	Had := IsSet(_ConfigDir), Saved := Had ? _ConfigDir : ""
	try {
		_ConfigDir := unset
		AssertEqual("", _HCReport_Identity()["config_dir"])
	} finally _ConfigDir := Had ? Saved : unset
}
Test("report effects: a refused step is named (report-effect-refusals)", _HROE_Refusals)

_HROE_Reveal() {
	Paths := Map("diagnostics_dir", "D")
	Reveal(Fail) => _HROE_Said(_HCReport_SaveAndReveal.Bind(_HCRE_Effects([], Fail), Paths, "n.md", "t"))
	AssertEqual("", Reveal(""))
	AssertEqual("WARNING The saved report could not be selected in Explorer.`n", Reveal("reveal"))
}
Test("report effects: only a report Explorer refused is warned about (report-reveal-said)",
	_LEX_Isolated.Bind(_HROE_Reveal))





; ==========================
; ==========================
; ======= 2/ Actions =======
; ==========================
; ==========================

_HROE_Action(Name, Fail := "", Paths := 0, Extra := 0) {
	return _HROE_Said(_HCRE_Perform.Bind(Name, [], Fail, Paths, Extra))
}
_HROE_Failed(Name, Reason) {
	return "START Diagnostics action '" . Name . "'…`nERROR Diagnostics action '" . Name . "' failed: " . Reason . "`n"
}

_HROE_Actions() {
	AssertEqual("START Diagnostics action 'copy'…`nSUCCESS Diagnostics action 'copy' done.`n", _HROE_Action("copy"))
	Refused := "The clipboard refused the report."
	AssertEqual(_HROE_Failed("copy", Refused), _HROE_Action("copy", "copy"))
	AssertEqual(_HROE_Failed("report", Refused), _HROE_Action("report", "copy"))
	AssertEqual(_HROE_Failed("report", "The browser could not be opened."), _HROE_Action("report", "open_url"))
	AssertEqual(_HROE_Failed("copy", "The day log is saved with the report, never copied."),
		_HROE_Action("copy", , , Map("day_log", true)))
	AssertEqual(_HROE_Failed("copy", "The diagnostic sharing preview is stale or invalid."),
		_HROE_Action("copy", , , Map("text", "x")))
	AssertEqual(_HROE_Failed("dance", "No handler for the action dance."), _HROE_Action("dance"))
}
Test("report actions: each outcome is logged with its reason (report-actions-said)", _LEX_Isolated.Bind(_HROE_Actions))

_HROE_Paths() {
	Paths := Map("logs_dir", "D:\logs", "errors_today", "D:\e.log")
	Open(Id, Fail := "") => _HROE_Action("open_path", Fail, Paths, Map("id", Id))
	AssertEqual(_HROE_Failed("open_path", "The path crash_dir is unknown."), Open("crash_dir"))
	AssertEqual(_HROE_Failed("open_path", "D:\logs does not exist."), Open("logs_dir", "exists"))
	AssertEqual(_HROE_Failed("open_path", "D:\e.log could not be opened."), Open("errors_today", "open"))
	AssertEqual("START Diagnostics action 'open_path'…`nINFO Diagnostics action 'open_path': D:\e.log does not exist yet.`n",
		Open("errors_today", "exists"))
	for Id in ["config_dir", "logs_dir", "crash_dir", "diagnostics_dir", "app_dir"] {
		Calls := []
		_HCRE_Perform("open_path", Calls, , Map(Id, "D:\x"), Map("id", Id))
		AssertEqual("make_dir|exists|open|", _CWL_Join(Calls), Id)
	}
}
Test("report actions: a path that cannot be opened is named (report-paths-said)", _LEX_Isolated.Bind(_HROE_Paths))

; A report with the day log ticked; Retained stands for what was prepared.
_HROE_WithLog(Retained, Calls) {
	Config := HealthCheck_Config()
	Snapshot := Map("schema_version", 2, "driver", "windows", "generated_at", "2026-01-02T03:04:05Z", "sections", Map(),
		"day_log_attachment", Map("included", true, "bytes", 2, "lines", 1))
	Action := Map("action", "report", "day_log", true,
		"text", HealthCheck_ShareDocument(Snapshot, Config["schema"], true)["text"])
	Effects := _HCRE_Effects([])
	Effects["save"] := (Dir, Name, Text) => (Calls.Push(Name . "=" . SubStr(Text, 1, 8)), Dir . "\" . Name)
	Outcome := _LXO_With(HealthCheck_DayLogRetained, (*) => Retained,
		HealthCheck_PerformAction.Bind(Action, Map("diagnostics_dir", "D"), Config, Effects, Snapshot))
	AssertEqual(3, Action.Count, "the page's own action is left as it was")
	return Outcome
}
_HROE_DayLog() {
	Calls := []
	AssertEqual(true, _HROE_WithLog(Map("text", "day text"), Calls)["ok"])
	AssertEqual(2, Calls.Length, "the log is saved, then the report")
	AssertTrue(RegExMatch(Calls[1], "day-log-windows-2026-01-02T03_04_05Z\.log=day text$") > 0, Calls[1])
	AssertContains(_HROE_Said(_HROE_WithLog.Bind(0, Calls)),
		"Diagnostics action 'report' failed: The day log was not prepared for this report.")
	AssertEqual(2, Calls.Length, "nothing is saved without it")
}
Test("report actions: the day log is saved beside the report (report-day-log)", _LEX_Isolated.Bind(_HROE_DayLog))





; ========================
; ========================
; ======= 3/ Forms =======
; ========================
; ========================

; Runs Body while the diagnostics collection answers with Paths and Template
; replaces the bug template's report field.
_HROE_With(Body, Paths := Map("diagnostics_dir", "D"), Template := "diagnostics", Completed := []) {
	Config := HealthCheck_Config().Clone()
	Config["templates"] := Config["templates"].Clone()
	Config["templates"]["templates"] := Config["templates"]["templates"].Clone()
	Bug := Config["templates"]["templates"]["bug"].Clone()
	Config["templates"]["templates"]["bug"] := Bug
	if (Template != "diagnostics")
		Bug["report_field"] := Template
	Snapshot := Map("schema_version", 2, "driver", "windows", "generated_at", "2026-01-02T03:04:05Z",
		"sections", Map("paths", Paths, "versions", Map("ergopti_version", "2.1.0"), "system", Map("os", "Windows 11")))
	Inner := () => _LXO_With(HealthCheck_CompleteConfiguration, (Self, Given, *) => Completed.Push(Given == Snapshot), Body)
	return _LXO_With(HealthCheck_Config, (*) => Config, () => _LXO_With(HealthCheck_Run, (*) => Snapshot, Inner))
}

; The effects of _HCRE_Effects, with the notices and addresses kept whole.
_HROE_Effects(Kept, Fail := "") {
	Effects := _HCRE_Effects([], Fail)
	Effects["notify"] := (Args*) => Kept.Push(_CWL_Join(Args))
	Effects["open_url"] := (Url) => (Kept.Push(Url), Fail != "open_url")
	return Effects
}

_HROE_Bug() {
	Kept := [], Completed := []
	Report(Fail := "", Template := "diagnostics") => _HROE_Said(
		_HROE_With.Bind(HealthCheck_ReportBug.Bind(_HROE_Effects(Kept, Fail)), , Template, Completed))
	Begin := "START Reporting a bug from the Debug menu…`nSTART Diagnostics action 'report'…`n"
	AssertEqual(Begin . "SUCCESS Diagnostics action 'report' done.`nSUCCESS Bug report form opened.`n", Report())
	AssertEqual(1, Completed.Length, "the configuration is read before the report is written")
	AssertEqual(1, Completed[1])
	AssertEqual(Begin . "ERROR Diagnostics action 'report' failed: The clipboard refused the report.`n"
		. "ERROR Bug report failed: the report action was refused.`n", Report("copy"))
	AssertEqual(t("menu.debug.report_bug") . "|" . t("notify.github_report_failed") . "|error|", Kept[Kept.Length])
	for Template in ["", 5]
		AssertContains(Report(, Template), "failed: The bug template names no report field.")
}
Test("report forms: a bug report says how it ended (report-bug-said)", _LEX_Isolated.Bind(_HROE_Bug))

_HROE_FieldRun() {
	Line := "check=field_report verdict=pass request=a"
	AssertEqual("A field report issue needs its evidence line.",
		_LXO_Message(HealthCheck_ReportFieldRun.Bind("x", "text", _HCRE_Effects([]))))
	Kept := []
	Report(Fail := "", Template := "diagnostics") => _HROE_Said(
		_HROE_With.Bind(HealthCheck_ReportFieldRun.Bind(Line, "text", _HROE_Effects(Kept, Fail)), , Template))
	Begin := "START Opening the bug form for the field report…`n"
	AssertEqual(Begin . "SUCCESS Field report issue form opened.`n", Report())
	AssertEqual("2.1.0", _THPA_QueryValue(Kept[1], "version"))
	AssertEqual("Windows%2011", _THPA_QueryValue(Kept[1], "os"))
	AssertEqual("Windows", _THPA_QueryValue(Kept[1], "driver"))
	Failed := Begin . "ERROR Field report issue failed: "
	AssertEqual(Failed . "The clipboard refused the field report.`n", Report("copy"))
	AssertEqual(Failed . "The browser could not be opened.`n", Report("open_url"))
	for Template in ["", 5]
		AssertEqual(Failed . "The bug template names no report field.`n", Report(, Template))
}
Test("report forms: a field report says how it ended (report-field-run-said)", _LEX_Isolated.Bind(_HROE_FieldRun))

_HROE_Feature() {
	Kept := []
	Suggest(Effects) => _HROE_Said(_HROE_With.Bind(HealthCheck_SuggestFeature.Bind(Effects)))
	Begin := "START Opening the feature request form…`n"
	AssertEqual(Begin . "SUCCESS Feature request form opened.`n", Suggest(_HROE_Effects(Kept)))
	Kept.Length := 0
	AssertEqual(Begin . "ERROR Feature request failed: The browser could not be opened.`n",
		Suggest(_HROE_Effects(Kept, "open_url")))
	AssertEqual(t("menu.debug.suggest_feature") . "|" . t("notify.github_report_failed") . "|error|", Kept[2])
	Kept.Length := 0
	Unknown := _HROE_Effects(Kept)
	Unknown["identity"] := () => Map("home", "", "user", "u")
	AssertContains(Suggest(Unknown), "Feature request failed: The profile folder is unknown")
	AssertEqual(1, Kept.Length, "no form opens before the redaction is known to work")
}
Test("report forms: a feature request says how it ended (report-feature-said)", _LEX_Isolated.Bind(_HROE_Feature))





; ============================================
; ============================================
; ======= 4/ A Report Without A Window =======
; ============================================
; ============================================

_HROE_Fallback() {
	global _I18nLocale
	Saved := [], Shown := [], Completed := []
	Deliver(Paths := Map("diagnostics_dir", "D")) {
		Effects := _HCRE_Effects([])
		Effects["save"] := (Dir, Name, Html) => (Saved.Push([Name, Html]), Dir . "\" . Name)
		Effects["notify"] := (Args*) => (Shown.Push(_CWL_Join(Args)), true)
		return _HROE_Said(_HROE_With.Bind(HealthCheck_DeliverWithoutWindow.Bind("probe", Effects, () => "1"), Paths, , Completed))
	}
	Begin := "START Writing the diagnostics report to a file: no window can show it (probe)…`n"
	HadLocale := IsSet(_I18nLocale), Locale := HadLocale ? _I18nLocale : ""
	try {
		_I18nLocale := unset
		Said := Deliver()
	} finally _I18nLocale := HadLocale ? Locale : unset
	AssertEqual(1, Completed.Length)
	AssertTrue(RegExMatch(Saved[1][1], "diagnostics-windows-2026-01-02T03_04_05Z\.html$") > 0, Saved[1][1])
	Path := "D\" . Saved[1][1]
	AssertEqual(Begin . "SUCCESS Diagnostics report written to " . Path . ".`n", Said)
	Html := Saved[1][2]
	AssertContains(Html, '<html lang="en">')
	AssertContains(Html, "<title>" . _HCReport_EscapeHtml(t("menu.debug.healthcheck")) . "</title>")
	AssertContains(Html, "<p>" . _HCReport_EscapeHtml(t("healthcheck.file_fallback.lead")) . "</p>")
	Failed := Begin . "ERROR The diagnostics report could not be written to a file: "
	for Paths in [Map(), Map("diagnostics_dir", "")]
		AssertEqual(Failed . "The diagnostics folder is unknown.`n", Deliver(Paths))
	Suffixless := (Self, Args*) => Map("name", "report.txt", "text", "x")
	Said := _LXO_With(HealthCheck_ShareDocument, Suffixless, Deliver)
	AssertEqual(Failed . "The report name does not end with the schema's suffix.`n", Said)
	AssertEqual(1, Saved.Length, "nothing else was written")
}
Test("report without a window: the page is written, named and announced (report-fallback)",
	_LEX_Isolated.Bind(_HROE_Fallback))

_HROE_Page() {
	Lines := StrSplit(HealthCheck_RenderHtml("T", "L", "R", "x", "fr"), "`n")
	AssertEqual('<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">', Lines[3])
	AssertEqual("<style>:root{color-scheme:light dark}"
		. "body{font:15px/1.5 system-ui,sans-serif;margin:2em auto;max-width:60em;padding:0 1em}"
		. "pre{white-space:pre-wrap;word-break:break-word;border:1px solid;padding:1em;border-radius:6px}</style>", Lines[5])
}
Test("report without a window: the page is readable on any screen (report-fallback-page)", _HROE_Page)
