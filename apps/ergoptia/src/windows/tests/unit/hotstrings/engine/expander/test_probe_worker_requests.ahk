; tests/unit/hotstrings/engine/expander/test_probe_worker_requests.ahk

; ==============================================================================
; MODULE: Questions to the Probe Worker
; DESCRIPTION:
; A question about the focused field is asked to a ready worker, one at a time,
; and gets one end whatever happens: its answer, its deadline, a refused message,
; the exit of the worker or the stop of the driver. A worker that keeps a question
; too long is ended; the caller may ask again from the very end of the last one.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Asking =======
; =========================
; =========================

; A ready worker of generation 7, window 42 and process 9.
_HUW_Running(Desk, Accepts := true) {
	State := Desk.State, Worker := _HUW_Worker(Desk, , Accepts)
	State.handle := Worker, State.worker_hwnd := 42, State.worker_process_handle := 9, State.worker_generation := 7, State.request_generation := 2
	return Worker
}

_HUW_Context(More := 0) {
	Context := Map("Hwnd", 11, "Control", 22, "InputEpoch", 33, "ProcName", "one.exe")
	if More is Map
		for Name, Value in More
			Context[Name] := Value
	return Context
}

; Notes each end as « status | details », and that it was given the caller's own context.
_HUW_End(Desk, Context) => (Status, Given, Result) => Desk.Calls.Push("told " . Status . "|" . (Given == Context) . "|" . (Result is Map ? Result.Get("Error", Result.Count) : "none"))

_HUW_Asks() {
	global UIASW_MAX_TEXT_CHARS, UIASW_PASSWORD_REQUEST_CODE, UIASW_URL_REQUEST_CODE, UIASW_CARET_TEXT_REQUEST_BASE
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State
		_HUW_Running(Desk)
		Context := _HUW_Context(), Hinted := _HUW_Context(Map("CaretHint", "uia_caret")), End := _HUW_End(Desk, Context)
		for Row in [[UIASW_Request, [], UIASW_MAX_TEXT_CHARS, -60], [UIASW_RequestPassword, [], UIASW_PASSWORD_REQUEST_CODE, -60], [UIASW_RequestBounds, [], UIASW_BoundsRequestCode(""), -60],
				[UIASW_RequestUrl, [700], UIASW_URL_REQUEST_CODE, -700], [UIASW_RequestCaretText, [40, 1], UIASW_CARET_TEXT_REQUEST_BASE + 40, -1]] {
			State.pending := 0
			AssertSameText("1", _HUW_Ask(Row[1], Context, End, Row[2]*))
			AssertSameText("timer " . Row[4] . " / post 42|" . (A_Index + 2) . "|" . Row[3], _HUW_Told(Desk), "its deadline, then the question")
			AssertSameText((A_Index + 2) . "|7", State.pending["request_generation"] . "|" . State.pending["worker_generation"])
			AssertTrue(State.pending["context"] == Context && State.pending["on_terminal"] == End && State.pending["deadline_fn"] == Desk.Timers[A_Index])
			AssertSameText("0", _HUW_Ask(Row[1], Context, End, Row[2]*), "one question at a time")
			AssertSameText("", _HUW_Told(Desk))
		}
		State.pending := 0
		AssertTrue(UIASW_BoundsRequestCode("uia_caret") != UIASW_BoundsRequestCode(""))
		AssertSameText("1", _HUW_Ask(UIASW_RequestBounds, Hinted, End))
		AssertSameText("timer -60 / post 42|8|" . UIASW_BoundsRequestCode("uia_caret"), _HUW_Told(Desk), "the source that answered last is asked first")
		State.pending := 0, State.post_fn := (Args*) => (Desk.Calls.Push("port " . _HUI_Join(Args)), true)
		AssertSameText("1", _HUW_Ask(_UIASW_Request, Context, End, 1))
		AssertSameText("timer -60 / port 42|9|1", _HUW_Told(Desk), "the port answers for the system")
	}
}
Test("probe worker: each question has its code and its deadline (probe-worker-requests)", _HUW_Asks)

