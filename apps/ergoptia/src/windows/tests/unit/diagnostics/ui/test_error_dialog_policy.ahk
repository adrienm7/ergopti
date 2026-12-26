; tests/unit/diagnostics/ui/test_error_dialog_policy.ahk

; ==============================================================================
; MODULE: Error Window Admission Tests (Windows)
; DESCRIPTION:
; When a logged error opens the window, what it remembers of it, how the Debug
; menu setting is read, and what keeps a pending window from opening.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with a private logger and every error window global put back after.
_EDX_Isolated(Body) {
	_LEX_Isolated(_EDX_Scope.Bind(Body))
}

_EDX_Scope(Body) {
	global
	local Saved := Map(), Name, Held
	for Name in ["_ED_Policy", "_ED_Decisions", "_ED_Enabled", "_ED_Busy", "_ED_Folded", "_ED_Session",
			"_ED_PendingRecord", "_ED_TimerFn", "_ED_ResetDone", "_ED_WindowEpoch", "_ED_OpeningHost", "_ED_RetiredHosts",
			"_ED_Gui", "_ED_Controller", "_ED_WebView", "_ED_MsgSub", "_DriverBootPhase", "_DriverStartupSmokeDir"]
		Saved[Name] := { Present: IsSet(%Name%), Value: IsSet(%Name%) ? %Name% : 0 }
	try {
		_ED_Policy := 0, _ED_PendingRecord := 0, _ED_Busy := false, _ED_Folded := 0, _ED_Session := 0
		_ED_ResetDone := true, _ED_OpeningHost := 0, _ED_RetiredHosts := []
		_ED_Gui := unset, _ED_Controller := unset, _ED_WebView := unset, _ED_MsgSub := unset
		Body.Call()
	} finally {
		for Name, Held in Saved
			%Name% := Held.Present ? Held.Value : unset
	}
}

_EDX_Logged() {
	Text := ""
	for _, Line in LoggerRingBufferSnapshot()
		Text .= Line . "`n"
	return Text
}

; Initializes the window with timers captured instead of armed.
_EDX_Init(Enabled := 1) {
	global _ED_TimerFn
	Timers := []
	_ED_TimerFn := (Fn, Period) => Timers.Push({ Fn: Fn, Period: Period })
	Assert(ErrorDialog_Init(Map("script", Map("show_error_dialog", Enabled))), "the shipped policy initializes")
	return Timers
}





; =============================================
; =============================================
; ======= 2/ Setting And Initialization =======
; =============================================
; =============================================

_EDX_SettingValues() {
	AssertEqual(true, _ErrorDialog_ReadSetting(Map("script", Map("show_error_dialog", 1))))
	AssertEqual(false, _ErrorDialog_ReadSetting(Map("script", Map("show_error_dialog", 0))))
	Default := ManifestFindEntryByPath("script.show_error_dialog")["default"]
	AssertEqual(Default == 1, _ErrorDialog_ReadSetting(Map()), "an absent setting takes the manifest default")
	for Bad in [2, -1, "yes", 0.5]
		AssertThrows(_ErrorDialog_ReadSetting.Bind(Map("script", Map("show_error_dialog", Bad))), "refused: " . Bad)
}
Test("error window: the setting is a boolean or the manifest default (error-dialog-setting)", _EDX_SettingValues)

_EDX_InitRefusalsBody() {
	global _ED_Policy, _ED_Enabled, _SharedDir
	AssertFalse(ErrorDialog_Init(Map("script", Map("show_error_dialog", 2))), "a bad setting refuses the window")
	AssertFalse(_ED_Policy is Map, "and leaves it unarmed")
	AssertContains(_EDX_Logged(), "The error window cannot start: ")
	SavedShared := _SharedDir
	try {
		_SharedDir := A_Temp . "\diag_no_shared_" . A_TickCount
		AssertFalse(ErrorDialog_Init(Map("script", Map("show_error_dialog", 1))), "no policy file, no window")
		AssertFalse(_ED_Policy is Map)
	} finally _SharedDir := SavedShared
	_ED_Enabled := false
	AssertTrue(ErrorDialog_Init(Map("script", Map("show_error_dialog", 1))))
	AssertEqual(true, ErrorDialog_IsEnabled())
	AssertContains(_EDX_Logged(), "Error window ready (enabled).")
	First := _ED_Policy
	AssertFalse(ErrorDialog_Init(Map("script", Map("show_error_dialog", 0))), "a second initialization is refused")
	AssertContains(_EDX_Logged(), "initialised twice")
	AssertTrue(_ED_Policy == First, "the first policy is kept")
	AssertEqual(true, ErrorDialog_IsEnabled(), "and so is the setting")
}
Test("error window: a broken setup or a second call never arms it (error-dialog-init)", _EDX_Isolated.Bind(_EDX_InitRefusalsBody))

