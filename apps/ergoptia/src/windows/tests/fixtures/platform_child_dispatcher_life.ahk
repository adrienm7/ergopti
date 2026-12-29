; tests/fixtures/platform_child_dispatcher_life.ahk

; ==============================================================================
; MODULE: Hook Dispatcher Life Fixture
; DESCRIPTION:
; Loads hook_dispatcher.ahk with every log line kept, and a described input hook,
; hotkeys and window messages that can be refused, so a start that fails half-way
; and what a fresh dispatcher holds can be read.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\core\logger\engine\wall_clock.ahk
#Include %A_LineFile%\..\..\..\platform\input\hook_dispatcher.ahk

global _DriverBootPhase := "ready"
global Refused := Map(), Counts := Map(), Begun := 0

Hotkey(Key, Action, Options := "") {
	if (Options == "Off")
		Out("off " . Key)
}
OnMessage(Number, Callback, MaxThreads := 1) {
	Out("message " . Number . " " . (HasMethod(Callback, "Call") ? "callback" : Callback) . " " . MaxThreads)
	if (MaxThreads != 0 && Refused.Has(Number))
		throw Error("no such message")
}
ErgoptiGlobalErrorHandler(Err, Mode) => Out("escalated " . Err.Message)
PerfCount(Name, Amount := 1) => Counts[Name] := Counts.Get(Name, 0) + 1
PerfStage_Begin() {
	global Begun
	Begun += 1
	return 0
}
PerfElapsedUs(Start) => 1
HotPath_Now() => 77
HotPath_LogIfSlow(Label, Start) => PerfCount("closed " . Label . " from " . Start)
TapHoldTrackKeyDownByScancode(VK, SC) => 0
TapHoldTrackKeyUpByScancode(VK, SC) => 0
TapHoldTrackOtherKeyActivityByScancode(VK, SC) => 0
TapHoldTrackAltGrLCtrl(VK, SC) => 0
TapHoldTrackScrollCancel() {
	if Refused.Has("scroll")
		throw Error(Refused["scroll"])
}
TapHoldTrackActivityCancel(Key, Reason) => Out("cancel <" . Key . "> " . Reason)

; The driver's own lines, without their time.
Sink(Line) {
	if InStr(Line, "[HookDispatcher]")
		Out(RegExReplace(Line, "^\S+ \S+ ", ""))
}
Verbose(Level := "DEBUG") {
	global LOGGER_MIN_LEVEL := Level
	_LoggerRefreshFastFlags()
}

; The input hook the dispatcher gets: a real one that is never started.
global HOOK := InputHook("V")
HOOK.DefineProp("KeyOpt", {Call: (Self, Keys, Options) => Out("hook keys " . Keys . " " . Options)})
HOOK.DefineProp("Start", {Call: (Self) => Out("hook start")})
HOOK.DefineProp("Stop", {Call: (Self) => Out("hook stop")})
InputHook.DefineProp("Call", {Call: MakeHook})
MakeHook(Self, Options) {
	Out("hook " . Options)
	if Refused.Has("hook")
		throw Error("no hook")
	return HOOK
}

; Every reference the dispatcher holds, "0" for none.
Held() {
	Text := ""
	for Name in ["_ih", "_hk_ldown", "_hk_lup", "_hk_rdown", "_hk_rup", "_hk_mdown", "_hk_mup", "_hk_x1down", "_hk_x1up",
			"_hk_x2down", "_hk_x2up", "_hk_wup", "_hk_wdn", "_hk_wright", "_hk_wleft", "_wheel_msg_cb"]
		Text .= IsObject(HookDispatcher.%Name%) ? "x" : HookDispatcher.%Name%
	return Text . " " . HookDispatcher._started
}

Fresh() {
	Out(Held())
	Out(HookDispatcher._last_wheel_msg_log_tick . " " . HookDispatcher._last_wheel_tick)
	HookDispatcher.Stop()
	Out("nothing to stop")
}

Life() {
	HookDispatcher.Register("probe", Named)
	Out(HookDispatcher.Start() . " " . Held())
	HookDispatcher.Stop()
	Out(Held())
}

