; tests/unit/core/ui/windows/test_error_dialog.ahk

; ==============================================================================
; MODULE: Error Window (Windows)
; DESCRIPTION:
; Drives the error window's policy wiring and page actions:
; 1. a logged ERROR, through the real logger, reaches ErrorDialog_OnError with
;    its module and its UNFORMATTED template, and arms one timer; nothing is
;    logged from inside the logging call;
; 2. the shared policy holds: the same signature never arms twice, an error
;    logged while the window is pending or open is folded into it, nothing is
;    armed while the Debug menu setting is unticked or before initialisation;
; 3. the page's actions act on the report the host holds: copy, report and
;    open go through the diagnostics actions; a forged text or an unknown
;    action changes nothing;
; 4. the global error handler no longer raises its own tray toast, and logs an
;    uncaught error under a template that names its site, so two faults in two
;    places are two signatures.
; ==============================================================================

#Requires AutoHotkey v2.0

_TED_NativeWindowTitle() {
	global _I18nCache, _I18nCacheLoaded, _SharedDir
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		Locales := JsonParse(FileRead(_SharedDir . "\core\i18n\data\locale_order.json", "UTF-8"))["order"]
		AssertEqual(21, Locales.Length)
		for Locale in Locales {
			Strings := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\" . Locale . ".json", "UTF-8")))
			Label := Strings["common.error_title"]
			_I18nCache := Map("common.error_title", Label), _I18nCacheLoaded := true
			Window := _ErrorDialog_NewWindow()
			try AssertEqual("Ergoptia — " . Label, Window.Title, Locale . " native error title")
			finally Window.Destroy()
		}
	} finally {
		_I18nCache := SavedCache, _I18nCacheLoaded := SavedLoaded
	}
}
Test("error window: the native title has one product prefix in every locale (error-window-title)",
	_TED_NativeWindowTitle)

; Captures the timers ErrorDialog_OnError arms instead of arming them.
global _TED_Timers := []

_TED_CaptureTimer(Fn, Period) {
	global _TED_Timers
	_TED_Timers.Push(Map("fn", Fn, "period", Period))
}

; Puts the error window back to a fresh, initialised session.
; @param Enabled {Boolean} The Debug menu setting.
_TED_Reset(Enabled := true) {
	global _ED_Policy, _ED_Decisions, _ED_Enabled, _ED_Busy, _ED_Folded, _ED_Session, _ED_TimerFn, _TED_Timers
	global _ED_ResetDone, _ED_WindowEpoch, _ED_PendingRecord
	_ED_Policy := 0
	_ED_PendingRecord := 0
	_ED_Busy := false
	_ED_Folded := 0
	_ED_Session := 0
	_ED_ResetDone := true
	_TED_Timers := []
	_ED_TimerFn := _TED_CaptureTimer
	Cache := Map("script", Map("show_error_dialog", Enabled ? 1 : 0))
	Assert(ErrorDialog_Init(Cache), "the error window must initialise from the shipped policy")
}

_TED_Restore() {
	global _ED_TimerFn, _ED_Policy, _ED_Busy, _ED_PendingRecord
	_ED_TimerFn := SetTimer
	_ED_Policy := 0
	; The captured timer never runs, so the window it announced stays pending.
	_ED_Busy := false
	_ED_PendingRecord := 0
}

_TED_LoggerReachesTheWindowWithTheTemplate() {
	global _ED_Decisions, _TED_Timers
	_TED_Reset()
	try {
		Lines := []
		LoggerSetTestSink((Line) => Lines.Push(Line))
		LoggerError("TedModule", "Flush failed: {1}", "disk full")
		LoggerClearTestSink()
		AssertEqual(1, Lines.Length, "the ERROR line itself is the only line: the hook must not log")
		Assert(_ED_Decisions["seen"].Has("TedModule|Flush failed: {1}"),
			"the signature is the module and the unformatted template")
		AssertEqual(1, _TED_Timers.Length, "one timer is armed")
		Assert(_TED_Timers[1]["period"] < 0, "the timer is one-shot")
	} finally _TED_Restore()
}
Test("error window: the logger hands ERRORs over with their template (error-dialog-windows)",
	_TED_LoggerReachesTheWindowWithTheTemplate)

