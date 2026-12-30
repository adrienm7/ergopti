; tests/unit/core/lifecycle/engine/reload/test_terminal_handoff_bounds.ahk

; ==============================================================================
; MODULE: Reload Terminal Hand-off Bound Tests
; DESCRIPTION:
; The instants a wait and a deferred reload end, and what is logged and retained
; when a stop, a close or a withdrawal fails. What a hand-off requires is in
; test_terminal_handoff_edges.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../support/core/lifecycle_child/terminal_fixture.ahk





; =============================
; =============================
; ======= 1/ The Bounds =======
; =============================
; =============================

_RTE_TheStallIsSaidOnItsMillisecond(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port)
	Port["probe"]["now"] := 1000 + 14999
	_RTP_RunArmed(Port)
	AssertEqual(0, Record["stall_reported"], "one millisecond early it is not a stall")
	Port["probe"]["now"] := 1000 + 15000
	loop 3
		_RTP_RunArmed(Port)
	AssertEqual(1, _RTE_Count(Lines, "Reload successor pid 4242 has neither asked this instance to close nor exited after 15000 ms"),
		"a stall is said once")
	DeadlineMs := ReloadSuccessorDeadlineMs()
	Port["probe"]["now"] := 1000 + DeadlineMs - 1
	_RTP_RunArmed(Port)
	AssertEqual(Record, ReloadTerminalHandoffPending(), "one millisecond before the deadline it is awaited")
	Port["probe"]["now"] := 1000 + DeadlineMs
	_RTP_RunArmed(Port)
	AssertEqual("stopping", Record["state"], "the deadline itself ends the wait")
	AssertEqual("the successor neither asked this instance to close nor exited within " . DeadlineMs
		. " ms; it was stopped and this instance keeps running", Record["stop_reason"])
}
Test("reload terminal: the stall and the deadline fall on their millisecond (reload-terminal-edges)",
	() => _RTE_With("stall", _RTE_TheStallIsSaidOnItsMillisecond))

_RTE_AnUnreadableSuccessorIsAwaited(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port)
	Port["probe"]["alive_throw"] := true
	loop 3
		AssertEqual(1, _RTP_RunArmed(Port), "the probe is armed again")
	AssertEqual("pending", Record["state"])
	AssertEqual(1, _RTE_Count(Lines, "Reload successor pid 4242 could not be probed: Injected native liveness failure."))
}
Test("reload terminal: a probe that fails is said once and repeated (reload-terminal-edges)",
	() => _RTE_With("unreadable", _RTE_AnUnreadableSuccessorIsAwaited))

_RTE_AnExitCodeIsNamed() {
	AssertEqual("", _ReloadTerminalHandoffExitDetail(Map("pid", 5)))
	AssertEqual(" (exit code 0)", _ReloadTerminalHandoffExitDetail(Map("exit_code", 0)))
	AssertEqual(" (exit code 3)", _ReloadTerminalHandoffExitDetail(Map("exit_code", 3)))
	AssertEqual(" (exit code 2: an AutoHotkey load-time error, such as a missing #Include or a syntax error)",
		_ReloadTerminalHandoffExitDetail(Map("exit_code", 2)))
}
Test("reload terminal: only exit code 2 is called a load error (reload-terminal-edges)", _RTE_AnExitCodeIsNamed)

_RTE_TheRetryBudgetSpansEveryClaim(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port), Runs := []
	Retry := {Settled: () => true, Run: () => Runs.Push(Port["probe"]["now"]), BudgetMs: 1000, PollMs: 20}
	for Now in [2000, 2999] {
		Port["probe"]["now"] := Now
		AssertEqual(Record, ReloadTerminalHandoffClaim("Reload"))
		AssertEqual(1, ReloadTerminalHandoffDeferClaim("Reload", Retry), "still within the budget at " . Now)
		AssertEqual(2000, Record["retry_started"], "the budget starts with the first deferral")
		AssertEqual(20, Port["probe"]["armed"][Port["probe"]["armed"].Length]["ms"])
		_RTP_RunArmed(Port)
		AssertEqual(A_Index, Runs.Length)
	}
	AssertEqual(1, _RTE_Count(Lines, "asked this instance to close after"), "a retry is the same request")
	Port["probe"]["now"] := 3000
	AssertEqual(Record, ReloadTerminalHandoffClaim("Reload"))
	AssertEqual(0, ReloadTerminalHandoffDeferClaim("Reload", Retry), "the budget is spent")
	AssertEqual("claimed", Record["state"], "the caller refuses it for real")
}
Test("reload terminal: one budget covers every retry of a reload (reload-terminal-edges)",
	() => _RTE_With("budget", _RTE_TheRetryBudgetSpansEveryClaim))

