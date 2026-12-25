; tests/unit/core/lifecycle/engine/test_transition_admission.ahk

; ==============================================================================
; MODULE: Lifecycle Transition Admission Tests
; DESCRIPTION:
; Which transactions, owners and answers the pause and resume bookkeeping
; accepts, what it records of a refusal, and when a pause must be compensated.
; The owners the driver registers are in test_transition.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with no transition on record, then puts the runner's own back.
_LTA_With(Body) {
	global _LifecycleLatestTransition, _LifecycleTransitionsByPhase, _LifecycleKeepAwakeAtPause
	Saved := [_LifecycleLatestTransition, _LifecycleTransitionsByPhase, _LifecycleKeepAwakeAtPause]
	_LifecycleLatestTransition := 0, _LifecycleTransitionsByPhase := Map(), _LifecycleKeepAwakeAtPause := false
	try Body.Call()
	finally {
		LoggerClearTestSink()
		_LifecycleLatestTransition := Saved[1], _LifecycleTransitionsByPhase := Saved[2]
		_LifecycleKeepAwakeAtPause := Saved[3]
	}
}

; What Body threw, as « Type: message », "" when it returned.
_LTA_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_LTA_Raise() {
	throw Error("no device")
}

_LTA_OnlyTheCurrentTransactionIsAdmitted() {
	AssertEqual("Error: unknown lifecycle transition phase: hibernate", _LTA_Thrown(() => LifecycleTransitionBegin("hibernate")))
	First := LifecycleTransitionBegin("quit")
	AssertEqual("quit", First.phase)
	AssertEqual(0, First.debt.Length)
	AssertEqual(0, First.started)
	AssertEqual(0, First.finished)
	Second := LifecycleTransitionBegin("quit")
	for Step in [LifecycleTransitionMarkStarted, LifecycleTransitionFinish, _LTA_RunQuitStep] {
		AssertEqual("Error: stale lifecycle transaction", _LTA_Thrown(Step.Bind(First)), "a replaced transaction")
		AssertEqual("TypeError: lifecycle transaction must be an object", _LTA_Thrown(Step.Bind("quit")))
		AssertEqual("Error: stale lifecycle transaction",
			_LTA_Thrown(Step.Bind({phase: "resume", debt: [], started: false, finished: false})), "a phase nobody began")
		for Field in ["phase", "debt", "started", "finished"] {
			Broken := {phase: "quit", debt: [], started: false, finished: false}
			Broken.DeleteProp(Field)
			AssertEqual("Error: invalid lifecycle transaction", _LTA_Thrown(Step.Bind(Broken)), "without " . Field)
		}
	}
	AssertEqual(0, First.started + First.finished, "a refused step changes nothing")
	Other := LifecycleTransitionBegin("resume")
	AssertEqual(1, LifecycleTransitionMarkStarted(Second), "another phase's transition does not retire this one")
	AssertEqual(1, Second.started)
	AssertEqual(1, LifecycleTransitionFinish(Second))
	AssertEqual(1, Second.finished)
	AssertEqual("Error: cannot start a finished lifecycle transition", _LTA_Thrown(() => LifecycleTransitionMarkStarted(Second)))
	AssertEqual("Error: cannot run an owner in a finished lifecycle transition", _LTA_Thrown(() => _LTA_RunQuitStep(Second)))
	AssertEqual(0, Other.finished)
}
_LTA_RunQuitStep(Transaction) {
	return _LifecycleRunRequiredStep(Transaction, "keyboard-layout", () => true)
}
Test("lifecycle transition: only the phase's current transaction is admitted (lifecycle-transition-admission)",
	() => _LTA_With(_LTA_OnlyTheCurrentTransactionIsAdmitted))

_LTA_TheAnswerOfAnOwner() {
	Transaction := LifecycleTransitionBegin("quit"), Ran := 0
	AssertEqual("Error: unregistered quit lifecycle owner: updater",
		_LTA_Thrown(() => _LifecycleRunRequiredStep(Transaction, "updater", () => Ran += 1)))
	AssertEqual(0, Ran, "an unregistered owner never runs")
	; An owner that acknowledges is read strictly, one that does not may answer anything.
	for Row in [[1, true, 1], [true, true, 1], ["1", true, 0], [1.0, true, 0], [2, true, 0], [0, true, 0],
			["", true, 0], [0, false, 1], ["", false, 1]] {
		Before := Transaction.debt.Length
		AssertEqual(Row[3], _LifecycleRunRequiredStep(Transaction, "keyboard-layout", _LTA_Same.Bind(Row[1]), Row[2]),
			"an owner that answered " . Type(Row[1]) . " " . String(Row[1]))
		AssertEqual(Row[3] ? Before : Before + 1, Transaction.debt.Length)
		if !Row[3]
			AssertEqual("returned false", Transaction.debt[Before + 1].message)
	}
	AssertEqual(0, _LifecycleRunRequiredStep(Transaction, "keyboard-layout", 0))
	AssertEqual("owner action is not callable", Transaction.debt[Transaction.debt.Length].message)
	AssertEqual(0, _LifecycleRunRequiredStep(Transaction, "keyboard-layout", _LTA_Raise))
	AssertEqual("no device", Transaction.debt[Transaction.debt.Length].message)
	AssertEqual("keyboard-layout", Transaction.debt[Transaction.debt.Length].owner)
	AssertEqual(0, LifecycleTransitionFinish(Transaction), "any debt fails the transition")
	AssertEqual(1, Transaction.finished, "and it is finished all the same")
}
_LTA_Same(Value) => Value
Test("lifecycle transition: an acknowledgement is the integer 1 (lifecycle-transition-admission)",
	() => _LTA_With(_LTA_TheAnswerOfAnOwner))