_EDX_PublishBody() {
	global _ED_PendingRecord, _ED_Busy, _ED_Folded, _ED_Enabled
	_ED_PendingRecord := Map("module", "m"), _ED_Busy := true, _ED_Folded := 4
	_ErrorDialog_PublishEnabled(true)
	AssertTrue(_ED_PendingRecord is Map, "ticking keeps the pending window")
	AssertEqual(4, _ED_Folded)
	_ErrorDialog_PublishEnabled(false)
	AssertEqual(false, _ED_Enabled)
	AssertEqual(0, _ED_PendingRecord, "unchecking drops the pending window")
	AssertEqual(false, _ED_Busy)
	AssertEqual(0, _ED_Folded)
	_ED_Busy := true, _ED_Folded := 2
	_ErrorDialog_PublishEnabled(false)
	AssertEqual(true, _ED_Busy, "an open window is not forgotten: nothing was pending")
	AssertEqual(2, _ED_Folded)
}
Test("error window: unchecking cancels only a window not yet opened (error-dialog-publish)", _EDX_Isolated.Bind(_EDX_PublishBody))

_EDX_RebuildBody() {
	global ConfigurationFile
	_EDX_Init()
	HadPath := IsSet(ConfigurationFile), SavedPath := HadPath ? ConfigurationFile : ""
	Fixture := 0
	try {
		Fixture := _ScopeOwnerFixture("[script]`nshow_error_dialog = false`n")
		ConfigurationFile := Fixture.path
		Rebuilds := [], Writes := []
		Rebuild := () => Rebuilds.Push(1)
		Quiet := (*) => 0
		AssertFalse(ErrorDialog_SetEnabled(false, (Path, Updates) => false, Quiet, Rebuild))
		AssertEqual(0, Rebuilds.Length, "a refused write leaves the menu as drawn")
		AssertContains(_EDX_Logged(), "The error window setting could not be saved; it is unchanged.")
		AssertTrue(ErrorDialog_SetEnabled(7, (Path, Updates) => (Writes.Push(Updates), true), Quiet, Rebuild))
		AssertEqual(1, Rebuilds.Length, "the menu is redrawn once")
		AssertEqual(true, Writes[1][1].Value.Value, "the saved value is a boolean, whatever was passed")
		AssertEqual(true, ErrorDialog_IsEnabled())
	} finally {
		ConfigurationFile := HadPath ? SavedPath : unset
		if IsObject(Fixture)
			_ScopeOwnerCleanup(Fixture)
	}
}
Test("error window: a saved setting redraws the menu once, a refused one does not (error-dialog-rebuild)",
	_EDX_Isolated.Bind(_EDX_RebuildBody))





; ================================
; ================================
; ======= 3/ Logged Errors =======
; ================================
; ================================

_EDX_RecordBody() {
	global _ED_PendingRecord, _ED_Policy, _ED_Busy
	Timers := _EDX_Init()
	ErrorDialog_OnError("Mod", "Failed: {1}", "Failed: disk", "2026-01-02 03:04:05")
	AssertEqual(true, _ED_Busy)
	AssertEqual("error", _ED_PendingRecord["kind"])
	AssertEqual("Mod", _ED_PendingRecord["module"])
	AssertEqual("Failed: disk", _ED_PendingRecord["message"], "the window shows the formatted line")
	AssertEqual("2026-01-02 03:04:05", _ED_PendingRecord["time"])
	AssertEqual(1, Timers.Length)
	AssertEqual(-_ED_Policy["present_delay_ms"], Timers[1].Period, "it opens after the policy's delay")
}
Test("error window: the pending window keeps the logged line (error-dialog-record)", _EDX_Isolated.Bind(_EDX_RecordBody))

