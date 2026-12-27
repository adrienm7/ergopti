; tests/unit/shortcuts/engine/test_win_keepawake_session.ahk

; ==============================================================================
; MODULE: Keep-Awake Session Steps (Windows)
; DESCRIPTION:
; The activity simulation from start to stop: what it arms, what each tick moves,
; and that the first key, click or mouse move of the user ends it. Timers,
; hotkeys, the input hook and the cursor are recorded, so no case moves the
; pointer or listens to the keyboard.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/native_calls.ahk





; ===================================
; ===================================
; ======= 1/ Recorded desktop =======
; ===================================
; ===================================

; A cancellation hook that records what the session does with it.
class _WKA_Hook {
	__New(Rig, Options := "") {
		this.Rig := Rig
		this.Options := Options
	}
	KeyOpt(Keys, Flags) {
		this.Rig.Events.Push("keyopt " . Keys . " " . Flags)
	}
	Start() {
		this.Rig.Events.Push("hook start " . this.Options)
		this.Rig.Step("start")
	}
	Stop() {
		this.Rig.Events.Push("hook stop critical=" . (A_IsCritical ? 1 : 0))
		this.Rig.Step("stop")
	}
}

; The desktop one keep-awake case sees.
class _WKA_Rig {
	__New() {
		this.Events := []
		this.X := 500, this.Y := 600
		this.Now := 90000
		this.Held := ""
		this.Draws := []
		this.On := Map()
		this.Hooks := []
		this.Notices := true
		this.Credited := 1
	}
	; Runs what the case wrote for a moment of the session.
	Step(Name) {
		if this.On.Has(Name)
			this.On[Name].Call()
	}
	Name(Fn) {
		for _, Known in [StopActivitySimulation, SimulateActivity, AwakeCheckMouseMoved,
				AwakeReturnToOrigin, AwakeCancelOnMouse, AwakeCancelOnKeypress]
			if Fn == Known
				return Known.Name
		return "other"
	}
	Timer(Fn, Period) {
		this.Events.Push("timer " . this.Name(Fn) . " " . Period)
	}
	Bind(Key, Fn, Mode) {
		this.Events.Push("hotkey " . Key . " " . this.Name(Fn) . " " . Mode)
		this.Step("hotkey")
	}
	Move(X, Y) {
		this.Events.Push("move " . X . " " . Y)
	}
	Draw(Low, High) {
		this.Events.Push("random " . Low . " " . High)
		return this.Draws.Length ? this.Draws.RemoveAt(1) : High
	}
	Notify(Message, Options) {
		if !this.Notices
			throw Error("no tray")
		this.Events.Push("notice " . Message . "|" . Options["title"])
	}
	Create(Options) {
		Hook := _WKA_Hook(this, Options)
		this.Hooks.Push(Hook)
		return Hook
	}
	Credit(Duration) {
		this.Events.Push("credit " . Duration)
		if this.Credited == "throws"
			throw Error("journal closed")
		return this.Credited
	}
	Log(Level) {
		return (Category, *) => this.Events.Push("log " . Level . " " . Category)
	}
	Text() {
		Out := ""
		for _, Event in this.Events
			Out .= Event . "`n"
		return Out
	}
}

_WKA_List(Values) {
	Out := ""
	for _, Value in Values
		Out .= Value . "`n"
	return Out
}