_HUW_AsksNothing() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Worker := _HUW_Running(Desk), Context := _HUW_Context(), End := _HUW_End(Desk, Context)
		Suspend(true)
		try AssertSameText("0", _HUW_Ask(UIASW_Request, Context, End), "paused")
		finally Suspend(false)
		for Row in [["text", End, 1], [{}, End, 1], [Context, 0, 1], [Context, End, 0], [Context, End, -1], [Context, End, "1"], [Context, End, 1.5]]
			AssertSameText("0", _HUW_Ask(_UIASW_Request, Row*), "row " . A_Index)
		AssertSameText("0", _HUW_Ask(UIASW_RequestBounds, "text", End))
		for Name in ["Hwnd", "Control", "InputEpoch", "ProcName"] {
			Partial := _HUW_Context()
			Partial.Delete(Name)
			AssertSameText("0", _HUW_Ask(UIASW_Request, Partial, End), "without " . Name)
		}
		State.worker_hwnd := 0
		AssertSameText("0", _HUW_Ask(UIASW_Request, Context, End), "not ready")
		AssertSameText("0|0", _HUW_Ask(UIASW_IsReady) . "|" . _HUW_Ask(UIASW_IsIdle))
		State.worker_hwnd := 42, State.handle := 0
		AssertSameText("0", _HUW_Ask(UIASW_Request, Context, End), "no worker")
		AssertSameText("0", _HUW_Ask(UIASW_IsReady))
		State.handle := Worker
		AssertSameText("1", _HUW_Ask(UIASW_IsReady))
		AssertSameText("1", _HUW_Ask(UIASW_IsIdle))
		State.pending := Map()
		AssertSameText("1", _HUW_Ask(UIASW_IsReady))
		AssertSameText("0", _HUW_Ask(UIASW_IsIdle), "a question is under way")
		AssertSameText("", _HUW_Told(Desk))
		AssertEqual(2, State.request_generation)
	}
}
Test("probe worker: an incomplete question, or one nobody can answer, is not asked (probe-worker-requests)", _HUW_AsksNothing)

; A question that cannot leave: its end says why, and the worker is replaced.
_HUW_CannotAsk() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Context := _HUW_Context(), Told := 0
		End(Status, Given, Result) {
			Told := Status . "|" . Result["Error"]
			AssertTrue(!IsObject(State.pending) && !IsObject(State.handle) && State.worker_generation == 8, "it can ask again already")
		}
		for Row in [["no timer left", "", true], ["busy", "timer -60 / post 42|3|8192 / ", _HOR_Throw], ["PostMessage rejected", "timer -60 / post 42|3|8192 / ", false]] {
			_HUW_Running(Desk), Told := 0
			Desk.TimerFails := A_Index == 1, Desk.Posts := ((Answer, Args*) => IsObject(Answer) ? Answer.Call() : Answer).Bind(Row[3])
			AssertSameText("0", _HUW_Ask(UIASW_Request, Context, End))
			AssertSameText(Row[2] . (A_Index == 1 ? "" : "timer 0 / ") . "kill 9 / close 9", _HUW_Told(Desk))
			AssertTrue(InStr(Told, "failed|") == 1 && InStr(Told, Row[1]), Told)
		}
		AssertEqual(0, Desk.Orphans)
	}
}
Test("probe worker: a question that cannot leave fails at once (probe-worker-requests)", _HUW_CannotAsk)

_HUW_Late() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		_HUW_Running(Desk)
		Context := _HUW_Context()
		_HUW_Ask(UIASW_Request, Context, _HUW_End(Desk, Context)), _HUW_Told(Desk)
		_HUW_Ask(Desk.Timers[1])
		AssertSameText("timer 0 / kill 9 / close 9 / told timeout|1|0", _HUW_Told(Desk), "a stalled worker is ended")
		AssertTrue(Desk.Timers[2] == Desk.Timers[1])
		_HUW_Ask(Desk.Timers[1])
		AssertSameText("", _HUW_Told(Desk), "once")
	}
}
Test("probe worker: a question unanswered in time ends the worker (probe-worker-requests)", _HUW_Late)





; ===============================
; ===============================
; ======= 2/ One end only =======
; ===============================
; ===============================

; Gives a running worker question 3, asked with End.
_HUW_Pending(Desk, End := 0) {
	Context := _HUW_Context()
	Worker := _HUW_Running(Desk)
	Desk.State.pending := Map("request_generation", 3, "worker_generation", 7, "context", Context, "on_terminal", IsObject(End) ? End : _HUW_End(Desk, Context), "deadline_fn", (*) => 0)
	return Worker
}

