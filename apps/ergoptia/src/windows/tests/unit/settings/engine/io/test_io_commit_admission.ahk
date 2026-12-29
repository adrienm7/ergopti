; tests/unit/settings/engine/io/test_io_commit_admission.ahk

; ==============================================================================
; MODULE: Commits that lose their right to publish, and their exact words
; DESCRIPTION:
; What happens to a change whose owner or admission is withdrawn before, during
; and after its durable write; which undo and recovery steps then run; and the
; whole sentence each refusal leaves in the log.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Commits Plan on Path and checks what the user and the log are told: Words is
; the whole detail, or its beginning when it ends in a blank; Partial says that the change may be half applied.
_TICM_Refused(Path, Plan, Writer, Words, Partial := true, Owner := 0) {
	global _TIOC_Notices
	_TIOC_Notices := []
	Log := _TIFW_Logged(() => AssertEqual(0, ConfigCommitBuilt(Path, "the case", (*) => Plan, Writer,
		_TIOC_Notify, Owner)))
	AssertContains(Log, "Could not persist the case: " . Words . (SubStr(Words, -1) == " " ? "" : "."))
	_TIOC_AssertNotice(Partial ? "onboarding.error.write_failed" : "dialog.bulk_toggle.save_failed")
}

; Every callback of a plan, each one recorded.
_TICM_Plan(Changes := Map()) {
	Plan := { updates: _TIOC_Rows("new"), compensate: _TIOC_Fn("compensate"), finalize: _TIOC_Fn("finalize"),
		publish: _TIOC_Fn("publish"), cleanup: _TIOC_Fn("cleanup"), retain: _TIOP_Retain }
	for Name, Value in Changes
		Plan.%Name% := Value
	return Plan
}

_TICM_Case(Name, Body) {
	Run() {
		Path := _TIOC_File()
		try Body.Call(Path)
		finally FileDelete(Path)
	}
	Test("io admission: " . Name, Run)
}

; A name another transaction holds for the time of Body.
_TICM_Reading(Path, Body) {
	Token := FileReadActivityEnter(Path)
	try return Body.Call()
	finally FileReadActivityLeave(Token)
}





; ===============================================
; ===============================================
; ======= 2/ Ownership lost after a write =======
; ===============================================
; ===============================================

; The lease goes away while the writer runs: the bytes are on disk, but nothing
; may be published, undone or rolled back in this commit's name any more.
_TICM_LeaseLostInWriter(Path) {
	Writer(Target, Updates) {
		_TIOC_Note("write", 1)
		_ConfigWriteLeaseRelease(_ConfigWriteLeaseCurrent(Target))
		return 1
	}
	_TICM_Refused(Path, _TICM_Plan(Map("rollback_updates", _TIOC_Rows("old"))), Writer,
		"the durable write succeeded but logical publication ownership was withdrawn")
	AssertEqual("write,retain:publication_admission_withdrawn", _TIOC_Trace())
	AssertTrue(_ConfigPublicationHasRecoveryDebt(Path), "the write stays to be reconciled")
}
_TICM_Case("a lease lost during the write publishes nothing", _TICM_LeaseLostInWriter)

_TICM_WithdrawnInFinalize(Path) {
	Live := { yes: 1 }
	Plan := _TICM_Plan(Map("admission", () => Live.yes, "finalize", () => (Live.yes := 0, 1)))
	_TICM_Refused(Path, Plan, 0, "the durable write succeeded but live publication failed: "
		. "logical publication ownership was withdrawn after durable ")
	AssertEqual("cleanup,retain:publication_admission_withdrawn", _TIOC_Trace())
	AssertTrue(_ConfigPublicationHasRecoveryDebt(Path))
	AssertContains(FileRead(Path, "UTF-8"), 'b = "new"')
}
_TICM_Case("an admission withdrawn before the publication publishes nothing", _TICM_WithdrawnInFinalize)

_TICM_RefusedBeforeWriter(Path) {
	Outcome := Map()
	_TICM_Refused(Path, _TICM_Plan(Map("admission", (*) => 0, "durable_outcome", Outcome)), 0,
		"the configuration writer failed: logical publication admission refused before writer invocation", false)
	AssertEqual("compensate", _TIOC_Trace(), "an undone preparation needs no recovery handle")
	AssertEqual(0, Outcome.Count, "a writer that never started has no outcome")
	_TIOC_AssertFree(Path)
}
_TICM_Case("a refused admission stops before the writer", _TICM_RefusedBeforeWriter)





; =====================================
; =====================================
; ======= 3/ Words of a failure =======
; =====================================
; =====================================

