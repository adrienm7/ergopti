; tests/unit/ai/navigation/test_automation_request.ahk

; ==============================================================================
; MODULE: Automation Request Boundary (Windows)
; DESCRIPTION:
; The window message an external program sends to insert the shown prediction:
; when it is answered, the one-shot timer that carries it out, the listener that
; opens and closes, and what is left when Windows refuses a step.
;
; ROOT CAUSE ENCODED:
; The request is carried out after the message is answered. A request kept
; across a stop, or a listener left open, would insert text no one asked for.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body on an active bridge with no request and no listener, and gives the globals back.
_LAUR_Run(Body) {
	global _LLM_Bridge_Active, _LLM_Automation_Generation, _LLM_Automation_Pending, _LLM_Automation_Listening
	Active := _LLM_Bridge_Active, Generation := _LLM_Automation_Generation
	Pending := _LLM_Automation_Pending, Listening := _LLM_Automation_Listening
	PreviousCritical := Critical("Off")
	try {
		_LLM_Bridge_Active := true, _LLM_Automation_Generation := 40, _LLM_Automation_Pending := 0, _LLM_Automation_Listening := false
		Body.Call()
	} finally {
		Critical(PreviousCritical)
		_LLM_Bridge_Active := Active, _LLM_Automation_Generation := Generation
		_LLM_Automation_Pending := Pending, _LLM_Automation_Listening := Listening
	}
}

; Runs Body with the driver paused.
_LAUR_Paused(Body) {
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		return Body.Call()
	} finally Suspend(WasSuspended)
}

; A listener port that records its calls; Refuses makes the registration fail.
_LAUR_Port(Calls, Refuses := false) {
	Listen(Message, Callback, Threads) {
		Calls.Push([Message, Callback, Threads, A_IsCritical ? 1 : 0])
		if Refuses
			throw Error("the listener is refused")
	}
	return Map("message", () => 0xC123, "listen", Listen)
}





; ========================================
; ========================================
; ======= 2/ Answering the message =======
; ========================================
; ========================================

_LAUR_Answer() {
	global _LLM_Bridge_Active
	Queued := []
	Ask(Queue) => _LAOV_With([[LLM_Tooltip_GetAcceptSnapshot, () => "the offer"],
		[_LLM_Automation_Queue, (Offer) => (Queued.Push(Offer), Queue)]], _LLM_Automation_OnAcceptMessage.Bind(1, 2, 3, 4))
	AssertEqual(1, Ask({}), "a queued request is acknowledged")
	AssertEqual("the offer", Queued[1], "for what is shown now")
	AssertEqual(0, Ask(0), "a refused one is not")
	AssertEqual(2, Queued.Length)
	AssertEqual(0, _LAUR_Paused(Ask.Bind({})), "a paused driver answers no")
	_LLM_Bridge_Active := false
	AssertEqual(0, Ask({}), "so does an AI that is off")
	AssertEqual(2, Queued.Length, "and neither queues anything")
}
Test("automation request: only an active driver acknowledges it", _LAUR_Run.Bind(_LAUR_Answer))

_LAUR_Queue() {
	global _LLM_Bridge_Active, _LLM_Automation_Pending
	Offer := {}, Armed := []
	Timer(Callback, Period) {
		Armed.Push([Callback, Period, A_IsCritical ? 1 : 0])
	}
	State := _LLM_Automation_Queue(Offer, Timer)
	AssertEqual(ObjPtr(State), ObjPtr(_LLM_Automation_Pending), "the request is owned until it runs")
	AssertEqual(ObjPtr(Offer), ObjPtr(State.Presented))
	AssertEqual("40|0", State.Generation . "|" . State.Cancelled)
	AssertEqual("-1|1", Armed[1][2] . "|" . Armed[1][3], "one shot, armed before anything else can run")
	AssertEqual(ObjPtr(State.Callback), ObjPtr(Armed[1][1]))
	Next := _LLM_Automation_Queue({}, Timer)
	AssertEqual(3, Armed.Length, "a newer request first retires the older one")
	AssertEqual("0|" . ObjPtr(Armed[1][1]), Armed[2][2] . "|" . ObjPtr(Armed[2][1]))
	AssertEqual(true, State.Cancelled)
	AssertEqual(0, State.Callback, "whose callback is let go")
	AssertEqual(0, _LLM_Automation_Queue("no offer", Timer))
	AssertEqual(0, _LAUR_Paused(_LLM_Automation_Queue.Bind({}, Timer)))
	_LLM_Bridge_Active := false
	AssertEqual(0, _LLM_Automation_Queue({}, Timer))
	AssertEqual(3, Armed.Length, "a refused request touches no timer")
	AssertEqual(ObjPtr(Next), ObjPtr(_LLM_Automation_Pending), "and leaves the one that waits")
	AssertEqual(0, A_IsCritical, "the thread is interruptible again")
}
Test("automation request: one request waits, a newer one replaces it", _LAUR_Run.Bind(_LAUR_Queue))