_HUW_Completes() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Worker := _HUW_Pending(Desk), Answer := Map("Text", "a")
		AssertSameText("0", _HUW_Ask(UIASW_Complete, 2, 7, "ok", Answer, true), "an earlier question")
		AssertSameText("0", _HUW_Ask(UIASW_Complete, 3, 6, "ok", Answer, true), "an earlier worker")
		AssertTrue(IsObject(State.pending) && State.handle == Worker)
		State.cleanup_debt.Push(_HUW_Worker(Desk, "other"))
		AssertSameText("1", _HUW_Ask(UIASW_Complete, 3, 7, "ok", Answer))
		AssertSameText("timer 0 / told ok|1|1", _HUW_Told(Desk))
		State.cleanup_debt.Length := 0
		AssertSameText("7|0|0|0|1|42|9|0", _HUW_Shown(Desk), "the worker is kept for the next one")
		AssertSameText("0", _HUW_Ask(UIASW_Complete, 3, 7, "ok", Answer), "one end")
		_HUW_Pending(Desk)
		AssertSameText("1", _HUW_Ask(UIASW_Complete, 3, 7, "timeout", Answer, true))
		AssertSameText("timer 0 / kill 9 / close 9 / told timeout|1|1", _HUW_Told(Desk))
		AssertSameText("8|0|0|0|0|0|0|0", _HUW_Shown(Desk))
		AssertTrue(Desk.Orphans == 0 && State.cleanup_debt.Length == 0)
		Next := _HUW_Pending(Desk), State.worker_generation := 8
		AssertSameText("1", _HUW_Ask(UIASW_Complete, 3, 7, "failed", Answer, true))
		AssertSameText("timer 0 / told failed|1|1", _HUW_Told(Desk))
		AssertTrue(State.handle == Next && State.worker_generation == 8, "the next worker is not the one that failed")
		_HUW_Pending(Desk, (*) => _HOR_Throw())
		AssertSameText("1", _HUW_Ask(UIASW_Complete, 3, 7, "ok", Answer), "a caller that fails had its end")
		AssertSameText("timer 0 / error", _HUW_Told(Desk))
	}
}
Test("probe worker: a question ends once (probe-worker-requests)", _HUW_Completes)

; Stops a controller that holds only what Prepare gives it.
_HUW_StopRow(Prepare, Asked, Verdict := "1", Owed := 0) {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State
		State.worker_generation := 7
		Prepare.Call(Desk, State)
		AssertSameText(Verdict, _HUW_Ask(UIASW_Stop), Asked)
		AssertSameText(Asked, _HUW_Told(Desk))
		AssertSameText("8|0|0|0|0|0|0|0", _HUW_Shown(Desk), "nothing of it is left")
		AssertTrue(!IsObject(State.pending) && Desk.Orphans == 0)
		AssertEqual(Owed, State.cleanup_debt.Length + State.process_cleanup_debt.Length)
		if (Verdict == "1") {
			AssertSameText("0", _HUW_Ask(UIASW_Stop), "there is nothing to stop any more")
			AssertEqual(8, State.worker_generation)
		}
	}
}

_HUW_Stops() {
	Asked(Desk, State) {
		_HUW_Pending(Desk), State.handle := 0, State.worker_hwnd := 0, State.worker_process_handle := 0
	}
	Refuses(Desk, State) {
		_HUW_Running(Desk, false), Desk.Ends := false
	}
	OwesOther(Desk, State) {
		_HUW_Running(Desk), State.cleanup_debt.Push(_HUW_Worker(Desk, "other", false))
	}
	OwesProcess(Desk, State) {
		State.start_failure_tick := 500, State.process_cleanup_debt.Push(5), Desk.Closes := false
	}
	_HUW_StopRow((Desk, State) => _HUW_Pending(Desk), "kill 9 / close 9 / timer 0 / told canceled|1|0")
	_HUW_StopRow(Asked, "timer 0 / told canceled|1|0")
	_HUW_StopRow((Desk, State) => _HUW_Running(Desk), "kill 9 / close 9")
	_HUW_StopRow((Desk, State) => State.start_deadline_fn := (*) => 0, "timer 0")
	_HUW_StopRow((Desk, State) => (State.start_failure_tick := 500, State.start_failures := 3), "")
	_HUW_StopRow((Desk, State) => State.starting_generation := 7, "")
	_HUW_StopRow((Desk, State) => State.cleanup_debt.Push(_HUW_Worker(Desk)), "end w")
	_HUW_StopRow((Desk, State) => State.process_cleanup_debt.Push(5), "close 5")
	_HUW_StopRow((Desk, State) => _HUW_Pending(Desk, (*) => _HOR_Throw()), "kill 9 / close 9 / timer 0 / error")
	_HUW_StopRow(Refuses, "kill 9 / close 9 / end w / timer -250 / end w", "0", 1)
	_HUW_StopRow(OwesOther, "kill 9 / close 9 / end other / timer -250", "0", 1)
	_HUW_StopRow(OwesProcess, "close 5 / timer -250", "0", 1)
}
Test("probe worker: the driver stops with nothing left behind (probe-worker-requests)", _HUW_Stops)

