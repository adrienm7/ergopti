; tests/unit/diagnostics/ui/healthcheck/test_healthcheck_core.ahk

; ==============================================================================
; MODULE: HealthCheck Core Behavioral Tests
; DESCRIPTION:
; Exercises the counter functions and HealthCheck_Run() from
; diagnostics/ui/healthcheck/core.ahk with real assertions. Replaces the 9 no-op
; AssertTrue(true) placeholder tests that previously lived in test_logger.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_TestHC_NativeWindowTitle() {
	global _I18nCache, _I18nCacheLoaded, _SharedDir
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		Locales := JsonParse(FileRead(_SharedDir . "\core\i18n\data\locale_order.json", "UTF-8"))["order"]
		AssertEqual(21, Locales.Length)
		for Locale in Locales {
			Strings := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\" . Locale . ".json", "UTF-8")))
			Label := Strings["menu.debug.healthcheck"]
			_I18nCache := Map("menu.debug.healthcheck", Label), _I18nCacheLoaded := true
			Window := _HC_NewWindow()
			try AssertEqual("Ergoptia — " . Label, Window.Title, Locale . " native diagnostics title")
			finally Window.Destroy()
		}
	} finally {
		_I18nCache := SavedCache, _I18nCacheLoaded := SavedLoaded
	}
}
Test("HealthCheck: native diagnostics title has one product prefix in every locale (diagnostics-window-title)",
	_TestHC_NativeWindowTitle)


; =============================================
; ======= 1/ Counter functions ================
; =============================================

_TestHC_RecordWarnIncrementsCounter() {
	global _HealthCheckWarnCount
	Before := _HealthCheckWarnCount
	HealthCheck_RecordWarn()
	Assert(_HealthCheckWarnCount == Before + 1,
		"RecordWarn must increment _HealthCheckWarnCount by 1")
}

Test("HealthCheck: RecordWarn increments the warning counter",
	_TestHC_RecordWarnIncrementsCounter)


_TestHC_RecordErrorStoresAndCounts() {
	global _HealthCheckErrCount, _HealthCheckLastError
	Before := _HealthCheckErrCount
	HealthCheck_RecordError("test error message")
	Assert(_HealthCheckErrCount == Before + 1,
		"RecordError must increment _HealthCheckErrCount by 1")
	Assert(_HealthCheckLastError == "test error message",
		"RecordError must store the message in _HealthCheckLastError")
}

Test("HealthCheck: RecordError increments counter and stores the message",
	_TestHC_RecordErrorStoresAndCounts)


_TestHC_MultipleRecordWarn() {
	global _HealthCheckWarnCount
	Before := _HealthCheckWarnCount
	loop 5
		HealthCheck_RecordWarn()
	Assert(_HealthCheckWarnCount == Before + 5,
		"Five RecordWarn calls must increment counter by 5")
}

Test("HealthCheck: multiple RecordWarn calls accumulate correctly",
	_TestHC_MultipleRecordWarn)


; =============================================
; ======= 2/ HealthCheck_Run structure ========
; =============================================

_TestHC_RunIsVersion2() {
	Result := HealthCheck_Run()
	Assert(Result is Map, "HealthCheck_Run must return a Map")
	AssertEqual(2, Result["schema_version"])
	AssertEqual("windows", Result["driver"])
	Assert(RegExMatch(Result["generated_at"], "^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"),
		"generated_at must be UTC ISO 8601: " . Result["generated_at"])
	for Id in ["github_api", "ai_health"]
		AssertEqual("not_run", Result["probes"][Id]["state"], Id . " must not start without extensive opt-in")
}

Test("HealthCheck: Run returns a version 2 quick snapshot with probes explicitly not run", _TestHC_RunIsVersion2)

; macOS alone published the manifest-derived absences, so a Windows user could
; not ask the diagnostics page why a documented feature is missing.
_TestHC_UnavailableListsEveryAbsence() {
	global FEATURES_MANIFEST
	Result := HealthCheck_Run()
	Items := Result["sections"]["unavailable"]["items"]
	AssertEqual(FEATURES_MANIFEST["unavailable"].Length, Items.Length, "every absence, explained or not")
	Assert(Items.Length > 0, "the Windows manifest lacks some features")
	for Index, Item in Items {
		Assert(!InStr(Item["platforms"], "Windows"), "Windows never offers what it lacks: " . Item["feature"])
		if (Index > 1)
			Assert(StrCompare(Items[Index - 1]["feature"], Item["feature"], true) <= 0, "ordered by feature")
	}
	Fixture := [
		Map("path", "z.silent", "section", "z", "platforms", ["hs"]),
		Map("path", "a.explained", "section", "a", "reason_key", "platform_reason.x", "platforms", ["hs", "linux"])]
	Built := _HealthCheck_Unavailable(Fixture)["items"]
	AssertEqual(2, Built.Length)
	AssertEqual("a.explained", Built[1]["feature"])
	AssertEqual("macOS, Linux", Built[1]["platforms"])
	AssertEqual("platform_reason.x", Built[1]["reason"])
	AssertEqual("z.silent", Built[2]["feature"])
	AssertFalse(Built[2].Has("reason"), "an unexplained absence is still listed, without a reason")
	Threw := false
	try _HealthCheck_Unavailable([Map("path", "q", "platforms", ["amiga"])])
	catch ValueError
		Threw := true
	AssertTrue(Threw, "an unknown platform code is refused")
}

