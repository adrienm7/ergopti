; tests/unit/ai/navigation/test_pointer_watch_ownership.ahk

; ==============================================================================
; MODULE: LLM Pointer Watch Ownership
; DESCRIPTION:
; The pointer watch holds seven dispatcher events, two hotkeys and one timer. It
; holds all of them or none, gives each back with the callback that took it, and
; cancels a prediction on the first pointer travel it samples. These cases check
; each acquisition, each failure on the way back, and each sample.
; ==============================================================================

#Requires AutoHotkey v2.0

global LPWO_EVENTS := "mouse_ldown,mouse_rdown,mouse_mdown,mouse_wup,mouse_wdn,mouse_wleft,mouse_wright"

; A port that logs what it is asked and fails where the case says.
_LPWO_Port(Log, FailOn := Map()) {
	Ask(Entry, Fn) {
		Log.Push([Entry, Fn])
		if FailOn.Has(Entry)
			throw Error(Entry . " refused")
	}
	return Map("register", (Event, Fn) => Ask("+" . Event, Fn), "unregister", (Event, Fn) => Ask("-" . Event, Fn),
		"hotkey", (Key, Fn, Mode) => Ask(Key . " " . Mode, Fn), "timer", (Fn, Period) => Ask("timer " . Period, Fn))
}

_LPWO_Text(Log) {
	Text := ""
	for Entry in Log
		Text .= (Text == "" ? "" : ",") . Entry[1]
	return Text
}

; The whole acquisition, and the whole release a stop performs.
_LPWO_Taken() {
	global LPWO_EVENTS
	return "+" . StrReplace(LPWO_EVENTS, ",", ",+") . ",~XButton1 On,~XButton2 On,timer 50"
}
_LPWO_Released() {
	global LPWO_EVENTS
	return "timer 0,-" . StrReplace(LPWO_EVENTS, ",", ",-") . ",~XButton1 Off,~XButton2 Off"
}





; ====================================
; ====================================
; ======= 1/ Taking and giving =======
; ====================================
; ====================================

_LPWO_StartAndStop() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_PointerWatch_Armed, _LLM_PointerWatch_CleanupPending, _LLM_PointerWatch_LastX, _LLM_PointerWatch_LastY
		global _LLM_PointerWatch_MoveFn, _LLM_PointerWatch_ActivityFn
		_LLM_PointerWatch_LastX := 5, _LLM_PointerWatch_LastY := 6
		Log := []
		AssertEqual(1, _LLM_PointerWatch_Stop(_LPWO_Port(Log))), AssertEqual(0, Log.Length, "nothing taken, nothing to give back")
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := _LLM_PointerWatch_Start(_LPWO_Port(Log)), "taking gives the thread back")
		AssertEqual(1, Answer.Value), AssertEqual(_LPWO_Taken(), _LPWO_Text(Log))
		AssertEqual(1, _LLM_PointerWatch_Armed), AssertEqual(0, _LLM_PointerWatch_CleanupPending)
		AssertFalse(IsSet(_LLM_PointerWatch_LastX) || IsSet(_LLM_PointerWatch_LastY), "an old position is no baseline")
		loop 9
			AssertTrue(Log[A_Index][2] == _LLM_PointerWatch_ActivityFn, "one callback for every event")
		AssertTrue(Log[10][2] == _LLM_PointerWatch_MoveFn, "one for the samples")
		_LBF_Stub(State, "LLM_Bridge_OnPointerActivity", "_LLM_PointerWatch_OnMoveTick")
		Log[1][2].Call("~LButton"), Log[10][2].Call()
		AssertEqual("~LButton", _LBF_Args(State, "LLM_Bridge_OnPointerActivity")[1]), AssertEqual(1, _LBF_Count(State, "_LLM_PointerWatch_OnMoveTick"))
		AssertEqual(1, _LLM_PointerWatch_Start(_LPWO_Port(Log))), AssertEqual(10, Log.Length, "a watch already armed takes nothing more")
		Taken := Log.Clone(), Log.Length := 0
		_LBF_AssertInterruptible(() => Answer.Value := _LLM_PointerWatch_Stop(_LPWO_Port(Log)), "giving back too")
		AssertEqual(1, Answer.Value), AssertEqual(_LPWO_Released(), _LPWO_Text(Log))
		AssertTrue(Log[1][2] == Taken[10][2] && Log[2][2] == Taken[1][2] && Log[10][2] == Taken[1][2], "with the callbacks that took them")
		AssertEqual(0, _LLM_PointerWatch_Armed), AssertEqual(0, _LLM_PointerWatch_CleanupPending)
		AssertFalse(IsSet(_LLM_PointerWatch_MoveFn) || IsSet(_LLM_PointerWatch_ActivityFn))
		Log.Length := 0, _LLM_PointerWatch_Start(_LPWO_Port(Log))
		AssertFalse(Log[1][2] == Taken[1][2] || Log[10][2] == Taken[10][2], "each watch has callbacks of its own")
	}
}
Test("LLM pointer watch: it takes every owner and gives each one back", _LPWO_StartAndStop)