; An input hook left by a start that failed after it is used again, then stopped.
Halfway() {
	HookDispatcher._ih := HOOK
	Out(HookDispatcher.Start())
	HookDispatcher._started := false, HookDispatcher._wheel_msg_cb := false
	HookDispatcher.Stop()
	Out(Held())
	HookDispatcher._wheel_msg_cb := (*) => 0
	HookDispatcher.Stop()
	Out(Held())
}

RefusedStarts() {
	Refused["hook"] := true
	Out(HookDispatcher.Start() . " " . Held())
	Refused.Delete("hook"), Refused[0x020E] := true
	Out(HookDispatcher.Start() . " " . HookDispatcher._started . HookDispatcher._wheel_msg_cb)
}

Named(*) => 0
Costs() {
	Verbose("INFO")
	HookDispatcher.Register("probe", Named)
	HookDispatcher.Register("probe", Named.Bind(1))
	HookDispatcher.Register("probe", Named.Bind(2), "owner")
	Sampled(1), Sampled(6), Sampled(1), Sampled(8)
	Sampled(Times) {
		loop Times
			HookDispatcher.Dispatch("probe")
		Out("timed " . Counts.Get("hook.sub_samples.probe.owner", 0))
	}
	for Name, Count in Counts
		Out(Name . " " . Count)
	Out("clock readings " . Begun)
	Counts.Clear()
	for Times in [1, 6, 1] {
		loop Times
			HookDispatcher._OnKeyDown(0, 65, 30)
		Out("timed " . Counts.Get("hook.keydown_pre_samples", 0))
	}
	HookDispatcher._OnKeyUp(0, 65, 30)
	HookDispatcher._OnChar(0, "a")
	for Name, Count in Counts
		Out(Name . " " . Count)
	Out("clock readings " . (Begun - 6))
}

; A subscriber named before a stop, then registered again without a name.
Renamed() {
	Verbose("INFO")
	HookDispatcher.Register("probe", Named, "Owner")
	HookDispatcher._started := true
	HookDispatcher.Stop()
	Counts.Clear()
	HookDispatcher.Register("probe", Named)
	loop 8
		HookDispatcher.Dispatch("probe")
	for Name, Count in Counts
		Out(Name . " " . Count)
}

; A record the log would not keep is not even built.
Silent() {
	Verbose("INFO")
	for Edge in ["Up", "Down", "Right", "Left"] {
		Before := LoggerVolume()["dropped"]
		HookDispatcher.%"_OnWheel" . Edge%()
		Out(Edge . " " . (LoggerVolume()["dropped"] - Before))
	}
}

Subscribers() {
	First := (*) => Out("first"), Second := (*) => Out("second")
	HookDispatcher.Register("probe", First)
	HookDispatcher.Register("probe", Second)
	HookDispatcher.Unregister("probe", First)
	HookDispatcher.Dispatch("probe")
	Suspend(true)
	HookDispatcher.Dispatch("probe")
	Suspend(false)
	Out("paused")
	global _DriverBootPhase := "starting"
	Fail(Text, *) {
		throw Error(Text)
	}
	HookDispatcher.Register("ab", Fail.Bind("c"))
	HookDispatcher.Register("a", Fail.Bind("bc"))
	HookDispatcher.Dispatch("ab")
	HookDispatcher.Dispatch("a")
	HookDispatcher._TrackFault("ab", Error("c"))
	HookDispatcher._TrackFault("a", Error("bc"))
}

Wheels() {
	Verbose()
	for Edge in ["Up", "Down", "Right", "Left", "Message"] {
		HookDispatcher._last_wheel_tick := 0
		Refused["scroll"] := "no tracker on " . Edge
		HookDispatcher.%"_OnWheel" . Edge%(0, 0, 0, 0)
		Out(Edge . " " . HookDispatcher.WasWheelRecently(10000))
	}
	HookDispatcher._OnWheelMessage(0, 0, 0, 0)
	Verbose("INFO")
	HookDispatcher._last_wheel_msg_log_tick := 5
	HookDispatcher._OnWheelMessage(0, 0, 0, 0)
	Out("last recorded " . HookDispatcher._last_wheel_msg_log_tick)
	HookDispatcher._OnLDown()
}

LoggerSetTestSink(Sink)
Verbose()
ChildMain(Map("fresh", Fresh, "life", Life, "halfway", Halfway, "refused", RefusedStarts, "costs", Costs,
	"subscribers", Subscribers, "wheels", Wheels, "renamed", Renamed, "silent", Silent))