_TED_PolicyHolds() {
	global _TED_Timers, _ED_Folded, _ED_Busy
	_TED_Reset()
	try {
		ErrorDialog_OnError("A", "one", "one", "t")
		ErrorDialog_OnError("A", "two", "two", "t")
		AssertEqual(1, _TED_Timers.Length, "an error logged while a window is pending arms nothing")
		AssertEqual(1, _ED_Folded, "it is folded into the pending window")
		_ErrorDialog_CloseWindow()
		AssertEqual(false, _ED_Busy, "closing frees the policy")
		ErrorDialog_OnError("A", "one", "again", "t")
		AssertEqual(1, _TED_Timers.Length, "a signature already shown this session never opens again")
		ErrorDialog_OnError("B", "three", "three", "t")
		AssertEqual(2, _TED_Timers.Length, "after close a new error opens a window again")
	} finally _TED_Restore()
}
Test("error window: one window per signature, folds while open (error-dialog-windows)", _TED_PolicyHolds)

_TED_UntickedKeepsQuiet() {
	global _TED_Timers
	_TED_Reset(false)
	try {
		AssertEqual(false, ErrorDialog_IsEnabled())
		ErrorDialog_OnError("A", "one", "one", "t")
		AssertEqual(0, _TED_Timers.Length, "an unticked setting keeps every error quiet")
	} finally _TED_Restore()
}
Test("error window: nothing opens while the setting is unticked (error-dialog-windows)", _TED_UntickedKeepsQuiet)

; A stall was logged as an error while a reload asked its gates: the window opened inside
; the driver that ended, and the reload took 11 s (hosted Windows, 2026-12-23).
_TED_WaitsForTheReload() {
	global _TED_Timers, _ED_Busy, _ReloadTerminalHandoff, _DriverBootPhase, _DriverStartupSmokeDir, ED_BOOT_RETRY_MS
	SavedHandoff := _ReloadTerminalHandoff
	HadPhase := IsSet(_DriverBootPhase), SavedPhase := HadPhase ? _DriverBootPhase : ""
	HadSmoke := IsSet(_DriverStartupSmokeDir), SavedSmoke := HadSmoke ? _DriverStartupSmokeDir : ""
	_TED_Reset()
	try {
		_DriverBootPhase := "ready"
		_DriverStartupSmokeDir := "error-dialog-reload-test"
		ErrorDialog_OnError("stall", "Held", "Held", "t")
		_ReloadTerminalHandoff := Map("state", "pending")
		_TED_Timers[1]["fn"].Call()
		AssertTrue(_ED_Busy, "the error keeps its window while the reload is decided")
		AssertEqual(2, _TED_Timers.Length, "which looks again later")
		AssertEqual(-ED_BOOT_RETRY_MS, _TED_Timers[2]["period"])
		_ReloadTerminalHandoff := 0
		_TED_Timers[2]["fn"].Call()
		AssertFalse(_ED_Busy, "a refused reload lets it reach the presentation")
		AssertEqual(2, _TED_Timers.Length)
	} finally {
		_ReloadTerminalHandoff := SavedHandoff
		_DriverBootPhase := HadPhase ? SavedPhase : unset
		_DriverStartupSmokeDir := HadSmoke ? SavedSmoke : unset
		_TED_Restore()
	}
}
Test("error window: none opens inside a reload (error-window-in-a-reload)", _TED_WaitsForTheReload)