_HUW_StopsAsSaid() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Deadline := (*) => 0, Turn := 0
		_HUW_Pending(Desk), State.start_deadline_fn := Deadline
		; Its end is refused now and accepted when it is tried again.
		State.handle.Accepts := () => ++Turn > 1, Desk.Ends := false
		AssertSameText("0", _HUW_Ask(UIASW_Stop, "paused"), "the end was refused once")
		AssertSameText("timer 0 / kill 9 / close 9 / end w / timer -250 / timer 0 / told paused|1|0 / end w", _HUW_Told(Desk))
		AssertTrue(Desk.Timers[1] == Deadline)
	}
}
Test("probe worker: a stop says why (probe-worker-requests)", _HUW_StopsAsSaid)





; ======================================
; ======================================
; ======= 3/ A worker that exits =======
; ======================================
; ======================================

_HUW_Exits() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Worker := 0, Seen := "", Asked := A_TickCount
		End(Status, Given, Result) {
			Seen := Status . "|" . (InStr(Result["Error"], "exited") > 0) . "|" . _HUW_Shown(Desk)
			State.handle := Worker
		}
		Worker := _HUW_Pending(Desk, End), State.start_deadline_fn := (*) => 0, State.starting_generation := 7
		_HUW_Ask(UIASW_OnWorkerExit, 6, 4, "", "")
		AssertSameText("", _HUW_Told(Desk), "an earlier worker")
		AssertEqual(7, State.worker_generation)
		_HUW_Ask(UIASW_OnWorkerExit, 7, 4, " out ", " wrong ")
		AssertSameText("timer 0 / close 9 / timer 0 / warn", _HUW_Told(Desk), "nothing is ended: it is gone")
		AssertSameText("failed|1|8|0|1|1|0|0|0|0", Seen, "the caller may ask again at once")
		AssertTrue(State.handle == Worker, "what the caller started is kept")
		AssertTrue(State.start_failure_tick >= Asked && Desk.Logged[1][3] == 4)
		AssertSameText("worker exited: out   wrong", State.start_diagnostic)
	}
}
Test("probe worker: a worker that exits fails its question and frees the place (probe-worker-requests)", _HUW_Exits)

_HUW_ExitWords() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, () => _HUI_With([[UIASW_Complete, (Args*) => Desk.Calls.Push("end " . _HUI_Join(Args))]], Body))
	Body() {
		State := Desk.State
		for Row in [["", "", "worker exited without a diagnostic"], ["", "no", "worker exited: no"], [_HUW_Long(401), "", "worker exited: " . _HUW_Long(400)]] {
			State.worker_generation := 7
			_HUW_Ask(UIASW_OnWorkerExit, 7, 1, Row[1], Row[2])
			AssertSameText("warn", _HUW_Told(Desk), "nothing was asked, nothing is owed")
			AssertSameText(Row[3], State.start_diagnostic)
		}
		_HUW_Pending(Desk)
		_HUW_Ask(UIASW_OnWorkerExit, 7, 1, "", "")
		AssertSameText("close 9 / end 3|7|failed|<Map>|0 / warn", _HUW_Told(Desk))
	}
}
Test("probe worker: its last words are kept, not all of them (probe-worker-requests)", _HUW_ExitWords)
