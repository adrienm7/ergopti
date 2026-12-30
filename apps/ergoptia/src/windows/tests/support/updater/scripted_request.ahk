; tests/support/updater/scripted_request.ahk

; ==============================================================================
; MODULE: Scripted Updater Request
; DESCRIPTION:
; What the updater's tests put in place of the network and of the log: a request
; that answers what the test wrote, and a capture of the lines a call logs.
;
; FEATURES & RATIONALE:
; 1. No byte leaves the machine: the double replaces the curl request the updater
;    builds, so a download is the text the test chose.
; 2. The double keeps what the updater asked for (address, budgets, owner), since
;    a request without a deadline or without an owner is a defect of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

; A curl request that never leaves the process.
class ScriptedUpdaterRequest {
	; @param Answer {Object} Status, Text, and optionally Sent, Arrives and EncodingValid.
	__New(Answer) {
		this.Answer := Answer
		this.Status := Answer.Status
		this.ResponseText := Answer.HasOwnProp("Text") ? Answer.Text : ""
		this.ResponseEncodingValid := Answer.HasOwnProp("EncodingValid") ? Answer.EncodingValid : true
		this.Arrives := Answer.HasOwnProp("Arrives") ? Answer.Arrives : true
		this.Aborted := false
		this.Sends := 0
		this.Headers := Map()
		this.OutputPath := ""
		this.AllowWhileSuspended := false
	}

	SetAllowWhileSuspended(Allow := true) => this.AllowWhileSuspended := Allow

	SetManagedRouting(SettingsReader := 0, OwnerCurrent := 0) {
		this.SettingsReader := SettingsReader
		this.OwnerCurrent := OwnerCurrent
	}

	SetDeadline(StartTick, TimeoutMs) {
		this.DeadlineStart := StartTick
		this.DeadlineMs := TimeoutMs
	}

	Open(Method, Url, Async := true) {
		this.Method := Method
		this.Url := Url
		this.Async := Async
	}

	SetRequestHeader(Name, Value) => this.Headers[Name] := Value

	SetTimeouts(Budgets*) => this.Timeouts := Budgets

	SetOutputFile(Path) => this.OutputPath := Path

	Send(Body := "") {
		this.Sends += 1
		if this.OutputPath != ""
			FileAppend(this.ResponseText, this.OutputPath, "UTF-8-RAW")
		return this.Answer.HasOwnProp("Sent") ? this.Answer.Sent : true
	}

	WaitForResponse(TimeoutSeconds := 0) => this.Arrives

	Abort() => this.Aborted := true

	_ManagedIsLive() => this.Arrives

	_Remaining() => 1
}

; Runs Fn while every request the updater builds is Request.
; @returns {Any} What Fn returned.
ScriptedUpdaterRequest_Serve(Request, Fn) {
	Had := CurlAsyncRequest.HasOwnProp("Call")
	Saved := Had ? CurlAsyncRequest.GetOwnPropDesc("Call") : 0
	CurlAsyncRequest.DefineProp("Call", {Call: (*) => Request})
	try
		return Fn.Call()
	finally {
		if Had
			CurlAsyncRequest.DefineProp("Call", Saved)
		else
			CurlAsyncRequest.DeleteProp("Call")
	}
}