_TED_DisablingCancelsPending() {
	global _TED_Timers, _ED_Busy, _DriverBootPhase, _DriverStartupSmokeDir, ConfigurationFile
	HadPhase := IsSet(_DriverBootPhase), SavedPhase := HadPhase ? _DriverBootPhase : ""
	HadSmoke := IsSet(_DriverStartupSmokeDir), SavedSmoke := HadSmoke ? _DriverStartupSmokeDir : ""
	HadPath := IsSet(ConfigurationFile), SavedPath := HadPath ? ConfigurationFile : ""
	Fixture := 0
	_TED_Reset()
	try {
		; Recording writers do not mint the native source authority they consume.
		Fixture := _ScopeOwnerFixture("[script]`nshow_error_dialog = true`n")
		ConfigurationFile := Fixture.path
		AssertTrue(ConfigSchemaCanPrepareWrite(ConfigurationFile), "cancellation starts from the genuine current source before its writer port")
		_DriverBootPhase := "ready"
		_DriverStartupSmokeDir := "error-dialog-cancellation-test"
		ErrorDialog_OnError("old", "Old failure", "Old failure", "t")
		Stale := _TED_Timers[1]["fn"]
		Quiet := (*) => 0
		Writer := (Path, Updates) => true
		Assert(ErrorDialog_SetEnabled(false, Writer, Quiet, Quiet))
		AssertEqual(false, _ED_Busy, "disabling releases the pending slot")
		Assert(ErrorDialog_SetEnabled(true, Writer, Quiet, Quiet))
		ErrorDialog_OnError("new", "New failure", "New failure", "t")
		AssertEqual(2, _TED_Timers.Length, "a new error can queue after reactivation")
		Stale.Call()
		AssertEqual(true, _ED_Busy, "the stale callback cannot consume the new pending window")
		_TED_Timers[2]["fn"].Call()
		AssertEqual(false, _ED_Busy, "the current callback reaches the headless presentation guard")
	} finally {
		try {
			_DriverBootPhase := HadPhase ? SavedPhase : unset
			_DriverStartupSmokeDir := HadSmoke ? SavedSmoke : unset
			ConfigurationFile := HadPath ? SavedPath : unset
			_TED_Restore()
		} finally {
			if IsObject(Fixture)
				_ScopeOwnerCleanup(Fixture)
		}
	}
}
Test("error window: disabling invalidates queued windows across reactivation (error-dialog-cancel)",
	_TED_DisablingCancelsPending)

_TED_BeforeInitNothing() {
	global _ED_Policy, _ED_TimerFn, _TED_Timers
	_TED_Timers := []
	_ED_Policy := 0
	_ED_TimerFn := _TED_CaptureTimer
	try {
		ErrorDialog_OnError("A", "one", "one", "t")
		AssertEqual(0, _TED_Timers.Length, "an error logged before initialisation opens nothing")
	} finally _TED_Restore()
}
Test("error window: nothing before initialisation (error-dialog-windows)", _TED_BeforeInitNothing)

_TED_SettingPersists() {
	global _ED_Enabled, ConfigurationFile
	HadPath := IsSet(ConfigurationFile), SavedPath := HadPath ? ConfigurationFile : ""
	Fixture := 0
	_TED_Reset()
	try {
		; Preserve the existing ACK ports beneath the actual selected source owner.
		Fixture := _ScopeOwnerFixture("[script]`nshow_error_dialog = true`n")
		ConfigurationFile := Fixture.path
		AssertTrue(ConfigSchemaCanPrepareWrite(ConfigurationFile), "the setting writer receives genuine source/schema admission")
		Seen := []
		Quiet := (*) => 0
		Refused := (Path, Updates) => false
		AssertEqual(false, ErrorDialog_SetEnabled(false, Refused, Quiet, Quiet), "a refused write is reported")
		AssertEqual(true, _ED_Enabled, "a refused write leaves the live flag unchanged")
		Writer := (Path, Updates) => (Seen.Push(Updates), true)
		Assert(ErrorDialog_SetEnabled(false, Writer, Quiet, Quiet), "the setting must be saved")
		AssertEqual(false, _ED_Enabled, "the live flag follows the saved one")
		AssertEqual(1, Seen.Length, "one write")
		AssertEqual("script", Seen[1][1].Section)
		AssertEqual("show_error_dialog", Seen[1][1].Key)
	} finally {
		try {
			ConfigurationFile := HadPath ? SavedPath : unset
			_TED_Restore()
		} finally {
			if IsObject(Fixture)
				_ScopeOwnerCleanup(Fixture)
		}
	}
}
Test("error window: the setting is saved to config.toml (error-dialog-windows)", _TED_SettingPersists)