_RTE_ADeferredReloadEnds(What, Expected, Logged, Bundle, Port, Lines) {
	Reasons := []
	Record := _RTP_Pending(Bundle, Port, 0, 0, 0, (Reason) => Reasons.Push(Reason))
	Retry := {Settled: () => false, Run: _RTE_Raise.Bind("no exit"), BudgetMs: 1000, PollMs: 20}
	if What == "raises"
		Retry.Settled := () => true
	if What == "gate"
		Retry.Settled := _RTE_Raise.Bind("no gate")
	ReloadTerminalHandoffClaim("Reload")
	AssertEqual(1, ReloadTerminalHandoffDeferClaim("Reload", Retry))
	Port["probe"]["armed"].RemoveAt(1)
	switch What {
		case "dead": Port["probe"]["alive"] := false
		case "late", "gate": Port["probe"]["now"] += 1000
		case "timer": Port["arm"] := _RTE_ArmAllBut.Bind(Port["arm"], 20)
	}
	_RTP_RunArmed(Port)
	AssertEqual("refuse", Record["stop_mode"])
	Port["probe"]["alive"] := false
	loop 3
		_RTP_RunArmed(Port)
	AssertEqual(1, Reasons.Length, "the caller is told once")
	AssertEqual(Expected, Reasons[1])
	if Logged != ""
		AssertEqual(1, _RTE_Count(Lines, Logged))
}
_RTE_ArmAllBut(ArmFn, Refused, Callback, DelayMs) {
	if DelayMs == Refused
		throw Error("no timer")
	return ArmFn.Call(Callback, DelayMs)
}
for _RTE_DeferRow in [
	["dead", "the successor exited while the reload was deferred", ""],
	["late", "the interrupted work did not settle within 1000 ms", ""],
	["gate", "the interrupted work did not settle within 1000 ms", "A deferred reload could not read its gate: no gate."],
	["raises", "the retry of the reload raised", "The retry of the reload raised: no exit."],
	["timer", "the retry of the reload could not be armed", "The retry of the reload could not be armed: no timer."]
]
	Test("reload terminal: a deferred reload that ends as " . _RTE_DeferRow[1] . " says why (reload-terminal-edges)",
		_RTE_With.Bind("defer-" . _RTE_DeferRow[1], _RTE_ADeferredReloadEnds.Bind(_RTE_DeferRow*)))

_RTE_ADeferredReloadWaits(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port), Asked := 0
	Retry := {Settled: () => (Asked += 1, false), Run: _RTE_Raise.Bind("must not run"), BudgetMs: 1000, PollMs: 20}
	ReloadTerminalHandoffClaim("Reload")
	ReloadTerminalHandoffDeferClaim("Reload", Retry)
	Port["probe"]["armed"].RemoveAt(1)
	Port["probe"]["now"] += 999
	Port["probe"]["alive_throw"] := true
	AssertEqual(1, _RTP_RunArmed(Port))
	AssertEqual(0, Asked, "a successor that cannot be read is never replaced on trust")
	AssertEqual(1, _RTE_Count(Lines, "The successor of a deferred reload could not be probed: Injected native liveness failure."))
	Port["probe"]["alive_throw"] := false
	AssertEqual(1, _RTP_RunArmed(Port), "it is looked at again")
	AssertEqual(1, Asked)
	AssertEqual("pending", Record["state"], "one millisecond before the budget it waits")
	; An exit that took the record over owns what happens next.
	Record["state"] := "claimed"
	AssertEqual(1, _RTP_RunArmed(Port))
	AssertEqual(1, Asked)
	AssertEqual(0, Port["probe"]["armed"].Length)
}
Test("reload terminal: a deferred reload waits while its work goes on (reload-terminal-edges)",
	() => _RTE_With("defer-wait", _RTE_ADeferredReloadWaits))