; Runs Body on a recorded desktop with the shared timings set to known values,
; then restores the session state the suite had.
_WKA_With(Body) {
	global _TimingsCache, ActivitySimulation, AwakeInputHook, AwakeOriginX, AwakeOriginY, AwakeStartedTick
	if !IsSet(ActivitySimulation)
		ActivitySimulation := false
	AssertFalse(ActivitySimulation, "the keep-awake tests require an idle production state")
	Assert(!IsObject(AwakeInputHook), "the keep-awake tests require no live cancellation hook")
	Rig := _WKA_Rig()
	Section := _TimingsCache["keep_awake"]
	Saved := Section.Clone()
	SavedX := AwakeOriginX, SavedY := AwakeOriginY, SavedTick := AwakeStartedTick
	Suspended := A_IsSuspended
	Section["jitter_px"] := 3, Section["tick_min_ms"] := 111, Section["tick_max_ms"] := 222
	Section["mouse_check_poll_ms"] := 33, Section["return_delay_ms"] := 44
	Doubles := [
		[SetTimer, ObjBindMethod(Rig, "Timer")], [Hotkey, ObjBindMethod(Rig, "Bind")],
		[MCGetPos, (*) => Map("x", Rig.X, "y", Rig.Y)], [MCSetPos, ObjBindMethod(Rig, "Move")],
		[Random, ObjBindMethod(Rig, "Draw")], [InputHook, ObjBindMethod(Rig, "Create")],
		[SendFinalResult, (Text, *) => Rig.Events.Push("send " . Text)],
		[NotifierSend, ObjBindMethod(Rig, "Notify")], [KL_RecordAwakeSession, ObjBindMethod(Rig, "Credit")],
		[GetKeyState, (Key, *) => Key == Rig.Held],
		[LoggerInfo, Rig.Log("info")], [LoggerWarn, Rig.Log("warn")], [LoggerError, Rig.Log("error")]
	]
	try {
		NativeCalls_With([["Kernel32\GetTickCount64", (*) => Rig.Now]],
			() => UpdaterDoubles_With(Doubles, () => Body.Call(Rig)))
	} finally {
		if A_IsSuspended != Suspended
			Suspend(Suspended)
		for Key, Value in Saved
			Section[Key] := Value
		ActivitySimulation := false
		AwakeInputHook := ""
		AwakeOriginX := SavedX, AwakeOriginY := SavedY, AwakeStartedTick := SavedTick
	}
}

_WKA_Disarmed() => [
	"timer StopActivitySimulation 0", "timer SimulateActivity 0", "timer AwakeCheckMouseMoved 0",
	"timer AwakeReturnToOrigin 0", "hotkey ~*$LButton AwakeCancelOnMouse Off",
	"hotkey ~*$RButton AwakeCancelOnMouse Off", "hotkey ~*$MButton AwakeCancelOnMouse Off"]

_WKA_EndNotice() => "notice " . t("shortcuts.keep_awake_ended") . "|" . t("keepawake.title")

; Puts the session state a running keep-awake has, without arming anything.
_WKA_Running(Rig) {
	global ActivitySimulation, AwakeInputHook, AwakeStartedTick, AwakeOriginX, AwakeOriginY
	ActivitySimulation := true
	AwakeInputHook := _WKA_Hook(Rig)
	AwakeStartedTick := Rig.Now - 1500
	AwakeOriginX := Rig.X, AwakeOriginY := Rig.Y
}





; ========================
; ========================
; ======= 2/ Start =======
; ========================
; ========================

_WKA_Armed() => ["random 111 222", "timer SimulateActivity 222",
	"hotkey ~*$LButton AwakeCancelOnMouse On", "hotkey ~*$RButton AwakeCancelOnMouse On",
	"hotkey ~*$MButton AwakeCancelOnMouse On"]

_WKA_Start(Rig) {
	global ActivitySimulation, AwakeStartedTick, AwakeOriginX, AwakeOriginY, AwakeInputHook
	AssertEqual(true, StartActivitySimulation())
	AssertEqual(true, ActivitySimulation)
	AssertEqual(90000, AwakeStartedTick)
	AssertEqual(500, AwakeOriginX)
	AssertEqual(600, AwakeOriginY)
	Expected := _WKA_Armed()
	Expected.Push("timer AwakeCheckMouseMoved 33", "keyopt {All} N", "hook start V L0 I", "log info shortcuts",
		"notice " . t("keepawake.started") . "|" . t("keepawake.title"))
	AssertEqual(_WKA_List(Expected), Rig.Text())
	Hook := Rig.Hooks[1]
	AssertTrue(AwakeInputHook == Hook, "the session owns the hook it started")
	AssertTrue(Hook.OnChar == AwakeCancelOnKeypress && Hook.OnKeyDown == AwakeCancelOnKeypress,
		"a character and a key press both cancel")
	Rig.Events := []
	AssertEqual(true, StartActivitySimulation(), "a running session is not restarted")
	AssertEqual("", Rig.Text())
}
Test("keep-awake: a start arms the tick, the mouse buttons, the movement check and the keys",
	_WKA_With.Bind(_WKA_Start))

_WKA_StartWithoutNotice(Rig) {
	Rig.Notices := false
	AssertEqual(true, StartActivitySimulation())
}
Test("keep-awake: a start stands when its notice cannot be shown", _WKA_With.Bind(_WKA_StartWithoutNotice))