_TICM_FinalizeWords(Path) {
	Ok := _TIOC_Writer.Bind([1, 1, 1, 1, 1])
	_TICM_Refused(Path, _TICM_Plan(Map("finalize", (*) => 0)), Ok,
		"the durable write succeeded but finalization was refused")
	_TICM_Refused(Path, _TICM_Plan(Map("finalize", _TIOC_Raise.Bind("boom"))), Ok,
		"the durable write succeeded but finalization failed: boom")
	AssertEqual("write:new,write:new", _TIOC_Trace(), "a plan that does not ask for it is not published")
	Both := Map("finalize", (*) => 0, "publish_on_finalize_failure", true, "publish", _TIOC_Raise.Bind("boom"))
	_TICM_Refused(Path, _TICM_Plan(Both), Ok, "the durable write succeeded but finalization was refused; "
		. "authoritative live publication after finalization failure also failed: boom")
	_TICM_Refused(Path, _TICM_Plan(Map("publish", _TIOC_Raise.Bind("boom"))), Ok,
		"the durable write succeeded but live publication failed: boom")
}
_TICM_Case("a failed finalization or publication reads as one sentence", _TICM_FinalizeWords)

_TICM_CleanupWords(Path) {
	Ok := _TIOC_Writer.Bind([1, 1])
	_TICM_Refused(Path, _TICM_Plan(Map("cleanup", _TIOC_Raise.Bind("boom"))), Ok, "post-commit cleanup failed: boom")
	_TICM_Refused(Path, _TICM_Plan(Map("cleanup", (*) => 0)), Ok, "post-commit cleanup was refused")
	AssertEqual("write:new,finalize,retain:cleanup_failed,publish,"
		. "write:new,finalize,retain:cleanup_failed,publish", _TIOC_Trace())
}
_TICM_Case("a failed cleanup is told once", _TICM_CleanupWords)

_TICM_WriterWords(Path) {
	_TICM_Refused(Path, _TICM_Plan(), (*) => 0,
		"the configuration writer refused or returned a malformed status", false)
	AssertEqual("compensate", _TIOC_Trace())
	_TICM_Refused(Path, _TICM_Plan(Map("compensate", (*) => 0)), (*) => 0,
		"the configuration writer refused or returned a malformed status; "
		. "pre-commit compensation was refused or returned a malformed status")
	AssertEqual("compensate,retain:compensation_failed", _TIOC_Trace(), "an undo that failed leaves a handle")
}
_TICM_Case("a refused writer is undone, or leaves a handle", _TICM_WriterWords)

; A rollback runs behind an earlier sentence, with either way to fail.
_TICM_RollbackWords(Path) {
	Start := "the durable write succeeded but finalization was refused; the durable rollback writer "
	Rows := Map("finalize", (*) => 0, "rollback_updates", _TIOC_Rows("old"))
	Writes := 0
	Second(Answer, Target, Updates) {
		Writes += 1
		return Mod(Writes, 2) ? 1 : Answer.Call()
	}
	_TICM_Refused(Path, _TICM_Plan(Rows), Second.Bind(() => 0), Start . "refused or returned a malformed status")
	_TICM_Refused(Path, _TICM_Plan(Rows), Second.Bind(_TIOC_Raise.Bind("boom")), Start . "failed: boom")
	Busy(Target, Updates) {
		if Mod(++Writes, 2)
			FileReadActivityEnter(Target)
		return 1
	}
	try _TICM_Refused(Path, _TICM_Plan(Rows), Busy, "the durable write succeeded but finalization was refused; "
		. "an exact configuration read is still in progress")
	finally _TICM_ForgetReads(Path)
}
_TICM_ForgetReads(Path) {
	for , Row in _FileReadActivityState().owners.Clone()
		if Row.key == FileReadActivityKey(Path)
			FileReadActivityLeave(Row.token)
}
_TICM_Case("a failed rollback is told behind the failure it answers", _TICM_RollbackWords)





; ===================================
; ===================================
; ======= 4/ Built candidates =======
; ===================================
; ===================================

_TICM_CandidateWords(Path) {
	Refuse(Plan, Words) => _TICM_Refused(Path, Plan, _TIOC_Raise.Bind("no writer may run"), Words, false)
	Refuse(0, "candidate construction was refused")
	; An admission nobody asked for must not hide the plan's own fault.
	Refuse({ updates: 5, admission: (*) => 0, compensate: _TIOC_Fn("compensate"), retain: _TIOP_Retain },
		"candidate construction returned no update batch")
	AssertEqual("compensate", _TIOC_Trace(), "an undone candidate keeps no recovery handle")
	Log := _TIFW_Logged(() => ConfigCommitBuilt(Path, "the case", _TIOC_Raise.Bind("boom"), 0, _TIOC_Notify))
	AssertContains(Log, "Could not persist the case: candidate construction failed: boom.")
	_TICM_Refused(Path, { updates: 5, compensate: (*) => 0, retain: _TIOP_Retain }, 0,
		"candidate construction returned no update batch; "
		. "pre-commit compensation was refused or returned a malformed status")
	AssertEqual("compensate,retain:compensation_failed", _TIOC_Trace())
}
_TICM_Case("a refused candidate says which part was wrong", _TICM_CandidateWords)

