; tests/unit/diagnostics/ui/healthcheck/test_report_issue.ahk

; ==============================================================================
; MODULE: Diagnostics Page Actions And Suggest A Feature (Windows)
; DESCRIPTION:
; Drives HealthCheck_PerformAction, what the diagnostics page's buttons do once
; HealthCheck_ValidateAction accepted them, over recorded side effects (the
; page's report button and Debug > Report a bug both send the "report" action):
; 1. copy writes the redacted report, and a refused clipboard is a failure
;    that keeps the window (nothing closes here);
; 2. save writes the redacted report under the snapshot's diagnostics folder
;    and selects it in Explorer;
; 3. report copies the report, then opens the bug form last with that whole
;    report prefilled (cut to the URL budget), its fields redacted; it saves
;    and selects nothing, so the form keeps the focus, and a refused clipboard
;    stops it before the browser;
; 4. open_path opens the path the host collected, creating a missing folder,
;    and refuses a file that does not exist;
; 5. an unknown profile folder refuses everything: nothing could be redacted;
; 6. Suggest a feature opens the feature form with the version and the system;
; 7. Report a bug runs the report action on a fresh snapshot without a window.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_report_durable.ahk





; ==============================
; ==============================
; ======= 1/ The Fixture =======
; ==============================
; ==============================

; Side effects that record every call in order.
; @param Calls {Array} Receives "name:argument" entries.
; @param Options {Map} { clipboard: Boolean, exists: Boolean }
; @returns {Map}
_THPA_Effects(Calls, Options := 0) {
	Options := (Options is Map) ? Options : Map()
	return Map(
		"copy",     (Text) => (Calls.Push("copy:" . Text), Options.Get("clipboard", true)),
		"save",     (Dir, Name, Text) => (Calls.Push("save:" . Dir . "\" . Name . ":" . Text), Dir . "\" . Name),
		"reveal",   (Path) => (Calls.Push("reveal:" . Path), true),
		"make_dir", (Dir) => (Calls.Push("make_dir:" . Dir), true),
		"exists",   (Path) => (Calls.Push("exists:" . Path), Options.Get("exists", true)),
		"open",     (Path) => (Calls.Push("open:" . Path), true),
		"open_url", (Url) => (Calls.Push("open_url:" . Url), true),
		"notify",   (Title, Body, Kind) => (Calls.Push("notify:" . Kind), true),
		"identity", () => Map("home", "C:\Users\JDoe", "user", "JDoe"))
}

; The snapshot's paths section of the fixture.
_THPA_Paths() {
	return Map(
		"logs_dir",        "C:\Users\JDoe\AppData\Local\" . AppDirsFolderName() . "\logs",
		"diagnostics_dir", "C:\Users\JDoe\AppData\Local\" . AppDirsFolderName() . "\logs\diagnostics",
		"errors_today",    "C:\Users\JDoe\AppData\Local\" . AppDirsFolderName() . "\logs\Ergoptia_errors_2026-09-24.log")
}

; Joins the recorded calls for a readable assertion.
_THPA_Join(Calls) {
	Out := ""
	for Index, Call in Calls
		Out .= (Index > 1 ? " | " : "") . Call
	return Out
}





; ============================
; ============================
; ======= 2/ The Tests =======
; ============================
; ============================

_THPA_Snapshot(Long := false) {
	Snapshot := Map("schema_version", 2, "driver", "windows", "generated_at", "2026-09-24T10:00:00Z",
		"sections", Map("versions", Map("ergopti_version", "2.1.0"), "system", Map("os", "Windows 11 Pro 26100.9457"),
			"hardware", Map("arch", "x64"), "issues", Map("recent", "private fixture text")),
		"probes", Map("github_api", Map("state", "error", "cleanup", "pending", "ms", 1)))
	if Long {
		Cohorts := []
		Loop 300
			Cohorts.Push(Map("probes", Map("github_api", Map("state", "timeout", "cleanup", "unknown", "ms", A_Index))))
		Snapshot["retired_probes"] := Cohorts
		; The readable report counts the retired runs in one line: many changed
		; settings are what makes it longer than the link
		Rows := []
		Loop 300
			Rows.Push(Map("setting", "gestures.swipe_" . A_Index, "type", "text", "value", "9"))
		Snapshot["sections"]["configuration"] := Map("items", Rows)
	}
	return Snapshot
}

_THPA_Approved(Long := false) {
	return HealthCheck_ShareDocument(_THPA_Snapshot(Long), HealthCheck_Config()["schema"])
}

_THPA_Perform(Action, Paths, Config, Effects) {
	Snapshot := _THPA_Snapshot(StrLen(Action.Get("text", "")) > Config["templates"]["max_url_bytes"])
	if Action["action"] == "copy" || Action["action"] == "save" || Action["action"] == "report" {
		Action := Action.Clone()
		Action["text"] := HealthCheck_ShareDocument(Snapshot, Config["schema"])["text"]
	}
	return HealthCheck_PerformAction(Action, Paths, Config, Effects, Snapshot)
}

_THPA_CopyIsRedacted() {
	Calls := []
	Outcome := _THPA_Perform(Map("action", "copy", "text", "log at c:\users\jdoe\x by JDoe"),
		_THPA_Paths(), HealthCheck_Config(), _THPA_Effects(Calls))
	AssertTrue(Outcome["ok"])
	AssertEqual("copy:" . _THPA_Approved()["text"], _THPA_Join(Calls))
	AssertFalse(InStr(Calls[1], "~\x"), "even redacted paths must be excluded")
}
Test("Diagnostics page: copy writes the redacted report (page-actions)", _THPA_CopyIsRedacted)

_THPA_RefusedCopyFails() {
	Calls := []
	Outcome := _THPA_Perform(Map("action", "copy", "text", "report"), _THPA_Paths(), HealthCheck_Config(),
		_THPA_Effects(Calls, Map("clipboard", false)))
	AssertFalse(Outcome["ok"], "a refused clipboard must be reported to the page as a failure")
}
Test("Diagnostics page: a refused clipboard is a failure (healthcheck-copy-receipt)", _THPA_RefusedCopyFails)

_THPA_SaveUnderDiagnostics() {
	Calls := []
	Name := _THPA_Approved()["name"]
	Outcome := _THPA_Perform(Map("action", "save", "text", "C:\Users\JDoe\file", "name", Name),
		_THPA_Paths(), HealthCheck_Config(), _THPA_Effects(Calls))
	Expected := _THPA_Paths()["diagnostics_dir"] . "\" . Name
	AssertTrue(Outcome["ok"])
	AssertEqual(Expected, Outcome["path"])
	AssertEqual("save:" . Expected . ":" . _THPA_Approved()["text"] . " | reveal:" . Expected, _THPA_Join(Calls))
}
Test("Diagnostics page: save writes under the diagnostics folder and selects it (page-actions)",
	_THPA_SaveUnderDiagnostics)

; The value of one query parameter of a URL, still percent-encoded.
_THPA_QueryValue(Url, Key) {
	return RegExMatch(Url, "[?&]" . Key . "=([^&]*)", &Match) ? Match[1] : ""
}

_THPA_ReportPrefillsTheReport() {
	Calls := []
	Fields := Map("version", "2.1.0", "os", "Windows 11 (C:\Users\JDoe)", "driver", "windows")
	Outcome := _THPA_Perform(Map("action", "report", "text", "report at C:\Users\JDoe\boom",
		"fields", Fields), _THPA_Paths(), HealthCheck_Config(), _THPA_Effects(Calls))
	Document := _THPA_Approved()
	AssertTrue(Outcome["ok"])
	AssertEqual(4, Calls.Length, _THPA_Join(Calls))
	AssertEqual("copy:" . Document["text"], Calls[1])
	AssertEqual("save:" . Outcome["path"] . ":" . Document["text"], Calls[2])
	AssertEqual("reveal:" . Outcome["path"], Calls[3])
	AssertTrue(InStr(Calls[4], "open_url:https://github.com/") = 1, Calls[4])
	AssertTrue(InStr(Calls[4], "template=bug_report.yml") > 0, Calls[4])
	AssertEqual("Windows%2011%20Pro%2026100.9457%20%28x64%29", _THPA_QueryValue(Calls[4], "os"),
		"The Windows build and architecture, not the driver name")
	Prefilled := _THPA_QueryValue(Calls[4], "diagnostics")
	AssertEqual(IssueLink_PercentEncode(Document["fields"]["diagnostics"]), Prefilled,
		"The form receives the compact report, which fits the budget")
	AssertTrue(InStr(Document["fields"]["diagnostics"], Chr(96) . Chr(96) . Chr(96) . "json") = 0, "The JSON block stays out of the URL")
	AssertTrue(InStr(Calls[4], "JDoe") = 0, "The form carries no private fields")
}
Test("Diagnostics page: report copies, then opens the bug form with the whole report (report-bug-flow)",
	_THPA_ReportPrefillsTheReport)

; The report used to be saved and selected in Explorer too: Explorer came up
; after the browser and took the focus from the form (report-focus).
_THPA_ReportSavesNothing() {
	Calls := []
	Outcome := _THPA_Perform(Map("action", "report", "text", "report", "fields",
		Map("driver", "windows")), _THPA_Paths(), HealthCheck_Config(), _THPA_Effects(Calls))
	AssertTrue(Outcome["ok"])
	AssertEqual(4, Calls.Length)
	for Index, Kind in ["copy:", "save:", "reveal:", "open_url:"]
		AssertEqual(1, InStr(Calls[Index], Kind), "The browser opens last after the complete local attachment")
}
Test("Diagnostics page: report saves its attachment and opens the browser last (report-focus)", _THPA_ReportSavesNothing)

_THPA_ReportCutsALongReport() {
	Calls := []
	Long := "report"
	Loop 2000
		Long .= "line of diagnostics é`n"
	Config := HealthCheck_Config()
	Outcome := _THPA_Perform(Map("action", "report", "text", Long, "fields",
		Map("version", "2.1.0", "driver", "windows")), _THPA_Paths(), Config, _THPA_Effects(Calls))
	AssertTrue(Outcome["ok"])
	Document := _THPA_Approved(true)
	Assert(StrLen(Document["text"]) > Config["templates"]["max_url_bytes"], "The real report exceeds the URL budget")
	AssertEqual("copy:" . Document["text"], Calls[1], "The clipboard preserves the complete report")
	AssertEqual("save:" . Outcome["path"] . ":" . Document["text"], Calls[2], "The local attachment is complete")
	Url := SubStr(Calls[4], StrLen("open_url:") + 1)
	AssertTrue(StrLen(Url) <= Config["templates"]["max_url_bytes"], "The form URL fits its budget")
	AssertEqual("2.1.0", _THPA_QueryValue(Url, "version"), "Only validated host identity is prefilled")
	Ending := IssueLink_PercentEncode(Config["templates"]["truncation_marker"] . "`n`n"
		. Config["schema"]["export_strings"][Config["schema"]["share_policy"]["truncated_note_key"]])
	Prefilled := _THPA_QueryValue(Url, "diagnostics")
	AssertTrue(InStr(Prefilled, IssueLink_PercentEncode("# ErgoptiPlus diagnostics")) = 1, "The compact report prefills the form")
	AssertEqual(Ending, SubStr(Prefilled, -StrLen(Ending)), "A cut report ends with the marker and the note saying where the complete report is")
}
Test("Diagnostics page: report cuts a long report in the URL and keeps it whole locally (report-bug-flow)",
	_THPA_ReportCutsALongReport)

; GitHub refuses an issue body over 65,536 characters; the pasted report is
; bounded under it, at whole lines, and the saved file keeps everything
_THPA_ReportBoundsTheBody() {
	Calls := []
	Config := HealthCheck_Config()
	Templates := Config["templates"]
	Snapshot := _THPA_Snapshot()
	Rows := []
	Loop 800
		Rows.Push(Map("setting", Format("gestures.swipe_{:04d}", A_Index), "type", "text", "value", "9"))
	Snapshot["sections"]["configuration"] := Map("items", Rows)
	Text := HealthCheck_ShareDocument(Snapshot, Config["schema"])["text"]
	Assert(StrPut(Text, "UTF-8") - 1 > Templates["full_report_max_bytes"], "The fixture exceeds the pasted report budget")
	Outcome := HealthCheck_PerformAction(Map("action", "report", "text", Text, "fields", Map("driver", "windows")),
		_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
	AssertTrue(Outcome["ok"])
	Pasted := SubStr(Calls[1], StrLen("copy:") + 1)
	AssertTrue(StrPut(Pasted, "UTF-8") - 1 <= Templates["full_report_max_bytes"], "The clipboard fits the bug form's body")
	Ending := Templates["truncation_marker"] . "`n`n"
		. Config["schema"]["export_strings"][Config["schema"]["share_policy"]["full_report_cut_note_key"]]
	AssertEqual(Ending, SubStr(Pasted, -StrLen(Ending)), "A cut report says the complete one is in the saved file")
	Head := SubStr(Text, 1, InStr(Text, "`n" . Chr(96) . Chr(96) . Chr(96) . "json`n"))
	AssertEqual(Head, SubStr(Pasted, 1, StrLen(Head)), "Every readable line is kept before the JSON block goes")
	AssertFalse(InStr(Pasted, Chr(96) . Chr(96) . Chr(96) . "json"), "An opened block it cannot hold is dropped whole")
	AssertEqual("save:" . Outcome["path"] . ":" . Text, Calls[2], "The local attachment keeps the whole report")
}
Test("Diagnostics page: report bounds a very large report on the clipboard and saves it whole (report-body-budget)",
	_THPA_ReportBoundsTheBody)

_THPA_ReportStopsOnRefusedClipboard() {
	Calls := []
	Outcome := _THPA_Perform(Map("action", "report", "text", "report", "fields", Map()),
		_THPA_Paths(), HealthCheck_Config(), _THPA_Effects(Calls, Map("clipboard", false)))
	AssertFalse(Outcome["ok"])
	for Call in Calls
		AssertTrue(InStr(Call, "open_url:") = 0, "the browser must not open without the report in the clipboard")
}
Test("Diagnostics page: report stops before the browser when the clipboard refuses (report-bug-flow)",
	_THPA_ReportStopsOnRefusedClipboard)

_THPA_OpenPath() {
	Calls := []
	Outcome := _THPA_Perform(Map("action", "open_path", "id", "diagnostics_dir"), _THPA_Paths(),
		HealthCheck_Config(), _THPA_Effects(Calls))
	Dir := _THPA_Paths()["diagnostics_dir"]
	AssertTrue(Outcome["ok"])
	AssertEqual("make_dir:" . Dir . " | exists:" . Dir . " | open:" . Dir, _THPA_Join(Calls))

	Calls := []
	Outcome := _THPA_Perform(Map("action", "open_path", "id", "errors_today"), _THPA_Paths(),
		HealthCheck_Config(), _THPA_Effects(Calls, Map("exists", false)))
	AssertFalse(Outcome["ok"], "a missing errors file must not be reported as opened")
	for Call in Calls
		AssertTrue(InStr(Call, "make_dir:") = 0 && InStr(Call, "open:") = 0, "a file is never created: " . Call)
}
Test("Diagnostics page: open_path opens the collected path, creating only folders (page-actions)", _THPA_OpenPath)

; Today's errors file exists only once something went wrong today, so asking
; to open it earlier is no failure of the program. It was logged as an ERROR,
; which created that very file, counted as a session error and would raise
; the error dialog; the page is now told the file does not exist yet
; (open-missing-file).
_THPA_OpenMissingFile() {
	global _HealthCheckErrCount, _HealthCheckWarnCount
	Calls := []
	Errors := _HealthCheckErrCount
	Warnings := _HealthCheckWarnCount
	Outcome := _THPA_Perform(Map("action", "open_path", "id", "errors_today"), _THPA_Paths(),
		HealthCheck_Config(), _THPA_Effects(Calls, Map("exists", false)))
	AssertFalse(Outcome["ok"], "a missing file is not reported as opened")
	AssertTrue(Outcome.Get("missing", false), "the page is told the file does not exist yet")
	AssertEqual(Errors, _HealthCheckErrCount, "a file not created yet is no error")
	AssertEqual(Warnings, _HealthCheckWarnCount, "a file not created yet is no warning either")
}
Test("Diagnostics page: a file not created yet is said, not logged as an error (open-missing-file)",
	_THPA_OpenMissingFile)

_THPA_UnknownHomeRefuses() {
	Calls := []
	Effects := _THPA_Effects(Calls)
	Effects["identity"] := () => Map("home", "", "user", "JDoe")
	Outcome := _THPA_Perform(Map("action", "copy", "text", "C:\Users\JDoe"), _THPA_Paths(),
		HealthCheck_Config(), Effects)
	AssertFalse(Outcome["ok"])
	AssertEqual(0, Calls.Length, "nothing may leave the machine unredacted: " . _THPA_Join(Calls))
}
Test("Diagnostics page: an unknown profile folder refuses every export (page-actions)", _THPA_UnknownHomeRefuses)

_THPA_SuggestFeature() {
	global _SharedDir
	Calls := []
	AssertTrue(HealthCheck_SuggestFeature(_THPA_Effects(Calls)))
	AssertEqual(1, Calls.Length, _THPA_Join(Calls))
	GitHub := JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))["github"]
	Prefix := "open_url:https://github.com/" . GitHub["owner"] . "/" . GitHub["repo"]
		. "/issues/new?template=feature_request.yml&"
	AssertEqual(Prefix, SubStr(Calls[1], 1, StrLen(Prefix)))
	; The same identity as the bug form, the driver (a dropdown option) before the system
	AssertContains(Calls[1], "&driver=Windows&os=Windows")
	AssertTrue(_THPA_QueryValue(Calls[1], "version") != "", "The version is prefilled: " . Calls[1])
	Assert(!InStr(Calls[1], "JDoe"), "the URL carries no account name")
}
Test("Suggest a feature: opens the feature form with the version and the system (report-bug-flow)",
	_THPA_SuggestFeature)

; Debug > Report a bug only opened the diagnostics window, so the menu never
; reached GitHub; it now runs the page's report action on a fresh snapshot
; (menu-report-bug).
_THPA_MenuReportBug() {
	global _SharedDir
	Calls := []
	AssertTrue(HealthCheck_ReportBug(_THPA_Effects(Calls)))
	AssertEqual(4, Calls.Length, _THPA_Join(Calls))
	for Index, Kind in ["copy:", "save:", "reveal:", "open_url:"]
		AssertEqual(1, InStr(Calls[Index], Kind), "The menu follows the page's report order: " . _THPA_Join(Calls))
	Copied := SubStr(Calls[1], StrLen("copy:") + 1)
	AssertTrue(InStr(Copied, "# ErgoptiPlus diagnostics") = 1, "The clipboard holds the approved report")
	AssertTrue(InStr(Calls[2], ":" . Copied) > 0, "The attachment holds the same approved report")
	GitHub := JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))["github"]
	Prefix := "open_url:https://github.com/" . GitHub["owner"] . "/" . GitHub["repo"]
		. "/issues/new?template=bug_report.yml&"
	AssertEqual(Prefix, SubStr(Calls[4], 1, StrLen(Prefix)), "Not a bare URL: the bug template is selected")
	AssertEqual("Windows", _THPA_QueryValue(Calls[4], "driver"), "The Driver dropdown option")
	AssertTrue(InStr(_THPA_QueryValue(Calls[4], "os"), "Windows") = 1, "The system is named, not the driver: " . Calls[4])
	AssertTrue(_THPA_QueryValue(Calls[4], "version") != "", "The version is prefilled: " . Calls[4])
	AssertTrue(_THPA_QueryValue(Calls[4], "version") != "unknown", "A source run names its commit: " . Calls[4])
	AssertTrue(_THPA_QueryValue(Calls[4], "diagnostics") != "", "The compact report prefills the form")
}
Test("Report a bug (menu): copies, saves and opens the prefilled bug form (menu-report-bug)",
	_THPA_MenuReportBug)

_THPA_MenuReportBugFailureNotifies() {
	Calls := []
	AssertFalse(HealthCheck_ReportBug(_THPA_Effects(Calls, Map("clipboard", false))))
	for Call in Calls
		AssertTrue(InStr(Call, "open_url:") = 0, "The browser must not open without the report: " . _THPA_Join(Calls))
	AssertEqual("notify:error", Calls[Calls.Length], "A refused report is said to the user")
}
Test("Report a bug (menu): a refused clipboard notifies instead of opening the form (menu-report-bug)",
	_THPA_MenuReportBugFailureNotifies)

; The field report window's « Create a GitHub issue » (field-report-window).
_THPA_FieldReportIssue() {
	global _SharedDir
	Calls := []
	Line := "check=field_report verdict=fail request=app-20261124T120000Z pass=1 fail=1 not_run=1"
		. " field_network=pass field_composer=fail"
	AssertTrue(HealthCheck_ReportFieldRun(Line, "Field report`nSaved in: C:\Users\JDoe\AppData\Local\" . AppDirsFolderName(),
		_THPA_Effects(Calls)))
	AssertEqual(2, Calls.Length, _THPA_Join(Calls))
	AssertEqual(1, InStr(Calls[1], "copy:"), "the report is on the clipboard before the form opens")
	AssertFalse(InStr(Calls[1], "JDoe"), "the clipboard holds the redacted report: " . Calls[1])
	AssertTrue(InStr(Calls[1], "Saved in: ") > 0, Calls[1])
	GitHub := JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))["github"]
	Prefix := "open_url:https://github.com/" . GitHub["owner"] . "/" . GitHub["repo"]
		. "/issues/new?template=bug_report.yml&"
	AssertEqual(Prefix, SubStr(Calls[2], 1, StrLen(Prefix)))
	AssertEqual(Line, UriDecode(_THPA_QueryValue(Calls[2], "diagnostics")), "the form carries the evidence line")
	AssertEqual("Windows", _THPA_QueryValue(Calls[2], "driver"))
	AssertFalse(InStr(Calls[2], "JDoe"), "the URL carries no account name")
	Refused := false
	try HealthCheck_ReportFieldRun("Saved in C:\Users\JDoe", "x", _THPA_Effects(Calls))
	catch ValueError
		Refused := true
	AssertTrue(Refused, "a line outside the evidence grammar never reaches a form")
	AssertEqual(2, Calls.Length, "nothing more left the machine")
	Blocked := []
	AssertFalse(HealthCheck_ReportFieldRun(Line, "x", _THPA_Effects(Blocked, Map("clipboard", false))))
	for Call in Blocked
		AssertTrue(InStr(Call, "open_url:") = 0, "the browser must not open without the report: " . _THPA_Join(Blocked))
}
Test("Field report issue: the evidence line in the form, the redacted report on the clipboard (field-report-window)",
	_THPA_FieldReportIssue)


