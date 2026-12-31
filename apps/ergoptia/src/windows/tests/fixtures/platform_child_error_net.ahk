; tests/fixtures/platform_child_error_net.ahk

; ==============================================================================
; MODULE: Error Net And Crash Report Fixture
; DESCRIPTION:
; Loads the error net and the crash reporter over recorders standing for the
; keyboard, the active window and the logger, so a report's facts and a fault's
; outcome can be read whole.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\core\text\engine\json.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\crash_reporter.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\error_net.ahk

; What each stand-in answers; a missing entry makes it refuse.
global Facts := Map("version", "1.2.3", "window", "editor.exe", "altgr", "RAlt", "ring", ["first", "second"],
	"held", "", "stuck", "")
global Noted := true
global Reports := 0

Note(Text) {
	global Noted
	if Noted
		Out(Text)
}
Answer(Name) {
	global Facts
	if !Facts.Has(Name)
		throw Error("no " . Name)
	return Facts[Name]
}
Listed(Names, Key) => InStr("," . Names . ",", "," . Key . ",") > 0

; ==== Stand-ins ====

GetKeyState(Key, Mode := "") => Mode = "P" ? Listed(Answer("held"), Key) : Listed(Answer("stuck"), Key)
SendEvent(Keys) => Note("send " . (Keys = "{Blind}{" . A_MenuMaskKey . "}" ? "mask" : Keys))
KS_AltGrKeyName() => Answer("altgr")
KS_IsMenuModifier(Key) => false
WinGetProcessName(Title) => (Note("window " . Title), Answer("window"))
Updater_CurrentVersion() => Answer("version")
LoggerRingBufferSnapshot() => Answer("ring")
LoggerCrashReportsDir() => CHILD_OUT . "-reports\"
DiagSnapshot_BuildCommit() => Map("commit", "abc")
_HealthCheck_AdapterSpecs() => Map()
CrashReportWorker_Start(Text, Done) {
	global Reports
	Reports += 1
	Note("report started")
	return true
}
NotifierSend(Text, Options) {
	Line := "notice " . Text
	for Key, Value in Options
		Line .= " " . Key . "=" . Value
	Note(StrReplace(Line, LoggerCrashReportsDir(), "<reports>"))
}
t(Key) => "[" . Key . "]"
; The driver's own log tag is a former product name: it is told as <driver>.
Logged(Level, Module, Template, Args*) {
	if (Module != "CrashReporter" && Module != "ErrorNet")
		Module := "<driver>"
	Note(StrReplace(Level . " " . Module . " " . Format(Template, Args*), LoggerCrashReportsDir(), "<reports>"))
}
LoggerError(Args*) => Logged("error", Args*)
LoggerWarn(Args*) => Logged("warn", Args*)
LoggerInfo(Args*) => Logged("info", Args*)
LoggerStart(Args*) => Logged("start", Args*)
LoggerSuccess(Args*) => Logged("success", Args*)
LoggerTrace(*) => 0
LoggerDone(Args*) => Logged("done", Args*)
LoggerDebug(Args*) => Logged("debug", Args*)
LoggerInit() => Out("logger-init")
_LoggerFlush(Force) => 0
Ui_MsgBox(Text, Title, Options) => Out("msgbox " . StrReplace(Text, "`n", "|") . " <" . Title . ">")
KL_Stop() => 0
class HookDispatcher {
	static Stop() => 0
}
PLC_ExitProcessNow(Code, Line) => 0
TapHoldReleaseSyntheticKeys() => (Out("release-keys"), true)
UpdateCapsLockLED() => Out("caps-led")

; Writes the named fields of a report on one line each.
Fields(Report, Names*) {
	for Name in Names
		Out(Name . "=" . StrReplace(Report[Name], "`n", "|"))
}

; ==== The Error Net ====

