; tests/unit/updater/windows/test_update_check_answers.ahk

; ==============================================================================
; MODULE: Update Check Answer Tests
; DESCRIPTION:
; What the update-check window is told by a check that ended: the message its
; page receives for each answer, the words of each failure, and when a failure
; also opens the failure window.
;
; FEATURES & RATIONALE:
; 1. The page's messages are read back whole: a field the page does not get, or
;    gets although it must not, is a sentence the user reads wrong.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UUA_Test(Name, Body) {
	Test("update-check answer: " . Name, (*) => _UUC_Scope(Body))
}

; The report of one network failure, as the check hands it over.
_UUA_Report(Cause) {
	Receipts := Map(
		"proxy", _MNW_ProxyReceipt(),
		"unreachable", Map("stage", "connect", "failure_provenance", "verified", "network_status", "unreachable"),
		"offline", Map("stage", "connect", "failure_provenance", "verified", "network_status", "disconnected"),
		"timeout", Map("stage", "connect", "failure_provenance", "verified", "network_status", "timed_out"),
		"certificate", Map("backend", "curl", "stage", "tls", "failure_provenance", "verified",
			"tls_verification", "enforced", "curl_exit", 60),
		"unknown", _MNW_UnknownReceipt())
	Report := ManagedNetworkFailureWindows_Classify(Receipts[Cause], _UFS_Yes)
	AssertEqual(Cause, Report["cause"])
	return Report
}

; What the page receives for one answer to a new check.
_UUA_Received(Browser, Fields*) {
	Request := _UUC_Open(Browser)
	AssertTrue(UpdateCheck_ShowResult(Request, Map(Fields*)))
	return _UUC_Received(Browser.Page)
}

; The fields of a message, in alphabetical order.
_UUA_Fields(Message) {
	Names := ""
	for Name in Message
		Names .= (A_Index == 1 ? "" : " ") . Name
	return Names
}





; ================================
; ================================
; ======= 2/ Page Messages =======
; ================================
; ================================

_UUA_PlainAnswers(State, Browser) {
	Common := "channel current latest others state type"
	for Phase in ["up_to_date", "no_release"] {
		Message := _UUA_Received(Browser, "state", Phase)
		AssertEqual(Common, _UUA_Fields(Message), Phase)
		AssertEqual("state", Message["type"])
		AssertEqual(Phase, Message["state"])
		AssertEqual("dev", Message["channel"])
		AssertTrue(Message["current"] == "" && Message["latest"] == "" && Message["others"].Length == 0,
			Phase . ": what the check did not find is empty")
	}
	Message := _UUA_Received(Browser, "state", "up_to_date", "current", "1.0.0", "latest", "0.9.0",
		"others", [Map("channel", "main", "tag", "v1.5.0"), Map("channel", "beta", "tag", 'v"2')],
		"withheld", Map("tag", "v3.0.0", "name", "Windows", "minimum", "10.0.26100"), "check_only", true)
	AssertEqual(Common . " withheld", _UUA_Fields(Message), "a check-only list says nothing of an installed version")
	AssertTrue(Message["current"] == "1.0.0" && Message["latest"] == "0.9.0")
	AssertEqual(2, Message["others"].Length)
	AssertTrue(Message["others"][1]["channel"] == "main" && Message["others"][1]["tag"] == "v1.5.0")
	AssertTrue(Message["others"][2]["channel"] == "beta" && Message["others"][2]["tag"] == 'v"2')
	AssertEqual("minimum name tag", _UUA_Fields(Message["withheld"]))
	AssertTrue(Message["withheld"]["tag"] == "v3.0.0" && Message["withheld"]["name"] == "Windows"
		&& Message["withheld"]["minimum"] == "10.0.26100")
}
_UUA_Test("the page learns the versions and the other channels", _UUA_PlainAnswers)