Test("HealthCheck: the snapshot lists every feature Windows lacks (diagnostics-unavailable)",
	_TestHC_UnavailableListsEveryAbsence)

/** Proves the actual starter admits only the independent extensive selection. */
_TestHC_ExtensiveAdmission(Selected, ExpectedStarts) {
	global _HC_Session, _HC_ProbeRun, _HC_WindowEpoch, _HC_ResetDone
	if _HC_ProbeRun
		throw Error("A foreign diagnostic probe run is active.")
	SavedSession := _HC_Session, SavedEpoch := _HC_WindowEpoch, SavedReset := _HC_ResetDone
	Calls := []
	Start(Epoch, Schema, Publish) {
		Calls.Push(Epoch)
		AssertTrue(Schema is Map)
		AssertTrue(HasMethod(Publish, "Call"))
		return true
	}
	try {
		_HC_WindowEpoch := 71, _HC_ResetDone := false
		_HC_Session := Map("extensive", Selected, "detailed", true)
		_HC_RestartProbes(71, Start)
		AssertEqual(ExpectedStarts, Calls.Length)
		if ExpectedStarts
			AssertEqual(71, Calls[1])
	} finally {
		_HC_Session := SavedSession, _HC_WindowEpoch := SavedEpoch, _HC_ResetDone := SavedReset
	}
}
Test("HealthCheck extensive: quick privacy opt-in creates no probe", _TestHC_ExtensiveAdmission.Bind(false, 0))
Test("HealthCheck extensive: explicit opt-in reaches actual starter once", _TestHC_ExtensiveAdmission.Bind(true, 1))



; Every section the schema declares for Windows is produced, and nothing the
; schema does not declare: the page would never show it.
_TestHC_RunMatchesTheSchema() {
	Result := HealthCheck_Run()
	Schema := HealthCheck_Config()["schema"]
	for Section in Schema["sections"] {
		if (Section.Get("kind", "fields") == "summary") || !_HealthCheck_Applies(Section)
			continue
		Assert(Result["sections"].Has(Section["id"]), "the snapshot misses the section " . Section["id"])
	}
	Check := HealthCheck_CheckFields(Result, Schema)
	AssertEqual(0, Check["undeclared"].Length, "undeclared fields: " . _HC_Join(Check["undeclared"], ", "))
}

Test("HealthCheck: Run produces the schema's sections and only its fields",
	_TestHC_RunMatchesTheSchema)


; The native navigation hook's front-position counters reach the input section
; (macOS reports its key accounting there), and only as counters.
_TestHC_InputReportsTheHookCounters() {
	Counters := Map("timer_high_resolution", 1, "keys_seen", 120, "injected_armed", 7,
		"reinstalls", 5, "reinstall_failures", 2, "last_failure_error", 1400)
	Input := _HealthCheck_Input(() => Counters)
	AssertTrue(Input["hook_installed"], "a loaded owner is an installed hook")
	AssertEqual(120, Input["hook_events_seen"])
	AssertEqual(7, Input["hook_foreign_injections"])
	AssertEqual(5, Input["hook_front_reinstalls"])
	AssertEqual(2, Input["hook_front_reinstall_failures"])
	AssertEqual(1400, Input["hook_last_error"])
	Declared := Map()
	for Section in HealthCheck_Config()["schema"]["sections"] {
		if (Section["id"] != "input")
			continue
		for Field in Section["fields"]
			Declared[Field["id"]] := Field.Get("platforms", ["windows"])
	}
	for Id in ["hook_installed", "hook_events_seen", "hook_foreign_injections", "hook_front_reinstalls",
		"hook_front_reinstall_failures", "hook_last_error"] {
		Assert(Declared.Has(Id), "the schema does not declare the input field " . Id)
		AssertEqual("windows", Declared[Id][1], Id . " is a Windows field")
	}
}

Test("HealthCheck: the input section reports the native hook counters (hook-health-fields)",
	_TestHC_InputReportsTheHookCounters)


; An owner that was never loaded is reported as not installed, with no counter
; invented and no DLL loaded by the snapshot itself.
_TestHC_InputWithoutNativeOwner() {
	Input := _HealthCheck_Input(() => 0)
	AssertFalse(Input["hook_installed"], "an unloaded owner is not an installed hook")
	AssertFalse(Input.Has("hook_front_reinstalls"), "no counter may be invented without an owner")
	AssertFalse(Input.Has("hook_last_error"), "no error code may be invented without an owner")
}

Test("HealthCheck: no native owner means hook_installed false and no counters (hook-health-fields)",
	_TestHC_InputWithoutNativeOwner)