_EDX_FoldingBody() {
	global _ED_Folded, _ED_Session, _ED_ResetDone, _ED_WindowEpoch, _ED_WebView
	Timers := _EDX_Init()
	ErrorDialog_OnError("A", "one", "one", "t")
	ErrorDialog_OnError("B", "two", "two", "t")
	AssertEqual(1, _ED_Folded)
	AssertEqual(1, Timers.Length, "with no window yet, nothing is pushed")
	Page := _EDX_Page()
	_ED_Session := Map("epoch", _ED_WindowEpoch), _ED_ResetDone := false, _ED_WebView := Page
	ErrorDialog_OnError("C", "three", "three", "t")
	AssertEqual(2, _ED_Folded)
	AssertEqual(2, Timers.Length, "the open window is told on its own timer")
	AssertEqual(-1, Timers[2].Period)
	AssertEqual(0, Page.Scripts.Length, "nothing is sent from the logging call itself")
	Timers[2].Fn.Call()
	AssertEqual(1, Page.Scripts.Length)
	AssertEqual('if(window.receiveErrorDialog)window.receiveErrorDialog({"type":"more","count":2})', Page.Scripts[1])
}
Test("error window: an error logged over the open window is counted in it (error-dialog-fold)", _EDX_Isolated.Bind(_EDX_FoldingBody))

; A page that only records the scripts it is asked to run.
class _EDX_Page {
	Scripts := []
	ExecuteScriptAsync(Script) {
		this.Scripts.Push(Script)
		return this
	}
	onSettled(*) {
	}
}

_EDX_PresentBody() {
	global _ED_PendingRecord, _ED_Busy, _ED_Folded, _DriverBootPhase, _DriverStartupSmokeDir, ED_BOOT_RETRY_MS
	Timers := _EDX_Init()
	ErrorDialog_OnError("Early", "boot", "boot", "t")
	ErrorDialog_OnError("Other", "boot2", "boot2", "t")
	Record := _ED_PendingRecord
	_DriverBootPhase := "keystats", _DriverStartupSmokeDir := ""
	Timers[1].Fn.Call()
	AssertEqual(2, Timers.Length, "a booting driver postpones the window")
	AssertEqual(-ED_BOOT_RETRY_MS, Timers[2].Period)
	AssertTrue(_ED_PendingRecord == Record, "the same window stays pending")
	_ErrorDialog_Present(Map("module", "stale"))
	AssertEqual(2, Timers.Length, "a request that was replaced does nothing")
	_DriverBootPhase := "ready", _DriverStartupSmokeDir := "x"
	Timers[2].Fn.Call()
	AssertEqual(0, _ED_PendingRecord, "a smoke run opens no window")
	AssertEqual(false, _ED_Busy)
	AssertEqual(0, _ED_Folded)
	AssertContains(_EDX_Logged(), "Startup smoke run: the error window for 'Early' is not opened.")
}
Test("error window: it waits for the boot and never opens in a smoke run (error-dialog-present)", _EDX_Isolated.Bind(_EDX_PresentBody))

_EDX_OpenRefusedBody() {
	global _ED_PendingRecord, _ED_ResetDone, _ED_WindowEpoch
	Record := Map("module", "m")
	Epoch := _ED_WindowEpoch
	_ED_PendingRecord := Map("module", "other")
	AssertFalse(_ErrorDialog_Open(Record), "only the pending request opens")
	_ED_PendingRecord := Record, _ED_ResetDone := false
	AssertFalse(_ErrorDialog_Open(Record), "never over an open window")
	AssertTrue(_ED_PendingRecord == Record)
	AssertEqual(Epoch, _ED_WindowEpoch, "a refused opening starts no window")
}
Test("error window: a second or replaced request opens nothing (error-dialog-open-refused)", _EDX_Isolated.Bind(_EDX_OpenRefusedBody))

_EDX_AnnounceBody() {
	Shown := []
	Record := Map("message", "broken")
	try {
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push([Text, Title]), "Cancel"))
		AssertEqual("Cancel", _ErrorDialog_AnnounceWithoutWindow(Record, 0, "why"), "the box's answer is returned")
		_ErrorDialog_AnnounceWithoutWindow(Record, Map("log_path", ""), "why")
	} finally TestMsgBoxResponder("")
	for Box in Shown
		AssertEqual(t("error_dialog.heading") . "`n`nbroken", Box[1], "no file is named when none is known")
	AssertContains(Shown[1][2], t("common.error_title"))
	AssertContains(_EDX_Logged(), "The error window cannot open (why); the error is shown in a message box.")
}
Test("error window: the fallback box names a file only when it knows one (error-dialog-box)", _EDX_Isolated.Bind(_EDX_AnnounceBody))
