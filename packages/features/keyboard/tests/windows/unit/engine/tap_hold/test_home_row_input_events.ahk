; tests/unit/keyboard/engine/tap_hold/test_home_row_input_events.ahk

; ==============================================================================
; MODULE: One home row event at a time on Windows
; DESCRIPTION:
; Sending a letter lets other hotkeys, a pause or a change of the settings run in the
; middle of an event. These tests put them there, through the sender's seam, and
; check that no later key is lost, doubled or stuck. The delay and the watch are
; held here too. The world is test_home_row.ahk's (_THR_With).
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ In the middle of a send =======
; ==========================================
; ==========================================

; Runs Fn once, in the middle of the next key the home row sends.
_THHI_DuringNextSend(Fn) {
	global _HomeRowSendSink
	Sink := _HomeRowSendSink
	Once(Keys) {
		_HomeRowSendSink := Sink
		Sink.Call(Keys)
		Fn.Call()
	}
	_HomeRowSendSink := Once
}

_THHI_AThrowIsNotTheEnd() {
	global _THR_ON
	Body(World) {
		_THHI_DuringNextSend(() => (HomeRowKey("*$SC013"), _THHI_Throw()))
		AssertThrows(() => HomeRowKey("*$SC016"), "the failure is told")
		World["log"] := ""
		AssertFalse(HomeRowTakes("*$SC02D"), "nothing is under way any more: an ordinary key is the system's")
		AssertEqual("SC021v SC021^", _THR_Play(World, ["down", 1000, "SC021"], ["up", 1050, "SC021"]),
			"later keys are heard, and what waited behind the failure does not come out late")
	}
	_THHI_With(_THR_ON, Body)
}
_THHI_Throw() {
	throw Error("the application refused the key")
}
Test("home row input: after an event that throws, later keys are heard (home-row-order)", _THHI_AThrowIsNotTheEnd)

