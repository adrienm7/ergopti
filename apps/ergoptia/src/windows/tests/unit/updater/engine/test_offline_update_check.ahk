; tests/unit/updater/engine/test_offline_update_check.ahk

; ==============================================================================
; MODULE: Offline Update Check (Windows)
; DESCRIPTION:
; Maintainer report 2026-12-18: with the Internet cut, « Check for updates »
; showed an error with a Report button, a WARNING in the errors file and the
; managed failure window, although nothing in the app had failed. A failed check
; is now one of three answers: offline (a calm notice), unavailable (HTTP 5xx,
; rate limit, timeout: try later) or error (the existing path). These cases
; drive the real completion (_Updater_OneClickUpdateCallback) with the receipts
; the native WinHTTP transport writes (vendor/ergopti_winhttp_transport.ps1).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

; Runs a manual check's completion with the window, the log and the genuine
; canonical managed-network contract captured.
_TOUC_Case(Scenario) {
	global _UC_PresentFn, _UC_RequestId, _UC_State, _UC_Release, UPDATER_LATEST_RELEASE, _UpdaterCheckInProgress
	global UPDATER_REQUEST_ORIGIN_MANUAL
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := _UpdaterTest_SaveRequestState()
	SavedNetwork := {Contract: _ManagedNetworkWindowsContract, Ports: _ManagedNetworkWindowsPorts,
		Initializing: _ManagedNetworkWindowsInitializing}
	SavedPresent := _UC_PresentFn
	SavedLatest := IsSet(UPDATER_LATEST_RELEASE) ? UPDATER_LATEST_RELEASE : ""
	SavedProgress := IsSet(_UpdaterCheckInProgress) ? _UpdaterCheckInProgress : false
	Shown := []
	Lines := []
	_UC_PresentFn := (State) => (Shown.Push(State), true)
	_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0, _ManagedNetworkWindowsInitializing := false
	try {
		AssertTrue(ManagedNetworkFailureWindows_Init(), "the canonical managed-network policy loads")
		_UpdaterTest_ResetRequestState()
		UPDATER_LATEST_RELEASE := ""
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "main")
		UpdateCheck_Begin(Request, "1.0.0")
		LoggerSetTestSink((Line) => Lines.Push(Line))
		; The tray menu is not redrawn: its log lines would reach the next case's.
		UpdaterDoubles_With([[_Updater_ScheduleMenuRebuildForRequest, (*) => true]],
			() => Scenario.Call(Request, Shown, Lines))
	} finally {
		LoggerClearTestSink()
		_UC_PresentFn := SavedPresent
		_UC_RequestId := 0, _UC_State := 0, _UC_Release := 0
		UPDATER_LATEST_RELEASE := SavedLatest
		_UpdaterCheckInProgress := SavedProgress
		_UpdaterTest_RestoreRequestState(Saved)
		_ManagedNetworkWindowsContract := SavedNetwork.Contract
		_ManagedNetworkWindowsPorts := SavedNetwork.Ports
		_ManagedNetworkWindowsInitializing := SavedNetwork.Initializing
	}
}

; The safe report FromTransport hands the check for one native WinHTTP failure
; of a direct route (ConvertTo-FailureReceipt).
_TOUC_WinHttpReport(NativeError, Stage := "connect") {
	Receipt := Map("backend", "winhttp", "stage", Stage, "failure_provenance", "verified",
		"tls_verification", "enforced", "proxy_mode", "direct", "http_response_source", "unavailable",
		"native_errno_domain", "win32", "native_errno", NativeError)
	Report := ManagedNetworkFailureWindows_Contract().Classify(Receipt, Map())
	Safe := JsonParse(ManagedNetworkFailureWindows_ReportJson(Report))
	Safe["kind"] := Report["kind"]
	return Safe
}

; Whether a captured log line went to the errors file (WARNING and above).
_TOUC_ErrorsFileLines(Lines) {
	Found := []
	for Line in Lines
		if InStr(Line, "[WARNING]") || InStr(Line, "[ERROR]") || InStr(Line, "[CRITICAL]")
			Found.Push(Line)
	return Found
}