_TED_ActionsUseTheHostsReport() {
	global _ED_Session, _ED_ResetDone, _ED_WindowEpoch
	_TED_Reset()
	try {
		Performed := []
		Perform := (Action, Paths, Config, Unused, Snapshot) => (Performed.Push(Map("action", Action, "paths", Paths, "snapshot", Snapshot)), Map("ok", true))
		Report := Map("text", "# Ergoptia diagnostics`n", "fields", Map("title", "Mod: boom"))
		Snapshot := _TED_SharingSnapshot()
		Config := HealthCheck_Config()
		Shared := HealthCheck_ShareDocument(Snapshot, Config["schema"])
		_ED_Session := Map("epoch", _ED_WindowEpoch, "report", Report, "open_id", "errors_today",
			"paths", Map("errors_today", "C:\x\errors.log"), "config", Config, "snapshot", Snapshot)
		_ED_ResetDone := false
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"copy","text":"forged"}', Perform)
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"report"}', Perform)
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"open_log"}', Perform)
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"open_path","id":"config_dir"}', Perform)
		AssertEqual(3, Performed.Length, "copy, report and open run; the unknown action does not")
		AssertEqual("copy", Performed[1]["action"]["action"])
		AssertEqual(Shared["text"], Performed[1]["action"]["text"], "the page cannot choose what is copied")
		AssertEqual("report", Performed[2]["action"]["action"])
		AssertFalse(Performed[2]["action"]["fields"].Has("title"), "sharing omits the free error title")
		; The host prefills the report itself and saves no file (report-focus)
		AssertEqual(Shared["text"], Performed[2]["action"]["text"], "report sends the report copy sends")
		AssertFalse(Performed[2]["action"].Has("name"), "a report names no file to save")
		AssertEqual("open_path", Performed[3]["action"]["action"])
		AssertEqual("errors_today", Performed[3]["action"]["id"], "open_log opens today's errors file, by id")
		_ErrorDialog_HandleMessage(_ED_WindowEpoch + 1, '{"action":"copy"}', Perform)
		AssertEqual(3, Performed.Length, "a message of another window is inert")
	} finally {
		_ED_ResetDone := true
		_ED_Session := 0
		_TED_Restore()
	}
}
Test("error window: page actions act on the host's report (error-dialog-windows)", _TED_ActionsUseTheHostsReport)

_TED_GlobalHandlerSurfacesThroughTheWindow() {
	Body := _DriverFuncBody("ErgoptiGlobalErrorHandler")
	Assert(Body != "", "ErgoptiGlobalErrorHandler must be readable")
	HandlerCode := _StripFullLineComments(Body)
	Assert(!InStr(HandlerCode, "error_caught"), "the global error handler must not raise its own tray toast")
	Assert(InStr(HandlerCode, "_ErrorNet_UncaughtTemplate(Exc)"),
		"an uncaught error is logged under a template that names its site")
	Exc := ValueError("the message varies", "Foo")
	SplitPath(Exc.File, &FileName)
	Template := _ErrorNet_UncaughtTemplate(Exc)
	AssertEqual("Uncaught ValueError in Foo (" . FileName . ":" . Exc.Line . "): {1}", Template,
		"the template names the type and the site, never the message")
	Braced := _ErrorNet_UncaughtTemplate(Error("m", "{x}"))
	Assert(InStr(Format(Braced, "boom"), "Uncaught Error in {x} (") == 1,
		"braces of the site are escaped so the template keeps its one placeholder: " . Braced)
	Assert(InStr(Format(Braced, "boom"), "): boom"), "the message fills the placeholder: " . Braced)
}
Test("error window: uncaught errors reach it by their site, without a toast (error-dialog-windows)",
	_TED_GlobalHandlerSurfacesThroughTheWindow)

; Boot stage aborts logged Message alone; the unassigned global lives in Extra.
_TED_DescribeKeepsExtraAndSite() {
	Exc := Error("This global variable has not been assigned a value.", "Foo", "_UserHotstringsLoadEpoch")
	SplitPath(Exc.File, &FileName)
	AssertEqual("This global variable has not been assigned a value. (_UserHotstringsLoadEpoch) at "
		. FileName . ":" . Exc.Line, ErrorNet_Describe(Exc), "the description names the variable and the site")
	Plain := ValueError("no extra")
	SplitPath(Plain.File, &PlainName)
	AssertEqual("no extra at " . PlainName . ":" . Plain.Line, ErrorNet_Describe(Plain),
		"an empty Extra adds no parentheses")
	AssertEqual("thrown text", ErrorNet_Describe("thrown text"), "a thrown string stays itself")
}
Test("error window: boot failures describe the unassigned variable and its site (boot-error-extra)",
	_TED_DescribeKeepsExtraAndSite)


