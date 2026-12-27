; tests/fixtures/onboarding/gesture_click_body.ahk

; Each state a click on the wizard's gesture button can find, in a private
; child. The machine ports (registry, elevation, device script) are passive and
; answer as the real ones do; the worker owner is the shipped one.

global DriverPid := "click" . DllCall("GetCurrentProcessId", "UInt")
global _GCW_PERIOD := 20
; No process carries this number: Windows numbers are multiples of four.
global _GCW_DEAD_PID := 999999
global _GCW := { applied: 0, onApply: 0, isolated: false, writes: true, timings: true, asked: 0,
	launches: [], onLaunch: 0, done: [] }

TimingsGet(Section, Key) {
	if !_GCW.timings
		throw Error("timings unreadable")
	if Section != "gestures" || Key != "worker_result_poll_ms"
		throw Error("no timing named " . Section . "." . Key)
	_GCW.asked += 1
	return _GCW_PERIOD
}
LoggerWarn(Tag, Text, Values*) => _GCW_Say("warned " . Format(Text, Values*))
LoggerError(Tag, Text, Values*) => _GCW_Say("logged " . Format(Text, Values*))
TouchpadRegistryApply() {
	_GCW.applied += 1
	if _GCW.onApply
		_GCW.onApply.Call()
	return true
}
TouchpadRegistrySkipsDeviceRestart(OnDone := 0) {
	if _GCW.isolated
		SetTimer(() => OnDone.Call(true), -1)
	return _GCW.isolated
}
_GestureRestartBuildPsScript(*) => "# é"
GestureRestartRunElevated(ScriptPath, &Pid) {
	Stem := SubStr(ScriptPath, 1, -4)
	Content := FileRead(ScriptPath, "RAW")
	Bytes := ""
	loop Content.Size
		Bytes .= Format("{:02X}", NumGet(Content, A_Index - 1, "UChar"))
	_GCW.launches.Push(SubStr(ScriptPath, -4) . " " . Bytes . " stale="
		. (FileExist(Stem . ".result") || FileExist(Stem . ".result.stage") ? "yes" : "no"))
	if _GCW.onLaunch
		_GCW.onLaunch.Call()
	; This process stands for a worker that is still running.
	Pid := DllCall("GetCurrentProcessId", "UInt")
}
FSDelete(Path) {
	try FileDelete(Path)
	return !FileExist(Path)
}
FSWrite(Path, Content) {
	if _GCW.writes
		FileAppend(Content, Path, "UTF-8-RAW")
	return _GCW.writes
}
FSRead(Path) => FileExist(Path) ? FileRead(Path, "UTF-8") : 0

_GCW_Say(Text) => FileAppend(Text . "`n", "*", "UTF-8")
_GCW_Done(Ok) => _GCW.done.Push(Ok)
_GCW_Click() => _Onboarding_StartGestureAuto(_GCW_Done)
_GCW_Stem(Epoch) => A_Temp . "\ergopti_gesture_config_" . DriverPid . "_" . Epoch
_GCW_Self() => DllCall("GetCurrentProcessId", "UInt")

; Lets the owner's timers run until Arrived, or for some periods without it.
_GCW_Settle(Arrived := 0) {
	Started := A_TickCount
	Limit := Arrived ? Integer(EnvGet("ERGOPTI_TEST_SETTLE_MS")) : 6 * _GCW_PERIOD
	while A_TickCount - Started < Limit && !(Arrived && Arrived.Call())
		Sleep(5) ; host-bound: the owner's SetTimer only fires while this thread sleeps
}

; The state of the slot a click finds, without the fields the case leaves out.
_GCW_Slot(Epoch, Pid, Fields*) {
	global _OnboardingGestureJob
	_OnboardingGestureJob := Map("epoch", Epoch, "pid", Pid, "script", _GCW_Stem(Epoch) . ".ps1",
		"result", _GCW_Stem(Epoch) . ".result", "done", _GCW_Done)
	loop Fields.Length // 2
		_OnboardingGestureJob[Fields[2 * A_Index - 1]] := Fields[2 * A_Index]
	_GCW.done := [], _GCW.launches := [], _GCW.applied := 0, _GCW.asked := 0
}

_GCW_Publish(Epoch, Token := "0") => FileAppend(Token, _GCW_Stem(Epoch) . ".result", "UTF-8-RAW")

_GCW_Told() {
	Text := ""
	for Ok in _GCW.done
		Text .= (A_Index > 1 ? "," : "") . Ok
	return Text == "" ? "nothing" : Text
}

_GCW_Report(Label, Started) => _GCW_Say(Label . ": started=" . Started . " written=" . _GCW.applied
	. " launched=" . _GCW.launches.Length . " told=" . _GCW_Told())

