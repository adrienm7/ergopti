; tests/unit/metrics/engine/journal_edges/test_owner_edges.ahk

; ==============================================================================
; MODULE: Journal Ownership Edge Tests
; DESCRIPTION:
; What the owner of the journal answers when it is busy, in debt or asked by the
; wrong holder, and what the functions that borrow it make of those answers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

_KOE_BusyAndIndebted() {
	Owner := KL_JournalOwner(), Port := Map("owner", Owner)
	AssertEqual("", Owner.Failure, "a new owner has refused nothing")
	AssertFalse(Owner.HasDebt())
	Token := Owner.Acquire()
	AssertEqual(0, Owner.Acquire(), "a held journal is not lent twice")
	AssertEqual(0, _KL_JournalEnter(0, Port))
	Accepts := false, Asked := 0
	AssertFalse(Owner.Rollback(Token, {}, 0, (*) => (Asked += 1, Accepts)))
	AssertEqual("refused", Owner.Failure)
	AssertEqual(0, _KL_JournalEnter(Token, Port), "not even its holder writes past an unrepaired batch")
	Owner.Release(Token)
	AssertEqual(0, Owner.Acquire())
	AssertEqual(0, _KL_JournalEnter(0, Port))
	AssertEqual(3, Asked, "each admission tries the repair once")
	Accepts := true
	Token := Owner.Acquire()
	AssertTrue(IsObject(Token), "a refused admission does not keep the journal")
	AssertEqual("", Owner.Failure, "a repair clears what was refused")
	AssertFalse(Owner.HasDebt())
	AssertEqual(4, Asked)
	Owner.Release(Token)
}
Test("Journal owner: a busy or indebted journal is lent to nobody (journal-owner-edges)", _KOE_BusyAndIndebted)

_KOE_Reasons() {
	Owner := KL_JournalOwner(), Port := Map("owner", Owner)
	AssertRefused("Error", "initialized twice", () => Owner.__New())
	Token := Owner.Acquire()
	AssertRefused("Error", "current ownership token", () => Owner.Require({}))
	AssertRefused("Error", "current ownership token", () => Owner.Rollback({}, {}, 0, (*) => true))
	AssertRefused("Error", "current ownership token", () => _KL_JournalEnter({}, Port))
	AssertRefused("ValueError", "byte boundary", () => Owner.Rollback(Token, {}, -1, (*) => true))
	AssertRefused("TypeError", "callable", () => Owner.Rollback(Token, {}, 0, 1))
	AssertFalse(Owner.HasDebt(), "a refused request leaves no debt")
	Said := ""
	Early := (*) => (_KOE_Release(Owner, Token, &Said), false)
	AssertFalse(Owner.Rollback(Token, {}, 0, Early))
	AssertContains(Said, "active owner")
	AssertRefused("Error", "unresolved debt", () => Owner.Rollback(Token, {}, 0, (*) => true))
	AssertRefused("TypeError", "integer zero", () => _KL_JournalEnter("0", Port))
	AssertRefused("TypeError", "KL_JournalOwner", () => _KL_JournalOwnerFor(Map("owner", {})))
	AssertRefused("TypeError", "'open' must be callable",
		() => _KL_JournalPendingEntries(Map("owner", KL_JournalOwner(), "open", 1)))
}
_KOE_Release(Owner, Token, &Said) {
	try Owner.Release(Token)
	catch Error as Err
		Said := Err.Message
}
Test("Journal owner: a wrong request is refused by name (journal-owner-edges)", _KOE_Reasons)

; A day change left half done is finished by the next one who asks for the journal.
_KOE_ResumesDayChange(Home) {
	FileAppend("{}`n", Keystats.today_log_path, "UTF-8-RAW")
	Keystats.today_log_offset := 3
	Scope := _KL_JournalEnter()
	try AssertTrue(_KL_RolloverPrepare(Scope.Token, "2030-01-02"))
	finally _KL_JournalLeave(Scope)
	Other := _KL_JournalEnter(0, Map("owner", KL_JournalOwner()))
	AssertTrue(IsObject(Other))
	_KL_JournalLeave(Other)
	AssertTrue(FileExist(Keystats.today_log_path), "another journal does not finish this one's change of day")
	Lock := FileOpen(Keystats.today_log_path, "r-d")
	AssertEqual(0, _KL_JournalEnter(), "nothing is written before the change of day ends")
	AssertRefused("Error", "busy", () => KL_OpenTodayFh())
	AssertFalse(KL_CloseTodayFh())
	Lock.Close()
	Scope := _KL_JournalEnter()
	AssertTrue(IsObject(Scope), "the refusal gave the journal back")
	_KL_JournalLeave(Scope)
	AssertFalse(FileExist(Keystats.today_log_path))
	AssertEqual("2030-01-02", Keystats.today_log_date)
	AssertEqual(0, Keystats.today_log_offset)
}
Test("Journal owner: a change of day left half done is finished first (journal-owner-edges)",
	JournalHome_Run.Bind(_KOE_ResumesDayChange))

_KOE_RestoresCritical() {
	Owner := KL_JournalOwner(), Port := Map("owner", Owner)
	Held := 0, Inside := 0, After := 0
	Critical("On")
	try {
		Held := A_IsCritical
		Scope := _KL_JournalEnter(0, Port)
		Inside := A_IsCritical
		_KL_JournalLeave(Scope)
		After := A_IsCritical
		_KL_JournalRestoreSnapshot([])
		AssertEqual(Held, A_IsCritical)
	} finally Critical("Off")
	AssertEqual(0, Inside, "the journal is written with the keyboard free")
	AssertEqual(Held, After)
	_KL_JournalRestoreSnapshot([])
	AssertEqual(0, A_IsCritical)
	_KL_JournalPendingEntries(Port)
	AssertEqual(0, A_IsCritical)
}
Test("Journal owner: the caller's Critical is put back (journal-owner-edges)", _KOE_RestoresCritical)