; An offline answer: the calm notice, no Report, no log, no managed failure
; window and nothing in the errors file.
_TOUC_AssertOffline(Request, Shown, Lines, Label) {
	Answer := Shown[Shown.Length]
	AssertEqual("offline", Answer["state"], Label . ": the window says offline")
	AssertEqual("update_check.offline", Answer["reason_key"], Label . ": the calm notice")
	Page := JsonParse(_UpdateCheck_StateJson(Answer))
	AssertEqual("offline", Page["state"], Label . ": the page phase")
	AssertFalse(Page.Has("log_path"), Label . ": no log for the page to offer")
	AssertFalse(ManagedNetworkTerminalFailure.Owners.Has("updater_check"),
		Label . ": no managed failure window for an offline PC")
	; The check itself wrote nothing to the errors file (read before the refused
	; Report below, whose own refusal is a WARNING by design)
	Errors := _TOUC_ErrorsFileLines(Lines)
	AssertEqual(0, Errors.Length, Label . ": nothing reaches the errors file"
		. (Errors.Length ? " (" . Errors[1] . ")" : ""))
	Logged := false
	for Line in Lines
		if InStr(Line, "[INFO]") && InStr(Line, "offline") && InStr(Line, "unreachable")
			Logged := true
	AssertTrue(Logged, Label . ": the technical cause is logged at INFO")
	Reports := []
	Outcome := UpdateCheck_Perform("report", "", Map("report", (*) => (Reports.Push(true), true)))
	AssertFalse(Outcome["ok"], Label . ": Report is refused offline")
	AssertEqual(0, Reports.Length, Label . ": no GitHub issue is offered")
}

_TOUC_DnsFailure(Request, Shown, Lines) {
	Request.NetworkFailureReport := _TOUC_WinHttpReport("12007")
	AssertEqual("unreachable", Request.NetworkFailureReport["cause"], "WinHTTP 12007 proves an unreachable host")
	_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
	_TOUC_AssertOffline(Request, Shown, Lines, "DNS failure")
}
Test("offline update check: a DNS failure is a calm notice, not an error (offline-update-check)",
	() => _TOUC_Case(_TOUC_DnsFailure))

_TOUC_Refused(Request, Shown, Lines) {
	Request.NetworkFailureReport := _TOUC_WinHttpReport("12029")
	_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
	_TOUC_AssertOffline(Request, Shown, Lines, "refused connection")
}
Test("offline update check: a refused connection is a calm notice, not an error (offline-update-check)",
	() => _TOUC_Case(_TOUC_Refused))

_TOUC_ServerError(Request, Shown, Lines) {
	_Updater_InterpretResponse(503, "", "", "main", "https://api.github.com/repos/o/r/releases", Request)
	AssertTrue(Request.HasOwnProp("ServerUnavailable") && Request.ServerUnavailable, "the 5xx is recorded on its check")
	_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
	Answer := Shown[Shown.Length]
	AssertEqual("unavailable", Answer["state"], "a 5xx is an unavailable service")
	AssertEqual("update_check.unavailable", Answer["reason_key"])
	AssertFalse(JsonParse(_UpdateCheck_StateJson(Answer)).Has("log_path"), "no log for an unavailable service")
	AssertFalse(ManagedNetworkTerminalFailure.Owners.Has("updater_check"), "no managed failure window")
}
Test("offline update check: an HTTP 5xx says the service is unavailable (offline-update-check)",
	() => _TOUC_Case(_TOUC_ServerError))

_TOUC_Timeout(Request, Shown, Lines) {
	Request.NetworkFailureReport := _TOUC_WinHttpReport("12002", "http")
	AssertEqual("timeout", Request.NetworkFailureReport["cause"], "WinHTTP 12002 after connect is a timeout")
	_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
	AssertEqual("unavailable", Shown[Shown.Length]["state"], "a timeout after connect is an unavailable service")
	AssertEqual("update_check.unavailable", Shown[Shown.Length]["reason_key"])
}
Test("offline update check: a timeout after connect says the service is unavailable (offline-update-check)",
	() => _TOUC_Case(_TOUC_Timeout))

