; tests/unit/diagnostics/engine/reports/test_error_net_machine.ahk

; ==============================================================================
; MODULE: Error Net Machine Tests (Windows)
; DESCRIPTION:
; What an uncaught error releases, says and reports, and what the snapshot given
; to the report worker holds when each source answers and when none does.
; ==============================================================================

#Requires AutoHotkey v2.0

; fixtures/platform_child_error_net.ahk
global _ENM_FIXTURE := "error_net.ahk"





; ==================================
; ==================================
; ======= 1/ A Fatal Startup =======
; ==================================
; ==================================

; The lines of a fatal startup whose cleanup says Receipt.
_ENM_Fatal(Receipt, Lines*) {
	Message := "msgbox " . Identifiers.ProductNames.ByName["app"] . " n'a pas pu démarrer (phase « config ») :||m||"
		. "Le driver va se fermer. Le journal des erreurs contient le détail. <erreur de démarrage>"
	Expected := ["error <driver> Fatal startup error during phase 'config': m at mod.ahk:7 | stack"]
	for Line in Lines
		if (Line = "release-keys" || Line = "caps-led")
			Expected.Push(Line)
	Expected.Push("info ErrorNet Fatal input cleanup completed: " . Receipt)
	for Line in Lines
		if (Line = "logger-init")
			Expected.Push(Line)
	Expected.Push(Message, Lines[Lines.Length])
	return Expected
}

_ENM_Startup() {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, "startup", _ENM_Fatal("synthetic_state=available, synthetic_release=proven, active_keys=1, pending_keys=0, "
		. "capsword_was_active=false, layer_was_active=true, caps_led_synced=true.",
		"release-keys", "caps-led", "layer 0")*)
}
Test("error net: a fatal startup gives back the keys, the LED and the layer (error-net-startup-release)", _ENM_Startup)

_ENM_StartupBare() {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, "startup-no-log", _ENM_Fatal("synthetic_state=unavailable, synthetic_release=proven, active_keys=0, pending_keys=0, "
		. "capsword_was_active=false, layer_was_active=false, caps_led_synced=false.", "logger-init", "layer absent")*)
}
Test("error net: a fault before the log file is known opens one (error-net-startup-bare)", _ENM_StartupBare)





; ===================================
; ===================================
; ======= 2/ A Running Driver =======
; ===================================
; ===================================

_ENM_Stuck(Scenario, Key) {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, Scenario, "send {" . Key . " Up}",
		"error <driver> Uncaught ValueError in Site (mod.ahk:7): m | stack", "window A", "report started",
		"a later timer", "reports 1")
}
Test("error net: a stuck AltGr is released once and one report starts (error-net-stuck-altgr)",
	_ENM_Stuck.Bind("stuck-plain", "RAlt"))
Test("error net: the AltGr key of a Kana-style layout is released too (error-net-stuck-kana)",
	_ENM_Stuck.Bind("stuck-kana", "SC138"))

_ENM_Expiry() {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, "expiry", "held back within a tick 1", "reported again later 1")
}
Test("error net: the throttle ends when its time is over, not before (error-net-expiry)", _ENM_Expiry)

_ENM_Limits() {
	global ERROR_NET_DEDUP_TTL_MS, ERROR_NET_DEDUP_CACHE_CAP
	AssertEqual(60000, ERROR_NET_DEDUP_TTL_MS, "one report a minute for one fault")
	AssertEqual(256, ERROR_NET_DEDUP_CACHE_CAP, "faults remembered at once")
}
Test("error net: the shipped throttle limits (error-net-limits)", _ENM_Limits)

_ENM_ThrownText() {
	AssertEqual(1, _ENR_Raise("enm-thrown", 2), "a thrown text is throttled like an error")
	AssertContains(_ENR_Logged(), " ms): String|@:.")
}
Test("error net: a thrown text is told apart by its type alone (error-net-thrown-text)",
	_ENR_Ready.Bind(_ENM_ThrownText))

_ENM_WorkerSaved() {
	global _NotifierDisplaySink
	SavedSink := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	Notices := []
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Notices.Push(Message . "|" . Title), 1))
		_CrashReport_WorkerDone(0, 0, "noise", "OK:C:\r\one.json")
	} finally NotifierSetDisplaySink(SavedSink)
	AssertEqual(1, Notices.Length, "the two outputs are read apart")
	AssertEqual("C:\r\one.json|" . t("crash.report.saved_title"), Notices[1])
	AssertContains(_ENR_Logged(), "Crash report saved by worker: C:\r\one.json.")
}
Test("error net: a report the worker saved is named in the log and the notice (error-net-worker-saved)",
	_LEX_Isolated.Bind(_ENM_WorkerSaved))