_LTA_ASnapshotIsACopy() {
	AssertEqual(0, LifecycleTransitionDebtSnapshot().Length, "nothing began yet")
	AssertEqual(0, LifecycleTransitionDebtSnapshot("quit").Length)
	Quit := LifecycleTransitionBegin("quit")
	_LifecycleRunRequiredStep(Quit, "keyboard-layout", _LTA_Raise)
	Resume := LifecycleTransitionBegin("resume")
	AssertEqual(0, LifecycleTransitionDebtSnapshot().Length, "without a phase, the latest transition is read")
	_LifecycleRunRequiredStep(Resume, "updater", 0)
	_LifecycleRunRequiredStep(Resume, "llm-menu", _LTA_Raise)
	Latest := LifecycleTransitionDebtSnapshot()
	AssertEqual(2, Latest.Length)
	AssertEqual("updater", Latest[1].owner)
	AssertEqual("owner action is not callable", Latest[1].message)
	AssertEqual("llm-menu", Latest[2].owner)
	AssertEqual("no device", Latest[2].message)
	Snapshot := LifecycleTransitionDebtSnapshot("quit")
	AssertEqual(1, Snapshot.Length)
	Snapshot[1].message := "changed"
	Snapshot.Pop()
	AssertEqual("no device", Quit.debt[1].message, "a reader cannot rewrite the record")
	AssertEqual(1, Quit.debt.Length)
}
Test("lifecycle transition: a debt snapshot is a copy of the phase asked (lifecycle-transition-admission)",
	() => _LTA_With(_LTA_ASnapshotIsACopy))

_LTA_CompensationNeedsAllThree() {
	AssertEqual(0, LifecycleTransitionNeedsCompensation("suspend"), "nothing was suspended")
	for Row in [[0, 0, 0, 0], [0, 0, 1, 0], [0, 1, 1, 0], [1, 0, 1, 0], [1, 1, 0, 0], [1, 1, 1, 1]] {
		Transaction := LifecycleTransitionBegin("suspend")
		if Row[2]
			LifecycleTransitionMarkStarted(Transaction)
		if Row[3]
			_LifecycleRunRequiredStep(Transaction, "keep-awake", _LTA_Raise)
		if Row[1]
			LifecycleTransitionFinish(Transaction)
		AssertEqual(Row[4], LifecycleTransitionNeedsCompensation("suspend"),
			Format("finished={1} started={2} debt={3}", Row[1], Row[2], Row[3]))
	}
}
Test("lifecycle transition: only a finished, started and indebted pause is compensated (lifecycle-transition-admission)",
	() => _LTA_With(_LTA_CompensationNeedsAllThree))

_LTA_KeepAwakeComesBackOnce() {
	global _LifecycleKeepAwakeAtPause, _LOGGER_DEDUP_KEY
	Lines := [], Starts := 0
	LoggerSetTestSink((Line) => Lines.Push(Line))
	AssertEqual(1, _LifecycleRestoreKeepAwake(() => Starts += 1), "it did not run at the pause")
	AssertEqual(0, Starts)
	for Row in [[_LTA_Same.Bind(1), 1, ""], [_LTA_Same.Bind(2), 0, "Keep-awake could not start again on resume."],
			[_LTA_Same.Bind(0), 0, "Keep-awake could not start again on resume."],
			[_LTA_Raise, 0, "Keep-awake could not start again on resume: no device."]] {
		_LifecycleKeepAwakeAtPause := true, _LOGGER_DEDUP_KEY := ""
		Lines.Length := 0
		AssertEqual(Row[2], _LifecycleRestoreKeepAwake(Row[1]))
		AssertEqual(0, _LifecycleKeepAwakeAtPause, "the next resume does not start it a second time")
		AssertEqual(Row[2] ? 0 : 1, Lines.Length)
		if !Row[2]
			AssertContains(Lines[1], Row[3])
	}
}
Test("lifecycle transition: keep-awake is given back once, its failure logged (lifecycle-transition-admission)",
	() => _LTA_With(_LTA_KeepAwakeComesBackOnce))
