; tests/fixtures/platform_child_debug_windows.ahk

; ==============================================================================
; MODULE: Debug Windows Fixture
; DESCRIPTION:
; Loads the small Debug menu owners (the console views, the log openers, the bug
; report shortcut and the control adapter) over recorders standing for the windows,
; the program starts and the native calls they make.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\adapters\control.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\console_window.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\log_openers.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\report_shortcut.ahk

global Errors := CHILD_OUT . "-errors.txt", Folder := CHILD_OUT . "-logs", Delivered := true, ProcessTimes := false

Listed(Args*) {
	Line := ""
	for Arg in Args
		Line .= " " . (IsSet(Arg) ? (IsObject(Arg) ? "obj" : Arg) : "-")
	return StrReplace(StrReplace(StrReplace(Line, CHILD_OUT, "<out>"), A_ScriptHwnd, "<own>"), "ahk_pid " . ProcessExist(), "<own process>")
}
ListVars() => Out("vars")
KeyHistory() => Out("history")
WinSetTitle(Args*) => Out("title" . Listed(Args*))
WinGetPos(&X, &Y, &Width, &Height, Title) {
	Out("frame" . Listed(Title))
	X := 1, Y := 2, Width := 3, Height := 4
}
MonitorGetPrimary() => 2
MonitorGetWorkArea(Index, &Left, &Top, &Right, &Bottom) {
	Out("screen " . Index)
	Left := 100, Top := 50, Right := 1100, Bottom := 850
}
WinMove(Args*) => Out("move" . Listed(Args*))
WinActivate(Args*) => Out("activate" . Listed(Args*))
Run(Command) => Out("run" . Listed(Command))
DllCall(Name, Args*) {
	Out("dll " . Name)
	if ProcessTimes && Name = "Kernel32\GetProcessTimes" {
		Times := Args[4], Places := ""
		for Index in [6, 8, 10]
			Places .= " " . (Args[Index] - Times.Ptr)
		Out("times " . Times.Size . " bytes, places" . Places . ", first " . NumGet(Times, 0, "UInt64"))
		NumPut("UInt64", 77, "UInt64", 88, "UInt64", 99, "UInt64", 11, Times)
		return 1
	}
	return Name = "Kernel32\GetCurrentProcess" ? -1 : 0
}
Hotkey(Chord, Action) => Out("hotkey " . Chord . " " . Action.Name)
HotIfWinActive(Args*) => Out("criterion" . Listed(Args*))
Logged(Level, Module, Template, Args*) => Out(StrReplace(Level . " " . Module . " " . Format(Template, Args*), CHILD_OUT, "<out>"))
LoggerError(Args*) => Logged("error", Args*)
LoggerInfo(Args*) => Logged("info", Args*)
LoggerDebug(Args*) => Logged("debug", Args*)
LoggerLogsDir() => Folder
LoggerTodayLogPath() => CHILD_OUT . "-today.txt"
LoggerTodayErrorsPath() => Errors
LoggerReadAfterFlush(Read, Refuse, Ports) => (Out("ports " . Type(Ports)), Read.Call())
ShellRunner_SystemProgramCommand(Name, Arguments) => "[" . Name . "] " . Arguments
NotifierSend(Text, Options) => (Out("notice " . Text . " " . Options["level"]), Delivered)
t(Key) => "[" . Key . "]"
PLC_CurrentProcessIdStrict() => ProcessExist()
JsonParse(Text) => Map("native_windows", Map("console", Map("width_ratio", 0.5, "height_ratio", 0.5)))
FileRead(Path, Options) => (Out("read " . Path . " " . Options), "")
global _SharedDir := "shared"

ConsoleViews() {
	Out(ConsoleWindow_Open("list_vars"))
	Out(ConsoleWindow_Open("key_history"))
}
Openers() {
	global Delivered, Folder
	Out(LogOpeners_OpenFolder())
	Out(LogOpeners_OpenTodayLog())
	Out(LogOpeners_OpenTodayErrors())
	Delivered := false
	Out(LogOpeners_OpenTodayErrors())
	FileAppend("warned", Errors)
	Out(LogOpeners_OpenTodayErrors())
	Folder := Errors . "\below"
	Out(LogOpeners_OpenFolder())
}
Shortcut() {
	ReportShortcut_Init()
}
Refused() {
	Refuse(Fn) {
		try Fn.Call()
		catch as Err
			Out(Type(Err) . " what=" . Err.What . " extra=" . Err.Extra)
	}
	Refuse(HealthCheck_ControlMessage)
	Refuse(HealthCheck_ControlCreationTime)
}

; The first presses of a driver started right after the computer: the clock is near zero.
FirstPress() {
	Loop 3
		Out(_ReportShortcut_Start([2, 3, 1002][A_Index], 1000, () => Out("report")))
}

Times() {
	global ProcessTimes := true
	Out(HealthCheck_ControlCreationTime())
}

ChildMain(Map("times", Times, "console", ConsoleViews, "openers", Openers, "shortcut", Shortcut, "first_press", FirstPress, "refused", Refused))
