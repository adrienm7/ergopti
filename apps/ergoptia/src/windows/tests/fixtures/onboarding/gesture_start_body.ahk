; tests/fixtures/onboarding/gesture_start_body.ahk

; The real gesture worker owner runs in this private child. The registry write,
; the elevated launch and the device script are passive ports, so no machine
; setting changes and no UAC prompt appears.

global DriverPid := "child" . DllCall("GetCurrentProcessId", "UInt")
global _GSW := { apply: true, launch: "ok", launches: 0, errors: "", done: [] }
global _GSW_PERIOD := 20

TimingsGet(*) => _GSW_PERIOD
LoggerWarn(*) => 0
LoggerError(Tag, Text, *) {
	_GSW.errors .= Text . "|"
}
TouchpadRegistryApply() => _GSW.apply
TouchpadRegistrySkipsDeviceRestart(*) => false
_GestureRestartBuildPsScript(*) => "# inert"
GestureRestartRunElevated(ScriptPath, &Pid) {
	_GSW.launches += 1
	if _GSW.launch == "throws"
		throw Error("elevation refused")
	; This process stands for a worker that is still running.
	Pid := DllCall("GetCurrentProcessId", "UInt")
}
FSDelete(Path) {
	try FileDelete(Path)
	return !FileExist(Path)
}
FSWrite(Path, Content) {
	FileAppend(Content, Path, "UTF-8-RAW")
	return true
}
FSRead(Path) => FileExist(Path) ? FileRead(Path, "UTF-8") : 0

_GSW_Say(Text) {
	FileAppend(Text . "`n", "*", "UTF-8")
}
_GSW_Done(Ok) {
	_GSW.done.Push(Ok)
}
; Lets the worker owner's own timers run.
_GSW_Settle(Periods, Arrived := 0) {
	Started := A_TickCount
	Limit := IsObject(Arrived) ? Integer(EnvGet("ERGOPTI_TEST_SETTLE_MS")) : Periods * _GSW_PERIOD
	while A_TickCount - Started < Limit && !(IsObject(Arrived) && Arrived.Call())
		Sleep(5) ; host-bound: the owner's SetTimer only fires while this thread sleeps
}

_GSW_Refused() {
	_GSW.apply := false
	_GSW_Say("started=" . _Onboarding_StartGestureAuto(_GSW_Done))
	_GSW_Say("launches=" . _GSW.launches)
	_GSW_Say("errors=" . _GSW.errors)
}

_GSW_LaunchFails() {
	_GSW.launch := "throws"
	_GSW_Say("first=" . _Onboarding_StartGestureAuto(_GSW_Done))
	_GSW_Say("second=" . _Onboarding_StartGestureAuto(_GSW_Done))
	_GSW_Say("launches=" . _GSW.launches)
}

_GSW_Running() {
	global _OnboardingGestureJob
	Result := A_Temp . "\ergopti_gesture_config_" . DriverPid . "_1.result"
	; A success left by an earlier run must not answer for the new worker.
	FileAppend("0", Result, "UTF-8-RAW")
	_GSW_Say("first=" . _Onboarding_StartGestureAuto(_GSW_Done))
	_GSW_Settle(5)
	_GSW_Say("early=" . _GSW.done.Length)
	_GSW_Say("second=" . _Onboarding_StartGestureAuto(_GSW_Done))
	FileAppend("0", Result, "UTF-8-RAW")
	_GSW_Settle(0, () => _GSW.done.Length > 0)
	_GSW_Say("delivered=" . _GSW.done.Length . (_GSW.done.Length ? "," . _GSW.done[1] : ""))
	; Once delivered nothing polls the job again: a receipt put back stays.
	_OnboardingGestureJob["pid"] := DllCall("GetCurrentProcessId", "UInt")
	_OnboardingGestureJob["done"] := _GSW_Done
	FileAppend("0", Result, "UTF-8-RAW")
	_GSW_Settle(6)
	_GSW_Say("after=" . _GSW.done.Length)
	try FileDelete(Result)
}

_GSW_Run(Mode) {
	try {
		if Mode == "refused"
			_GSW_Refused()
		else if Mode == "launch-fails"
			_GSW_LaunchFails()
		else
			_GSW_Running()
	} catch Any as Failure {
		_GSW_Say("threw=" . Failure.Message)
	}
	try FileDelete(A_Temp . "\ergopti_gesture_config_" . DriverPid . "_*")
	ExitApp(0)
}

_GSW_Run(A_Args[1])