; Supplies only synthetic host data; no collector, window or clipboard runs.
_TED_SharingSnapshot() {
	return Map("driver", "windows", "schema_version", 2, "detailed", false,
		"generated_at", "2026-09-24T08:15:02Z", "sections", Map(
			"versions", Map("ergopti_version", "2.1.0", "commit", "abcdef123456"),
			"system", Map("os", "Windows 11", "arch", "x64"),
			"issues", Map("warn_count", 1, "err_count", 2, "recent", ["CANARY-private.invalid/notes"]),
			"paths", Map("errors_today", "C:\synthetic-owner\errors.log")),
		"probes", Map("appleevent_transport", Map("state", "error", "native_status", -1744, "ms", 12, "cleanup", "settled")))
}

_TED_RealSharingSink() {
	global _ED_Session, _ED_ResetDone, _ED_WindowEpoch
	SavedSession := _ED_Session, SavedReset := _ED_ResetDone, SavedEpoch := _ED_WindowEpoch
	try {
		Snapshot := _TED_SharingSnapshot()
		Snapshot["sections"]["paths"]["diagnostics_dir"] := "C:\synthetic-owner\diagnostics"
		Fields := _ErrorDialog_BuildReport(Map("kind", "error", "module", "synthetic",
			"message", "CANARY-private.invalid/notes", "time", "local"), (*) => Snapshot)
		Assert(Fields["snapshot"] == Snapshot, "the builder retains the exact captured host snapshot")
		AssertContains(Fields["report"]["text"], "CANARY", "local detailed report remains available")
		Copied := [], Opened := [], Saved := [], Revealed := [], Order := []
		Overrides := Map("identity", (*) => Map("home", "C:\synthetic-owner", "user", "synthetic"),
			"copy", (Text) => (Order.Push("copy"), Copied.Push(Text), true),
			"save", (Dir, Name, Text) => (Order.Push("save"), Saved.Push(Map("dir", Dir, "name", Name, "text", Text)), Dir . "\" . Name),
			"reveal", (Path) => (Order.Push("reveal"), Revealed.Push(Path), true),
			"open_url", (Url) => (Order.Push("browser"), Opened.Push(Url), true))
		Perform := (Action, Paths, Config, Unused := 0, Retained := 0) => HealthCheck_PerformAction(Action, Paths, Config, Overrides, Retained)
		Fields["record"] := Map("kind", "error", "module", "synthetic",
			"message", "CANARY-private.invalid/notes", "time", "local")
		Preview := JsonParse(_ErrorDialog_InitJson(Fields))["text"]
		_ED_Session := Fields
		_ED_ResetDone := true ; The response port refuses before any WebView use.
		_ErrorDialog_Perform(_ED_WindowEpoch, "copy", Perform)
		_ErrorDialog_Perform(_ED_WindowEpoch, "report", Perform)
		AssertEqual(2, Copied.Length, "both callers reach the actual approved copy sink")
		AssertEqual(1, Opened.Length, "the actual issue builder opens after copying")
		AssertEqual(1, Saved.Length, "the complete reviewed report has one attachment before browser launch")
		AssertEqual("C:\synthetic-owner\diagnostics", Saved[1]["dir"], "the host owns the synthetic attachment destination")
		AssertEqual(Copied[2], Saved[1]["text"], "the attachment contains the same approved complete report")
		AssertEqual(1, Revealed.Length, "the saved attachment is revealed exactly once")
		AssertEqual(Saved[1]["dir"] . "\" . Saved[1]["name"], Revealed[1], "only the returned owned attachment is revealed")
		AssertEqual(5, Order.Length, "copy action and complete report action reach only their admitted ports")
		for Index, Expected in ["copy", "copy", "save", "reveal", "browser"]
			AssertEqual(Expected, Order[Index], "browser admission follows attachment save and reveal")
		AssertEqual(Copied[1], Preview, "the displayed preview equals the copied report")
		AssertEqual(Copied[1], Copied[2], "both actions use the same retained projection")
		AssertFalse(InStr(Copied[1], "CANARY"), "private error details never leave")
		AssertContains(Copied[1], "-1744", "admitted technical status remains useful")
		AssertFalse(InStr(Opened[1], "CANARY"), "the issue URL cannot leak the error")
		Overrides["copy"] := (*) => false
		_ErrorDialog_Perform(_ED_WindowEpoch, "report", Perform)
		AssertEqual(1, Opened.Length, "copy refusal prevents another browser action")
		AssertEqual(1, Saved.Length, "copy refusal reaches no new attachment writer")
		AssertEqual(1, Revealed.Length, "copy refusal reaches no new reveal port")
		AssertEqual(5, Order.Length, "copy refusal leaves the complete port ordering unchanged")
	} finally {
		_ED_Session := SavedSession, _ED_ResetDone := SavedReset, _ED_WindowEpoch := SavedEpoch
	}
}
Test("error window: actual sharing caller retains snapshot and excludes private details", _TED_RealSharingSink)

; The report copied from the error window said "configuration: pending" and
; "unknown" changed settings: no page ran the deferred configuration probe
; behind it (maintainer's report, 2026-12-12).
_TED_ConfigurationCollected() {
	Snapshot := _TED_SharingSnapshot()
	Snapshot["probes"]["configuration"] := Map("state", "pending", "cleanup", "settled")
	Calls := []
	Complete(Target, Schema) {
		Calls.Push(Target)
		Target["probes"]["configuration"] := Map("state", "ok", "cleanup", "settled", "ms", 1)
		Target["sections"]["configuration"] := Map("items", [Map("setting", "gestures.enabled",
			"type", "boolean", "value", "false")])
		return true
	}
	Fields := _ErrorDialog_BuildReport(Map("kind", "error", "module", "synthetic",
		"message", "synthetic", "time", "local"), (*) => Snapshot, Complete)
	AssertEqual(1, Calls.Length, "the pending configuration is collected once")
	Assert(Calls[1] == Snapshot, "on the snapshot the window keeps")
	Text := HealthCheck_ShareDocument(Fields["snapshot"], Fields["config"]["schema"])["text"]
	AssertFalse(InStr(Text, "configuration: pending"), "the report no longer says pending")
	AssertContains(Text, "gestures.enabled = false", "the changed settings are listed")
	Snapshot["probes"]["configuration"] := Map("state", "ok", "cleanup", "settled", "ms", 1)
	_ErrorDialog_BuildReport(Map("kind", "error", "module", "synthetic",
		"message", "synthetic", "time", "local"), (*) => Snapshot, Complete)
	AssertEqual(1, Calls.Length, "an answered configuration is not read again")
}
Test("error window: the report collects the pending configuration (error-dialog-configuration)",
	_TED_ConfigurationCollected)

; Without WebView2 the error was only a TrayTip, gone in seconds and never
; in the history: the error the window exists for was lost. It now stays on
; screen in a modal box naming the errors file (error-dialog-no-webview).
_TED_NoWindowKeepsTheErrorOnScreen() {
	global _LOGGER_TEST_SINK
	Shown := [], Logs := []
	PreviousSink := _LOGGER_TEST_SINK
	Record := Map("kind", "error", "module", "synthetic", "message", "Flush failed: disk full", "time", "local")
	Fields := Map("log_path", "C:\synthetic-owner\logs\Ergoptia_errors_2026-11-25.log")
	try {
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Map("text", Text, "title", Title, "options", Options)), "OK"))
		LoggerSetTestSink((Line) => Logs.Push(Line))
		_ErrorDialog_AnnounceWithoutWindow(Record, Fields, "the WebView2 binding is not loaded")
		_LoggerFlushRepeats(true)
	} finally {
		LoggerSetTestSink(PreviousSink)
		TestMsgBoxResponder("")
	}
	AssertEqual(1, Shown.Length, "the error is shown in exactly one message box")
	AssertContains(Shown[1]["text"], t("error_dialog.heading"), "the box says an error happened")
	AssertContains(Shown[1]["text"], "Flush failed: disk full", "the box names the error")
	AssertContains(Shown[1]["text"], StrReplace(t("error_dialog.logged_in"), "%s", Fields["log_path"]),
		"the box names the errors file that holds it")
	AssertContains(Shown[1]["options"], "Iconx", "the box is an error box")
	Warned := 0
	for Line in Logs
		if InStr(Line, "[WARNING]") && InStr(Line, "the error is shown in a message box")
			Warned += 1
	AssertEqual(1, Warned, "the missing window is logged once, with the box that replaced the notice")
	Source := _StripFullLineComments(_DriverFuncBody("_ErrorDialog_Open"))
	Assert(Source != "", "_ErrorDialog_Open must be readable")
	AssertFalse(InStr(Source, "NotifierSend("), "a missing window never leaves the error to a transient notice")
	AssertEqual(2, StrSplit(Source, "_ErrorDialog_AnnounceWithoutWindow(").Length - 1,
		"both refusals (WebView2 unavailable, controller not created) keep the error on screen")
}
Test("error window: without WebView2 the error stays on screen and names its file (error-dialog-no-webview)",
	_TED_NoWindowKeepsTheErrorOnScreen)

