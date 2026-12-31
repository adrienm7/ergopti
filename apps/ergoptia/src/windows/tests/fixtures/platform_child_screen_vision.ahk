; tests/fixtures/platform_child_screen_vision.ahk

; ==============================================================================
; MODULE: Screen Vision Fixture Ground
; DESCRIPTION:
; Loads screen_vision.ahk with its real JSON owner over
; recorders for the text matcher, the shell, the timings, the folders, the timers and the logger,
; and the assertions its scenarios use.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\core\text\engine\json.ahk
#Include %A_LineFile%\..\..\..\platform\system\vision\screen_vision.ahk

global _VendorDir := CHILD_OUT . ".vendor"
global Logged := "", PollPeriod := 0, Timers := ""
EnvSet("SVF_CACHE", CHILD_OUT . ".cache")
DirCreate(_VendorDir)
for Path in _ScreenVisionWorkerFiles()
	FileAppend("x", Path)
OnExit(_Sweep)

_Sweep(*) {
	global _VendorDir
	try DirDelete(_VendorDir, true)
	try DirDelete(CHILD_OUT . ".cache", true)
}

; The matcher has its own tests: here its answer shows what it was given.
TextTargetFindAll(Words, Targets) => [Map("words", Words.Length, "targets", Targets.Length, "width", 3)]
AppDirsWindowsCacheBaseEnv() => "SVF_CACHE"
AppDirsWindowsCacheRelative() => "app"
ShellRunner_WinPsPath() => "C:\ps\powershell.exe"
ShellRunner_WinPsArgs(Args*) {
	All := ["-NoProfile"]
	All.Push(Args*)
	return All
}
ShellRunner_SpawnTreeOwned(*) {
	throw Error("the scenarios set their own spawn")
}
TimingsGet(Section, Key) {
	static Values := Map("worker_poll_ms", 25, "worker_start_timeout_ms", 20000, "ocr_timeout_ms", 30000,
		"capture_keep_requests", 3)
	if Section != "screen_vision"
		throw Error("unexpected section " . Section)
	return Values[Key]
}
SetTimer(Callback, Period) {
	global PollPeriod, Timers
	if Callback != _ScreenVisionPoll
		throw Error("an unexpected timer")
	PollPeriod := Period, Timers .= Period . " "
}
Log(Level, Source, Text, Args) {
	global Logged
	Logged .= Level . " " . Source . " " . Format(Text, Args*) . "`n"
}
LoggerStart(Source, Text, Args*) => Log("start", Source, Text, Args)
LoggerSuccess(Source, Text, Args*) => Log("success", Source, Text, Args)
LoggerInfo(Source, Text, Args*) => Log("info", Source, Text, Args)
LoggerWarn(Source, Text, Args*) => Log("warn", Source, Text, Args)
LoggerError(Source, Text, Args*) => Log("error", Source, Text, Args)
LoggerSetTestSink(*) => 0

Assert(Condition, Message := "assertion failed") {
	if !Condition
		throw Error(Message)
}
AssertEqual(Expected, Actual, Message := "values differ") {
	if Expected !== Actual
		throw Error(Message . " - expected <" . (IsObject(Expected) ? Type(Expected) : Expected) . "> got <"
			. (IsObject(Actual) ? Type(Actual) : Actual) . ">")
}
AssertTrue(Value, Message := "expected true") => Assert(Value, Message)
AssertFalse(Value, Message := "expected false") => Assert(!Value, Message)
AssertThrows(Callback, Message := "expected exception") {
	try Callback.Call()
	catch
		return
	throw Error(Message)
}