; =====================================
; =====================================
; ======= 2/ Failed Retirements =======
; =====================================
; =====================================

_RTE_ACompensationThatFailsKeepsTheRecord(Bundle, Port, Lines) {
	Port["probe"]["alive"] := false
	Record := _RTP_Pending(Bundle, Port, 0, _RTP_Record.Bind("commit"), _RTP_Record.Bind("abort"),
		_RTP_Record.Bind("refused"), _RTP_Record.Bind("release"), _RTE_Raise.Bind("locked"))
	ReloadTerminalHandoffClaim("Reload")
	ReloadTerminalHandoffCommit(Record)
	AssertEqual(1, ReloadTerminalHandoffRefuse(Record, "late gate"), "the withdrawal was accepted")
	AssertEqual("compensation_failed", Record["state"])
	AssertEqual("launch,commit,abort", _RTP_Join(_RTP_Events), "the caller is not told of a half-undone reload")
	AssertEqual(1, _RTE_Count(Lines, "Reload retraction raised: locked."))
	AssertEqual(1, _RTE_Count(Lines, "The pause intent published for the refused reload could not be retracted; the next start restores the pause."))
	AssertEqual(1, ReloadTerminalHandoffActive(), "its bundle stays owned")
	; Hand the record back so the fixture can release its bundle.
	Record["state"] := "refusal_ready"
	_ReloadTerminalHandoffDeliverRefusal(Record, "test end")
}
Test("reload terminal: a pause intent that cannot be withdrawn keeps the record (reload-terminal-edges)",
	() => _RTE_With("compensation", _RTE_ACompensationThatFailsKeepsTheRecord))

_RTE_ACloseThatFailsIsRetained(CloseFn, Raised, Bundle, Port, Lines) {
	global _ReloadTerminalHandoff, _ReloadTerminalRetirements
	Port["probe"]["alive"] := false
	Port["close"] := CloseFn
	Record := _RTP_Pending(Bundle, Port, 0, 0, 0, _RTP_Record.Bind("refused"))
	ReloadTerminalHandoffRefuse(Record, "vetoed")
	_RTP_RunArmed(Port)
	try {
		AssertEqual("launch,refused", _RTP_Join(_RTP_Events), "the caller is told all the same")
		AssertEqual("close_failed", Record["state"])
		AssertTrue(_ReloadTerminalRetirements.Get(Record["id"], 0) == Record, "the handle keeps an owner")
		AssertFalse(_ReloadTerminalHandoff is Map)
		AssertEqual(1, ReloadTerminalHandoffActive())
		AssertEqual(0, ReloadTerminalHandoffNativeStopPending(), "a stopped process is no stop debt")
		AssertEqual(1, _RTE_Count(Lines, "Reload successor handle close remains unacknowledged; its owning record is retained."))
		AssertEqual(Raised, _RTE_Count(Lines, "Reload successor handle close raised: bad handle."))
		AssertEqual(0, ReloadTerminalHandoffPrepare(Bundle), "no new hand-off starts over it")
	} finally _ReloadTerminalRetirements.Delete(Record["id"])
}
for _RTE_CloseRow in [["0", _RTE_Answer.Bind(0), 0], ["text", _RTE_Answer.Bind("1"), 0], ["2", _RTE_Answer.Bind(2), 0],
		["an error", _RTE_Raise.Bind("bad handle"), 1]]
	Test("reload terminal: a handle whose close answers " . _RTE_CloseRow[1] . " stays owned (reload-terminal-edges)",
		_RTE_With.Bind("close", _RTE_ACloseThatFailsIsRetained.Bind(_RTE_CloseRow[2], _RTE_CloseRow[3])))