_TestHC_RunReflectsCounters() {
	global _HealthCheckLastError

	HealthCheck_RecordWarn()
	HealthCheck_RecordError("run-reflects-test")

	Issues := HealthCheck_Run()["sections"]["issues"]
	Assert(Issues["warn_count"] >= 1, "warn_count must reflect recorded warnings")
	Assert(Issues["err_count"] >= 1, "err_count must reflect recorded errors")
	; HealthCheck_Run probes live adapters and may itself record a newer diagnostic.
	; The snapshot must therefore mirror the current healthcheck state at the end
	; of the probe, rather than assuming the pre-probe test message stays newest.
	AssertEqual(_HealthCheckLastError, Issues["last_error"],
		"last_error must reflect the healthcheck state captured by HealthCheck_Run")
}

Test("HealthCheck: Run reflects recorded warnings, errors, and last error message",
	_TestHC_RunReflectsCounters)


; The last error is the whole logged line, as on macOS and Linux: the bare body
; told a reader neither when it happened nor which module raised it.
_TestHC_LoggerErrorRecordsFullLine() {
	global _HealthCheckLastError
	Marker := "full-line-" . A_TickCount
	LoggerError("HcProbe", "boom {1}", Marker)
	AssertContains(_HealthCheckLastError, "[ERROR] [HcProbe] boom " . Marker,
		"a real LoggerError must reach the last error with its level and module")
}

Test("HealthCheck: a LoggerError is recorded as its full line (healthcheck-last-error-wired)",
	_TestHC_LoggerErrorRecordsFullLine)


_TestHC_RunSystemAndVersions() {
	Sections := HealthCheck_Run()["sections"]
	Assert(Sections["system"]["uptime"] >= 0, "uptime must be non-negative")
	AssertContains(Sections["system"]["os"], "Windows")
	AssertEqual("AutoHotkey " . A_AhkVersion, SubStr(Sections["versions"]["runtime"], 1, 11 + StrLen(A_AhkVersion)))
	Assert(Sections["developer"]["phase_a_ms"] is Number, "the synchronous phase must record its duration")
}

Test("HealthCheck: Run reports the system, the runtime and its own duration",
	_TestHC_RunSystemAndVersions)


; Open applications are opt-in: collected only when the user ticks the box.
_TestHC_RunningAppsAreOptIn() {
	AssertFalse(HealthCheck_Run(false)["sections"]["system"].Has("running_apps"),
		"the open applications must not be collected without details")
	Assert(HealthCheck_Run(true)["sections"]["system"]["running_apps"] is Array,
		"the open applications must be collected once details are included")
}

Test("HealthCheck: open applications are collected only with details (opt-in)",
	_TestHC_RunningAppsAreOptIn)


; Phase A runs on the thread that serves the keyboard hook, within 5 ms. The
; recent-issue bounds were read and parsed from the shared tree on every
; opening (1.6 ms of that budget, measured): the shared documents are read
; once, so an opening after the first reads no shared file at all
; (phase-a-shared-files-once).
_TestHC_SecondOpeningReadsNoSharedFile() {
	global _SharedDir
	HealthCheck_Run()
	Saved := _SharedDir
	_SharedDir := A_Temp . "\ergopti_hc_no_shared_" . A_TickCount
	try {
		Issues := HealthCheck_Run()["sections"]["issues"]
	} finally {
		_SharedDir := Saved
	}
	AssertTrue(Issues.Has("recent_source"), "the issues section must be collected")
	AssertTrue(Issues["recent_source"] != "unavailable",
		"a second opening read the recent-issue bounds from the shared tree again")
}

Test("HealthCheck: an opening after the first reads no shared file (phase-a-shared-files-once)",
	_TestHC_SecondOpeningReadsNoSharedFile)


; Phase A logged its own overrun of the budget as a WARNING, which the next
; snapshot counted among the session's problems: the window inflated the
; counts it reports. The duration stays in the developer section. Compared
; with the same two collections under a budget they cannot overrun, so a
; collector's own warning does not count here (phase-a-budget-not-a-warning).
_TestHC_OverBudgetIsNotAWarning() {
	global _HealthCheckWarnCount
	Schema := HealthCheck_Config()["schema"]
	Saved := Schema["phase_a_budget_ms"]
	try {
		Schema["phase_a_budget_ms"] := 1000000
		Before := _HealthCheckWarnCount
		HealthCheck_Run()
		HealthCheck_Run()
		WithinBudget := _HealthCheckWarnCount - Before
		; Every collection overruns a negative budget
		Schema["phase_a_budget_ms"] := -1
		Before := _HealthCheckWarnCount
		HealthCheck_Run()
		Last := HealthCheck_Run()
		OverBudget := _HealthCheckWarnCount - Before
	} finally {
		Schema["phase_a_budget_ms"] := Saved
	}
	AssertEqual(WithinBudget, OverBudget, "an over-budget collection logged a warning")
	Assert(Last["sections"]["developer"]["phase_a_ms"] is Number, "the duration stays in the developer section")
}

Test("HealthCheck: an over-budget collection is not a warning (phase-a-budget-not-a-warning)",
	_TestHC_OverBudgetIsNotAWarning)


; =============================================
; ======= 2b/ The probes ======================
; =============================================

