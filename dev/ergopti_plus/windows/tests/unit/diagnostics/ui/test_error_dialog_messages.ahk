; tests/unit/diagnostics/ui/test_error_dialog_messages.ahk

; ==============================================================================
; MODULE: Error Window Message Tests (Windows)
; DESCRIPTION:
; What the page is sent when it is ready, what its messages may make the host
; do, and what the report of an error holds.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_EDLGM_Snapshot(Paths := unset) {
	if !IsSet(Paths)
		Paths := Map("errors_today", EnvGet("USERPROFILE") . "\logs\errors.log")
	return Map("driver", "windows", "schema_version", 2, "detailed", false, "generated_at", "2026-01-02T03:04:05Z",
		"sections", Map("versions", Map("ergopti_version", "9.8.7", "commit", "abcdef123456"),
			"system", Map("os", "Windows 11"), "issues", Map("warn_count", 4, "err_count", 5, "recent", ["earlier-marker"]),
			"paths", Paths),
		"probes", Map())
}

; A fake open window whose page records what it is sent.
_EDLGM_Session() {
	global _ED_Session, _ED_ResetDone, _ED_WindowEpoch, _ED_WebView
	Home := EnvGet("USERPROFILE")
	_ED_WebView := _EDX_Page(), _ED_ResetDone := false
	_ED_Session := Map("epoch", _ED_WindowEpoch, "config", HealthCheck_Config(), "snapshot", _EDLGM_Snapshot(),
		"report", Map("text", "local"), "open_id", "errors_today", "paths", Map("errors_today", "p"),
		"log_path", Home . "\logs\errors.log",
		"record", Map("kind", "error", "module", "Mod", "message", "cannot read " . Home . "\private\notes.txt"))
	return _ED_WebView
}

_EDLGM_Sent(Json) {
	return "if(window.receiveErrorDialog)window.receiveErrorDialog(" . Json . ")"
}

_EDLGM_Recorder(Performed, Outcome, Action, Paths, Config, Unused, Snapshot) {
	Performed.Push(Action)
	return Outcome
}

_EDLGM_Refuse(*) {
	throw Error("clipboard busy")
}

class _EDLGM_Args {
	__New(Value, Reads) {
		this.Value := Value, this.Reads := Reads
	}
	TryGetWebMessageAsString() {
		this.Reads.Push(1)
		if this.Value == ""
			throw Error("not a string message")
		return this.Value
	}
}





; ================================
; ================================
; ======= 2/ Page Messages =======
; ================================
; ================================

_EDLGM_InitBody() {
	global _ED_Folded, _ED_WindowEpoch
	Page := _EDLGM_Session()
	_ED_Folded := 2
	_ErrorDialog_HandleMessage(_ED_WindowEpoch, "ready")
	AssertEqual(1, Page.Scripts.Length)
	Head := "if(window.receiveErrorDialog)window.receiveErrorDialog("
	AssertEqual(1, InStr(Page.Scripts[1], Head))
	Sent := JsonParse(SubStr(Page.Scripts[1], StrLen(Head) + 1, -1))
	AssertEqual("init", Sent["type"])
	AssertEqual("error", Sent["kind"])
	AssertEqual("Mod", Sent["module"])
	AssertEqual(2, Sent["more"])
	Home := EnvGet("USERPROFILE")
	AssertContains(Sent["message"], "cannot read ")
	AssertFalse(InStr(Sent["message"], Home), "the message is redacted: " . Sent["message"])
	AssertContains(Sent["log_path"], "errors.log")
	AssertFalse(InStr(Sent["log_path"], Home), "so is the log path: " . Sent["log_path"])
	AssertContains(Sent["text"], "9.8.7", "the preview is the shareable report")
	AssertFalse(InStr(Sent["text"], "earlier-marker"))
}
Test("error window: the page is sent the redacted error and report (error-dialog-init-message)", _EDX_Isolated.Bind(_EDLGM_InitBody))

_EDLGM_RefusedBody() {
	global _ED_WindowEpoch
	Page := _EDLGM_Session()
	Performed := []
	Perform := _EDLGM_Recorder.Bind(Performed, Map("ok", true))
	for Raw in ["not json", "[1]", "{}", '{"action":5}', '{"action":{}}', '{"action":"quit"}', '{"action":"COPY2"}']
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, Raw, Perform)
	AssertEqual(0, Performed.Length)
	AssertEqual(0, Page.Scripts.Length, "a refused message is not answered")
	AssertContains(_EDX_Logged(), "Refused an error window message that is not one of its actions.")
}
Test("error window: only the page's four actions are performed (error-dialog-actions)", _EDX_Isolated.Bind(_EDLGM_RefusedBody))

_EDLGM_AnswersBody() {
	global _ED_WindowEpoch
	Page := _EDLGM_Session()
	Performed := []
	for Row in [[Map("ok", true), '{"type":"action","action":"open_log","ok":true}'],
			[Map("ok", false), '{"type":"action","action":"open_log","ok":false}'],
			[Map("ok", false, "missing", true), '{"type":"action","action":"open_log","ok":false,"missing":true}'],
			[Map("ok", true, "missing", false), '{"type":"action","action":"open_log","ok":true}']] {
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"open_log"}', _EDLGM_Recorder.Bind(Performed, Row[1]))
		AssertEqual(_EDLGM_Sent(Row[2]), Page.Scripts[Page.Scripts.Length])
	}
	_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"copy"}', _EDLGM_Refuse)
	AssertEqual(_EDLGM_Sent('{"type":"action","action":"copy","ok":false}'), Page.Scripts[Page.Scripts.Length],
		"a failed action answers the page")
	AssertContains(_EDX_Logged(), "The error window action 'copy' failed: clipboard busy")
}
Test("error window: the page is told how its action ended (error-dialog-outcomes)", _EDX_Isolated.Bind(_EDLGM_AnswersBody))