_RTE_AStopIsReportedOnce(Bundle, Port, Lines) {
	Port["probe"]["terminate_throw"] := true
	Record := _RTP_Pending(Bundle, Port)
	AssertEqual(1, ReloadTerminalHandoffNativeStopPending(), "a launched successor is still to be stopped")
	AssertEqual(0, ReloadTerminalHandoffRefuse(Record, "vetoed"))
	AssertEqual(0, ReloadTerminalHandoffRefuse(Record, "again"), "a second refusal answers the first one's request")
	loop 3
		_RTP_RunArmed(Port)
	AssertEqual(1, Port["probe"]["terminated"])
	AssertEqual(1, _RTE_Count(Lines, "Reload successor pid 4242 stop request failed: termination raised: "
		. "Injected native termination failure.; native ownership remains retained."))
	AssertEqual(0, _RTE_Count(Lines, "termination was not acknowledged"), "one failed stop is one line")
	AssertEqual("vetoed", Record["stop_reason"], "the first reason is the reason")
	AssertEqual(1, ReloadTerminalHandoffNativeStopPending())
	Port["probe"]["alive"] := false
	_RTP_RunArmed(Port)
	AssertEqual(1, _RTE_Count(Lines, "Stopped reload successor pid 4242."))
	AssertEqual(1, _RTE_Count(Lines, "Reload refused after launch: vetoed."))
	AssertEqual(0, ReloadTerminalHandoffNativeStopPending())
}
Test("reload terminal: a stop that fails is reported once and watched (reload-terminal-edges)",
	() => _RTE_With("stop", _RTE_AStopIsReportedOnce))

_RTE_OnlyAStoppingRecordIsStopped(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port)
	AssertEqual(0, _ReloadTerminalHandoffStopSuccessor(Record))
	AssertEqual(0, Port["probe"]["terminated"], "a reload still under way keeps its successor")
	ReloadTerminalHandoffRefuse(Record, "vetoed")
	AssertEqual(1, Port["probe"]["terminated"])
	Port["probe"]["alive"] := false
	Record["stop_busy"] := true
	AssertEqual(0, _ReloadTerminalHandoffStopSuccessor(Record), "a stop already running is not entered twice")
	AssertEqual("stopping", Record["state"])
	Record["stop_busy"] := false
	AssertEqual(1, _ReloadTerminalHandoffStopSuccessor(Record))
	AssertEqual("refusal_ready", Record["state"])
	Record["abort"] := _RTE_Raise.Bind("undone twice")
	AssertEqual(0, _ReloadTerminalHandoffCompleteStop(Record), "what was undone is not undone again")
	AssertEqual("refusal_ready", Record["state"])
	AssertEqual(0, _RTE_Count(Lines, "undone twice"))
}
Test("reload terminal: only a refused reload stops its successor, one stop at a time (reload-terminal-edges)",
	() => _RTE_With("stopping", _RTE_OnlyAStoppingRecordIsStopped))

_RTE_ALivenessIsABoolean(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port)
	for Alive in ["1", 2, -1, ""] {
		Port["probe"]["alive"] := Alive
		if A_Index == 1
			AssertEqual(0, ReloadTerminalHandoffRefuse(Record, "vetoed"))
		else
			_RTP_RunArmed(Port)
		AssertEqual("stopping", Record["state"], "a liveness of " . Type(Alive) . " proves no end")
		AssertEqual(0, Port["probe"]["terminated"])
	}
	AssertEqual(1, _RTE_Count(Lines, "Reload successor native retirement remains owned: "
		. "The reload successor liveness port did not return a Boolean.."))
}
Test("reload terminal: only 0 proves that the successor ended (reload-terminal-edges)",
	() => _RTE_With("liveness", _RTE_ALivenessIsABoolean))

