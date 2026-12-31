; tests/unit/platform/input/test_clipboard_restore_retry.ahk

; ==============================================================================
; MODULE: Clipboard Restore Retry Behaviour
; DESCRIPTION:
; One retry may restore, retire or keep a debt. The cases record the restore and
; sequence boundaries and take the real native lock with a second window of this
; process, which refuses the coordinator exactly as another holder would.
; ==============================================================================

#Requires AutoHotkey v2.0

; Takes the native lock for Hwnd (0 for a windowless opener). The desktop shares it:
; Windows reads each new content for its history and refuses the lock meanwhile.
_CBT_TakeNativeLock(Hwnd) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount
	while !DllCall("User32\OpenClipboard", "Ptr", Hwnd, "Int") {
		AssertTrue(TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS, "setup: another program keeps the clipboard")
		Sleep(10)
	}
}

; Nobody keeps the native lock: a program of the desktop reading the clipboard lets it
; go in a moment, a lock this process forgot never does.
_CBT_AssertLockFree(Why := "the lock is free again") {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount
	while Holder := DllCall("User32\GetOpenClipboardWindow", "Ptr") {
		if Holder == A_ScriptHwnd || TickElapsed(Started) >= TEST_NATIVE_SETTLE_TIMEOUT_MS
			break
		Sleep(1)
	}
	AssertEqual(0, Holder, Why)
}

; Asks Probe again until it answers true, while a program of the desktop reads the
; clipboard. @returns {Any} Its last answer.
_CBT_Eventually(Probe) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount
	while !(Answer := Probe.Call()) && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	return Answer
}

; Retries the debt until it is paid. Each attempt takes the real native lock, which
; Windows may hold at that very instant for its clipboard history.
; @returns {Any} Whether the debt is settled.
_CBT_PaysDebt(Debt := 0) {
	return _CBT_Eventually(() => CB_RetryRestoreDebt(Debt))
}

; Runs Body while Hwnd holds the native lock.
_CBT_WhileHeld(Hwnd, Body) {
	_CBT_TakeNativeLock(Hwnd)
	try return Body.Call()
	finally DllCall("User32\CloseClipboard", "Int")
}

; Runs Body with a second window of this process as the lock holder.
_CBT_WhileOtherWindowHolds(Body) {
	Holder := Gui()
	try return _CBT_WhileHeld(Holder.Hwnd, Body.Bind(Holder.Hwnd))
	finally Holder.Destroy()
}

_CBT_ExpectedZeroWithoutForce() {
	_CBT_Isolate(_Body)
	_Body() {
		for Sequence in [0, 900] {
			State := _CBT_DebtState(true, Sequence)
			Token := CB_TryBeginPasteTransaction("unfenced")
			AssertTrue(_CBT_Debt(State, 0, true, false, Token) || _CBT_PaysDebt(), "nothing was published, so nothing is owed")
			AssertEqual(0, State.Restores, "an unforced zero sequence never overwrites the clipboard")
			AssertFalse(CBClipboardOwner.restore_debt is Map)
			AssertEqual(0, CBClipboardOwner.active.Count)
		}
	}
}
Test("clipboard retry: an unforced unsequenced debt restores nothing (clipboard-retry)", _CBT_ExpectedZeroWithoutForce)

_CBT_FalseRestoreKeepsDebt() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false)
		AssertFalse(_CBT_Debt(State))
		Debt := CBClipboardOwner.restore_debt
		AssertEqual(1, Debt["attempts"])
		AssertEqual(0, Debt["attempting"])
		AssertFalse(CB_RetryRestoreDebt(Map()), "a successor's debt is not borrowed by an older handoff")
		AssertEqual(1, State.Restores)
		AssertEqual(1, Debt["attempts"])
		State.Accept := true
		AssertTrue(_CBT_PaysDebt(Debt))
		AssertEqual(2, State.Restores)
		AssertTrue(CB_RetryRestoreDebt(), "no debt is a settled debt")
		AssertTrue(CB_RetryRestoreDebt(Debt), "a settled handoff reports success")
		AssertEqual(2, State.Restores)
	}
}
Test("clipboard retry: a refused restore keeps its exact debt (clipboard-retry)", _CBT_FalseRestoreKeepsDebt)