_LPWO_NativeOwners() {
	_LBF_Run(_Body)
	_Body(State) {
		global HookDispatcher, _LLM_PointerWatch_MoveFn, _LLM_PointerWatch_Armed
		_LBF_Stub(State, "Hotkey")
		Register := HookDispatcher.GetOwnPropDesc("Register"), Unregister := HookDispatcher.GetOwnPropDesc("Unregister"), Log := []
		try {
			HookDispatcher.DefineProp("Register", {Call: (Self, Event, Fn, Name := "") => Log.Push(["+" . Event . ":" . Name, Fn])})
			HookDispatcher.DefineProp("Unregister", {Call: (Self, Event, Fn) => Log.Push(["-" . Event, Fn])})
			AssertEqual(1, _LLM_PointerWatch_Start()), AssertEqual(7, Log.Length)
			AssertEqual("+mouse_ldown:LLM", Log[1][1], "the shared dispatcher owns the buttons and the wheel")
			AssertEqual("~XButton1", _LBF_Args(State, "Hotkey")[1]), AssertEqual("On", _LBF_Args(State, "Hotkey")[3]), AssertTrue(_LBF_Args(State, "Hotkey")[2] == Log[1][2])
			AssertEqual(50, _LBF_Args(State, "SetTimer")[2]), AssertTrue(_LBF_Args(State, "SetTimer")[1] == _LLM_PointerWatch_MoveFn)
			Move := _LLM_PointerWatch_MoveFn, State.Calls := []
			AssertEqual(1, _LLM_PointerWatch_Stop()), AssertEqual(14, Log.Length), AssertEqual("-mouse_ldown", Log[8][1])
			AssertTrue(_LBF_Args(State, "SetTimer")[1] == Move), AssertEqual(0, _LBF_Args(State, "SetTimer")[2])
			AssertEqual("~XButton2", _LBF_Args(State, "Hotkey", 2)[1]), AssertEqual("Off", _LBF_Args(State, "Hotkey", 2)[3])
			State.Calls := [], Log.Length := 0
			State.Answers["SetTimer"] := (Fn, Period) => Period ? _LBF_Throw("no timer left") : 0
			AssertEqual("Error: no timer left", _LBF_Raised(() => _LLM_PointerWatch_Start()))
			AssertEqual(0, _LBF_Args(State, "SetTimer", 2)[2], "a timer that may have started is cancelled"), AssertEqual(14, Log.Length)
			AssertEqual(0, _LLM_PointerWatch_Armed)
			State.Answers["SetTimer"] := (Fn, Period) => _LBF_Throw("timer " . Period)
			AssertEqual("Error: Pointer watcher start failed and rollback left cleanup debt: timer 50; timer 0", _LBF_Raised(() => _LLM_PointerWatch_Start()))
			AssertEqual(1, _LLM_PointerWatch_Armed)
		} finally {
			HookDispatcher.DefineProp("Register", Register), HookDispatcher.DefineProp("Unregister", Unregister)
		}
		State.Answers["SetTimer"] := ""
		AssertEqual("ValueError: Pointer watcher teardown only accepts timer cancellation.", _LBF_Raised(() => _LLM_PointerWatch_StopTimer(() => 0, 1)))
	}
}
Test("LLM pointer watch: without a port it uses the shared dispatcher and native timers", _LPWO_NativeOwners)

