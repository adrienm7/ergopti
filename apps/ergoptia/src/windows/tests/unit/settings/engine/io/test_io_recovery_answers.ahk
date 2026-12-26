; tests/unit/settings/engine/io/test_io_recovery_answers.ahk

; ==============================================================================
; MODULE: What the recovery seams answer
; DESCRIPTION:
; Whether an accepted save still owes a durable publication, and whether a
; broken recovery callback lets a commit claim the live state is untouched.
; ==============================================================================

#Requires AutoHotkey v2.0





_TIOR_AcceptedRequestReportsItsDebt(Path) {
	State := _ConfigFullSaveCoordinator()
	AssertTrue(_ConfigFullSaveRequest(true, Path) > 0)
	AssertFalse(_ConfigFullSaveRequest(true, , State), "an accepted request owes nothing before a failure")
	_CFGFS_CreateActualDurableDebt(Path, [{ Section: "journal_debt_test", Key: "retained", Value: "native" }])
	AssertTrue(_ConfigFullSaveRequest(true, , State), "the accepted request now carries an unpublished write")
}
Test("io recovery: an accepted save says it still owes a publication",
	_CFGFS_DurableDebtFixture.Bind(_TIOR_AcceptedRequestReportsItsDebt))

; A cleanup that cannot run leaves whatever the plan prepared in place.
_TIOR_UncallableCompensationMayHaveChangedState() {
	Detail := "", Unchanged := true
	AssertFalse(_ConfigValidateCommitCallbacks(0, 0, "no", 0, 0, 0, &Detail, &Unchanged))
	AssertFalse(Unchanged, "an undo that cannot be called leaves the state unknown")
}
Test("io recovery: an uncallable compensation does not claim an untouched state",
	_TIOR_UncallableCompensationMayHaveChangedState)

; The undo failed, then keeping a recovery handle raised: the notice must not
; tell the user that nothing changed.
_TIOR_RaisingRetentionWarnsOfPartialState() {
	global _TIOC_Notices
	Outcome := _TIOE_Commit({ compensate: (*) => false, retain: _TIOC_Raise.Bind("boom") })
	AssertFalse(Outcome[1])
	AssertEqual(1, _TIOC_Notices.Length)
	AssertEqual(t("onboarding.error.write_failed"), _TIOC_Notices[1]["message"],
		"not the notice saying the settings were left as they were")
	FileDelete(Outcome[3])
}
Test("io recovery: a raising retention never reports an untouched state",
	_TIOR_RaisingRetentionWarnsOfPartialState)
