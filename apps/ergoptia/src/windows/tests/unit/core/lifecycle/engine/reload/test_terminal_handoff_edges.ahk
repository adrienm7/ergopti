; tests/unit/core/lifecycle/engine/reload/test_terminal_handoff_edges.ahk

; ==============================================================================
; MODULE: Reload Terminal Hand-off Edge Tests
; DESCRIPTION:
; What a hand-off requires before it exists, the exact answers a callback must
; give, and which observers hear a refusal. Its bounds and failed retirements are in
; test_terminal_handoff_bounds.ahk. The successful and refused reloads end to end are in
; test_terminal_pending.ahk and test_successor_quiescence.ahk, whose fake
; successor these tests drive.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../support/core/lifecycle_child/terminal_fixture.ahk





; ================================
; ================================
; ======= 1/ Preconditions =======
; ================================
; ================================

_RTE_APreparationIsComplete(Bundle, Port, Lines) {
	AssertEqual(0, ReloadTerminalHandoffPrepare("bundle"), "a bundle is an object")
	for Position in [1, 2, 3, 4, 5, 6] {
		for Bad in [1, "", "0"] {
			Arguments := [0, 0, 0, 0, 0, 0]
			Arguments[Position] := Bad
			AssertEqual(0, ReloadTerminalHandoffPrepare(Bundle, Arguments*),
				"callback " . Position . " of " . Type(Bad) . " <" . String(Bad) . ">")
		}
	}
	AssertEqual(0, ReloadTerminalHandoffPending())
	First := ReloadTerminalHandoffPrepare(Bundle)
	AssertEqual("authorized", First["state"])
	AssertEqual(0, ReloadTerminalHandoffPending(), "an authorized record has no successor yet")
	AssertEqual(1, ReloadTerminalHandoffActive())
	AssertEqual(0, ReloadTerminalHandoffPrepare(Bundle), "one hand-off at a time")
	AssertEqual(1, ReloadTerminalHandoffCancel(First))
	AssertEqual("canceled", First["state"])
	AssertEqual(0, ReloadTerminalHandoffActive())
	AssertEqual(0, ReloadTerminalHandoffCancel(First), "a withdrawn record is gone")
	Second := ReloadTerminalHandoffPrepare(Bundle)
	AssertEqual(First["id"] + 1, Second["id"], "each record has its own number")
	AssertEqual(1, ReloadTerminalHandoffCancel(Second))
}
Test("reload terminal: a record exists only with a bundle and usable callbacks (reload-terminal-edges)",
	() => _RTE_With("prepare", _RTE_APreparationIsComplete))

_RTE_ALaunchNeedsItsPort(Bundle, Port, Lines) {
	AssertEqual("TypeError: Reload terminal hand-off requires a successor launcher.",
		_RTE_Thrown(() => ReloadTerminalInvoke(Bundle, 0, 0, Port)))
	AssertEqual("TypeError: Reload terminal hand-off requires a successor port.",
		_RTE_Thrown(() => ReloadTerminalInvoke(Bundle, 0, _RTP_LaunchReturnsAtOnce, {})))
	for Name in ["alive", "terminate", "close", "arm", "now"] {
		for Missing in [true, false] {
			Broken := Port.Clone()
			if Missing
				Broken.Delete(Name)
			else
				Broken[Name] := 1
			AssertEqual("TypeError: Reload terminal port lacks a callable '" . Name . "'.",
				_RTE_Thrown(ReloadTerminalInvoke.Bind(Bundle, 0, _RTP_LaunchReturnsAtOnce, Broken)))
		}
	}
	AssertEqual("", _RTP_Join(_RTP_Events), "no successor starts without a way to stop it")
	AssertEqual(0, ReloadTerminalHandoffActive())
}
Test("reload terminal: nothing launches without the whole port (reload-terminal-edges)",
	() => _RTE_With("port", _RTE_ALaunchNeedsItsPort))