_UUA_Offer(State, Browser) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO, _UC_Release
	Request := _UUC_Open(Browser)
	AssertEqual(0, _UC_Release)
	Release := _UUC_Release()
	Release.Body := "a </script> b"
	Request.OtherChannels := [Map("channel", "main", "tag", "v1.5.0")]
	Request.Withheld := Map("tag", "v3.0.0", "name", "Windows", "minimum", "10.0.26100")
	Log := UpdaterLog_Of(() => AssertTrue(UpdateCheck_ShowAvailable(Release, Request)))
	AssertContains(Log, "[INFO] [UpdateCheck] Update check window: available (channel dev).")
	Script := Browser.Page.Scripts[Browser.Page.Scripts.Length]
	AssertEqual(0, InStr(Script, "</script>"), "release text never ends the page's script")
	Message := _UUC_Received(Browser.Page)
	AssertEqual("channel current latest notes others state type withheld", _UUA_Fields(Message))
	AssertEqual("available", Message["state"])
	AssertEqual(Updater_CurrentVersion(), Message["current"])
	AssertEqual("v2.0.0-dev.1", Message["latest"])
	AssertEqual("v1.5.0", Message["others"][1]["tag"])
	AssertEqual("v3.0.0", Message["withheld"]["tag"])
	AssertTrue(Message["notes"]["body"] == Release.Body && Message["notes"]["owner"] == UPDATER_GH_OWNER
		&& Message["notes"]["repo"] == UPDATER_GH_REPO)
	AssertTrue(_UC_Release == Release)
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "available", "release", Release, "check_only", true)))
	AssertTrue(_UUC_Received(Browser.Page)["check_only"], "a release that cannot be installed here says so")
	AssertTrue(UpdateCheck_Begin(_UUC_Request(), "1.0.0"))
	AssertEqual(0, _UC_Release, "a new check offers nothing")
	AssertEqual("channel current latest others state type", _UUA_Fields(_UUC_Received(Browser.Page)))
}
_UUA_Test("an offered release comes with its notes", _UUA_Offer)

_UUA_FailureFields(State, Browser) {
	global _UpdaterCheckState
	Failure := ["state", "error", "reason", "no_connection", "detail", "GitHub could not be reached"]
	Message := _UUA_Received(Browser, Failure*)
	AssertEqual("channel current latest log_path others reason_key stale state type", _UUA_Fields(Message))
	AssertEqual("updater.no_connection", Message["reason_key"])
	AssertEqual(LoggerTodayLogPath(), Message["log_path"])
	AssertEqual(false, Message["stale"], "an app that never checked is not blocked yet")
	Now := _Updater_EpochNow()
	_UpdaterCheckState := Map("seed", "ab12", "last_check_at", Now, "last_success_at", Now - 9 * 86400, "failures", 12)
	Message := _UUA_Received(Browser, Failure*)
	AssertEqual(Now - 9 * 86400, Message["last_success_at"])
	AssertEqual("error", Message["state"])
	Message := _UUA_Received(Browser, Failure*)
	UpdaterDoubles_With([[Updater_CheckHealth, () => {Stale: true, LastSuccessAt: ""}]],
		() => _UUA_HealthCase(Browser, Failure, "channel current latest log_path others reason_key stale state type", 1))
	UpdaterDoubles_With([[Updater_CheckHealth, () => ""]],
		() => _UUA_HealthCase(Browser, Failure, "channel current latest log_path others reason_key state type", 0))
	Message := _UUA_Received(Browser, "state", "error", "reason", "no_connection", "server_unavailable", true)
	AssertEqual("unavailable", Message["state"])
	AssertEqual("channel current last_success_at latest others reason_key stale state type", _UUA_Fields(Message),
		"a service that is down offers no log of the app")
	AssertEqual("update_check.unavailable", Message["reason_key"])
	Message := _UUA_Received(Browser, "state", "error", "reason", "no_connection", "network_report", _UUA_Report("offline"))
	AssertEqual("offline", Message["state"])
	AssertEqual("channel current last_success_at latest others reason_key stale state type", _UUA_Fields(Message))
	AssertEqual("update_check.offline", Message["reason_key"])
}
_UUA_HealthCase(Browser, Failure, Fields, Stale) {
	Message := _UUA_Received(Browser, Failure*)
	AssertEqual(Fields, _UUA_Fields(Message))
	AssertEqual(Stale, Message.Get("stale", 0))
}
_UUA_Test("a failure names its reason, its log and the last success", _UUA_FailureFields)