; A fault during startup, after the logger resolved its file or before.
Startup() {
	global LOGGER_LOG_PATH := "C:\logs\today.log", LayerEnabled := true, _HardwareCapsLockOn := false
	global _TH_SyntheticHeldKeys := Map("a", 1), _TH_SyntheticReleasePendingKeys := Map()
	StartupFault()
}
StartupBare() {
	global LOGGER_LOG_PATH := ""
	StartupFault()
}
StartupFault() {
	global _DriverBootPhase := "config", LayerEnabled
	OnExit((*) => (Out("layer " . (IsSet(LayerEnabled) ? LayerEnabled : "absent")), Out("done"), 0))
	ErgoptiGlobalErrorHandler(Fault(), "Exit")
}

Fault() {
	Err := ValueError("m", "Site")
	Err.File := "C:\dir\mod.ahk", Err.Line := 7, Err.Stack := "stack"
	return Err
}

Ready() {
	global _DriverBootPhase := "ready", _ConfigDir := "cfg"
}

; One fault while Stuck keys are down without the user holding them.
Stuck(AltGr, Keys) {
	global Facts
	Ready()
	Facts["altgr"] := AltGr, Facts["stuck"] := Keys
	Critical("On")
	ErgoptiGlobalErrorHandler(Fault(), "Return")
	SetTimer(() => Out("a later timer"), -1)
	Critical("Off")
	Sleep(100) ; host-bound: the deferred report is started by a timer
	Out("reports " . Reports)
}

; The same fault again and again: within a tick the throttle of 0 ms still holds
; it back, later it does not.
Expiry() {
	global ERROR_NET_DEDUP_TTL_MS, Noted
	Ready()
	ERROR_NET_DEDUP_TTL_MS := 0, Noted := false
	Err := Fault()
	Critical("On")
	loop 3000
		ErgoptiGlobalErrorHandler(Err, "Return")
	Critical("Off")
	Sleep(200) ; host-bound: the deferred reports are started by timers
	Before := Reports
	Out("held back within a tick " . (Before < 3000))
	ErgoptiGlobalErrorHandler(Err, "Return")
	Sleep(100) ; host-bound: the deferred report is started by a timer
	Out("reported again later " . (Reports - Before))
}

; ==== The Cheap Snapshot ====

CheapNames := ["version", "os_version", "os_arch", "hs_version", "dpi", "locale", "uptime_sec", "active_app",
	"stuck_modifiers", "session_warnings", "session_errors", "keystats_initialized", "config_dir", "log_tail"]

CheapKnown() {
	global Facts, _ConfigDir := "cfg", Keystats := { initialized: true }
	Facts["held"] := "LControl,RControl,LShift,RShift,LAlt,RAlt,LWin,RWin"
	Snapshot := _CrashReport_CheapSnapshot(ValueError("m"))
	Fields(Snapshot, CheapNames*)
	Keystats.initialized := false
	Fields(_CrashReport_CheapSnapshot(ValueError("m")), "keystats_initialized")
}

CheapUnknown() {
	global Facts := Map("altgr", "RAlt", "held", ""), _ConfigDir := "cfg"
	Fields(_CrashReport_CheapSnapshot(ValueError("m")), CheapNames*)
}

HeldAltGr() {
	global Facts, _ConfigDir := "cfg"
	Facts["held"] := "RAlt,SC138"
	Fields(_CrashReport_CheapSnapshot(ValueError("m")), "stuck_modifiers")
	Facts["altgr"] := "SC138"
	Fields(_CrashReport_CheapSnapshot(ValueError("m")), "stuck_modifiers")
}

ChildMain(Map("startup", Startup, "startup-no-log", StartupBare,
	"stuck-plain", Stuck.Bind("RAlt", "RAlt"), "stuck-kana", Stuck.Bind("SC138", "SC138"), "expiry", Expiry,
	"cheap-known", CheapKnown, "cheap-unknown", CheapUnknown, "held-altgr", HeldAltGr))