_RTE_AnExitIsAbandonedOnlyOnce(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port), Resumed := 0
	AssertEqual(0, ReloadTerminalHandoffPrepareAbandon(Record, "Exit", 1), "a continuation is callable")
	AssertEqual("pending", Record["state"])
	AssertEqual(0, ReloadTerminalHandoffPrepareAbandon(Map("id", -1), "Exit"), "another record is not this one")
	Port["probe"]["alive"] := false
	AssertEqual(1, ReloadTerminalHandoffPrepareAbandon(Record, "Exit", (*) => Resumed += 1))
	AssertEqual("abandon_ready", Record["state"])
	AssertEqual(1, ReloadTerminalHandoffPrepareAbandon(Record, "Exit"), "asking again finds it ready")
	AssertEqual(Record, ReloadTerminalHandoffPending(), "until the exit takes it, it is still the pending one")
	_RTP_RunArmed(Port)
	AssertEqual(0, Resumed, "an exit that did not have to wait goes on by itself")
	AssertEqual(0, ReloadTerminalHandoffRefuse(Record, "late"), "an abandoned reload is not refused")
	AssertEqual(1, ReloadTerminalHandoffAbandon(Record, "Logoff"))
	AssertEqual("abandoned", Record["state"])
	AssertEqual(1, _RTE_Count(Lines, "Exit reason 'Logoff' superseded the pending reload."))
	AssertEqual(0, ReloadTerminalHandoffAbandon(Record, "Logoff"))
}
Test("reload terminal: an exit takes over a reload once (reload-terminal-edges)",
	() => _RTE_With("abandon", _RTE_AnExitIsAbandonedOnlyOnce))

_RTE_ARefusalNeedsAReloadUnderWay(Bundle, Port, Lines) {
	AssertEqual(0, ReloadTerminalHandoffRefuseForShutdown("Reload", "gate"), "nothing is pending")
	AssertEqual(0, ReloadTerminalHandoffClaim("Reload"))
	Record := _RTP_Pending(Bundle, Port)
	for Reason in ["reload", "Exit", 5] {
		AssertEqual(0, ReloadTerminalHandoffClaim(Reason), "OnExit's own word, exactly")
		AssertEqual(0, ReloadTerminalHandoffRefuseForShutdown(Reason, "gate"))
		AssertEqual(0, ReloadTerminalHandoffDeferClaim(Reason, {}))
	}
	AssertEqual("pending", Record["state"])
	AssertEqual(1, ReloadTerminalHandoffRefuseForShutdown("Reload", "the log is busy"))
	AssertEqual("an OnExit gate refused the close request (the log is busy)", Record["stop_reason"])
}
Test("reload terminal: a gate refuses only the reload that asked (reload-terminal-edges)",
	() => _RTE_With("gate", _RTE_ARefusalNeedsAReloadUnderWay))

_RTE_StopDebtByState() {
	Successor := Map("pid", 9)
	for Row in [["launching", 0, 0, 1], ["launching", 0, 1, 0], ["authorized", Successor, 0, 0], ["pending", Successor, 0, 1],
			["pending", 0, 0, 0], ["claimed", Successor, 0, 1], ["committed", Successor, 0, 1], ["commit_failed", Successor, 0, 1],
			["stopping", Successor, 0, 1], ["stopping", Successor, 1, 0], ["finished", Successor, 0, 0]]
		AssertEqual(Row[4], _ReloadTerminalHandoffNativeStopDebt(Map("state", Row[1], "successor", Row[2],
			"stop_acknowledged", Row[3])), Row[1] . " acknowledged=" . Row[3])
}
Test("reload terminal: only a live successor is a stop debt (reload-terminal-edges)", _RTE_StopDebtByState)

_RTE_TheRefusalNotice() {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink, Shown := []
	NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push([Message, Title]), 1))
	try {
		ReloadRefusalDeliver(0, "vetoed")
		ReloadRefusalDeliver((Reason) => Shown.Push([Reason]), "vetoed")
	} finally NotifierSetDisplaySink(Saved)
	AssertEqual(2, Shown.Length)
	AssertEqual(t("init.reload_refused_body"), Shown[1][1])
	AssertEqual(t("init.reload_refused_title"), Shown[1][2])
	AssertEqual("vetoed", Shown[2][1], "a caller hears the reason itself")
}
Test("reload terminal: a refusal nobody takes is told to the user (reload-terminal-edges)", _RTE_TheRefusalNotice)