/** Replays the same synthetic sharing corpus as the JavaScript and Lua ports. */
_THPA_SharingVectors() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\healthcheck\share_vectors.json", "UTF-8"))
	Config := HealthCheck_Config()
	for Vector in Corpus["vectors"] {
		Snapshot := Vector["snapshot"]
		Document := HealthCheck_ShareDocument(Snapshot, Config["schema"])
		for Canary in Vector["canaries"]
			AssertFalse(InStr(Document["text"], Canary), "sharing corpus leaked " . Vector["name"])
		Readable := StrSplit(Document["text"], Chr(96) . Chr(96) . Chr(96) . "json")[1]
		for Id in ["versions", "hardware", "system", "input", "ai", "permissions", "issues"]
			AssertContains(Readable, "## " . Config["schema"]["export_strings"]["healthcheck.section." . Id])
		; One readable line per probe; the earlier runs are counted, their facts
		; stay in the JSON block
		AssertContains(Readable, "`nappleevent_transport: timeout (cleanup=pending, native_status=-1744, ms=99)`n")
		AssertContains(Readable, "`nretired_runs: " . Document["snapshot"]["retired_probes"].Length . "`n")
		AssertFalse(InStr(Readable, "| --- |"), "the readable report has no Markdown table")
		AssertEqual("timeout", Document["snapshot"]["probes"]["appleevent_transport"]["state"])
		AssertEqual("pending", Document["snapshot"]["probes"]["appleevent_transport"]["cleanup"])
		AssertEqual(-1744, Document["snapshot"]["probes"]["appleevent_transport"]["native_status"])
		for ActionName in ["copy", "save", "report"] {
			Calls := []
			Outcome := HealthCheck_PerformAction(Map("action", ActionName, "text", Document["text"],
				"name", "ergopti-diagnostics-PRIVATE_USER_ZEBRA.md", "fields", Map("os", "PRIVATE_ORG_SEQUOIA")),
				_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
			AssertTrue(Outcome["ok"], "the approved sharing sink remains usable")
			for Call in Calls
				for Canary in Vector["canaries"]
					AssertFalse(InStr(Call, Canary), "sharing sink leaked " . Vector["name"])
		}
		Calls := []
		Outcome := HealthCheck_PerformAction(Map("action", "copy", "text", Vector["canaries"][1]),
			_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
		AssertFalse(Outcome["ok"], "arbitrary page text cannot become a shared document")
		AssertEqual(0, Calls.Length, "the refused preview must not publish")
	}
}
Test("Diagnostics sharing: synthetic three-driver corpus excludes private fields", _THPA_SharingVectors)

; The readable report, byte for byte as share.lua and model.js write it: the
; host refuses a page preview that differs from its own text (report-readable).
_THPA_ReportVectors() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\healthcheck\report_vectors.json", "UTF-8"))
	Schema := HealthCheck_Config()["schema"]
	for Vector in Corpus["vectors"] {
		Document := HealthCheck_ShareDocument(Vector["snapshot"], Schema)
		AssertEqual(Vector["diagnostics"], Document["fields"]["diagnostics"], "report vector " . Vector["id"])
		AssertEqual(1, InStr(Document["text"], Vector["diagnostics"] . "`n" . Chr(96) . Chr(96) . Chr(96) . "json`n"),
			"the complete report starts with the same text, then its JSON block: " . Vector["id"])
		AssertFalse(InStr(Document["text"], "PRIVATE_USER_ZEBRA"), Vector["id"] . " leaked a path")
	}
}
Test("Diagnostics sharing: the readable report matches the shared vectors (report-readable)", _THPA_ReportVectors)