; A plan whose recovery handle cannot even be read adds no second complaint.
_TICM_UnreadableRetention(Path) {
	Plan := { compensate: (*) => 0 }
	Plan.DefineProp("retain", { Get: _TIOC_Raise.Bind("retain getter") })
	_TICM_Refused(Path, Plan, 0, "candidate plan inspection failed: retain getter; "
		. "pre-commit compensation was refused or returned a malformed status")
}
_TICM_Case("an unreadable recovery handle is told once", _TICM_UnreadableRetention)

; Without any callback, the driver's own writer and notifier serve the commit.
_TICM_Defaults(Path) {
	AssertEqual(1, ConfigCommitBuilt(Path, "the case", (*) => { updates: _TIOC_Rows("built") }))
	AssertContains(FileRead(Path, "UTF-8"), 'b = "built"')
	AssertEqual(1, ConfigCommitUpdates(Path, _TIOC_Rows("plain"), "the case"))
	AssertContains(FileRead(Path, "UTF-8"), 'b = "plain"')
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-admission")
	try {
		AssertEqual(1, ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("lent"), "the case"))
		Log := _TIFW_Logged(() => _TIFW_Desktop((Shown) =>
			(AssertEqual(0, ConfigCommitBuilt(Path, "the case", (*) => { updates: [] })),
			_TIFW_AssertShown(Shown, "dialog.bulk_toggle.save_failed", "error"))))
	} finally _ConfigWriteLeaseRelease(Token)
	AssertContains(FileRead(Path, "UTF-8"), 'b = "lent"')
	AssertContains(Log, "Could not persist the case: another configuration transaction is already in progress.")
}
_TICM_Case("a commit without callbacks still writes and notifies", _TICM_Defaults)

; A file that is not the driver's own needs no schema permission.
_TICM_OtherFileNoop(Path) {
	Asked := []
	Watched(Count, Target, Request := "", *) {
		Asked.Push(Request)
	}
	AssertEqual(1, _TICA_Watch(ConfigMigrateBoot, Watched,
		() => ConfigCommitBuilt(Path, "the case", (*) => { noop: true })))
	AssertEqual(0, Asked.Length)
}
_TICM_Case("a change that writes nothing asks no schema about another file", _TICM_OtherFileNoop)

_TICM_UnadmittedSource(Path) {
	global ConfigurationFile
	Saved := ConfigurationFile
	ConfigurationFile := Path
	try _TICM_Refused(Path, _TICM_Plan(), 0, "candidate plan inspection failed: "
		. "The native configuration source/schema refused candidate construction", false)
	finally ConfigurationFile := Saved
	AssertEqual("", _TIOC_Trace(), "no candidate is built over a file nobody admitted")
}
_TICM_Case("a file the schema owner never admitted builds nothing", _TICM_UnadmittedSource)

; The commit already undid its preparation when its report raises: the failure
; is reported again, but the preparation is not undone a second time.
_TICM_ReportThatRaises(Path) {
	Raise(Count, *) {
		if Count == 1
			throw Error("report broke")
	}
	AssertEqual(0, _TICA_Watch(ConfigReportPersistenceFailure, Raise,
		() => ConfigCommitBuilt(Path, "the case", (*) => _TICM_Plan(), (*) => 0, _TIOC_Notify)))
	AssertEqual("compensate", _TIOC_Trace())
	_TIOC_AssertFree(Path)
}
_TICM_Case("a failed report undoes nothing twice", _TICM_ReportThatRaises)

_TICM_BorrowedWords(Path) {
	global _TIOC_Notices
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-admission")
	try Log := _TIFW_Logged(() => AssertEqual(0, ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("v"),
		"the case", (*) => 0, _TIOC_Notify)))
	finally _ConfigWriteLeaseRelease(Token)
	AssertContains(Log, "Could not persist the case: "
		. "the borrowed configuration writer refused or returned a malformed status.")
	_TIOC_AssertNotice("dialog.bulk_toggle.save_failed")
}
_TICM_Case("a refused borrowed write leaves the state as it was", _TICM_BorrowedWords)

; The caller's thread may be Critical; the write, the builder and the notice are not.
_TICM_NeverFrozen(Path) {
	Seen := []
	Note(Answer, *) => (Seen.Push(A_IsCritical), Answer)
	Token := 0
	_TICA_Critical(() => ConfigCommitUpdates(Path, _TIOC_Rows("v"), "the case", Note.Bind(1), Note.Bind(1)))
	_TICA_Critical(() => ConfigCommitBuilt(Path, "the case", Note.Bind(0), 0, Note.Bind(1)))
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-admission")
	try _TICA_Critical(() => ConfigCommitBorrowedUpdates(Token, Path, _TIOC_Rows("v"), "the case",
		Note.Bind(0), Note.Bind(1)))
	finally _ConfigWriteLeaseRelease(Token)
	AssertEqual(5, Seen.Length)
	for Critically in Seen
		AssertEqual(0, Critically, "callback " . A_Index)
}
_TICM_Case("a commit asked by a Critical thread runs interruptible", _TICM_NeverFrozen)