_WKA_StartForgetsTheLastMove(Rig) {
	global ActivitySimulation
	_WKA_Running(Rig)
	SimulateActivity()
	StopActivitySimulation(false)
	Rig.X := 2000
	AssertEqual(true, StartActivitySimulation())
	Rig.Events := []
	SimulateActivity()
	AssertTrue(ActivitySimulation, "the new session's first tick stops nothing")
	AssertTrue(InStr(Rig.Text(), "move ") > 0, Rig.Text())
}
Test("keep-awake: a new start does not compare with the previous session's pointer",
	_WKA_With.Bind(_WKA_StartForgetsTheLastMove))

; The session's length is read from the 64-bit tick, which does not wrap.
_WKA_StartReadsTheWideTick(Rig) {
	Types := []
	Tick(ReturnType := "none") {
		Types.Push(ReturnType)
		return Rig.Now
	}
	NativeCalls_With([["Kernel32\GetTickCount64", Tick]], StartActivitySimulation)
	AssertEqual(1, Types.Length)
	AssertEqual("Int64", Types[1])
}
Test("keep-awake: a start notes its time on the clock that never wraps",
	_WKA_With.Bind(_WKA_StartReadsTheWideTick))

_WKA_StartSuspended(Rig) {
	global ActivitySimulation
	Suspend(true)
	AssertEqual(false, StartActivitySimulation())
	AssertEqual(false, ActivitySimulation)
	AssertEqual("", Rig.Text())
}
Test("keep-awake: a paused driver starts no session", _WKA_With.Bind(_WKA_StartSuspended))

_WKA_StartRefused(Moment, How, Rig) {
	global ActivitySimulation, AwakeInputHook
	Rig.On[Moment] := How
	AssertEqual(false, StartActivitySimulation())
	AssertEqual(false, ActivitySimulation)
	Text := Rig.Text()
	AssertTrue(InStr(Text, "log info shortcuts`ncredit 0") > 0, "the aborted session is stopped: " . Text)
	AssertFalse(InStr(Text, "notice "), "an aborted start shows no notice")
	if Moment == "hotkey" {
		AssertFalse(InStr(Text, "timer AwakeCheckMouseMoved 33"), Text)
		AssertFalse(InStr(Text, "hook start"), Text)
	} else
		AssertTrue(InStr(Text, "hook start") > 0 && InStr(Text, "hook stop") > 0, Text)
	AssertEqual(How == _WKA_Pause ? 0 : 1, _WKA_Errors(Text), "an arming failure is logged: " . Text)
	Assert(!IsObject(AwakeInputHook), "no observer stays behind")
}
_WKA_Pause() => Suspend(true)
_WKA_Fail() {
	throw Error("refused")
}
_WKA_Errors(Text) {
	StrReplace(Text, "log error shortcuts", "", true, &Count)
	return Count
}
for _WKA_Index, _WKA_Case in [["hotkey", _WKA_Fail], ["hotkey", _WKA_Pause], ["start", _WKA_Fail],
		["start", _WKA_Pause]]
	Test("keep-awake: a start stopped half-way leaves nothing armed " . _WKA_Index,
		_WKA_With.Bind(_WKA_StartRefused.Bind(_WKA_Case[1], _WKA_Case[2])))

_WKA_StartWithStaleHook(Rig) {
	global AwakeInputHook, ActivitySimulation
	Stale := _WKA_Hook(Rig)
	AwakeInputHook := Stale
	Rig.On["stop"] := _WKA_Fail
	AssertEqual(false, StartActivitySimulation())
	AssertEqual(false, ActivitySimulation)
	AssertTrue(AwakeInputHook == Stale, "the live observer stays owned for a retry")
	AssertEqual(_WKA_List(["hook stop critical=1", "log error shortcuts", "log error shortcuts"]), Rig.Text())
	Rig.On := Map()
	Rig.Events := []
	AssertEqual(true, StartActivitySimulation())
	AssertEqual("hook stop critical=1", Rig.Events[1], "the old observer is stopped first")
	AssertTrue(AwakeInputHook == Rig.Hooks[1])
}
Test("keep-awake: a start waits for the previous key observer to stop", _WKA_With.Bind(_WKA_StartWithStaleHook))





; ==================================
; ==================================
; ======= 3/ Stop and credit =======
; ==================================
; ==================================