; A config.toml with many changed settings: the bug link is cut in the
; settings, the last group, after every error, check and permission. The
; settings used to come first and cut the errors off the link (report-budget).
_THPA_ReportBudget() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\healthcheck\report_vectors.json", "UTF-8"))
	Config := HealthCheck_Config(), Schema := Config["schema"], Templates := Config["templates"]
	Large := Corpus["large"], Base := 0
	for Vector in Corpus["vectors"]
		if Vector["id"] == Large["vector"]
			Base := Vector
	Snapshot := JsonParse(_HC_ValueToJson(Base["snapshot"]))
	Items := Snapshot["sections"]["configuration"]["items"]
	Loop Large["rows"]
		Items.Push(Map("setting", Large["setting_prefix"] . A_Index, "type", "text", "value", "9"))
	Document := HealthCheck_ShareDocument(Snapshot, Schema)
	Url := IssueLink_BuildUrl(Templates, Config["repository"], "bug", Document["fields"], Document["notes"])
	; A signed-out click's login redirect carries the URL encoded again
	Redirect := StrLen(Templates["login_redirect_prefix"]) + StrLen(IssueLink_PercentEncode(Url))
	AssertTrue(StrLen(Url) <= Templates["max_url_bytes"], "the bug link fits its budget")
	AssertTrue(Redirect <= Templates["max_redirect_bytes"], "its login redirect fits its budget")
	AssertTrue(StrLen(Url) > Templates["max_url_bytes"] - 64 || Redirect > Templates["max_redirect_bytes"] - 64,
		"the bug link fills one of its budgets")
	AssertEqual("macOS", _THPA_QueryValue(Url, "driver"), "the Driver dropdown option")
	Prefilled := _THPA_QueryValue(Url, "diagnostics")
	Title := "## " . Schema["export_strings"]["healthcheck.export.changed_settings"]
	Before := IssueLink_PercentEncode(SubStr(Base["diagnostics"], 1, InStr(Base["diagnostics"], Title, true) + StrLen(Title) - 1))
	AssertEqual(Before, SubStr(Prefilled, 1, StrLen(Before)), "every group before the changed settings is whole")
	AssertTrue(InStr(Prefilled, IssueLink_PercentEncode("`ngestures.enabled = false`n")) > 0, "the first changed settings fit")
	Ending := IssueLink_PercentEncode(Templates["truncation_marker"] . "`n`n" . Schema["export_strings"][Schema["share_policy"]["truncated_note_key"]])
	AssertEqual(Ending, SubStr(Prefilled, -StrLen(Ending)), "the note sends the user to the Full report field")
}
Test("Diagnostics sharing: a large configuration is cut in its changed settings only (report-budget)", _THPA_ReportBudget)