_UUA_ReportedDetail(State, Browser) {
	global _UC_State
	Request := _UUC_Open(Browser)
	AssertTrue(_UUP_Error(Request))
	AssertEqual("GitHub could not be reached", _UC_State["detail"])
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "error", "reason", "parse_failed")))
	AssertEqual("", _UC_State["detail"])
	AssertTrue(_UUP_Error(Request, _UUA_Report("certificate")))
	AssertEqual("network.failure.certificate", _UC_State["reason_key"])
	AssertEqual("", _UC_State["detail"], "a proven cause replaces the general sentence")
}
_UUA_Test("the detail of a failure is the check's own", _UUA_ReportedDetail)

_UUA_WrongAnswers(State, Browser) {
	Request := _UUC_Open(Browser)
	Scripts := Browser.Page.Scripts.Length
	for Phase, Text in Map("installing", "Unknown update-check answer: installing", "checking", "Unknown update-check answer: checking",
		"offline", "An update-check failure names its reason, not its phase: offline",
		"unavailable", "An update-check failure names its reason, not its phase: unavailable")
		AssertEqual(Text, _UUA_Thrown(Request, Map("state", Phase)))
	AssertEqual("Unknown update-check answer: ", _UUA_Thrown(Request, Map()))
	AssertEqual("Unknown update-check failure reason: boom", _UUA_Thrown(Request, Map("state", "error", "reason", "boom")))
	AssertEqual("Unknown update-check failure reason: ", _UUA_Thrown(Request, Map("state", "error")))
	AssertEqual(Scripts, Browser.Page.Scripts.Length)
	Log := UpdaterLog_Of(() => AssertEqual(false, UpdateCheck_ShowResult(_UUC_Request(), Map("state", "up_to_date"))))
	AssertEqual("[DEBUG] [UpdateCheck] Discarded the answer of a superseded update check.`n", Log)
}
_UUA_Thrown(Request, Answer) => _UFS_Thrown(() => UpdateCheck_ShowResult(Request, Answer))
_UUA_Test("an answer nobody defined is refused", _UUA_WrongAnswers)

_UUA_InterruptedAnswer(State, Browser) {
	global _UC_State
	Request := _UUC_Open(Browser)
	Next := _UUC_Request()
	UpdaterDoubles_With([[LoggerTodayLogPath, () => (UpdateCheck_Begin(Next, "1.0.0"), "C:\log")]],
		() => AssertEqual(false, _UUP_Error(Request), "a check replaced while its answer is written shows nothing"))
	AssertEqual("checking", _UC_State["state"])
	AssertEqual("checking", _UUC_Received(Browser.Page)["state"])
}
_UUA_Test("a new check wins over an answer being written", _UUA_InterruptedAnswer)





; ================================
; ================================
; ======= 3/ Failure Words =======
; ================================
; ================================

_UUA_Classified(State, Browser) {
	Expected := [
		["parse_failed", true, true, "offline", "updater.parse_failed", "error"],
		["unexpected", true, true, "offline", "update_check.error_unexpected", "error"],
		["no_connection", true, true, "offline", "update_check.error_rate_limited", "unavailable"],
		["no_connection", false, true, "offline", "update_check.unavailable", "unavailable"],
		["no_connection", false, false, "offline", "update_check.offline", "offline"],
		["no_connection", false, false, "unreachable", "update_check.offline", "offline"],
		["no_connection", false, false, "proxy", "network.failure.proxy", "offline"],
		["no_connection", false, false, "timeout", "update_check.unavailable", "unavailable"],
		["no_connection", false, false, "certificate", "network.failure.certificate", "error"],
		["no_connection", false, false, "unknown", "updater.no_connection", "error"]]
	for Row in Expected {
		Label := Row[1] . " " . Row[2] . Row[3] . " " . Row[4]
		Failure := UpdateCheck_ClassifyFailure(Row[1], Row[2], Row[3], _UUA_Report(Row[4]))
		AssertEqual(Row[5], Failure["key"], Label)
		AssertEqual(Row[6], Failure["state"], Label)
		AssertEqual(Row[5], UpdateCheck_FailureKey(Row[1], Row[2], _UUA_Report(Row[4]), Row[3]), Label)
	}
	AssertEqual("updater.no_connection", UpdateCheck_FailureKey("no_connection"), "without evidence the general sentence stays")
	AssertEqual("error", UpdateCheck_ClassifyFailure("no_connection")["state"])
	Report := _UUA_Report("offline")
	Report["message_key"] := "network.failure.proxy"
	AssertEqual("updater.no_connection", UpdateCheck_FailureKey("no_connection", false, Report), "a report in the wrong words proves nothing")
	for Key, Words in Map("rate_limited", "update_check.error_rate_limited", "server_unavailable", "update_check.unavailable")
		AssertEqual(Words, _UUA_Received(Browser, "state", "error", "reason", "no_connection", Key, true)["reason_key"])
}
_UUA_Test("each failure has its own words", _UUA_Classified)





