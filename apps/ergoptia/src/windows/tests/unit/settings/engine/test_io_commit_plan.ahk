; tests/unit/settings/engine/test_io_commit_plan.ahk

; ==============================================================================
; MODULE: Built commit plans
; DESCRIPTION:
; Candidate construction under the path lease: the refusals, the no-op, the
; rollback, cleanup and retention of a failed activation, and the durable
; outcome a caller reads.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Plans =======
; ========================
; ========================

_TIOP_Build(Path, Plan, Writes := unset, Context := "plan case", Owner := 0) {
	Results := IsSet(Writes) ? Writes : [true]
	return ConfigCommitBuilt(Path, Context, (*) => Plan, _TIOC_Writer.Bind(Results), _TIOC_Notify, Owner)
}

_TIOP_RefusedCandidates() {
	Cases := Map(
		"candidate construction was refused", (*) => 0,
		"candidate construction failed: kaput", _TIOC_Raise.Bind("kaput"),
		"candidate construction returned no update batch", (*) => { updates: 5, compensate: _TIOC_Fn("compensate") })
	for Detail, Builder in Cases {
		Path := _TIOC_File()
		Candidate := Builder, Context := "refused: " . Detail
		Log := _TIOC_Logged(() => AssertFalse(ConfigCommitBuilt(Path, Context, Candidate,
			_TIOC_Writer.Bind([true]), _TIOC_Notify)))
		AssertContains(Log, Detail)
		AssertEqual(InStr(Detail, "batch") ? "compensate" : "", _TIOC_Trace())
		_TIOC_AssertNotice("dialog.bulk_toggle.save_failed")
		_TIOC_AssertFree(Path)
		FileDelete(Path)
	}
}
Test("io plan: a refused candidate writes nothing and frees the path", _TIOP_RefusedCandidates)

_TIOP_InvalidOwnerIsRefused() {
	for Owner in ["owner", 1] {
		Path := _TIOC_File()
		Candidate := Owner, Context := "owner " . Owner
		Log := _TIOC_Logged(() => AssertFalse(_TIOP_Build(Path, { updates: _TIOC_Rows("x") }, , Context, Candidate)))
		AssertContains(Log, "invalid borrowed configuration owner")
		AssertEqual("", _TIOC_Trace())
		FileDelete(Path)
	}
}
Test("io plan: an owner that is neither lease nor zero is refused", _TIOP_InvalidOwnerIsRefused)

_TIOP_NoopWritesNothingAndSettles() {
	global _TIOC_Notices
	for Plan in [{ noop: true, compensate: _TIOC_Fn("compensate") }, Map("noop", true)] {
		Path := _TIOC_File()
		Outcome := Map()
		if Plan is Map
			Plan["durable_outcome"] := Outcome
		else
			Plan.durable_outcome := Outcome
		AssertTrue(_TIOP_Build(Path, Plan))
		AssertEqual("", _TIOC_Trace())
		AssertEqual(0, _TIOC_Notices.Length)
		AssertEqual("committed", Outcome["status"])
		AssertTrue(Outcome["committed"])
		_TIOC_AssertFree(Path)
		FileDelete(Path)
	}
}
Test("io plan: a no-op succeeds without writing or compensating", _TIOP_NoopWritesNothingAndSettles)

_TIOP_MapPlanRunsItsCallbacks() {
	Path := _TIOC_File()
	Plan := Map("updates", _TIOC_Rows("m"), "publish", _TIOC_Fn("publish"),
		"finalize", _TIOC_Fn("finalize"), "cleanup", _TIOC_Fn("cleanup"))
	AssertTrue(_TIOP_Build(Path, Plan))
	AssertEqual("write:m,finalize,cleanup,publish", _TIOC_Trace())
	_TIOC_AssertFree(Path)
	FileDelete(Path)
}
Test("io plan: a Map plan is honoured like an object plan", _TIOP_MapPlanRunsItsCallbacks)

_TIOP_Activation(Extra) {
	Plan := { updates: _TIOC_Rows("new"), rollback_updates: _TIOC_Rows("old"),
		finalize: _TIOC_Fn("finalize", false), publish: _TIOC_Fn("publish"),
		compensate: _TIOC_Fn("compensate"), retain: _TIOP_Retain }
	for Name, Value in Extra.OwnProps()
		Plan.%Name% := Value
	return Plan
}

_TIOP_Retain(Stage) {
	global _TIOC_Events
	_TIOC_Events.Push("retain:" . Stage)
	return true
}

_TIOP_RollbackRestoresTheOldValue() {
	Path := _TIOC_File()
	AssertFalse(_TIOP_Build(Path, _TIOP_Activation({}), [true, true]))
	AssertEqual("write:new,finalize,compensate,write:old", _TIOC_Trace())
	_TIOC_AssertNotice("dialog.bulk_toggle.save_failed")
	_TIOC_AssertFree(Path)
	FileDelete(Path)
}
Test("io plan: a refused activation rolls the durable value back", _TIOP_RollbackRestoresTheOldValue)