_CBT_ReentrantRetryRefused() {
	_CBT_Isolate(_Body)
	_Body() {
		Seen := {Nested: -1, Calls: 0}
		AssertTrue(CB_RestoreOwnedAllEventually("original", 4, 0, "reentrant", true, false,
			_Restore, () => 4) || _CBT_PaysDebt())
		AssertEqual(0, Seen.Nested, "a restore in flight refuses a second attempt")
		AssertEqual(1, Seen.Calls)
		_Restore(Saved) {
			Seen.Calls += 1
			if Seen.Calls == 1
				Seen.Nested := CB_RetryRestoreDebt()
			return true
		}
	}
}
Test("clipboard retry: one attempt at a time (clipboard-retry)", _CBT_ReentrantRetryRefused)

_CBT_DebtRetiredDuringSequence() {
	_CBT_Isolate(_Body)
	_Body() {
		Seen := {Restores: 0}
		Result := CB_RestoreOwnedAllEventually("original", 4, 0, "retired", true, false,
			(*) => (Seen.Restores += 1, true), _Sequence)
		AssertFalse(Result, "a debt retired meanwhile is not restored by the stale attempt")
		AssertEqual(0, Seen.Restores)
		_Sequence() {
			_CB_SettleRestoreDebt(CBClipboardOwner.restore_debt)
			return 4
		}
	}
}
Test("clipboard retry: a debt retired during the sequence read is not restored (clipboard-retry)", _CBT_DebtRetiredDuringSequence)

_CBT_BorrowedOwnLeaseIsNotUsed() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true)
		_CBT_WhileHeld(A_ScriptHwnd, _Held)
		AssertTrue(_CBT_PaysDebt(), "the debt settles once the caller releases")
		AssertEqual(1, State.Restores)
		_Held() {
			AssertFalse(_CBT_Debt(State), "a lease borrowed from the caller blocks the restore")
			AssertEqual(0, State.Restores)
			AssertEqual(A_ScriptHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
				"a skipped attempt never closes the caller's lease")
		}
	}
}
Test("clipboard retry: the caller's own lease is never borrowed (clipboard-retry)", _CBT_BorrowedOwnLeaseIsNotUsed)

_CBT_OtherHolderBlocks() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true)
		_CBT_WhileOtherWindowHolds(_Held)
		AssertTrue(_CBT_PaysDebt())
		AssertEqual(1, State.Restores)
		_Held(HolderHwnd) {
			AssertFalse(_CBT_Debt(State))
			AssertEqual(0, State.Restores)
			AssertEqual(0, CBClipboardOwner.restore_debt["attempting"])
			AssertEqual(HolderHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"))
		}
	}
}
Test("clipboard retry: a held lock keeps the debt untouched (clipboard-retry)", _CBT_OtherHolderBlocks)

_CBT_LeaseIsClosedAfterEveryOutcome() {
	_CBT_Isolate(_Body)
	_Body() {
		for Outcome in [{Expected: 501, Sequence: 501, Accept: false}, {Expected: 501, Sequence: 777, Accept: true},
				{Expected: 501, Sequence: 501, Accept: true}, {Expected: 501, Sequence: 0, Accept: true}] {
			State := _CBT_DebtState(Outcome.Accept, Outcome.Sequence)
			_CBT_Debt(State, Outcome.Expected)
			_CBT_AssertLockFree("no attempt may keep the lock")
			AssertEqual(17, _CBT_CriticalAfter(), "the attempt restores the caller's Critical")
			CBClipboardOwner.restore_debt := 0
		}
		_CBT_CriticalAfter() {
			Critical(17)
			CB_RetryRestoreDebt()
			Value := A_IsCritical
			Critical("On")
			return Value
		}
	}
}
Test("clipboard retry: every outcome releases its lock (clipboard-retry)", _CBT_LeaseIsClosedAfterEveryOutcome)