; =================================
; =================================
; ======= 4/ Failure Window =======
; =================================
; =================================

_UUA_FailureWindow(State, Browser) {
	Request := _UUC_Open(Browser)
	Page := Browser.Page
	AssertTrue(_UUP_Error(Request, _UUA_Report("proxy")))
	AssertEqual(0, ManagedDownloadFailureWindow.Current, "a missing network stays in the check's window")
	AssertTrue(_UUP_Error(Request, _UUA_Report("certificate")))
	Host := ManagedDownloadFailureWindow.Current
	AssertEqual("certificate", Host.Failure.Report["cause"], "a fault to act on opens the failure window")
	AssertEqual(WindowTitle(t("update_check.window_title")), Host.Gui.Title)
	AssertTrue(_UUP_Error(Request))
	_UUA_AssertNoFailure(Host, "the next answer takes it away")
	AssertTrue(_UUP_Error(Request, _UUA_Report("certificate")))
	Host := ManagedDownloadFailureWindow.Current
	AssertTrue(UpdateCheck_Begin(_UUC_Request(), "1.0.0"))
	_UUA_AssertNoFailure(Host, "so does a new check")
	AssertEqual("checking", _UUC_Received(Page)["state"])
	Request := _UUC_Open(Browser)
	AssertTrue(_UUP_Error(Request, _UUA_Report("certificate")))
	Host := ManagedDownloadFailureWindow.Current
	_UpdateCheck_CloseWindow()
	_UUA_AssertNoFailure(Host, "and closing the check's window")
}
_UUA_AssertNoFailure(Host, Label) {
	AssertEqual(0, ManagedDownloadFailureWindow.Current, Label)
	AssertEqual(0, Host.Gui, Label)
	AssertEqual(0, _UTF_Owner("updater_check"), Label)
}
_UUA_Test("a fault the user can act on opens the failure window", _UUA_FailureWindow)

_UUA_RetryAnswered(Browser, Again) {
	global _UC_State
	Checks := []
	Check() {
		Checks.Push(1)
		if Again
			UpdateCheck_Begin(_UUC_Request(), "1.0.0")
	}
	Request := _UUC_Open(Browser)
	AssertTrue(_UUP_Error(Request, _UUA_Report("certificate")))
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	UpdaterDoubles_With([[Updater_OneClickUpdate, Check]],
		() => Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry")))
	AssertEqual(1, Checks.Length, "its retry button checks again")
	AssertEqual(0, ManagedDownloadFailureWindow.Current)
	AssertEqual(Again ? "checking" : "error", _UC_State["state"])
	UpdaterDoubles_With([[Updater_OneClickUpdate, Check]], () => AssertEqual(Again, _UpdateCheck_RetryManaged()))
	_UpdateCheck_CloseWindow()
}
_UUA_Retry(State, Browser) {
	global _UC_State, _UpdaterChannelEpoch
	for Again in [true, false]
		_UUA_RetryAnswered(Browser, Again)
	UpdaterDoubles_With([[Updater_OneClickUpdate, () => _UC_RequestId := 5]],
		() => AssertEqual(false, _UpdateCheck_RetryManaged(), "a check without a window did not start"))
	_UUC_ClearState()
	Request := _UUC_Open(Browser)
	AssertTrue(_UUP_Error(Request))
	AssertTrue(_UpdateCheck_ManagedCurrent(Request, _UC_State))
	AssertEqual(false, _UpdateCheck_ManagedCurrent(Request, _UC_State.Clone()))
	_UpdaterChannelEpoch += 1
	AssertEqual(false, _UpdateCheck_ManagedCurrent(Request, _UC_State), "a channel change ends the check's failure")
}
_UUA_Test("the failure window checks again", _UUA_Retry)