; Runs Fn and returns the lines it logged, each as "[LEVEL] [module] text",
; joined by line feeds. Nothing is folded and nothing reaches a file. A call that
; returns while still holding the keyboard thread (Critical) is a failure.
; No timer interrupts Fn, unless it waits for one: the line of another module's timer
; joined the answer on a busy host.
; @param Fn {Func}
; @returns {String}
UpdaterLog_Of(Fn) {
	global LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, LOGGER_MIN_LEVEL, _LOGGER_DEDUP_KEY
	global _LOGGER_REPEAT_ENABLED, _LOGGER_TEST_SINK
	Saved := {Path: LOGGER_LOG_PATH, Errors: LOGGER_ERRORS_LOG_PATH, Level: LOGGER_MIN_LEVEL,
		Repeat: _LOGGER_REPEAT_ENABLED, Sink: _LOGGER_TEST_SINK}
	Text := ""
	Keep(Line) {
		; A loaded machine makes any step slow: the driver's note of it is no answer.
		if InStr(Line, "[HotPath] Slow ")
			return
		Text .= RegExReplace(Line, "^[^\[]*") . "`n"
		; The next identical line is a line of its own, not a repeat.
		_LOGGER_DEDUP_KEY := ""
	}
	; Held before the first line is kept and until the last one is: a timer due during
	; Fn runs as soon as it is let go.
	TestTimersHold(SetTimer, true)
	try {
		LOGGER_LOG_PATH := "", LOGGER_ERRORS_LOG_PATH := "", LOGGER_MIN_LEVEL := "TRACE"
		_LOGGER_DEDUP_KEY := "", _LOGGER_REPEAT_ENABLED := false
		_LoggerRefreshFastFlags()
		_LOGGER_TEST_SINK := Keep
		Held := A_IsCritical
		Fn.Call()
		AssertEqual(Held, A_IsCritical, "the call gives the keyboard thread back")
	} finally {
		LOGGER_LOG_PATH := Saved.Path, LOGGER_ERRORS_LOG_PATH := Saved.Errors, LOGGER_MIN_LEVEL := Saved.Level
		_LOGGER_REPEAT_ENABLED := Saved.Repeat, _LOGGER_TEST_SINK := Saved.Sink
		_LoggerRefreshFastFlags()
		TestTimersHold(SetTimer, false)
	}
	return Text
}

; Runs Fn on a timer thread whose request to exit is refused, as a shutdown gate
; would, and returns how often it asked. The refused thread ends there.
; @param Fn {Func}
; @param DuringExit {Func} What the shutdown does before it is refused.
; @returns {Integer}
UpdaterExit_Asked(Fn, DuringExit := () => 0) {
	Asked := 0, Ended := false, Total := 0
	Refuse(*) => (Asked += 1, DuringExit(), 1)
	Run() {
		try
			Fn.Call()
		finally
			Ended := true
	}
	Settle() {
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Ended && A_TickCount < Deadline
			Sleep(10)
	}
	OnExit(Refuse, -1)
	try {
		SetTimer(Run, -1)
		TestTimersAwait(Settle)
		; An exit a timer asks for after the end is not Fn's.
		Total := Asked
		AssertTrue(Ended, "the call never ended")
	} finally {
		SetTimer(Run, 0)
		OnExit(Refuse, 0)
	}
	return Total
}

; Runs Fn while some functions answer what the test wrote, even when the driver
; calls them directly.
; @param Doubles {Array} Pairs [function, replacement]; a replacement receives the call's arguments.
; @param Fn {Func}
; @returns {Any} What Fn returned.
UpdaterDoubles_With(Doubles, Fn) {
	Answer(Replacement) => {Call: (This, Args*) => Replacement(Args*)}
	Replaced := []
	try {
		for Pair in Doubles {
			Replaced.InsertAt(1, [Pair[1], Pair[1].HasOwnProp("Call") ? Pair[1].GetOwnPropDesc("Call") : 0])
			Pair[1].DefineProp("Call", Answer(Pair[2]))
		}
		return Fn.Call()
	} finally
		for Pair in Replaced
			if Pair[2]
				Pair[1].DefineProp("Call", Pair[2])
			else
				Pair[1].DeleteProp("Call")
}

; Waits until Condition holds, letting timers run.
; @param Condition {Func}
; @param Message {String} What the user would miss.
UpdaterWait_Until(Condition, Message) {
	TestTimersAwait(Settle)
	Settle() {
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Condition() && A_TickCount < Deadline
			Sleep(10)
	}
	AssertTrue(Condition(), Message)
}