_WKA_Stop(Rig) {
	global ActivitySimulation, AwakeInputHook
	_WKA_Running(Rig)
	AssertEqual(true, StopActivitySimulation())
	AssertEqual(false, ActivitySimulation)
	AssertEqual("", AwakeInputHook)
	Expected := _WKA_Disarmed()
	Expected.Push("hook stop critical=1", "log info shortcuts", "credit 1500", _WKA_EndNotice())
	AssertEqual(_WKA_List(Expected), Rig.Text())
	AssertFalse(A_IsCritical, "the caller's interruptibility is restored")
	Rig.Events := []
	AssertEqual(true, StopActivitySimulation())
	AssertEqual(_WKA_List(_WKA_Disarmed()), Rig.Text(), "an idle stop says and credits nothing")
}
Test("keep-awake: a stop disarms everything, credits the session and says it ended", _WKA_With.Bind(_WKA_Stop))

_WKA_StopQuiet(Rig) {
	_WKA_Running(Rig)
	Rig.On["stop"] := _WKA_Fail
	AssertEqual(false, StopActivitySimulation(false), "a refused observer stop is reported to the caller")
	Text := Rig.Text()
	AssertFalse(InStr(Text, "notice "))
	AssertTrue(InStr(Text, "credit 1500") > 0, Text)
}
Test("keep-awake: a silent stop reports an observer it could not stop", _WKA_With.Bind(_WKA_StopQuiet))

_WKA_HookReplacedDuringStop(Rig) {
	global AwakeInputHook
	First := _WKA_Hook(Rig), Second := _WKA_Hook(Rig)
	AwakeInputHook := First
	Rig.On["stop"] := () => AwakeInputHook := Second
	AssertEqual(true, AwakeStopCancellationHook())
	AssertTrue(AwakeInputHook == Second, "a successor's observer is not forgotten")
	AwakeInputHook := ""
	Rig.Events := []
	AssertEqual(true, AwakeStopCancellationHook())
	AssertEqual("", Rig.Text())
}
Test("keep-awake: stopping one observer keeps its successor", _WKA_With.Bind(_WKA_HookReplacedDuringStop))

_WKA_Credit(Rig) {
	global AwakeStartedTick
	for _, Row in [[1, true, 85000, "credit 5000`n"], [0, false, 85000, "credit 5000`nlog warn shortcuts`n"],
			["throws", false, 85000, "credit 5000`nlog warn shortcuts`n"], [1, true, 90007, "credit 0`n"]] {
		Rig.Events := []
		Rig.Credited := Row[1]
		AssertEqual(Row[2], AwakeCreditSession(Row[3]))
		AssertEqual(Row[4], Rig.Text())
	}
}
Test("keep-awake: a session is credited with its length, a refusal is logged", _WKA_With.Bind(_WKA_Credit))

_WKA_Toggle(Rig) {
	global ActivitySimulation
	Asked := []
	Mode(Start, Stop, Active) {
		Asked.Push(Start == StartActivitySimulation && Stop == StopActivitySimulation)
		ActivitySimulation := false
		Asked.Push(Active.Call())
		ActivitySimulation := true
		Asked.Push(Active.Call())
		return "toggled"
	}
	UpdaterDoubles_With([[AutoClickToggleMode, Mode]], () => AssertEqual("toggled", ToggleActivitySimulation()))
	AssertEqual(true, Asked[1])
	AssertEqual(false, Asked[2])
	AssertEqual(true, Asked[3])
}
Test("keep-awake: the shortcut toggles the running session", _WKA_With.Bind(_WKA_Toggle))





; ========================
; ========================
; ======= 4/ Ticks =======
; ========================
; ========================

_WKA_TickMoves(Rig) {
	global ActivitySimulation
	SimulateActivity(true)
	AssertEqual("", Rig.Text(), "a reset moves nothing")
	SimulateActivity()
	AssertEqual("", Rig.Text(), "an idle session moves nothing")
	_WKA_Running(Rig)
	Rig.Draws := [2, -1]
	SimulateActivity()
	AssertEqual(_WKA_List(["random -3 3", "random -3 3", "move 502 599", "send {VKFF}",
		"timer AwakeReturnToOrigin -44", "random 111 222", "timer SimulateActivity 222"]), Rig.Text())
	Suspend(true)
	Rig.Events := []
	SimulateActivity()
	AssertEqual("", Rig.Text(), "a paused driver moves nothing")
}
Test("keep-awake: a tick moves the pointer around its origin and returns it", _WKA_With.Bind(_WKA_TickMoves))