_RTE_ASuccessorHasAProcess(Bundle, Port, Lines) {
	global _LOGGER_DEDUP_KEY
	for Launched in [0, Map(), Map("pid", 0), Map("pid", -4), Map("pid", "4242"), Map("pid", 1.5)] {
		Lines.Length := 0, _LOGGER_DEDUP_KEY := ""
		AssertEqual(0, ReloadTerminalInvoke(Bundle, 0, _RTE_Answer.Bind(Launched), Port))
		AssertEqual(1, _RTE_Count(Lines, "Reload successor launch failed: the launcher returned no successor process."))
		AssertEqual(0, ReloadTerminalHandoffActive(), "the caller still owns its bundle")
	}
	AssertEqual(1, ReloadTerminalInvoke(Bundle, 0, _RTE_Answer.Bind(Map("pid", 1)), Port), "any process id is one")
	AssertEqual(1, _RTE_Count(Lines, "for reload successor pid 1 to ask this instance to close"))
	AssertEqual(1000, ReloadTerminalHandoffPending()["launch_tick"], "the wait counts from the launch")
	AssertEqual(500, Port["probe"]["armed"][1]["ms"], "a dead successor is noticed within half a second")
}
Test("reload terminal: a launch that names no process launched nothing (reload-terminal-edges)",
	() => _RTE_With("successor", _RTE_ASuccessorHasAProcess))

_RTE_AFailedClockRefuses(Bundle, Port, Lines) {
	Port["now"] := _RTE_Raise.Bind("no clock")
	Port["probe"]["alive"] := false
	Reasons := []
	AssertEqual(1, ReloadTerminalInvoke(Bundle, 0, _RTP_LaunchReturnsAtOnce, Port, 0, 0, (Reason) => Reasons.Push(Reason)),
		"the successor exists: the bundle is the hand-off's")
	_RTP_RunArmed(Port)
	AssertEqual(1, Reasons.Length)
	AssertEqual("the successor launch clock failed: no clock", Reasons[1])
}
Test("reload terminal: a launch that cannot be timed is refused (reload-terminal-edges)",
	() => _RTE_With("clock", _RTE_AFailedClockRefuses))





; ==================================
; ==================================
; ======= 2/ Exact Callbacks =======
; ==================================
; ==================================

_RTE_ACancelNeedsItsAbort(Bundle, Port, Lines) {
	global _ReloadTerminalHandoff
	for Row in [[_RTE_Answer.Bind(1), 1, "canceled"], [_RTE_Answer.Bind(0), 0, "cancel_failed"],
			[_RTE_Answer.Bind("1"), 0, "cancel_failed"], [_RTE_Answer.Bind(2), 0, "cancel_failed"],
			[_RTE_Raise.Bind("locked"), 0, "cancel_failed"]] {
		Record := ReloadTerminalHandoffPrepare(Bundle, 0, 0, Row[1])
		AssertEqual(Row[2], ReloadTerminalHandoffCancel(Record))
		AssertEqual(Row[3], Record["state"])
		AssertFalse(_ReloadTerminalHandoff is Map, "a failed abort keeps no record")
	}
	AssertEqual(1, _RTE_Count(Lines, "Reload terminal abort failed: locked."))
}
Test("reload terminal: an abort that does not acknowledge fails the withdrawal (reload-terminal-edges)",
	() => _RTE_With("cancel", _RTE_ACancelNeedsItsAbort))

