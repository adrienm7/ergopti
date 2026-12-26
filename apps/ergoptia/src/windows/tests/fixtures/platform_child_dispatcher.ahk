; tests/fixtures/platform_child_dispatcher.ahk

; ==============================================================================
; MODULE: Hook Dispatcher Fixture
; DESCRIPTION:
; Loads hook_dispatcher.ahk over recorders for the hotkey and message bindings,
; the logger, the profiler, the key state and the tap-hold trackers, so every
; bound native callback can be fired by hand and no hotkey is installed.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\core\logger\engine\wall_clock.ahk
#Include %A_LineFile%\..\..\..\platform\input\hook_dispatcher.ahk

global _DriverBootPhase := "ready"
global Bound := Map(), Order := [], Messages := Map()
global State := Map("debug", false, "throws", false, "input", 0, "cancel", "", "counts", Map(), "events", "")

Hotkey(Key, Action, Options := "") {
	global Bound, Order
	if (Options == "Off") {
		Out("off " . Key . " " . (Bound.Has(Key) && Bound[Key] == Action ? "own" : "other"))
		return
	}
	if (Key == "~*NotAKey")
		throw ValueError("no such key")
	Bound[Key] := Action
	Order.Push(Key . " " . Options)
}
OnMessage(Number, Callback, MaxThreads := 1) {
	global Messages
	if (MaxThreads == 0)
		Out("message off " . Format("0x{:04X}", Number) . " " . (Messages[Number] == Callback ? "own" : "other"))
	else
		Messages[Number] := Callback
}
; The real logger and key state come with the dispatcher; their lines are read
; back through the logger's test sink, the message part only.
Sink(Line) {
	if RegExMatch(Line, "(WARNING|ERROR)", &Level) || (State["debug"] && InStr(Line, "wheel message"))
		Out(RegExReplace(Line, "^.*\[HookDispatcher\]\s*", ""))
}
ErgoptiGlobalErrorHandler(Err, Mode) => Out("escalated " . Err.Message . " " . Mode)
PerfCount(Name, Amount := 1) => State["counts"][Name] := State["counts"].Get(Name, 0) + 1
PerfStage_Begin() => 0
PerfElapsedUs(Start) => 1
HotPath_Now() => 0
HotPath_LogIfSlow(*) => 0
Tracker() {
	if State["throws"]
		throw Error("tracker down")
}
TapHoldTrackKeyDownByScancode(VK, SC) => Tracker()
TapHoldTrackKeyUpByScancode(VK, SC) => Tracker()
TapHoldTrackOtherKeyActivityByScancode(VK, SC) => Tracker()
TapHoldTrackAltGrLCtrl(VK, SC) => Tracker()
TapHoldTrackScrollCancel() => Tracker()
TapHoldTrackActivityCancel(Key, Reason) {
	State["cancel"] := Reason
	Tracker()
}

Heard(Name, *) {
	State["events"] .= " " . Name
}
Listen() {
	for Name in ["keyboard_char", "keyboard_down", "keyboard_up", "mouse_ldown", "mouse_lup", "mouse_rdown",
			"mouse_rup", "mouse_mdown", "mouse_mup", "mouse_x1down", "mouse_x2down", "mouse_wup", "mouse_wdn",
			"mouse_wright", "mouse_wleft"]
		HookDispatcher.Register(Name, Heard.Bind(Name))
}
Fire(Label, Callback, Args*) {
	State["events"] := "", State["cancel"] := ""
	Before := KS_GetPhysicalInputGeneration()
	Callback.Call(Args*)
	State["input"] := KS_GetPhysicalInputGeneration() - Before
	Out(Label . " ->" . State["events"] . " input=" . State["input"] . " cancel=<" . State["cancel"] . ">")
}
Mouse() {
	Listen()
	Out(HookDispatcher.Start())
	for Entry in Order
		Out("on " . Entry)
	for Entry in Order {
		Key := SubStr(Entry, 1, InStr(Entry, " ", , -1) - 1)
		Fire(Key, Bound[Key], Key)
	}
	Out(HookDispatcher.Start())
	Out(Messages.Count . " " . Messages.Has(0x020A) . Messages.Has(0x020E))
	Fire("message", Messages[0x020A], 0, 0, 0x020A, 0)
	HookDispatcher.Stop()
	Out((HookDispatcher._ih == false) . HookDispatcher._started . " " . HookDispatcher._subscribers.Count)
	HookDispatcher.Stop()
	HookDispatcher._SafeHotkey("~*NotAKey", (*) => 0)
}
Keys() {
	Listen()
	HookDispatcher.Start()
	Hook := HookDispatcher._ih
	Out(Hook.NotifyNonText . " " . Hook.InProgress)
	Fire("char", Hook.OnChar, Hook, "é")
	Fire("down", Hook.OnKeyDown, Hook, 65, 30)
	Fire("up", Hook.OnKeyUp, Hook, 65, 30)
	State["counts"] := Map()
	loop 8
		HookDispatcher._OnKeyDown(Hook, 65, 30)
	Out("sampled " . State["counts"].Get("hook.keydown_pre_samples", 0) . " of " . State["counts"]["hook.keydown"])
}
Faults() {
	State["throws"] := true
	Loop 2 {
		Out("round " . A_Index)
		HookDispatcher._OnKeyDown(0, 65, 30)
		HookDispatcher._OnKeyUp(0, 65, 30)
		HookDispatcher._OnWheelUp()
		HookDispatcher._OnWheelDown()
		HookDispatcher._OnWheelRight()
		HookDispatcher._OnWheelLeft()
		HookDispatcher._OnWheelMessage(0, 0, 0, 0)
		HookDispatcher._OnLDown()
	}
}
Delta() {
	global LOGGER_MIN_LEVEL := "DEBUG"
	_LoggerRefreshFastFlags()
	State["debug"] := true
	for Raw in [120, 0xFF88, 0x7FFF, 0x8000] {
		HookDispatcher._last_wheel_msg_log_tick := 0
		HookDispatcher._OnWheelMessage(Raw << 16, 7, 0x020A, 9)
	}
}
Broken(*) {
	throw Error("subscriber down")
}
Errors() {
	HookDispatcher.Unregister("never registered", Broken)
	HookDispatcher.Register("probe", Broken)
	HookDispatcher.Register("probe", Heard.Bind("survivor"))
	Fire("first", HookDispatcher.Dispatch.Bind(HookDispatcher), "probe")
	Fire("second", HookDispatcher.Dispatch.Bind(HookDispatcher), "probe")
}

LoggerSetTestSink(Sink)
ChildMain(Map("mouse", Mouse, "keys", Keys, "faults", Faults, "delta", Delta, "errors", Errors))