_TestHC_GithubAnswerIsRead() {
	Answer := _HC_GithubAnswer(200, '{"resources":{"core":{"limit":60,"remaining":57}}}')
	AssertEqual("ok", Answer["result"]["state"])
	AssertEqual("HTTP 200, 57/60", Answer["sections"]["network"]["github_api"])
	AssertEqual("HTTP 503", _HC_GithubAnswer(503, "")["result"]["detail"])
	AssertEqual("error", _HC_GithubAnswer(0, "")["result"]["state"], "no answer at all is an error, not a success")
}

Test("HealthCheck: the GitHub probe reads the rate limit and reports a failed request",
	_TestHC_GithubAnswerIsRead)


; A probe answers once into its run, and a cancelled run publishes nothing.
_TestHC_CancelledRunPublishesNothing() {
	global _HC_ProbeRun
	Published := []
	Aborted := []
	Request := { Abort: (*) => (Aborted.Push(true), true) }
	Run := { Epoch: 5, Cancelled: false, Requests: [Request], Publish: (Epoch, Id, Result, Sections) => Published.Push(Id) }
	_HC_ProbeFinish(Run, "github_api", A_TickCount, Map("state", "ok"))
	AssertEqual(1, Published.Length, "a live run publishes its answer")
	Saved := _HC_ProbeRun
	try {
		_HC_ProbeRun := Run
		HealthCheck_CancelProbes()
		AssertTrue(Run.Cancelled, "cancelling marks the run")
		AssertEqual(1, Aborted.Length, "cancelling stops the run's curl children")
		AssertEqual(0, _HC_ProbeRun, "no run remains current")
		_HC_ProbeFinish(Run, "ai_health", A_TickCount, Map("state", "ok"))
		AssertEqual(1, Published.Length, "a cancelled run must not publish a late answer")
		HealthCheck_CancelProbes()
	} finally {
		_HC_ProbeRun := Saved
	}
}

Test("HealthCheck: a cancelled probe run publishes nothing and stops its children",
	_TestHC_CancelledRunPublishesNothing)


; The load: the machine's processor, and ErgoptiPlus's own share of it and
; memory, which a report of a slow or stuck driver is read for (system-load).
_TestHC_ProcessMemoryInPhaseA() {
	Memory := HealthCheck_Run()["sections"]["system"].Get("process_memory", 0)
	AssertTrue(Memory is Integer, "the working set is a byte count")
	AssertTrue(Memory > 1048576, "a running AutoHotkey process uses more than 1 MB, got " . Memory)
}

Test("HealthCheck: phase A reports ErgoptiPlus's memory (system-load)", _TestHC_ProcessMemoryInPhaseA)

_TestHC_CpuSharesArithmetic() {
	; 100 ns units; Windows counts the idle time inside the kernel time
	Before := Map("idle", 1000, "kernel", 3000, "user", 1000, "process", 100)
	After := Map("idle", 2500, "kernel", 6000, "user", 2000, "process", 500)
	Shares := HealthCheck_CpuShares(Before, After)
	AssertEqual(62.5, Shares["system"], "4000 elapsed, 1500 idle")
	AssertEqual(10.0, Shares["process"], "400 of 4000")
	Threw := false
	try HealthCheck_CpuShares(After, After)
	catch ValueError
		Threw := true
	AssertTrue(Threw, "two identical samples measure nothing and must say so")
}

Test("HealthCheck: the processor shares come from two samples (system-load)", _TestHC_CpuSharesArithmetic)

_TestHC_CpuProbeSamplesTwice() {
	Published := []
	Run := { Epoch: 7, Cancelled: false, Requests: [],
		Publish: (Epoch, Id, Result, Sections) => Published.Push(Map("id", Id, "result", Result, "sections", Sections)) }
	_HC_ProbeCpu(Run, Map("sample_ms", 30, "timeout_ms", 4000))
	AssertEqual(0, Published.Length, "the second sample waits for its timer")
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while (Published.Length = 0 && A_TickCount < Deadline)
		Sleep(20)
	AssertEqual(1, Published.Length, "the probe answers once after its sample")
	AssertEqual("cpu_load", Published[1]["id"])
	AssertEqual("ok", Published[1]["result"]["state"])
	System := Published[1]["sections"]["system"]
	for Key in ["cpu_usage", "process_cpu"]
		AssertTrue(System[Key] >= 0 && System[Key] <= 100, Key . " is a share of the machine, got " . System[Key])
	Cancelled := { Epoch: 8, Cancelled: false, Requests: [], Publish: (*) => Published.Push("late") }
	_HC_ProbeCpu(Cancelled, Map("sample_ms", 30, "timeout_ms", 4000))
	Cancelled.Cancelled := true
	Sleep(150)
	AssertEqual(1, Published.Length, "a cancelled sample publishes nothing")
}

Test("HealthCheck: the processor probe publishes the load once (system-load)", _TestHC_CpuProbeSamplesTwice)


; =============================================
; ======= 3/ Registered in run_all ============
; =============================================

