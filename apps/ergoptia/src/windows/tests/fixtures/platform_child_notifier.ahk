; tests/fixtures/platform_child_notifier.ahk

; ==============================================================================
; MODULE: Notifier Fixture
; DESCRIPTION:
; Loads platform/system/notifier.ahk over recorders for TrayTip, the logger,
; the catalogue and the clock, so no balloon is shown.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\notifier.ahk

global State := Map("elapsed", 0, "traythrows", false, "tthrows", false)

TrayTip(Message, Title, Flag) {
	global State
	if State["traythrows"]
		throw OSError(5)
	Out("tray " . Message . " | " . Title . " | " . Flag)
}
Log(Level, Source, Text, Args) {
	Line := Level . " " . Source . " " . Text
	for Arg in Args
		Line .= " | " . (InStr(Arg, "(5)") ? "os" : Arg)
	Out(Line)
}
LoggerError(Source, Text, Args*) => Log("error", Source, Text, Args)
LoggerWarn(Source, Text, Args*) => Log("warn", Source, Text, Args)
LoggerInfo(Source, Text, Args*) => Log("info", Source, Text, Args)
LoggerDebug(Source, Text, Args*) => Log("debug", Source, Text, Args)
t(Key) {
	global State
	if State["tthrows"]
		throw Error("no string")
	return "<" . Key . ">"
}
TimingsGet(Section, Key) => (Section == "ui" && Key == "paused_refusal_repeat_ms") ? 3000 : 0
TickElapsed(Since) => State["elapsed"]

Send(Opts, DisplayFn := 0) => Out(NotifierSend("m", Opts, DisplayFn))

Desktop() {
	global State
	EnvSet("GITHUB_ACTIONS", "")
	Send(0)
	Send("not a map")
	Send(Map("title", "T", "level", "error", "sound", 2))
	Send(Map("title", "", "level", "", "sound", 0))
	Send(Map("level", "warning", "sound", true))
	Send(Map("level", "success", "sound", "1"))
	EnvSet("GITHUB_ACTIONS", "1")
	Send(0)
	EnvSet("GITHUB_ACTIONS", "true")
	Send(0)
	State["traythrows"] := true
	EnvSet("GITHUB_ACTIONS", "")
	Send(0)
}
Displays() {
	EnvSet("GITHUB_ACTIONS", "")
	Show(Name, Reply) => (Message, Title, Flag) => (Out(Name . " " . Flag), Reply)
	for Reply in [1, 2, 0, "1"]
		Send(0, Show("own", Reply))
	NotifierSetDisplaySink(Show("sink", 1))
	Send(0)
	Send(0, Show("own", 1))
	Out(ADAPTER_NOTIFIER.Count . " " . (ADAPTER_NOTIFIER["send"] == NotifierSend))
}
Sender(Reply := 1) => (Text, Opts) => (Out("send " . Text . " " . Opts["level"] . " " . Opts.Count), Reply)
Raising(*) {
	throw Error("gone")
}
Features() {
	for Enabled in [true, 1, 2, false, 0, "1"]
		NotifyFeature("Gestures", Enabled, Sender())
	NotifyFeature("Gestures", true, Sender(0))
	NotifyFeature("Gestures", true, Raising)
	EnvSet("GITHUB_ACTIONS", "")
	NotifyFeature("Gestures", false)
}
Startup() {
	global State
	for Enabled in [true, 2, false, 0, "1"]
		NotifyStartAtLogin(Enabled, Sender())
	State["tthrows"] := true
	NotifyStartAtLogin(true, Sender())
}
Notices() {
	NotifyQuitRefused(Sender())
	NotifyPauseState(true, Sender())
	NotifyPauseState(false, Sender())
	NotifyQuitRefused(Raising)
	NotifyPauseState(true, Raising)
	NotifyPauseState(false, Sender(0))
}
Paused() {
	global State
	State["elapsed"] := 0
	Out(NotifyPausedRefusal("Reload", Sender()))
	State["elapsed"] := 2999
	Out(NotifyPausedRefusal("Reload", Sender()))
	Out(NotifyPausedRefusal("Update", Sender()))
	State["elapsed"] := 3000
	Out(NotifyPausedRefusal("Reload", Sender()))
}

ChildMain(Map("desktop", Desktop, "displays", Displays, "features", Features, "startup", Startup,
	"notices", Notices, "paused", Paused))