_LAUR_NativeTimer() {
	global _LLM_Automation_Pending
	Armed := []
	Native := [[SetTimer, (Callback, Period) => Armed.Push([Callback, Period])]]
	State := _LAOV_With(Native, _LLM_Automation_Queue.Bind({}))
	AssertEqual("-1|" . ObjPtr(State.Callback), Armed[1][2] . "|" . ObjPtr(Armed[1][1]), "Windows' own timer by default")
	_LAOV_With(Native, _LLM_Automation_CancelPending)
	AssertEqual(0, Armed[2][2], "and it is the one that is cancelled")
	AssertEqual(0, _LLM_Automation_Pending)
	_LAOV_With(Native, () => (_LLM_Automation_NativeTimer(State, -250), _LLM_Automation_NativeTimer(State, 0)))
	AssertEqual("-250|0", Armed[3][2] . "|" . Armed[4][2])
	for Period in [1, 250, -1.5, "-1", ""]
		AssertEqual("Automation timers require cancellation or a negative one-shot period.",
			_LNQF_Refusal(_LAOV_With.Bind(Native, _LLM_Automation_NativeTimer.Bind(State, Period))), "period " . A_Index)
	AssertEqual(4, Armed.Length, "a repeating timer is never armed")
}
Test("automation request: the timer runs once or is cancelled", _LAUR_Run.Bind(_LAUR_NativeTimer))





; ===============================
; ===============================
; ======= 3/ The listener =======
; ===============================
; ===============================

_LAUR_Listener() {
	global _LLM_Automation_Generation, _LLM_Automation_Listening
	Calls := [], Port := _LAUR_Port(Calls)
	_LLM_Automation_Listen(false, Port)
	AssertEqual("41|0", _LLM_Automation_Generation . "|" . Calls.Length, "closing what is closed only outdates the requests")
	_LLM_Automation_Listen(true, Port)
	AssertEqual("42|" . true, _LLM_Automation_Generation . "|" . _LLM_Automation_Listening)
	AssertEqual("49443|1|1", Calls[1][1] . "|" . Calls[1][3] . "|" . Calls[1][4], "the registered message, one thread, in one step")
	AssertEqual(ObjPtr(_LLM_Automation_OnAcceptMessage), ObjPtr(Calls[1][2]))
	AssertEqual("The prediction automation listener is already active.", _LNQF_Refusal(_LLM_Automation_Listen.Bind(true, Port)))
	AssertEqual(1, Calls.Length)
	_LLM_Automation_Listen(false, Port)
	AssertEqual("0|" . false, Calls[2][3] . "|" . _LLM_Automation_Listening, "no thread is left")
	AssertEqual(0, A_IsCritical)
	Native := []
	_LAOV_With([[LLM_Automation_AcceptMessage, () => 0xC777], [OnMessage, (Values*) => Native.Push(Values)]], _LLM_Automation_Listen.Bind(true))
	AssertEqual("51063|1", Native[1][1] . "|" . Native[1][3], "Windows by default")
}
Test("automation request: the listener opens once and closes", _LAUR_Run.Bind(_LAUR_Listener))

_LAUR_StartRefused() {
	global _LLM_Bridge_Active
	Refused := _LAUR_Port([], true), Stops := 0, Lines := []
	_LAOV_With([[LLM_Bridge_Stop, () => Stops += 1]],
		() => AssertEqual("the listener is refused", _LNQF_Refusal(_LLM_Automation_StartListener.Bind(Refused))))
	AssertEqual("1|" . false, Stops . "|" . _LLM_Bridge_Active, "the bridge that had started is stopped")
	_LLM_Bridge_Active := true, _LLM_Automation_Listen(false, _LAUR_Port([]))
	_LAUR_WithLog(Lines, () => AssertEqual("the listener is refused",
		_LNQF_Refusal(_LLM_Automation_StartListener.Bind(Refused, () => _LAUR_Throw("the stop too"))), "the first failure is the one reported"))
	AssertEqual(false, _LLM_Bridge_Active, "even when stopping fails")
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "Automation listener cleanup also failed: the stop too.")
	_LLM_Bridge_Active := true, _LLM_Automation_Listen(false, _LAUR_Port([]))
	_LLM_Automation_StartListener(_LAUR_Port([]), () => Stops += 1)
	AssertEqual("1|" . true, Stops . "|" . _LLM_Bridge_Active, "an accepted listener stops nothing")
}
_LAUR_Throw(Message) {
	throw Error(Message)
}

_LAUR_WithLog(Lines, Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := _LOGGER_TEST_SINK
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	LoggerSetTestSink((Line) => InStr(Line, "[LLM]", true) ? Lines.Push(Line) : 0)
	try Body.Call()
	finally _LOGGER_TEST_SINK := Saved
}
Test("automation request: a refused listener stops the bridge that had started", _LAUR_Run.Bind(_LAUR_StartRefused))

_LAUR_TimerRefused() {
	Lines := [], Refuses := (Callback, Period) => _LAUR_Throw(Period == -1 ? "no timer" : "no cancellation")
	_LAUR_WithLog(Lines, () => AssertEqual("no timer", _LNQF_Refusal(_LLM_Automation_Queue.Bind({}, Refuses))))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "Automation timer retirement also failed: no cancellation.")
}
Test("automation request: a refused timer is reported with its first cause", _LAUR_Run.Bind(_LAUR_TimerRefused))

Test("automation request: a message number the system refuses is an error",
	_LOCH_Verdict.Bind("refused", "LLM_Automation_AcceptMessage", "automation_message_body.ahk"))