; The second tick finds the pointer DX,DY away from where the first one left it.
_WKA_SecondTick(DX, DY, Stops, Rig) {
	global ActivitySimulation
	SimulateActivity(true)
	_WKA_Running(Rig)
	Rig.Draws := [2, -1]
	SimulateActivity()
	Rig.X := 502 + DX, Rig.Y := 599 + DY
	Rig.Events := []
	SimulateActivity()
	AssertEqual(!Stops, ActivitySimulation)
	AssertEqual(Stops, !InStr(Rig.Text(), "move "), Rig.Text())
}
for _WKA_Index, _WKA_Case in [[3, 0, false], [-3, 0, false], [0, 3, false], [0, -3, false],
		[4, 0, true], [-4, 0, true], [0, 4, true], [0, -4, true]]
	Test("keep-awake: a tick stops once the user moved the pointer " . _WKA_Index,
		_WKA_With.Bind(_WKA_SecondTick.Bind(_WKA_Case[1], _WKA_Case[2], _WKA_Case[3])))

_WKA_RestartForgetsTheLastMove(Rig) {
	global ActivitySimulation
	SimulateActivity(true)
	_WKA_Running(Rig)
	SimulateActivity()
	SimulateActivity(true)
	Rig.X := 2000
	Rig.Events := []
	SimulateActivity()
	AssertTrue(ActivitySimulation)
	AssertTrue(InStr(Rig.Text(), "move ") > 0, "a new session does not compare with the old one")
}
Test("keep-awake: a new session forgets where the previous one left the pointer",
	_WKA_With.Bind(_WKA_RestartForgetsTheLastMove))

; A screen left of the primary one has negative coordinates: -1 is a position.
_WKA_UserMoveFromMinusOne(Rig) {
	global ActivitySimulation
	SimulateActivity(true)
	Rig.X := -1, Rig.Y := -1
	_WKA_Running(Rig)
	Rig.Draws := [0, 0]
	SimulateActivity()
	Rig.X := 900
	Rig.Events := []
	SimulateActivity()
	AssertFalse(ActivitySimulation, "the user's move ends the session")
	AssertFalse(InStr(Rig.Text(), "move "), "the pointer is not pulled back: " . Rig.Text())
}
Test("keep-awake: a user move is seen after a jitter that landed on -1 (keepawake-minus-one-position)",
	_WKA_With.Bind(_WKA_UserMoveFromMinusOne))

_WKA_Return(Rig) {
	AwakeReturnToOrigin()
	AssertEqual("", Rig.Text())
	_WKA_Running(Rig)
	Rig.X := 700
	AwakeReturnToOrigin()
	AssertEqual("move 500 600`n", Rig.Text())
	Rig.Events := []
	Suspend(true)
	AwakeReturnToOrigin()
	AssertEqual("", Rig.Text())
}
Test("keep-awake: the pointer goes back to where the session found it", _WKA_With.Bind(_WKA_Return))

_WKA_Poll(DX, DY, Queued, Rig) {
	_WKA_Running(Rig)
	Rig.X := 500 + DX, Rig.Y := 600 + DY
	AwakeCheckMouseMoved()
	AssertEqual(Queued ? "timer StopActivitySimulation -1`n" : "", Rig.Text())
}
for _WKA_Index, _WKA_Case in [[0, 0, false], [3, 3, false], [-3, -3, false], [4, 0, true], [-4, 0, true],
		[0, 4, true], [0, -4, true]]
	Test("keep-awake: the movement check ends the session past the jitter radius " . _WKA_Index,
		_WKA_With.Bind(_WKA_Poll.Bind(_WKA_Case[1], _WKA_Case[2], _WKA_Case[3])))

_WKA_PollIdle(Rig) {
	Rig.X := 9000
	AwakeCheckMouseMoved()
	_WKA_Running(Rig)
	Rig.X := 9999
	Suspend(true)
	AwakeCheckMouseMoved()
	AssertEqual("", Rig.Text())
}
Test("keep-awake: the movement check is quiet when idle or paused", _WKA_With.Bind(_WKA_PollIdle))