_TestHC_FunctionsExist() {
	Assert(IsSet(HealthCheck_RecordWarn),
		"HealthCheck_RecordWarn must be defined")
	Assert(IsSet(HealthCheck_RecordError),
		"HealthCheck_RecordError must be defined")
	Assert(IsSet(HealthCheck_Run),
		"HealthCheck_Run must be defined")
}

Test("HealthCheck: core functions are defined (core.ahk included in run_all)",
	_TestHC_FunctionsExist)

_TestHC_ShareDocumentText() {
	global _I18nCache, _I18nCacheLoaded
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		_I18nCache := Map("healthcheck.deep_tests.title", "In-depth checks",
			"healthcheck.probe.not_run", "Not run: %s",
			"healthcheck.deep_tests.reason.not_embedded", "The suite is not embedded",
			"healthcheck.export.privacy_notice", "Only approved technical facts are shared")
		_I18nCacheLoaded := true
		Snapshot := Map("driver", "windows", "generated_at", "2026-10-09T09:10:36Z", "sections", Map())
		Text := HealthCheck_ShareDocument(Snapshot, HealthCheck_Config()["schema"])["text"]
		Config := HealthCheck_Config()
		AssertContains(Text, Config["schema"]["export_strings"][Config["schema"]["share_policy"]["notice_key"]],
			"The quick export uses canonical English without consulting the UI notice override.")
		; The readable report names the driver; no page check before the page sent one
		AssertContains(Text, "`nDriver: Windows`n")
		AssertFalse(InStr(Text, "`npage."), "no page check is reported before the page sent one")
		AssertContains(Text, '"driver":"windows"')
		AssertContains(Text, '"generated_at":"2026-10-09T09:10:36Z"')
		AssertEqual(0, InStr(Text, "%s"), "the quick export must interpolate the locale placeholder")
	} finally {
		_I18nCache := SavedCache, _I18nCacheLoaded := SavedLoaded
	}
}
Test("HealthCheck: the quick export formats the unexecuted-test reason", _TestHC_ShareDocumentText)

