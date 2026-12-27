; tests/unit/platform/input/test_clipboard_restore_debt_log.ahk

; ==============================================================================
; MODULE: Clipboard Restore Debt Reports
; DESCRIPTION:
; How often a blocked restore says so, and that one attempt is never reentered
; by the restore it is running.
; ==============================================================================

#Requires AutoHotkey v2.0

_MWD_Blocked(Lines) {
	return _MWT_Count(Lines, "[WARNING] [Clipboard]", "Restore debt from registry_case is still blocked after attempt")
}

; Windows wakes readers (clipboard history, remote desktop, managers) after any write,
; also that of an earlier case. An attempt that meets one is counted and restores
; nothing, rightly: a CI machine counted 18 restores for 20 attempts on 2026-12-27. The
; case is then played again, and one round without a reader must restore each time.
_MWD_RefusedRestoreIsSaidSparsely(Attempt) {
	Rounds := 3
	loop Rounds {
		State := _CBT_DebtState(false)
		_CBT_Isolate(_Body)
		if State.Restores == 20
			break
	}
	AssertEqual(20, State.Restores, "every attempt tries to restore")
	_Body() {
		Lines := _MWT_Logged(() => _CBT_Debt(State))
		AssertEqual(1, _MWD_Blocked(Lines), "the first refusal is said")
		Lines := _MWT_Logged(_Retry.Bind(18))
		AssertEqual(0, _MWD_Blocked(Lines), "attempts 2 to 19 are silent")
		Lines := _MWT_Logged(_Retry.Bind(1))
		AssertEqual(1, _MWT_Count(Lines, "still blocked after attempt 20;"), "the twentieth is said")
	}
	_Retry(Times) {
		loop Times
			Attempt.Call()
	}
}
Test("clipboard debt reports: a refused restore is said once in twenty (debt-reports)", _MWD_RefusedRestoreIsSaidSparsely.Bind(() => CB_RetryRestoreDebt()))

_MWD_ReaderCrossesTwoAttempts() {
	Calls := 0
	_MWD_RefusedRestoreIsSaidSparsely(_Attempt)
	AssertEqual(2 * 19, Calls, "the round a reader crossed is played again, once")
	_Attempt() {
		Calls += 1
		if Calls == 5 || Calls == 6
			_CBT_WhileOtherWindowHolds((*) => CB_RetryRestoreDebt())
		else
			CB_RetryRestoreDebt()
	}
}
Test("clipboard debt reports: a reader that holds the clipboard for two attempts changes no count (debt-reports)", _MWD_ReaderCrossesTwoAttempts)

_MWD_LockedClipboardIsSaidSparsely() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true)
		_CBT_WhileOtherWindowHolds((Hwnd) => _Locked(State))
		AssertEqual(0, State.Restores, "nothing is restored through a held lock")
	}
	_Locked(State) {
		Lines := _MWT_Logged(() => _CBT_Debt(State))
		AssertEqual(1, _MWD_Blocked(Lines), "the first refused lock is said")
		Lines := _MWT_Logged(_Retry.Bind(18))
		AssertEqual(0, _MWD_Blocked(Lines))
		Lines := _MWT_Logged(_Retry.Bind(1))
		AssertEqual(1, _MWT_Count(Lines, "still blocked after attempt 20;"))
	}
	_Retry(Times) {
		loop Times
			CB_RetryRestoreDebt()
	}
}
Test("clipboard debt reports: a held clipboard is said once in twenty (debt-reports)", _MWD_LockedClipboardIsSaidSparsely)

_MWD_AttemptIsNotReentered() {
	_CBT_Isolate(_Body)
	_Body() {
		Seen := { Nested: -1, Attempting: -1, Attempts: -1, Restores: 0 }
		Restore(Saved) {
			Seen.Restores += 1
			Debt := CBClipboardOwner.restore_debt
			Seen.Attempting := Debt["attempting"]
			Seen.Nested := CB_RetryRestoreDebt()
			Seen.Attempts := Debt["attempts"]
			return true
		}
		AssertTrue(CB_RestoreOwnedAllEventually("original", 501, 0, "reentry_case", false, false,
			Restore, () => 501))
		AssertEqual(1, Seen.Attempting, "the debt says an attempt runs")
		AssertEqual(0, Seen.Nested, "a nested retry is refused")
		AssertEqual(1, Seen.Attempts, "and counts no attempt")
		AssertEqual(1, Seen.Restores)
	}
}
Test("clipboard debt reports: a running attempt refuses a nested one (debt-reports)", _MWD_AttemptIsNotReentered)

_MWD_UnreadableOwnershipKeepsTheDebt() {
	_CBT_Isolate(_Body)
	_Body() {
		Restores := { N: 0 }
		Restore(Saved) {
			Restores.N += 1
			return true
		}
		Answer := 1
		Lines := _MWT_Logged(() => Answer := CB_RestoreOwnedAllEventually("original", 501, 0, "unreadable_case",
			false, false, Restore, _MWR_Fail))
		AssertEqual(0, Answer, "a debt whose ownership cannot be read is not settled")
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]", "unreadable_case could not read clipboard ownership"))
		AssertEqual(0, Restores.N)
		AssertTrue(CBClipboardOwner.restore_debt is Map)
		AssertEqual(0, DllCall("User32\GetOpenClipboardWindow", "Ptr"), "the lease is released")
	}
}
Test("clipboard debt reports: unreadable ownership keeps the debt (debt-reports)", _MWD_UnreadableOwnershipKeepsTheDebt)

_MWD_UnavailableSequenceKeepsTheDebt() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true, 0)
		AssertEqual(0, _CBT_Debt(State), "without a sequence the content cannot be proven ours")
		AssertEqual(0, State.Restores)
		AssertTrue(CBClipboardOwner.restore_debt is Map)
		_CBT_WhileOtherWindowHolds((Hwnd) => _Locked())
	}
	_Locked() {
		AssertEqual(0, CB_RetryRestoreDebt(), "a locked clipboard settles nothing")
	}
}
Test("clipboard debt reports: an unavailable sequence keeps the debt (debt-reports)", _MWD_UnavailableSequenceKeepsTheDebt)