_THHI_PausedInAReplay() {
	global _THR_ON
	Body(World) {
		_THR_Play(World, ["down", 0, "SC021"], ["down", 40, "SC020"])
		_THHI_DuringNextSend(HomeRowReleaseAll)
		AssertEqual("SC021v SC020v SC021^", _THR_Play(World, ["up", 60, "SC021"]),
			"the letters struck before the pause come out, none waits for a key-up")
		_THR_Play(World, ["up", 100, "SC020"])
		AssertEqual("yield +LShift", _THR_Play(World, ["down", 2000, "SC021"], ["tick", 2250]),
			"after it the home row holds its modifiers again")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a pause in the middle of a replay loses no letter (home-row-release)", _THHI_PausedInAReplay)

_THHI_PauseDropsTheQueue() {
	global _THR_ON
	Body(World) {
		_THHI_DuringNextSend(() => (HomeRowKey("*$SC013"), HomeRowReleaseAll()))
		HomeRowKey("*$SC016")
		AssertEqual("SC016v", _THR_Play(World), "an event of before the pause does not run after it")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a pause ends the events under way (home-row-release)", _THHI_PauseDropsTheQueue)

_THHI_TurnedOffInAnEvent() {
	global _THR_ON
	Body(World) {
		_THHI_DuringNextSend(() => HomeRowInstall(""))
		HomeRowKey("*$SC016")
		AssertEqual("SC016v", _THR_Play(World))
		AssertFalse(HomeRowIsOn())
		AssertEqual(0, _HomeRowState()["timer"], "no delay runs without a home row")
		AssertEqual(0, _HomeRowState()["watch"], "and nothing is watched")
		_HomeRowOnTimer("watch", "watch")
		AssertEqual("", World["log"], "a watch that was already due finds nothing to do")
		AssertFalse(_HomeRowState()["running"])
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: it can be turned off in the middle of an event (home-row-off)", _THHI_TurnedOffInAnEvent)

; A queue that says whether another thread could have come between a look at it and
; what is done next: a key posted there would find the queue read and never run.
class _THHI_WatchedQueue extends Array {
	Seen := []
	Length {
		get {
			this.Seen.Push(A_IsCritical ? 1 : 0)
			return super.Length
		}
	}
	RemoveAt(Index) {
		this.Seen.Push(A_IsCritical ? 1 : 0)
		return super.RemoveAt(Index)
	}
	Push(Values*) {
		this.Seen.Push(A_IsCritical ? 1 : 0)
		super.Push(Values*)
	}
}

_THHI_QueueIsNotShared() {
	global _THR_ON
	Body(World) {
		Watched := _THHI_WatchedQueue()
		_HomeRowState()["queue"] := Watched
		Previous := Critical("Off")
		try {
			HomeRowKey("*$SC016")
			AssertEqual(0, A_IsCritical, "the keyboard is not held once the key is sent")
			HomeRowKey("*$SC016 up")
		} finally Critical(Previous)
		AssertEqual("SC016v SC016^", _THR_Play(World))
		AssertEqual(8, Watched.Seen.Length, "each event is queued, looked for, taken, and the end is seen")
		for Alone in Watched.Seen
			AssertEqual(1, Alone, "look " . A_Index . " at the queue is one no other key can interrupt")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: no key can slip between the queue and its reader (home-row-order)", _THHI_QueueIsNotShared)

_THHI_UnknownEvent() {
	global _THR_ON
	Body(World) {
		Told := ""
		try _HomeRowPost("nonsense")
		catch ValueError as Err
			Told := Err.What . ": " . Err.Message . " " . Err.Extra
		AssertEqual("_HomeRowRun: Unknown home row event. nonsense", Told)
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: an event it does not know is refused by name (home-row-order)", _THHI_UnknownEvent)





; ==========================================
; ==========================================
; ======= 2/ The delay and the watch =======
; ==========================================
; ==========================================

; How long until a timer fires, in ms, 0 when it is not armed.
_THHI_ArmedMs(Name) {
	Armed := _HomeRowState()[Name]
	return Armed == 0 ? 0 : (Armed is Map) ? -Armed["Interval"] : "not a timer"
}

; The clock is the world's: Critical keeps the real timers from running meanwhile.
_THHI_ArmedTimes() {
	Watch := TimingsGet("tap_hold", "home_row_watch_ms")
	Body(World) {
		_THR_Play(World, ["down", 0, "SC021"])
		AssertEqual(1000, _THHI_ArmedMs("timer"), "the delay of the settings")
		AssertEqual(0, _THHI_ArmedMs("watch"), "nothing is held yet, so nothing is watched")
		_THR_Play(World, ["down", 400, "SC020"])
		AssertEqual(600, _THHI_ArmedMs("timer"), "what is left of it, whatever is struck meanwhile")
		_THR_Play(World, ["down", 1000, "SC020"])
		AssertEqual(1, _THHI_ArmedMs("timer"), "due now, it fires at once")
		_THR_Play(World, ["tick", 1000], ["click", 1010])
		AssertEqual(400, _THHI_ArmedMs("timer") + 10, "then the next letter's own delay")
		AssertEqual(Watch, _THHI_ArmedMs("watch"), "a modifier held is watched")
		Held := _HomeRowState()["watch"]
		_THR_Play(World, ["click", 1020])
		AssertTrue(_HomeRowState()["watch"] == Held, "by one watch, not one per event")
		_THR_Play(World, ["release", 1030])
		AssertEqual(0, _THHI_ArmedMs("timer"), "a pause ends the delay")
		AssertEqual(0, _THHI_ArmedMs("watch"), "and the watch")
		AssertTrue(Held["Fired"], "for good")
		_THR_Play(World, ["up", 1040, "SC021"], ["up", 1050, "SC020"], ["down", 3000, "SC021"], ["up", 3050, "SC021"])
		AssertEqual(0, _THHI_ArmedMs("timer"), "once decided, no delay runs")
	}
	Previous := Critical("On")
	try _THHI_With("[home_row]`nenabled = true`nhold_ms = 1000`n", Body)
	finally Critical(Previous)
}
Test("home row input: the delay and the watch run while a key is down (home-row-send)", _THHI_ArmedTimes)

_THHI_TheDelayFires() {
	Body(World) {
		_THR_Play(World, ["down", 0, "SC021"])
		World["now"] := 1100
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while (World["log"] == "" && A_TickCount < Deadline)
			Sleep(10)
		AssertEqual("+LShift", World["log"], "the modifier comes without another key")
	}
	_THHI_With("[home_row]`nenabled = true`nhold_ms = 100`n", Body)
}
Test("home row input: a letter held becomes its modifier by itself (home-row-send)", _THHI_TheDelayFires)

; A timer the pause caught just as it fired does nothing, and is armed no more.
_THHI_TimersInAPause() {
	global _THR_ON
	Body(World) {
		_THR_Play(World, ["down", 0, "SC021"], ["tick", 250], ["down", 300, "SC020"])
		World["now"] := 1700
		State := _HomeRowState()
		Suspend(true)
		try {
			for Name in ["timer", "watch"] {
				Armed := State[Name]
				TimerCancel(Armed)
				Armed["UserCallback"].Call()
				AssertEqual(0, State[Name], "the " . Name . " that fired is over")
			}
		} finally Suspend(false)
		AssertEqual("", World["log"], "and decides nothing while the driver is paused")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a delay that ends in a pause does nothing (home-row-release)", _THHI_TimersInAPause)