_TIOP_FailedRollbackIsRetained() {
	Path := _TIOC_File()
	Log := _TIOC_Logged(() => AssertFalse(_TIOP_Build(Path, _TIOP_Activation({}), [true, false])))
	AssertEqual("write:new,finalize,compensate,write:old,retain:rollback_failed", _TIOC_Trace())
	AssertContains(Log, "the durable rollback writer refused or returned a malformed status")
	_TIOC_AssertNotice("onboarding.error.write_failed")
	FileDelete(Path)
}
Test("io plan: a failed rollback keeps a recovery handle", _TIOP_FailedRollbackIsRetained)

_TIOP_NoRollbackWhileCandidateMayBeLive() {
	Path := _TIOC_File()
	AssertFalse(_TIOP_Build(Path, _TIOP_Activation({ compensate: _TIOC_Fn("compensate", false) }), [true, true]))
	AssertEqual("write:new,finalize,compensate,retain:compensation_failed", _TIOC_Trace())
	_TIOC_AssertNotice("onboarding.error.write_failed")
	FileDelete(Path)
}
Test("io plan: no rollback write when compensation failed", _TIOP_NoRollbackWhileCandidateMayBeLive)

_TIOP_ForwardPublicationAfterFailureNeedsNoRollback() {
	Path := _TIOC_File()
	Plan := { updates: _TIOC_Rows("new"), finalize: _TIOC_Fn("finalize", false),
		publish: _TIOC_Fn("publish"), publish_on_finalize_failure: true }
	AssertFalse(_TIOP_Build(Path, Plan))
	AssertEqual("write:new,finalize,publish", _TIOC_Trace())
	_TIOC_AssertNotice("onboarding.error.write_failed")
	FileDelete(Path)
	Path := _TIOC_File()
	Plan.rollback_updates := _TIOC_Rows("old")
	AssertFalse(_TIOP_Build(Path, Plan, [true, true]))
	AssertEqual("write:new,finalize,write:old", _TIOC_Trace(), "a rollback plan never publishes forward")
	FileDelete(Path)
}
Test("io plan: publish_on_finalize_failure publishes only without a rollback",
	_TIOP_ForwardPublicationAfterFailureNeedsNoRollback)

_TIOP_CleanupFailurePublishesAndRetains() {
	for Detail, Cleanup in Map("post-commit cleanup was refused", _TIOC_Fn("cleanup", false),
			"post-commit cleanup failed: locked", _TIOC_Raise.Bind("locked")) {
		Path := _TIOC_File()
		Plan := { updates: _TIOC_Rows("new"), publish: _TIOC_Fn("publish"), cleanup: Cleanup, retain: _TIOP_Retain }
		Failing := Plan, Context := "cleanup: " . Detail
		Log := _TIOC_Logged(() => AssertFalse(_TIOP_Build(Path, Failing, , Context)))
		AssertContains(Log, Detail)
		AssertContains(_TIOC_Trace(), "retain:cleanup_failed,publish")
		_TIOC_AssertNotice("onboarding.error.write_failed")
		FileDelete(Path)
	}
}
Test("io plan: a failed cleanup still publishes and keeps a handle", _TIOP_CleanupFailurePublishesAndRetains)

_TIOP_RetentionFailuresAreNamed() {
	for Detail, Retain in Map("recovery retention was refused", (*) => false,
			"recovery retention raised an error: no room", _TIOC_Raise.Bind("no room")) {
		Path := _TIOC_File()
		Plan := { updates: _TIOC_Rows("new"), compensate: _TIOC_Fn("compensate", false), retain: Retain }
		Failing := Plan, Context := "retain: " . Detail
		Log := _TIOC_Logged(() => AssertFalse(_TIOP_Build(Path, Failing, [false], Context)))
		AssertContains(Log, Detail)
		AssertContains(Log, "pre-commit compensation was refused or returned a malformed status")
		FileDelete(Path)
	}
}
Test("io plan: a retention that fails is written to the log", _TIOP_RetentionFailuresAreNamed)

_TIOP_UncallableRetainAndRollbackShapeRefuse() {
	Cases := Map("recovery retention callback is not callable", { retain: 5 },
		"post-commit cleanup callback is not callable", { cleanup: "x" },
		"durable rollback updates must be an Array", { rollback_updates: Map() })
	for Detail, Extra in Cases {
		Path := _TIOC_File()
		Plan := { updates: _TIOC_Rows("new") }
		for Name, Value in Extra.OwnProps()
			Plan.%Name% := Value
		Failing := Plan, Context := "shape: " . Detail
		Log := _TIOC_Logged(() => AssertFalse(_TIOP_Build(Path, Failing, , Context)))
		AssertContains(Log, Detail)
		AssertEqual("", _TIOC_Trace(), "no write for a malformed plan")
		FileDelete(Path)
	}
}
Test("io plan: a malformed retention, cleanup or rollback refuses", _TIOP_UncallableRetainAndRollbackShapeRefuse)