#Include ../webview/test_error_dialog_startup_owner.ahk


; The actual boot owner starts without a policy or an enabled window. Recreate
; only that module lifecycle state while the private file goes through genuine
; native bootstrap admission; no window or scheduler port is replaced.
_TED_AuthoredSetting(Label, Raw, Outdated) {
	static FixtureSequence := 0
	FixtureSequence += 1
	global ConfigurationFile, _BootConfigSnapshot
	global _ConfigBootRejectedOverrides, _ConfigBootOutdatedEntries, _ConfigBootReadFailed
	global _ED_Policy, _ED_Decisions, _ED_Enabled, _ED_Busy, _ED_PendingRecord, _ED_TimerFn
	SavedFileSet := IsSet(ConfigurationFile)
	SavedFile := SavedFileSet ? ConfigurationFile : ""
	SavedSnapshotSet := IsSet(_BootConfigSnapshot)
	SavedSnapshot := SavedSnapshotSet ? _BootConfigSnapshot : 0
	SavedRejected := _ConfigBootRejectedOverrides
	SavedOutdated := _ConfigBootOutdatedEntries
	SavedReadFailure := _ConfigBootReadFailed
	SavedPolicy := _ED_Policy, SavedDecisions := _ED_Decisions, SavedEnabled := _ED_Enabled
	SavedTimer := _ED_TimerFn
	AssertFalse(_ED_Busy, "the fixture must not replace an active native error window")
	AssertFalse(_ED_PendingRecord is Map, "the fixture must not replace a pending native error request")
	Path := A_Temp . "\ergopti_error_setting_" . A_TickCount . "_" . A_ScriptHwnd
		. "_" . FixtureSequence . ".toml"
	try {
		_ED_Policy := 0, _ED_Decisions := 0, _ED_Enabled := false
		ConfigurationFile := Path
		Source := "[_meta]`nschema_version = " . ConfigMigrateCurrentVersion() . "`n[script]`n"
		if Raw is String
			Source .= "show_error_dialog = " . Raw . "`n"
		AssertTrue(FSWrite(Path, Source))
		Before := FSReadUtf8Exact(Path)
		_ConfigBootRejectedOverrides := 0
		_ConfigBootOutdatedEntries := Map()
		_ConfigBootReadFailed := false
		Journal := ConfigMigrateBoot(Path)
		AssertTrue(Journal is Map, "the actual native journal must initialize the private current-schema source")
		AssertEqual("current", Journal.Get("status", "missing"))
		Bootstrap := ParseConfigTomlFile(Path)
		Tree := ManifestBuildFeaturesMap()
		AssertTrue(ApplyBootConfigToml(Tree, Path, &_BootConfigSnapshot) >= 0)
		AssertEqual(0, _ConfigBootRejectedOverrides)
		AssertFalse(_ConfigBootReadFailed)
		AssertEqual(Outdated ? 1 : 0, _ConfigBootOutdatedEntries.Count)
		AssertTrue(Bootstrap == _BootConfigSnapshot.Cache,
			"the early diagnostic owner must receive the actual retained bootstrap cache")
		Expected := Tree[ConfigKey.SCRIPT][ConfigLeaf.SHOW_ERROR_DIALOG]
		AssertTrue(Expected is Integer)
		Started := ErrorDialog_Init(Bootstrap)
		FileAppend("# error-window source admission: fixture=" . Label
			. ", outdated=" . _ConfigBootOutdatedEntries.Count . ", initialized=" . Started
			. ", enabled=" . ErrorDialog_IsEnabled() . ", expected=" . Expected . "`n", "*")
		AssertTrue(Started, "an outdated authored diagnostic switch must not prevent cold initialization")
		AssertTrue(_ED_Policy is Map, "the genuine shipped error policy must be adopted")
		AssertEqual(Expected, ErrorDialog_IsEnabled(),
			"cold diagnostic publication must retain the canonical authored/default switch")
		AssertFalse(_ED_Busy, "loading the switch must not open or schedule an error window")
		AssertFalse(_ED_PendingRecord is Map)
		AssertTrue(_ED_TimerFn == SavedTimer, "initialization must retain the native scheduling owner")
		AssertTrue(ConfigTomlReadSnapshot(Path) == _BootConfigSnapshot,
			"diagnostic initialization cannot mutate the admitted native source")
		AssertTrue(FSUtf8ExactMatches(Path, Before), "outdated preferences must retain all physical source bytes")
	} finally {
		_ED_Policy := SavedPolicy, _ED_Decisions := SavedDecisions, _ED_Enabled := SavedEnabled
		ConfigurationFile := SavedFileSet ? SavedFile : unset
		_BootConfigSnapshot := SavedSnapshotSet ? SavedSnapshot : unset
		_ConfigBootRejectedOverrides := SavedRejected
		_ConfigBootOutdatedEntries := SavedOutdated
		_ConfigBootReadFailed := SavedReadFailure
		_TOML_InvalidateParseCache(Path)
		FSDelete(Path)
	}
}