_THPA_EnglishExport() {
	Config := HealthCheck_Config()
	Document := _THPA_Approved()
	AssertContains(Document["text"], Config["schema"]["export_strings"][Config["schema"]["share_policy"]["notice_key"]])
	AssertContains(Document["text"], "## " . Config["schema"]["export_strings"]["healthcheck.section.versions"])
	AssertFalse(InStr(Document["text"], "private fixture text"))
}
Test("Diagnostics export: canonical English labels independent of UI locale (english-attachment)", _THPA_EnglishExport)

_THPA_AttachmentSaveRefuses() {
	Calls := []
	Effects := _THPA_Effects(Calls)
	Effects["save"] := (*) => _THPA_RefuseAttachmentWrite()
	Outcome := _THPA_Perform(Map("action", "report", "text", "report", "fields", Map()),
		_THPA_Paths(), HealthCheck_Config(), Effects)
	AssertFalse(Outcome["ok"])
	AssertEqual(1, Calls.Length, "A refused attachment must stop before reveal and browser")
	AssertContains(Calls[1], "copy:")
}
_THPA_RefuseAttachmentWrite() {
	throw Error("inert attachment write refusal")
}
Test("Diagnostics export: write refusal prevents issue form (english-attachment)", _THPA_AttachmentSaveRefuses)