_EDLGM_CloseActionBody() {
	global _ED_WindowEpoch, _ED_Session
	_EDLGM_Session()
	Performed := []
	Epoch := _ED_WindowEpoch
	_ErrorDialog_HandleMessage(Epoch, '{"action":"close"}', _EDLGM_Recorder.Bind(Performed, Map("ok", true)))
	AssertEqual(0, Performed.Length, "close is the window's own action")
	AssertEqual(0, _ED_Session)
	AssertEqual(Epoch + 1, _ED_WindowEpoch)
}
Test("error window: the close action closes the window (error-dialog-close-action)", _EDX_Isolated.Bind(_EDLGM_CloseActionBody))

_EDLGM_WebMessageBody() {
	global _ED_WindowEpoch
	Page := _EDLGM_Session()
	Reads := []
	_ErrorDialog_OnWebMessage(_ED_WindowEpoch - 1, 0, _EDLGM_Args("ready", Reads))
	AssertEqual(0, Reads.Length, "a closed window's message is not even read")
	_ErrorDialog_OnWebMessage(_ED_WindowEpoch, 0, _EDLGM_Args("", Reads))
	AssertContains(_EDX_Logged(), "An error window message could not be read: not a string message.")
	_ErrorDialog_OnWebMessage(_ED_WindowEpoch, 0, _EDLGM_Args("ready", Reads))
	AssertEqual(0, Page.Scripts.Length, "the message is handled after the callback returns")
	AssertTrue(_CRWT_WaitUntil(() => Page.Scripts.Length == 1), "then the page is answered")
	AssertContains(Page.Scripts[1], '"type":"init"')
}
Test("error window: a page message is handled off the native callback (error-dialog-web-message)", _EDX_Isolated.Bind(_EDLGM_WebMessageBody))

_EDLGM_SendGatesBody() {
	global _ED_WindowEpoch, _ED_ResetDone, _ED_WebView
	Page := _EDLGM_Session()
	_ErrorDialog_Send(_ED_WindowEpoch - 1, "1")
	_ED_ResetDone := true
	_ErrorDialog_Send(_ED_WindowEpoch, "2")
	_ED_ResetDone := false
	_ErrorDialog_Send(_ED_WindowEpoch, "3")
	AssertEqual(1, Page.Scripts.Length)
	AssertEqual(_EDLGM_Sent("3"), Page.Scripts[1])
}
Test("error window: nothing is sent to a closed or replaced page (error-dialog-send)", _EDX_Isolated.Bind(_EDLGM_SendGatesBody))





; =============================
; =============================
; ======= 3/ The Report =======
; =============================
; =============================

_EDLGM_Build() {
	Record := Map("kind", "error", "module", "ModX", "message", "boom-marker", "time", "12:00")
	Snapshot := _EDLGM_Snapshot(Map("errors_today", "C:\x\errors.log"))
	Asked := []
	Fields := _ErrorDialog_BuildReport(Record, (Detailed) => (Asked.Push(Detailed), Snapshot))
	AssertEqual(false, Asked[1], "the quick snapshot, not the detailed one")
	AssertEqual("C:\x\errors.log", Fields["log_path"])
	AssertEqual("errors_today", Fields["open_id"])
	Fields["paths"]["errors_today"] := "changed"
	AssertEqual("C:\x\errors.log", Snapshot["sections"]["paths"]["errors_today"], "the paths are a copy")
	for Expected in ["ModX", "boom-marker", "9.8.7", "abcdef123456", "Windows 11", "earlier-marker"]
		AssertContains(Fields["report"]["text"], Expected)
}
Test("error window: the report holds the error and the machine (error-dialog-report)", _EDLGM_Build)

_EDLGM_NoLog() {
	Record := Map("kind", "error", "module", "m", "message", "x", "time", "t")
	for Paths in [Map(), Map("errors_today", "")] {
		Snapshot := _EDLGM_Snapshot(Paths)
		Message := ""
		try _ErrorDialog_BuildReport(Record, (*) => Snapshot)
		catch as Err
			Message := Err.Message
		AssertEqual("The file this error is logged in is unknown.", Message)
	}
}
Test("error window: a report without its errors file is refused (error-dialog-report-path)", _EDLGM_NoLog)

_EDLGM_ReportBody() {
	global _HealthCheckStartMs
	HadStart := IsSet(_HealthCheckStartMs), SavedStart := HadStart ? _HealthCheckStartMs : 0
	try {
		_HealthCheckStartMs := A_TickCount
		Record := Map("kind", "error", "module", "updater", "message", "CANARY-secret-text", "time", "t")
		Performed := []
		AssertTrue(ErrorDialog_Report(Record, _EDLGM_Recorder.Bind(Performed, Map("ok", true))) == true)
		AssertEqual("report", Performed[1]["action"])
		AssertTrue(Performed[1]["text"] != "")
		AssertFalse(InStr(Performed[1]["text"], "CANARY"), "the free error text never leaves")
		AssertTrue(Performed[1]["fields"] is Map)
		AssertTrue(ErrorDialog_Report(Record, _EDLGM_Recorder.Bind(Performed, Map("ok", false))) == false)
		AssertFalse(ErrorDialog_Report(Map("module", "updater"), _EDLGM_Recorder.Bind(Performed, Map("ok", true))))
		AssertEqual(2, Performed.Length, "nothing is reported without a report")
		AssertContains(_EDX_Logged(), "The report of 'updater' could not be built: ")
	} finally _HealthCheckStartMs := HadStart ? SavedStart : unset
}
Test("error window: another window reports through the same redacted report (error-dialog-external)", _EDX_Isolated.Bind(_EDLGM_ReportBody))