; Every top-level window this process owns, hidden ones included.
_TestHC_OwnWindows() {
	PreviousDetect := DetectHiddenWindows(true)
	try return WinGetList("ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist())
	finally DetectHiddenWindows(PreviousDetect)
}

; The diagnostics TreeView that stood in for the page is gone (maintainer
; decision 2026-11-21), and the refusal that replaced it left the user with no
; report at all: the diagnostics depended on the very component they diagnose.
; The suite never loads WebView2, so the opening writes the approved report to
; an HTML file and opens it in the browser instead (maintainer decision
; 2026-11-25), before any probe or host runs (healthcheck-webview-only).
; @param Effects {Map} Recording side effects of the windowless delivery.
; @returns {Map} { shown: Array, logs: Array, created: Integer, had_gui, has_gui }
_TestHC_OpenWithoutWebView(Effects) {
	global _HC_Gui, _HC_Opening, _LOGGER_TEST_SINK, _HC_WindowlessEffects
	HadGui := IsSet(_HC_Gui)
	Shown := [], Logs := [], Before := Map()
	for Hwnd in _TestHC_OwnWindows()
		Before[Hwnd] := true
	PreviousSink := _LOGGER_TEST_SINK
	PreviousEffects := _HC_WindowlessEffects
	try {
		_HC_WindowlessEffects := Effects
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
		_LoggerFlushRepeats(true)
		LoggerSetTestSink((Line) => Logs.Push(Line))
		HealthCheck_ShowWindow()
		_LoggerFlushRepeats(true)
	} finally {
		LoggerSetTestSink(PreviousSink)
		TestMsgBoxResponder("")
		_HC_WindowlessEffects := PreviousEffects
	}
	AssertFalse(_HC_Opening, "the windowless opening must release its in-progress flag")
	Created := 0
	for Hwnd in _TestHC_OwnWindows()
		if !Before.Has(Hwnd)
			Created += 1
	AssertEqual(0, Created, "no native diagnostics window may be built")
	AssertEqual(HadGui, IsSet(_HC_Gui), "no diagnostics host is published without WebView2")
	return Map("shown", Shown, "logs", Logs)
}

; Counts the log lines of a level that contain a text.
_TestHC_CountLines(Logs, Level, Text) {
	Count := 0
	for Line in Logs
		if InStr(Line, "[" . Level . "]") && (Text == "" || InStr(Line, Text))
			Count += 1
	return Count
}

; Recording side effects of the windowless delivery.
_TestHC_WindowlessEffects(Calls, Options := 0) {
	Options := (Options is Map) ? Options : Map()
	Save(Dir, Name, Text) {
		if Options.Get("save_fails", false)
			throw Error("synthetic refusal")
		Calls.Push(Map("kind", "save", "dir", Dir, "name", Name, "text", Text))
		return Dir . "\" . Name
	}
	return Map(
		"save",   Save,
		"open",   (Path) => (Calls.Push(Map("kind", "open", "path", Path)), Options.Get("opens", true)),
		"notify", (Title, Body, Kind) => (Calls.Push(Map("kind", "notify", "title", Title, "body", Body)), true),
		"alert",  (Title, Text) => (Calls.Push(Map("kind", "alert", "title", Title, "body", Text)), ""))
}

_TestHC_WebViewOnly() {
	Calls := []
	Seen := _TestHC_OpenWithoutWebView(_TestHC_WindowlessEffects(Calls))
	AssertEqual(0, Seen["shown"].Length, "a delivered report needs no refusal box")
	AssertEqual(3, Calls.Length, "the report is saved, opened, then named to the user")
	for Index, Kind in ["save", "open", "notify"]
		AssertEqual(Kind, Calls[Index]["kind"], "delivery order")
	Saved := Calls[1]
	AssertTrue(InStr(Saved["dir"], "\diagnostics"), "the file lands in the logs' diagnostics folder: " . Saved["dir"])
	AssertEqual(".html", SubStr(Saved["name"], -5), "the report is an HTML file: " . Saved["name"])
	AssertEqual(1, InStr(Saved["text"], "<!doctype html>"), "the file is a complete page")
	AssertFalse(InStr(Saved["text"], "<script"), "the page runs no script")
	AssertContains(Saved["text"], "# Ergoptia diagnostics", "the page holds the approved report")
	AssertContains(Saved["text"], _HCReport_EscapeHtml(t("webview.required")), "the page says how to get the window back")
	Path := Saved["dir"] . "\" . Saved["name"]
	AssertEqual(Path, Calls[2]["path"], "the browser opens the saved file")
	AssertEqual(StrReplace(t("healthcheck.file_fallback.notice"), "{1}", Path), Calls[3]["body"],
		"the user is told where the report is")
	AssertEqual(1, _TestHC_CountLines(Seen["logs"], "WARNING", "The diagnostics window cannot open"),
		"the missing window is logged once")
	AssertEqual(1, _TestHC_CountLines(Seen["logs"], "SUCCESS", "Diagnostics report written to " . Path),
		"the delivery's success names the file")
	AssertEqual(0, _TestHC_CountLines(Seen["logs"], "ERROR", ""), "a delivered report is no error")
}
Test("HealthCheck: an absent WebView2 delivers the report as an HTML file in the browser (healthcheck-webview-only)",
	_TestHC_WebViewOnly)

_TestHC_WebViewOnlyBrowserRefused() {
	Calls := []
	Seen := _TestHC_OpenWithoutWebView(_TestHC_WindowlessEffects(Calls, Map("opens", false)))
	AssertEqual(3, Calls.Length, "the report is saved, the browser tried, then the file named")
	AssertEqual("alert", Calls[3]["kind"], "a browser that did not start leaves a box naming the file")
	AssertEqual(StrReplace(t("healthcheck.file_fallback.unopened"), "{1}", Calls[2]["path"]), Calls[3]["body"])
	AssertEqual(1, _TestHC_CountLines(Seen["logs"], "WARNING", "The browser did not open the diagnostics report"))
}
Test("HealthCheck: a browser that does not start leaves the report's path on screen (healthcheck-webview-only)",
	_TestHC_WebViewOnlyBrowserRefused)

_TestHC_WebViewOnlyUnwritable() {
	Calls := []
	Seen := _TestHC_OpenWithoutWebView(_TestHC_WindowlessEffects(Calls, Map("save_fails", true)))
	AssertEqual(0, Calls.Length, "nothing is opened or announced without a file")
	AssertEqual(1, Seen["shown"].Length, "the user is told exactly once")
	AssertEqual(t("webview.required"), Seen["shown"][1], "the message is the shared WebView2-required text")
	AssertEqual(1, _TestHC_CountLines(Seen["logs"], "ERROR", "The diagnostics report could not be written to a file"),
		"the failed delivery is logged at ERROR")
	AssertEqual(1, _TestHC_CountLines(Seen["logs"], "ERROR", "The diagnostics window cannot open: WebView2 is required"),
		"the refusal is logged once at ERROR")
}
Test("HealthCheck: a report that cannot be written ends in the shared refusal (healthcheck-webview-only)",
	_TestHC_WebViewOnlyUnwritable)

/** Replay the actual poll with a deterministic tick and a recording request. */
_TestHC_ProbeRollover(Started, Elapsed, Completed := false, Cancellation := "", AbortAllowed := true) {
	Now := Started + Elapsed
	Published := [], Arms := [], Aborts := [], Waits := [], Interpretations := []
	Request := { Status: 200, ResponseText: "literal-success", WaitForResponse: Wait, Abort: Abort }
	ProbeRun := { Epoch: 73, Cancelled: Cancellation == "before", Requests: [Request], Publish: Publish }
	Wait(This, Milliseconds) {
		AssertEqual(0, Milliseconds, "the actual poll never waits for network work")
		Waits.Push(Milliseconds)
		return Completed
	}
	Abort(This) {
		Aborts.Push(true)
		if Cancellation == "abort"
			ProbeRun.Cancelled := true
		return AbortAllowed
	}
	Publish(Epoch, Id, Result, Sections) {
		AssertEqual(73, Epoch, "publication retains the admitted window epoch")
		AssertEqual("clock-regression", Id)
		AssertTrue(Sections is Map)
		Published.Push(Result)
	}
	Interpret(Status, Body) {
		AssertEqual(200, Status)
		AssertEqual("literal-success", Body)
		Interpretations.Push(true)
		return Map("result", Map("state", "ok"))
	}
	Arm(ActualRun, Id, ActualRequest, ActualInterpret, ActualStarted, Timeout) {
		AssertTrue(ActualRun == ProbeRun && ActualRequest == Request, "rearming keeps exact owner identities")
		AssertTrue(ActualInterpret == Interpret)
		AssertEqual(Started, ActualStarted)
		AssertEqual(2000, Timeout)
		Arms.Push(Id)
	}
	_HC_ProbeStarted("clock-regression", "isolated deterministic polling")
	_HC_ProbePoll(ProbeRun, "clock-regression", Request, Interpret, Started, 2000, Now, Arm)
	InitiallyCancelled := Cancellation == "before"
	Overdue := !Completed && Elapsed > 3000
	Terminal := !InitiallyCancelled && (Completed || Overdue) && !(Overdue && Cancellation == "abort")
	AssertEqual(InitiallyCancelled ? 0 : 1, Waits.Length, "a retired run never queries the transport")
	AssertEqual(!InitiallyCancelled && Completed ? 1 : 0, Interpretations.Length,
		"a pending timeout cannot become an interpreted success")
	AssertEqual(Terminal ? 1 : 0, Published.Length, "only terminal current results publish once")
	AssertEqual(!InitiallyCancelled && Overdue ? 1 : 0, Aborts.Length)
	AssertEqual(!InitiallyCancelled && !Completed && !Overdue ? 1 : 0, Arms.Length,
		"the exact budget remains pending under the existing strict greater-than rule")
	AssertTrue(ProbeRun.Requests.Length == 1 && ProbeRun.Requests[1] == Request,
		"transport cleanup authority remains attached even when Abort refuses")
	if Terminal {
		AssertEqual(Completed ? "ok" : "timeout", Published[1]["state"],
			"pending expiry stays timeout even when transport cleanup refuses")
		AssertEqual(Elapsed, Published[1]["ms"], "published duration retains the full native monotonic difference")
	} else if !InitiallyCancelled && !Overdue {
		ProbeRun.Cancelled := true
		_HC_ProbePoll(ProbeRun, "clock-regression", Request, Interpret, Started, 2000, Now, Arm)
		AssertEqual(0, Published.Length, "later cancellation cannot publish the pending result")
		AssertEqual(1, Waits.Length, "the cancelled replay cannot touch its transport")
		AssertEqual(1, Arms.Length, "the cancelled replay cannot schedule more work")
	}
}

/** Every finish caller retains full native duration without changing its result. */
_TestHC_ProbeFinishRollover(Started, Elapsed := 80) {
	Published := []
	Sections := Map("system", Map("fixture", "unchanged"))
	Result := Map("state", "error", "detail", "literal-error")
	ProbeRun := { Epoch: 93, Cancelled: false, Publish: Publish }
	Publish(Epoch, Id, ActualResult, ActualSections) {
		AssertEqual(93, Epoch)
		AssertEqual("clock-finish", Id)
		AssertTrue(ActualResult == Result && ActualSections == Sections, "finish retains actual result and section objects")
		Published.Push(ActualResult)
	}
	_HC_ProbeStarted("clock-finish", "isolated finish duration")
	_HC_ProbeFinish(ProbeRun, "clock-finish", Started, Result, Sections, Started + Elapsed)
	AssertEqual(1, Published.Length)
	AssertEqual(Elapsed, Result["ms"], "the shared finish owner retains full native elapsed time")
	AssertEqual("error", Result["state"], "an elapsed-time fix cannot convert failure into success")
	AssertEqual("literal-error", Result["detail"])
}

for _HCClockOrigin in [100, 0xFFFFFFF0] {
	_HCClockLabel := _HCClockOrigin == 100 ? "ordinary" : "DWORD-boundary"
	for _HCClockElapsed in [2999, 3000, 3001]
		Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " budget " . _HCClockElapsed,
			_TestHC_ProbeRollover.Bind(_HCClockOrigin, _HCClockElapsed))
	Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " observed completion wins",
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 4000, true))
	Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " cancelled run drops completion",
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 4000, true, "before"))
	Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " abort refusal remains timeout",
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 4000, false, "", false))
	Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " cancellation during abort drops result",
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 4000, false, "abort"))
	Test("HealthCheck probe-clock-native64: " . _HCClockLabel . " shared finish retains failure",
		_TestHC_ProbeFinishRollover.Bind(_HCClockOrigin))
}