_RTE_ACommitIsTheIntegerOne(Commit, Expected, Logged, Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port, 0, Commit)
	AssertEqual(0, ReloadTerminalHandoffCommit(Record), "an unclaimed record commits nothing")
	AssertEqual("pending", Record["state"])
	AssertEqual(Record, ReloadTerminalHandoffClaim("Reload"))
	AssertEqual(1, _RTE_Count(Lines, "Reload successor pid 4242 asked this instance to close after 0 ms."))
	AssertEqual(0, ReloadTerminalHandoffCommit(Map("id", Record["id"], "state", "claimed")), "nor does another record")
	AssertEqual(Expected, ReloadTerminalHandoffCommit(Record))
	AssertEqual(Expected ? "committed" : "commit_failed", Record["state"])
	AssertEqual(0, ReloadTerminalHandoffCommit(Record), "a commit runs once")
	AssertEqual(Logged, _RTE_Count(Lines, "Reload terminal commit failed: disk full."))
	AssertEqual(Expected, ReloadTerminalHandoffFinish(Record), "only a committed record finishes")
}
for _RTE_CommitRow in [["nothing to commit", 0, 1, 0], ["1", _RTE_Answer.Bind(1), 1, 0], ["true text", _RTE_Answer.Bind("1"), 0, 0],
		["2", _RTE_Answer.Bind(2), 0, 0], ["0", _RTE_Answer.Bind(0), 0, 0], ["an error", _RTE_Raise.Bind("disk full"), 0, 1]]
	Test("reload terminal: a commit that answers " . _RTE_CommitRow[1] . " is read exactly (reload-terminal-edges)",
		_RTE_With.Bind("commit", _RTE_ACommitIsTheIntegerOne.Bind(_RTE_CommitRow[2], _RTE_CommitRow[3], _RTE_CommitRow[4])))

_RTE_AFinishRunsOnce(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port, _RTE_Raise.Bind("no notice"), _RTP_Record.Bind("commit"))
	AssertEqual(0, ReloadTerminalHandoffFinish(Record), "a pending reload is not finished")
	ReloadTerminalHandoffClaim("Reload")
	for Bad in [1, "", "0"]
		AssertEqual(0, ReloadTerminalHandoffFinish(Record, Bad), "a teardown of " . Type(Bad))
	AssertEqual("claimed", Record["state"], "a refused finish leaves the claim")
	AssertEqual(1, ReloadTerminalHandoffFinish(Record, _RTE_Raise.Bind("no hook")),
		"past the last gate, no callback can undo the reload")
	AssertEqual("launch,commit", _RTP_Join(_RTP_Events), "a claimed record commits on its way")
	AssertEqual("finished", Record["state"])
	AssertEqual(1, _RTE_Count(Lines, "Reload terminal teardown callback failed after acceptance: no hook."))
	AssertEqual(1, _RTE_Count(Lines, "Reload terminal callback failed after every refusal gate accepted: no notice."))
	AssertEqual(0, ReloadTerminalHandoffFinish(Record))
	AssertEqual(0, ReloadTerminalHandoffActive())
}
Test("reload terminal: an accepted reload finishes once whatever its callbacks do (reload-terminal-edges)",
	() => _RTE_With("finish", _RTE_AFinishRunsOnce))

_RTE_ObserversAreKeyedByOwner(Bundle, Port, Lines) {
	Record := _RTP_Pending(Bundle, Port), Owner := {}, Heard := []
	AssertEqual("TypeError: A reload refusal observer needs an owner identity.",
		_RTE_Thrown(() => ReloadTerminalHandoffObserveRefusal(Record, "me", (*) => 0)))
	AssertEqual("TypeError: A reload refusal observer must be callable.",
		_RTE_Thrown(() => ReloadTerminalHandoffObserveRefusal(Record, Owner, 0)))
	AssertEqual(1, ReloadTerminalHandoffObserveRefusal(Record, Owner, (Reason) => Heard.Push("first " . Reason)))
	AssertEqual(1, ReloadTerminalHandoffObserveRefusal(Record, Owner, (Reason) => Heard.Push("second " . Reason)))
	ReloadTerminalHandoffClaim("Reload")
	AssertEqual(0, ReloadTerminalHandoffObserveRefusal(Record, {}, (Reason) => Heard.Push("late")),
		"an exit under way takes no new observer")
	Port["probe"]["alive"] := false
	ReloadTerminalHandoffRefuse(Record, "vetoed")
	_RTP_RunArmed(Port), _RTP_RunArmed(Port)
	AssertEqual("second vetoed", _RTP_Join(Heard), "an owner is told once, by its last callback")
}
Test("reload terminal: an observer is known by its owner (reload-terminal-edges)",
	() => _RTE_With("observers", _RTE_ObserversAreKeyedByOwner))