_CBT_SettleIsExact() {
	_CBT_Isolate(_Body)
	_Body() {
		Hooks := {Count: 0}
		CBClipboardOwner.settle_hook := (*) => Hooks.Count += 1
		CBClipboardOwner.active[5] := Map("source", "a", "suppress_paste", false, "preserve_provenance", true)
		CBClipboardOwner.paste_transaction := 9
		Debt := Map("release_owner", true, "owner_token", 5)
		AssertFalse(_CB_SettleRestoreDebt(Debt), "a debt that is not current cannot settle")
		CBClipboardOwner.restore_debt := Map("release_owner", true, "owner_token", 5)
		AssertFalse(_CB_SettleRestoreDebt(Debt), "nor can another debt's value")
		AssertTrue(CBClipboardOwner.active.Has(5))
		AssertEqual(0, Hooks.Count)
		AssertTrue(_CB_SettleRestoreDebt(CBClipboardOwner.restore_debt))
		AssertFalse(CBClipboardOwner.active.Has(5))
		AssertEqual(9, CBClipboardOwner.paste_transaction, "another owner's paste slot survives")
		AssertFalse(CBClipboardOwner.restore_debt is Map)
		AssertEqual(1, Hooks.Count)
		CBClipboardOwner.restore_debt := Map("release_owner", true, "owner_token", 5)
		AssertThrows(() => _CB_SettleRestoreDebt(CBClipboardOwner.restore_debt), "a lost owner is corrupt state")
		CBClipboardOwner.restore_debt := Map("release_owner", false, "owner_token", 5)
		AssertTrue(_CB_SettleRestoreDebt(CBClipboardOwner.restore_debt), "a caller-kept owner is not required")
		CBClipboardOwner.paste_transaction := 0
	}
}
Test("clipboard retry: settlement retires only its own debt and owner (clipboard-retry)", _CBT_SettleIsExact)

_CBT_ReleaseRestoreLock() {
	_CBT_Isolate(_Body)
	_Body() {
		AssertTrue(_CB_ReleaseRestoreLock({Opened: true, Released: true, PreviousCritical: 0}))
		Lock := {Opened: false, Released: false, PreviousCritical: 17}
		AssertTrue(_CB_ReleaseRestoreLock(Lock))
		AssertEqual(1, Lock.Released)
		AssertEqual(17, A_IsCritical, "the release restores the Critical it was given")
		Critical("On")
		_CBT_WhileOtherWindowHolds(_Foreign)
		_CBT_TakeNativeLock(A_ScriptHwnd)
		Own := {Opened: true, Released: false, PreviousCritical: "On"}
		AssertTrue(_CB_ReleaseRestoreLock(Own))
		_CBT_AssertLockFree("the owned lease is closed")
		AssertEqual(0, Own.Opened)
		_Foreign(HolderHwnd) {
			Later := {Opened: true, Released: false, PreviousCritical: "On"}
			AssertTrue(_CB_ReleaseRestoreLock(Later))
			AssertEqual(HolderHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
				"a later holder's lease is never closed")
		}
	}
}
Test("clipboard retry: the restore lock closes only its own lease (clipboard-retry)", _CBT_ReleaseRestoreLock)

_CBT_DebtBlocksEveryMutator() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false)
		AssertFalse(_CBT_Debt(State))
		Before := CB_GetSequenceNumber()
		AssertFalse(CB_Write("must not be published"))
		AssertEqual("__CB_SAVE_ERROR__", CB_SaveAll())
		Sequence := 7
		AssertFalse(CB_WriteTextWithReceipt("must not be published", &Sequence))
		AssertEqual(0, Sequence)
		AssertFalse(CB_ClearWithReceipt())
		Sequence := 7
		AssertFalse(CB_WriteBitmapFile(A_ScriptDir . "\no_such.bmp", &Sequence))
		AssertEqual(0, Sequence)
		AssertEqual(Before, CB_GetSequenceNumber(), "a blocked debt protects the clipboard")
		AssertEqual(6, State.Restores, "each mutator gives the debt one chance first")
		State.Accept := true
		AssertTrue(CB_SaveAll() is ClipboardAll, "a settled debt lets the mutator proceed")
		AssertEqual(7, State.Restores)
	}
}
Test("clipboard retry: a blocked debt refuses every mutator (clipboard-retry)", _CBT_DebtBlocksEveryMutator)