_THPA_TemplateOnlyReport() {
	Calls := [], Config := HealthCheck_Config()
	Document := _THPA_Approved(false)
	Outcome := _THPA_Perform(Map("action", "report", "text", "report",
		"fields", Map("diagnostics", "private query text", "title", "PRIVATE_TITLE", "description", "PRIVATE_DESCRIPTION", "reproduction", "PRIVATE_REPRODUCTION", "version", "9.9.9", "os", "private host", "driver", "foreign")),
		_THPA_Paths(), Config, _THPA_Effects(Calls))
	AssertEqual(true, Outcome["ok"])
	Repo := Config["repository"]
	Prefix := "open_url:https://github.com/" . Repo["owner"] . "/" . Repo["repo"] . "/issues/new?template=bug_report.yml&version=2.1.0&driver=Windows&os=Windows%2011%20Pro%2026100.9457%20%28x64%29&diagnostics="
	AssertEqual(Prefix, SubStr(Calls[4], 1, StrLen(Prefix)), "The page cannot change the identity")
	AssertTrue(_THPA_QueryValue(Calls[4], "diagnostics") != IssueLink_PercentEncode("private query text"), "The host report replaces the page's text")
	AssertTrue(InStr(Calls[4], "PRIVATE") = 0, "No page-derived text reaches the URL")
	for Id in ["title", "description", "reproduction", "architecture"]
		AssertEqual("", _THPA_QueryValue(Calls[4], Id), "Undeclared fields stay out of the URL")
	AssertEqual("copy:" . Document["text"], Calls[1])
	AssertEqual("save:" . Outcome["path"] . ":" . Document["text"], Calls[2])
}
Test("Diagnostics stable host metadata URL preserves complete local output", _THPA_TemplateOnlyReport)