_LPWO_IncompletePorts() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_PointerWatch_Armed, _LLM_PointerWatch_CleanupPending, _LLM_PointerWatch_MoveFn
		for Name in ["register", "unregister", "hotkey", "timer"] {
			Log := [], Port := _LPWO_Port(Log), Port.Delete(Name)
			AssertEqual("TypeError: Pointer watcher port is missing callable '" . Name . "'.", _LBF_Raised(() => _LLM_PointerWatch_Start(Port)))
			AssertEqual(0, Log.Length), AssertEqual(0, _LLM_PointerWatch_Armed)
			if Name == "register"
				continue
			_LLM_PointerWatch_Armed := true
			AssertEqual("TypeError: Pointer watcher stop port is missing callable '" . Name . "'.", _LBF_Raised(() => _LLM_PointerWatch_Stop(Port)))
			AssertEqual(0, Log.Length), AssertEqual(1, _LLM_PointerWatch_Armed, "a watch that could not be stopped is still armed")
			_LLM_PointerWatch_Armed := false
		}
		Log := [], _LLM_PointerWatch_Armed := true
		AssertEqual(1, _LLM_PointerWatch_Stop(_LPWO_Port(Log))), AssertEqual(0, Log.Length, "without a callback there is nothing to give back")
		_LLM_PointerWatch_Armed := true, _LLM_PointerWatch_MoveFn := () => 0
		_LLM_PointerWatch_Stop(_LPWO_Port(Log)), AssertEqual("timer 0", _LPWO_Text(Log))
		_LLM_PointerWatch_Armed := true, _LLM_PointerWatch_CleanupPending := true
		AssertEqual("Error: Pointer watcher cleanup is pending; Stop must succeed before Start can retry.", _LBF_Raised(() => _LLM_PointerWatch_Start(_LPWO_Port(Log))))
	}
}
Test("LLM pointer watch: an incomplete port or a pending cleanup takes nothing", _LPWO_IncompletePorts)





; ===================================
; ===================================
; ======= 2/ Partial failures =======
; ===================================
; ===================================

_LPWO_FailureAtEachStep() {
	global LPWO_EVENTS
	Steps := StrSplit(_LPWO_Taken(), ","), Undo := []
	; What each step leaves to give back, the last taken first.
	for Index, Step in Steps {
		Given := ""
		for Entry in Undo
			Given .= "," . Entry
		_LBF_Run(_Body.Bind(Index, Step, SubStr(Given, 2), Undo.Clone()))
		if Index < 8
			Undo.InsertAt(1, "-" . SubStr(Step, 2))
		else if Index < 10
			Undo.InsertAt(1, StrReplace(Step, " On", " Off"))
	}
	_Body(Index, Step, Given, Undo, State) {
		global _LLM_PointerWatch_Armed, _LLM_PointerWatch_CleanupPending, _LLM_PointerWatch_MoveFn, _LLM_PointerWatch_ActivityFn
		Log := [], Rollback := Step == "timer 50" ? "timer 0," . Given : Given
		Port := _LPWO_Port(Log, Map(Step, true))
		AssertEqual("Error: " . Step . " refused", _LBF_Raised(() => _LLM_PointerWatch_Start(Port)))
		Log.RemoveAt(1, Index)
		AssertEqual(Rollback, _LPWO_Text(Log), Step . ": only what was taken is given back, last first")
		AssertEqual(0, _LLM_PointerWatch_Armed), AssertEqual(0, _LLM_PointerWatch_CleanupPending)
		AssertFalse(IsSet(_LLM_PointerWatch_MoveFn) || IsSet(_LLM_PointerWatch_ActivityFn))
		if Step == "timer 50"
			Undo.InsertAt(1, "timer 0")
		for Stuck in Undo {
			Log.Length := 0
			AssertEqual("Error: Pointer watcher start failed and rollback left cleanup debt: " . Step . " refused; " . Stuck . " refused",
				_LBF_Raised(_LLM_PointerWatch_Start.Bind(_LPWO_Port(Log, Map(Step, true, Stuck, true)))), Stuck . " cannot be given back")
			AssertEqual(Index + Undo.Length, Log.Length, Stuck . ": the others are")
			AssertEqual(1, _LLM_PointerWatch_Armed), AssertEqual(1, _LLM_PointerWatch_CleanupPending, "what is stuck is still owned")
			AssertTrue(_LLM_PointerWatch_ActivityFn == Log[1][2] && HasMethod(_LLM_PointerWatch_MoveFn, "Call"), "by its own callbacks")
			Log.Length := 0
			AssertEqual(1, _LLM_PointerWatch_Stop(_LPWO_Port(Log)), "a stop retries all of it"), AssertEqual(_LPWO_Released(), _LPWO_Text(Log))
			AssertEqual(0, _LLM_PointerWatch_CleanupPending)
		}
		Previous := Critical("Off")
		try {
			_LBF_Raised(() => _LLM_PointerWatch_Start(Port))
			AssertEqual(0, A_IsCritical, "a failure gives the thread back")
		} finally Critical(Previous)
	}
}
Test("LLM pointer watch: a failure at any step gives back exactly what was taken", _LPWO_FailureAtEachStep)