; Delivers what the worker of an epoch wrote, then proves nothing polls it again.
_GCW_Finish(Label, Epoch) {
	global _OnboardingGestureJob
	_GCW_Settle(() => _GCW.done.Length > 0)
	_GCW_Say(Label . ": told=" . _GCW_Told())
	_OnboardingGestureJob["pid"] := _GCW_Self(), _OnboardingGestureJob["done"] := _GCW_Done
	_GCW_Publish(Epoch)
	_GCW_Settle()
	_GCW_Say(Label . ": told in all=" . _GCW_Told())
	_OnboardingGestureJob["pid"] := 0
}

; An idle slot, with files an earlier run left under the same name.
_GCW_Files() {
	global _OnboardingGestureJob := Map("epoch", 0, "pid", 0)
	_GCW_Publish(1)
	FileAppend("half", _GCW_Stem(1) . ".result.stage", "UTF-8-RAW")
	_GCW_Report("idle", _GCW_Click())
	_GCW_Say("worker=" . _GCW.launches[1])
	FileAppend("half", _GCW_Stem(1) . ".result.stage", "UTF-8-RAW")
	_GCW_Publish(1)
	_GCW_Settle(() => _GCW.done.Length > 0)
	_GCW_Say("told=" . _GCW_Told())
	for Suffix in [".ps1", ".result", ".result.stage"]
		_GCW_Say("left" . Suffix . "=" . (FileExist(_GCW_Stem(1) . Suffix) ? "yes" : "no"))
}

_GCW_Refusals() {
	_GCW_Slot(20, 0, "starting", false)
	_GCW.timings := false
	_GCW_Report("no timing", _GCW_Click())
	_GCW.timings := true, _GCW.writes := false
	_GCW_Report("no script", _GCW_Click())
	_GCW.writes := true, _GCW.onLaunch := _GCW_Refuse
	_GCW_Report("refused prompt", _GCW_Click())
	_GCW_Say("left script=" . (FileExist(_GCW_Stem("*.ps1")) ? "yes" : "no"))
	_GCW.onLaunch := 0
	_GCW_Report("next click", _GCW_Click())
}
_GCW_Refuse() {
	throw Error("elevation refused")
}

_GCW_Isolated() {
	_GCW.isolated := true
	Started := _GCW_Click()
	_GCW_Settle(() => _GCW.done.Length > 0)
	_GCW_Report("isolated", Started)
}

_GCW_Earlier() {
	_GCW_Slot(30, 0, "starting", true)
	_GCW_Report("starting", _GCW_Click())
	_GCW_Slot(40, _GCW_Self(), "starting", false)
	_GCW_Report("running", _GCW_Click())
	_GCW_Say("running: polls armed=" . _GCW.asked)
	_GCW_Slot(50, _GCW_DEAD_PID, "starting", false)
	_GCW_Report("vanished", _GCW_Click())
	_GCW_Slot(60, _GCW_Self())
	_GCW_Publish(60)
	_GCW_Report("finished", _GCW_Click())
}

_GCW_Paused() {
	_GCW_Slot(70, _GCW_Self(), "starting", false)
	_GCW_Publish(70)
	Suspend(true)
	_GCW_Report("paused", _GCW_Click())
	_GCW_Settle()
	_GCW_Say("still paused: told=" . _GCW_Told())
	Suspend(false)
	_GCW_Finish("resumed", 70)
}

; The elevation prompt stays open for several polls before the worker starts.
_GCW_SlowPrompt() {
	_GCW_Slot(80, 0, "starting", false)
	_GCW.onLaunch := () => _GCW_Settle(() => _GCW.asked >= 3)
	_GCW_Report("slow prompt", _GCW_Click())
	_GCW_Publish(81)
	_GCW_Finish("accepted", 81)
}

; Another click, or an abort, handled while the first one is still at work.
_GCW_Overtaken() {
	_GCW_Slot(90, 0, "starting", false)
	_GCW.onApply := () => _GCW_Slot(95, _GCW_Self(), "starting", false)
	_GCW_Report("overtaken", _GCW_Click())
	_GCW.onApply := 0
	for Label, Overtake in Map("aborted", () => _OnboardingGestureJob["starting"] := false,
		"replaced", () => _GCW_Slot(200, 0, "starting", true),
		"unmarked", () => _OnboardingGestureJob.Delete("starting")) {
		_GCW_Slot(100 + 10 * A_Index, 0, "starting", false)
		_GCW.onLaunch := Overtake
		Said := "published"
		try _GCW_Click()
		catch as Err
			Said := Err.Message
		_GCW_Say(Label . ": " . Said . " pid=" . _OnboardingGestureJob["pid"])
	}
}

; A timer's error ends the child with its reason instead of a waiting dialog.
OnError((Failure, *) => (_GCW_Say("failed " . Failure.Message), ExitApp(1)))
_GCW_Run(Mode) {
	try %"_GCW_" . Mode%()
	catch Any as Failure
		_GCW_Say("threw=" . Failure.Message)
	try FileDelete(A_Temp . "\ergopti_gesture_config_" . DriverPid . "_*")
	ExitApp(0)
}

_GCW_Run(A_Args[1])