_THPA_PageObservations() {
	global _HC_Session, _HC_ResetDone, _HC_WindowEpoch, _HC_WebView
	Config := HealthCheck_Config(), Rows := Map()
	for Spec in Config["schema"]["diagnostic_checks"]["items"]
		Rows[Spec["id"]] := Spec.Has("reason") ? Map("state", "not_run", "scope", Spec["scope"], "reason", Spec["reason"])
			: Map("state", "ok", "scope", Spec["scope"], "ms", 3)
	Observed := HealthCheck_PageChecks(Rows, Config["schema"])
	Assert(Observed is Map)
	Snapshot := _THPA_Snapshot(false), Snapshot["export_revision"] := 1
	Action := Map("page_check_observations", Observed, "generated_at", Snapshot["generated_at"], "snapshot_revision", 2)
	AssertFalse(HealthCheck_CapturePageChecks(Snapshot, Action))
	AssertFalse(Snapshot.Has("page_check_observations"))
	Action["snapshot_revision"] := 1
	AssertTrue(HealthCheck_CapturePageChecks(Snapshot, Action))
	Doc := HealthCheck_ShareDocument(Snapshot, Config["schema"])
	AssertContains(Doc["text"], Chr(34) . "installed_page_reported" . Chr(34))
	AssertContains(Doc["text"], "`npage.redaction: ")
	AssertEqual("not_run", Doc["snapshot"]["page_check_observations"]["results"]["driver_suites"]["state"])
	SavedSession := _HC_Session, SavedReset := _HC_ResetDone
	SavedEpoch := _HC_WindowEpoch, HadView := IsSet(_HC_WebView), SavedView := HadView ? _HC_WebView : 0
	try {
		_HC_ResetDone := false, _HC_WindowEpoch := 71
		_HC_WebView := unset ; The actual sender refuses before any WebView operation.
		Current := _THPA_Snapshot(false), Current["export_revision"] := 1
		_HC_Session := Map("snapshot", Current)
		Action["action"] := "export_snapshot", Action["export_sequence"] := 1
		Action["snapshot_revision"] := 2
		_HC_PerformPageAction(71, Action, Config)
		AssertFalse(Current.Has("page_check_observations"), "The real host rejects a stale generation")
		Action["snapshot_revision"] := 1
		_HC_PerformPageAction(71, Action, Config)
		AssertTrue(Current.Has("page_check_observations"), "The real host retains current observations before formatting")
		AssertEqual(3, Current["page_check_observations"]["results"]["redaction"]["ms"])
	} finally {
		_HC_Session := SavedSession
		_HC_ResetDone := SavedReset
		_HC_WindowEpoch := SavedEpoch, _HC_WebView := HadView ? SavedView : unset
	}
	Rows["redaction"]["text"] := "PRIVATE_TEXT"
	AssertFalse(HealthCheck_PageChecks(Rows, Config["schema"]))
}
Test("Diagnostics export: retained page observations remain unqualified and current", _THPA_PageObservations)