; ==============================
; ==============================
; ======= 3/ The samples =======
; ==============================
; ==============================

_LPWO_Samples() {
	for Row in [[1, 2, 1, 2, false], [1, 2, 2, 2, true], [1, 2, 1, 3, true], [1, 2, 3, 4, true], [0, 0, 0, 0, false], [-1, 0, 1, 0, true]]
		AssertEqual(Row[5], _LLM_PointerMoved(Row[1], Row[2], Row[3], Row[4]) ? true : false, "case " . A_Index)
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_PointerWatch_LastX, _LLM_PointerWatch_LastY
		Cursor := {X: 100, Y: 200, Reads: 0}
		_LBF_Stub(State, "LLM_Bridge_HasActivePredictionWork", "LLM_Bridge_OnPointerActivity")
		_LBF_StubDirect(State, "MouseGetPos", (Self, &X, &Y) => (Cursor.Reads += 1, X := Cursor.X, Y := Cursor.Y))
		State.Answers["LLM_Bridge_HasActivePredictionWork"] := true
		Sample(X, Y) {
			Cursor.X := X, Cursor.Y := Y, State.Calls := []
			_LBF_AssertInterruptible(() => _LLM_PointerWatch_OnMoveTick(), "a sample gives the thread back")
			return _LBF_Count(State, "LLM_Bridge_OnPointerActivity") ? _LBF_Args(State, "LLM_Bridge_OnPointerActivity")[1] : ""
		}
		AssertEqual("", Sample(100, 200), "the first sample is the baseline")
		AssertEqual(100, _LLM_PointerWatch_LastX), AssertEqual(200, _LLM_PointerWatch_LastY)
		AssertEqual("", Sample(100, 200), "a pointer at rest is no activity")
		AssertEqual("move dx=3 dy=0", Sample(103, 200)), AssertEqual("move dx=0 dy=4", Sample(103, 196), "travel has no sign")
		AssertEqual("move dx=8 dy=1", Sample(95, 197)), AssertEqual("", Sample(95, 197), "each sample is compared with the one before")
		State.Answers["LLM_Bridge_HasActivePredictionWork"] := false, Reads := Cursor.Reads
		AssertEqual("", Sample(500, 500)), AssertEqual(Reads, Cursor.Reads, "without a prediction the pointer is not read")
		AssertFalse(IsSet(_LLM_PointerWatch_LastX) || IsSet(_LLM_PointerWatch_LastY), "and the baseline is dropped")
		State.Answers["LLM_Bridge_HasActivePredictionWork"] := true
		AssertEqual("", Sample(700, 700), "so the next prediction starts from where the pointer is")
		Suspend(true)
		AssertEqual("", Sample(1, 1)), AssertEqual(700, _LLM_PointerWatch_LastX, "a paused driver samples nothing")
		AssertEqual("", _LBF_Order(State))
		Suspend(false)
	}
}
Test("LLM pointer watch: the first travel while a prediction is pending ends it", _LPWO_Samples)