_ENM_Unpruned() {
	global _NotifierDisplaySink
	SavedSink := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	try {
		NotifierSetDisplaySink((*) => 1)
		_LXO_With(CrashReport_PruneReports, _CWRU_Throw.Bind("in use"), () => _CrashReport_WorkerDone(0, 0, "OK:C:\r\one.json", ""))
	} finally NotifierSetDisplaySink(SavedSink)
	AssertContains(_ENR_Logged(), "Crash report saved by worker: C:\r\one.json.")
	AssertContains(_ENR_Logged(), "Crash reports could not be pruned: in use.")
}
Test("error net: old reports that cannot be removed are logged (error-net-unpruned)", _LEX_Isolated.Bind(_ENM_Unpruned))





; ===============================
; ===============================
; ======= 3/ Descriptions =======
; ===============================
; ===============================

; The parts of an error that are no text, each on its own.
_ENM_Unreadable() {
	Err := ValueError("m", "Site")
	Err.File := "C:\dir\mod.ahk", Err.Line := Map()
	AssertEqual("m at mod.ahk:", ErrorNet_Describe(Err), "a line that is no text is left blank")
	Err.What := Map()
	AssertEqual("startup-smoke: uncaught ValueError during phase 'load': m at mod.ahk:",
		ErrorNet_StartupSmokeFatalLine(Err, "load"))
	AssertEqual("Uncaught ValueError in  (mod.ahk:): {1}", _ErrorNet_UncaughtTemplate(Err))
	Err.File := Map()
	AssertEqual("Uncaught ValueError in  (:): {1}", _ErrorNet_UncaughtTemplate(Err))
}
Test("error net: a site that is no text is left blank (error-net-unreadable)", _ENM_Unreadable)

_ENM_Braces() {
	Err := ValueError("m", "a{b}")
	Err.File := "C:\{c}.ahk", Err.Line := 1
	AssertEqual("Uncaught ValueError in a{{}b{}} ({{}c{}}.ahk:1): {1}", _ErrorNet_UncaughtTemplate(Err))
}
Test("error net: every brace of a site is escaped in the template (error-net-braces)", _ENM_Braces)





; =================================
; =================================
; ======= 4/ Cheap Snapshot =======
; =================================
; =================================

_ENM_CheapKnown() {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, "cheap-known", "window A", "version=1.2.3", "os_version=" . A_OSVersion,
		"os_arch=64 bits", "hs_version=" . A_AhkVersion, "dpi=" . A_ScreenDPI, "locale=" . A_Language, "uptime_sec=-1",
		"active_app=editor.exe", "stuck_modifiers=LControl, RControl, LShift, RShift, LAlt, RAlt, LWin, RWin",
		"session_warnings=unknown", "session_errors=unknown", "keystats_initialized=true", "config_dir=cfg",
		"log_tail=first|second", "window A", "keystats_initialized=false")
}
Test("error net: the worker snapshot holds every fact the driver knows (error-net-cheap-known)", _ENM_CheapKnown)

_ENM_CheapUnknown() {
	global _ENM_FIXTURE
	PlatformChildExpect(_ENM_FIXTURE, "cheap-unknown", "window A", "version=unknown", "os_version=" . A_OSVersion,
		"os_arch=64 bits", "hs_version=" . A_AhkVersion, "dpi=" . A_ScreenDPI, "locale=" . A_Language, "uptime_sec=-1",
		"active_app=", "stuck_modifiers=none", "session_warnings=unknown", "session_errors=unknown",
		"keystats_initialized=unknown", "config_dir=cfg", "log_tail=")
}
Test("error net: a fact that cannot be read is unknown, never made up (error-net-cheap-unknown)", _ENM_CheapUnknown)

_ENM_CheapTimestamp() {
	Snapshot := _CrashReport_CheapSnapshot(ValueError("m"))
	AssertTrue(RegExMatch(Snapshot["timestamp"], "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$") > 0)
	AssertEqual("", _CrashReport_CheapSnapshot({})["stack_trace"])
	Err := ValueError("m")
	AssertEqual(Err.Stack, _CrashReport_CheapSnapshot(Err)["stack_trace"])
}
Test("error net: the worker snapshot holds its time and the stack (error-net-cheap-stack)", _ENM_CheapTimestamp)