for _HCClockOrigin in [100, 0x100000064] {
	for _HCClockElapsed in [0x100000BB7, 0x100000BB8, 0x100000BB9]
		Test("HealthCheck probe-clock-native64: long budget origin=" . _HCClockOrigin . " elapsed=" . _HCClockElapsed,
			_TestHC_ProbeRollover.Bind(_HCClockOrigin, _HCClockElapsed))
	Test("HealthCheck probe-clock-native64: long observed completion origin=" . _HCClockOrigin,
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 0x100000FA0, true))
	Test("HealthCheck probe-clock-native64: long cancelled origin=" . _HCClockOrigin,
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 0x100000FA0, true, "before"))
	Test("HealthCheck probe-clock-native64: long abort refusal origin=" . _HCClockOrigin,
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 0x100000FA0, false, "", false))
	Test("HealthCheck probe-clock-native64: long cancellation during abort origin=" . _HCClockOrigin,
		_TestHC_ProbeRollover.Bind(_HCClockOrigin, 0x100000FA0, false, "abort"))
	Test("HealthCheck probe-clock-native64: long shared finish origin=" . _HCClockOrigin,
		_TestHC_ProbeFinishRollover.Bind(_HCClockOrigin, 0x100000050))
}


/** Exercises the actual cancel/refresh/export owner without a live WebView or probe run. */
_TestHC_CancelRefreshExportHistory(Refresh := true) {
	global _HC_Session, _HC_ResetDone, _HC_ProbeRun, _HC_WindowEpoch, _HC_WebView
	if _HC_ProbeRun
		throw Error("A foreign diagnostic probe run is active.")
	SavedSession := _HC_Session, SavedReset := _HC_ResetDone, SavedProbeRun := _HC_ProbeRun
	SavedEpoch := _HC_WindowEpoch, HadView := IsSet(_HC_WebView), SavedView := HadView ? _HC_WebView : 0
	try {
		_HC_ResetDone := false, _HC_WindowEpoch := 71
		_HC_WebView := unset
		; This Windows-host fixture supplies the identity required by typed sharing.
		_HC_Session := Map("snapshot", Map("driver", "windows", "probes", Map(
			"github_api", Map("state", "timeout", "cleanup", "unknown", "ms", 23),
			"ai_health", Map("state", "pending"))), "extensive", false, "detailed", false)
		Config := HealthCheck_Config()
		AssertEqual("windows", _HC_Session["snapshot"]["driver"], "the native Windows fixture has its host identity before cancel/export")
		AssertEqual("windows", HealthCheck_ShareSnapshot(_HC_Session["snapshot"], Config["schema"])["driver"],
			"the genuine sharing owner admits the fixture's known host identity")
		AssertThrows(() => HealthCheck_ShareSnapshot(Map("probes", Map()), Config["schema"]),
			"the genuine sharing owner still refuses a missing host identity")
		AssertThrows(() => HealthCheck_ShareSnapshot(Map("driver", "unknown", "probes", Map()), Config["schema"]),
			"the genuine sharing owner still refuses an invalid host identity")
		_HC_PerformPageAction(71, Map("action", "cancel"), Config)
		if Refresh {
			_HC_PerformPageAction(71, Map("action", "refresh", "detailed", false, "extensive", false), Config)
			AssertTrue(_HC_Session["snapshot"].Has("retired_probes"), "refresh must retain unconfirmed prior cleanup")
			AssertEqual(1, _HC_Session["snapshot"]["retired_probes"].Length)
			_HC_PerformPageAction(71, Map("action", "refresh", "detailed", false, "extensive", false), Config)
			AssertEqual(1, _HC_Session["snapshot"]["retired_probes"].Length, "idle refresh must not duplicate the cohort")
		}
		_HC_PerformPageAction(71, Map("action", "export_snapshot", "export_sequence", 3), Config)
		Encoded := JsonParse(_HC_ValueToJson(_HC_Session["snapshot"]))
		Rows := Refresh ? Encoded["retired_probes"][1]["probes"] : Encoded["probes"]
		AssertEqual("timeout", Rows["github_api"]["state"], "cleanup metadata must not change a terminal business result")
		AssertEqual("unknown", Rows["github_api"]["cleanup"], "export must not invent a cleanup ACK")
		AssertEqual(23, Rows["github_api"]["ms"])
		AssertEqual("cancelled", Rows["ai_health"]["state"])
		AssertEqual("pending", Rows["ai_health"]["cleanup"])
		if Refresh
			AssertFalse(Encoded["retired_probes"][1]["probes"].Has("configuration"),
				"a local probe owns nothing to clean up")
	} finally {
		; A quick refresh starts the local configuration probe: its run is the
		; fixture's to stop
		HealthCheck_CancelProbes()
		_HC_Session := SavedSession
		_HC_ResetDone := SavedReset
		_HC_WindowEpoch := SavedEpoch
		_HC_WebView := HadView ? SavedView : unset
		AssertEqual(SavedProbeRun, _HC_ProbeRun, "the fixture retains the exact idle probe owner after session/reset restoration")
	}
}
Test("HealthCheck cleanup-history: cancel then refresh then export preserves unknown cleanup", _TestHC_CancelRefreshExportHistory)
Test("HealthCheck cleanup-history: immediate cancel export retains existing truthful metadata", _TestHC_CancelRefreshExportHistory.Bind(false))

#Include test_session_owner.ahk
#Include test_pac_response.ahk
#Include test_pac_encoding.ahk
#Include test_pac_boundaries.ahk

#Include test_pac_native_decode.ahk

#Include test_native64_uptime.ahk

#Include test_collection_lifetime.ahk