_THPA_RecentErrorFacts() {
	global _SharedDir
	Config := HealthCheck_Config()
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\healthcheck\recent_error_fact_vectors.json", "UTF-8"))
	for Vector in Corpus["vectors"] {
		Snapshot := Vector["snapshot"], Original := _HC_ValueToJson(Snapshot)
		Doc := HealthCheck_ShareDocument(Snapshot, Config["schema"])
		AssertEqual(_HC_ValueToJson(Vector["expected"]), _HC_ValueToJson(Doc["snapshot"]["sections"]["issues"]["recent_error_facts"]))
		for Canary in Corpus["canaries"]
			AssertFalse(InStr(Doc["text"], Canary), Canary)
		AssertContains(Doc["text"], Vector["expected"]["events"][1]["code"])
		AssertContains(Doc["text"], "log_observation_only")
		for ActionName in ["copy", "save", "report"] {
			Calls := []
			Outcome := HealthCheck_PerformAction(Map("action", ActionName, "text", Doc["text"], "name", Doc["name"], "fields", Map()),
				_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
			AssertTrue(Outcome["ok"], "The real report sink receives the retained fact snapshot")
			for Call in Calls
				for Canary in Corpus["canaries"]
					if Canary != "https://" || !InStr(Call, "open_url:https://github.com/")
						AssertFalse(InStr(Call, Canary), Canary)
		}
		AssertEqual(Original, _HC_ValueToJson(Snapshot))
	}
}
Test("Diagnostics export: closed recent error observations exclude private text", _THPA_RecentErrorFacts)

_THPA_ConfigDirContext() {
	Config := HealthCheck_Config()
	Dir := "D:\Work\config\Ergopti"
	Effects := _THPA_Effects([])
	Effects["identity"] := () => Map("home", "C:\Users\JDoe", "user", "JDoe", "config_dir", Dir)
	Context := HealthCheck_RedactionContext(Effects)
	AssertEqual(Dir, Context["config_dir"], "the redaction context carries the configuration directory")
	AssertEqual("read '<config>\hotstrings\<name>\<name>'",
		Redact_Apply("read '" . Dir . "\hotstrings\my_pack\a.toml'", Config["redaction"], Context),
		"a hotstring pack name under the configuration directory never reaches a report")
}
Test("Diagnostics export: the redaction context masks the configuration directory (config-dir-masking)", _THPA_ConfigDirContext)


; The reader a day log test hands the collector instead of the real file.
_THPA_DayLogReader(Text) {
	return (Cap) => Map("found", true, "size", StrPut(Text, "UTF-8") - 1, "text", Text)
}

; A minimal host snapshot of the fixture.
_THPA_DayLogSnapshot() {
	return Map("schema_version", 2, "driver", "windows", "generated_at", "2026-09-24T10:00:00Z",
		"sections", Map("versions", Map("ergopti_version", "2.4.0")), "probes", Map())
}

_THPA_DayLog() {
	Config := HealthCheck_Config()
	Raw := "2026-09-24 09:00:00:001 [INFO] [A] opened C:\Users\JDoe\x`n2026-09-24 09:00:01:002 [INFO] [B] token=abcdefghijkl`n"
	Redacted := "2026-09-24 09:00:00:001 [INFO] [A] opened ~\x`n2026-09-24 09:00:01:002 [INFO] [B] token=<secret>`n"
	Snapshot := _THPA_DayLogSnapshot()
	Context := HealthCheck_RedactionContext(_THPA_Effects([]))

	; Collecting redacts the log and records only the closed record
	Reply := HealthCheck_DayLogPrepare(Snapshot, Config, Context, _THPA_DayLogReader(Raw))
	AssertEqual("ready", Reply["state"])
	AssertEqual(2, Reply["lines"])
	AssertEqual(StrPut(Redacted, "UTF-8") - 1, Reply["bytes"])
	AssertFalse(InStr(_HC_ValueToJson(Snapshot), "abcdefghijkl"), "the snapshot never holds the log")
	With := HealthCheck_ShareDocument(Snapshot, Config["schema"], true)
	AssertContains(With["text"], "`n" . Config["schema"]["export_strings"]["healthcheck.export.day_log"] . ": yes (bytes=")
	AssertFalse(InStr(HealthCheck_ShareDocument(Snapshot, Config["schema"])["text"], "day_log_attachment"),
		"a report that does not save the log does not record it")

	; Save writes the log first, then the report
	Calls := []
	Outcome := HealthCheck_PerformAction(Map("action", "save", "text", With["text"], "name", With["name"], "day_log", true),
		_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
	AssertTrue(Outcome["ok"])
	Saves := []
	for Call in Calls
		if (SubStr(Call, 1, 5) == "save:")
			Saves.Push(Call)
	AssertEqual(2, Saves.Length)
	AssertEqual("save:C:\Users\JDoe\AppData\Local\" . AppDirsFolderName() . "\logs\diagnostics\ergopti-day-log-windows-2026-09-24T10_00_00Z.log:" . Redacted, Saves[1])
	AssertContains(Saves[2], With["name"])

	; Copy never carries the log
	Calls := []
	Outcome := HealthCheck_PerformAction(Map("action", "copy", "text", With["text"], "day_log", true),
		_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
	AssertFalse(Outcome["ok"])
	AssertEqual(0, Calls.Length, "a refused copy touches nothing")

	; Without the flag nothing about the log is saved or recorded
	Plain := HealthCheck_ShareDocument(Snapshot, Config["schema"])
	Calls := []
	Outcome := HealthCheck_PerformAction(Map("action", "save", "text", Plain["text"], "name", Plain["name"]),
		_THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
	AssertTrue(Outcome["ok"])
	Saves := []
	for Call in Calls
		if (SubStr(Call, 1, 5) == "save:")
			Saves.Push(Call)
	AssertEqual(1, Saves.Length)

	; An unprepared log is refused before any file is written
	HealthCheck_DayLogDiscard(Snapshot)
	Calls := []
	Outcome := HealthCheck_PerformAction(Map("action", "report", "text", With["text"], "name", With["name"],
		"fields", Map(), "day_log", true), _THPA_Paths(), Config, _THPA_Effects(Calls), Snapshot)
	AssertFalse(Outcome["ok"])
	AssertEqual(0, Calls.Length, "nothing is copied or saved for an unprepared log")

	; Over the cap, empty and missing are refused with their reason
	Limits := Config["day_log"]
	AssertEqual("too_large", HealthCheck_DayLogPrepare(Snapshot, Config, Context,
		(Cap) => Map("found", true, "size", Limits["max_bytes"] + 1, "text", ""))["state"])
	AssertFalse(Snapshot.Has("day_log_attachment"))
	AssertEqual("empty", HealthCheck_DayLogPrepare(Snapshot, Config, Context, _THPA_DayLogReader(""))["state"])
	AssertEqual("missing", HealthCheck_DayLogPrepare(Snapshot, Config, Context,
		(Cap) => Map("found", false, "size", 0, "text", ""))["state"])
	HealthCheck_DayLogDiscard(Snapshot)
}
Test("Diagnostics export: the opt-in day log is redacted, saved with the report and never copied (day-log-host)", _THPA_DayLog)


; Public collector coverage: UTF-16 preview boundaries must retain complete
; supplementary code points while leaving the full attachment unchanged.
_THPA_DayLogUnicodePreview() {
	Config := HealthCheck_Config()
	Limits := Config["day_log"].Clone()
	Limits["preview_head_lines"] := 1
	Limits["preview_tail_lines"] := 1
	Context := Map("home", "", "user", "", "config_dir", "", "case_insensitive", true)
	Face := Chr(0x1F600)
	Raw := "A" . Face . "B`nmiddle`n" . Face . "AB`n"
	Expected := [
		["A" . Chr(0x2026), Face . Chr(0x2026)],
		["A" . Face . Chr(0x2026), Face . "A" . Chr(0x2026)],
		["A" . Face . "B", Face . "AB"],
		["A" . Face . "B", Face . "AB"]
	]
	for Limit, Preview in Expected {
		Limits["preview_line_max_chars"] := Limit
		Result := DayLog_Collect(Raw, StrPut(Raw, "UTF-8") - 1, Config["redaction"], Context, Limits)
		AssertTrue(Result["ok"])
		AssertEqual(Preview[1], Result["head"][1], "head at code-point limit " . Limit)
		AssertEqual(Preview[2], Result["tail"][1], "tail at code-point limit " . Limit)
		AssertEqual(Raw, Result["text"], "preview cutting must not truncate the attachment")
		AssertEqual(StrPut(Raw, "UTF-8") - 1, Result["bytes"])
		AssertEqual(3, Result["lines"])
	}
}
Test("Diagnostics day log: supplementary characters survive head and tail preview boundaries (day-log-unicode-preview)",
	_THPA_DayLogUnicodePreview)