for Fixture in [
	["quoted-boolean", '"false"'], ["integer", "2"], ["float", "0.0"],
	["array", "[]"], ["record", "{}"], ["signed-zero", "-0"], ["plus-zero", "+0"]
]
	Test("error window: outdated authored " . Fixture[1] . " keeps cold admission (error-window-authored-admission)",
		_TED_AuthoredSetting.Bind(Fixture[1], Fixture[2], true))

for Fixture in [
	["true", "true", false], ["false", "false", false],
	["legacy-zero", "0", false], ["legacy-one", "1", false],
	["legacy-zero-comment", "0 # explicit opt-out", false],
	["legacy-one-comment", "1 # explicit opt-in", false],
	["boolean-comment", "true # explicit diagnostics", false],
	["missing-marker", '"_"', true], ["absent", 0, false]
]
	Test("error window: authored " . Fixture[1] . " cold control applies (error-window-authored-admission)",
		_TED_AuthoredSetting.Bind(Fixture[1], Fixture[2], Fixture[3]))

; In-memory callers do not own a physical spelling: they keep the strict
; contract instead of borrowing another file's outdated-value admission.
_TED_DetachedSettingRejects(Value) {
	Cache := Map("script", Map("show_error_dialog", Value))
	Rejected := false
	try _ErrorDialog_ReadSetting(Cache)
	catch ValueError as Err {
		Rejected := true
		AssertEqual("script.show_error_dialog must be a boolean.", Err.Message)
	}
	AssertTrue(Rejected, "detached invalid candidates require the actual typed setting refusal")
}

for Fixture in [["quoted-boolean", "false"], ["number", 2], ["float", 0.0],
	["array", []], ["record", Map()]]
	Test("error window: detached " . Fixture[1] . " remains strict (error-window-setting-candidate)",
		_TED_DetachedSettingRejects.Bind(Fixture[2]))

_TED_DetachedSettingApplies(Value) {
	Cache := Map("script", Map("show_error_dialog", Value))
	AssertEqual(Value, _ErrorDialog_ReadSetting(Cache))
}

for Value in [0, 1]
	Test("error window: detached boolean " . Value . " applies (error-window-setting-candidate)",
		_TED_DetachedSettingApplies.Bind(Value))