_TOUC_RealError(Request, Shown, Lines) {
	; A list GitHub served whose latest release names no tag: the app's error
	_Updater_OneClickUpdateCallback('{"name":"no tag"}', "1.0.0", Request, 0, true)
	Answer := Shown[Shown.Length]
	AssertEqual("error", Answer["state"], "a parse failure stays the app's error")
	AssertEqual("updater.parse_failed", Answer["reason_key"])
	AssertTrue(JsonParse(_UpdateCheck_StateJson(Answer)).Has("log_path"), "the error offers today's log")
	Reports := []
	Outcome := UpdateCheck_Perform("report", "", Map("report", (*) => (Reports.Push(true), true)))
	AssertTrue(Outcome["ok"], "Report stays offered for the app's error")
	AssertEqual(1, Reports.Length)
}
Test("offline update check: a genuine parse failure keeps the error path (offline-update-check)",
	() => _TOUC_Case(_TOUC_RealError))

; An unproven failure (no receipt) is not claimed as offline: it stays an error.
_TOUC_Unproven(Request, Shown, Lines) {
	_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
	AssertEqual("error", Shown[Shown.Length]["state"], "no evidence proves nothing")
	AssertEqual("updater.no_connection", Shown[Shown.Length]["reason_key"])
}
Test("offline update check: a failure without evidence stays an error (offline-update-check)",
	() => _TOUC_Case(_TOUC_Unproven))

; The Versions window logged WARNING « Release sources exhausted » for an
; offline PC (maintainer report 2026-12-18): its log level now follows the
; failed source's canonical report, which only a missing network makes INFO.
_TOUC_VersionsWindow(Request, Shown, Lines) {
	AssertTrue(_CLW_NetworkOffline({NetworkReport: _TOUC_WinHttpReport("12007")}),
		"an unresolved host proves the PC offline")
	AssertTrue(!_CLW_NetworkOffline({NetworkReport: _TOUC_WinHttpReport("12002")}),
		"a timeout is an unavailable service, still a warning")
	AssertTrue(!_CLW_NetworkOffline({NetworkReport: 0}), "a failure without a report proves nothing")
	AssertTrue(!_CLW_NetworkOffline({}), "a source that kept no report proves nothing")
}
Test("offline update check: the Versions window logs an offline PC at INFO (offline-versions-window)",
	() => _TOUC_Case(_TOUC_VersionsWindow))

; Circut-inspired: a failed check says when one last succeeded, and after a
; week of failures what may block them, instead of only the failure.
_TOUC_Health(Request, Shown, Lines) {
	global _UpdaterCheckState, UPDATER_CHECK_INTERVAL
	SavedRecord := _UpdaterCheckState
	Now := _Updater_EpochNow()
	try {
		_UpdaterCheckState := Map("seed", "ab12", "last_check_at", Now,
			"last_success_at", Now - 9 * 86400 - UPDATER_CHECK_INTERVAL, "failures", 12)
		_Updater_OneClickUpdateCallback("", "1.0.0", Request, 0, true)
		Answer := Shown[Shown.Length]
		AssertEqual(true, Answer["stale"], "nine days of failures past the interval are flagged")
		AssertEqual(Now - 9 * 86400 - UPDATER_CHECK_INTERVAL, Answer["last_success_at"], "the last success is named")
		Sent := JsonParse(_UpdateCheck_StateJson(Answer))
		AssertTrue(Sent.Has("stale") && Sent["stale"], "the page receives the flag")
		AssertEqual(Answer["last_success_at"], Sent["last_success_at"], "the page receives the time")
	} finally _UpdaterCheckState := SavedRecord
}
Test("offline update check: a failed check names its last success and a week of failures (update-check-health)",
	() => _TOUC_Case(_TOUC_Health))
