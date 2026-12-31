; tests/unit/platform/clipboard/test_clipboard_debt_lifecycle.ahk

; ==============================================================================
; MODULE: Clipboard Restore Debt Lifecycle
; DESCRIPTION:
; How the Windows clipboard adapter (clipboard.ahk) gives the user's clipboard
; back: with its default ports a restore debt writes the real snapshot back and
; releases its owner, an unfenced debt is never forced by default, a settled
; paste debt frees the paste slot, and every refusal on the way names its
; reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Default ports =======
; ================================
; ================================

_CBD_DefaultsRestoreTheUsersCopy() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("user copy"), "setup: the user's copy")
		Snapshot := CB_SaveAll()
		AssertTrue(Snapshot is ClipboardAll, "setup: its snapshot")
		Token := CB_TryBeginOwnedTransaction("cbd_case")
		AssertTrue(Token > 0)
		AssertTrue(CB_Write("temporary payload"))
		Sequence := CB_GetSequenceNumber()
		CB_RestoreOwnedAllEventually(Snapshot, Sequence, Token, "cbd_case")
		_CBT_Eventually(() => !(CBClipboardOwner.restore_debt is Map) || (CB_RetryRestoreDebt(), false))
		AssertFalse(CBClipboardOwner.restore_debt is Map, "the debt is paid")
		AssertEqual("user copy", CB_Read(), "the user's own copy is back")
		AssertFalse(CBClipboardOwner.active.Has(Token), "and its owner is released with it")
	}
}
Test("clipboard debt lifecycle: the default ports give the user's copy back and release the owner",
	_CBD_DefaultsRestoreTheUsersCopy)

_CBD_UnfencedDebtIsNotForcedByDefault() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true, 0)
		Result := CB_RestoreOwnedAllEventually("original", 0, 0, "cbd_case", true, ,
			(Saved) => (State.Restores += 1, true), () => State.Sequence)
		AssertTrue(Result, "the debt is retired")
		AssertEqual(0, State.Restores, "an unfenced snapshot is not written back unless forced")
	}
}
Test("clipboard debt lifecycle: an unfenced debt is not forced by default", _CBD_UnfencedDebtIsNotForcedByDefault)

_CBD_SettledPasteDebtFreesTheSlot() {
	_CBT_Isolate(_Body)
	_Body() {
		Token := CB_TryBeginPasteTransaction("cbd_paste")
		AssertTrue(Token > 0)
		State := _CBT_DebtState(true, 501)
		AssertTrue(_CBT_Debt(State, 501, true, false, Token) || _CBT_PaysDebt())
		AssertEqual(0, CBClipboardOwner.paste_transaction, "the paste slot is free again")
		AssertFalse(CBClipboardOwner.active.Has(Token))
	}
}
Test("clipboard debt lifecycle: a settled paste debt frees the paste slot", _CBD_SettledPasteDebtFreesTheSlot)

_CBD_SettledDebtStopsRetrying() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false, 501)
		AssertFalse(_CBT_Debt(State), "control: a refused restore arms a retry")
		State.Accept := true
		AssertTrue(_CBT_PaysDebt(), "the retry pays the debt")
		; A debt published without its own retry: only a retry left armed by the
		; paid one could attempt it.
		Probe := { Attempts: 0 }
		CBClipboardOwner.restore_debt := Map("saved", "probe", "expected_sequence", 501, "owner_token", 0,
			"source", "cbd_probe", "release_owner", true, "force", false,
			"restore_fn", (Saved) => (Probe.Attempts += 1, false), "sequence_fn", () => 501,
			"attempting", false, "attempts", 0)
		; The isolation runs Critical, which holds every timer back: let them run.
		Previous := Critical("Off")
		try Sleep(200)  ; host-bound: a retry that must not come has no event to wait for
		finally Critical(Previous)
		AssertEqual(0, Probe.Attempts, "no retry is left armed once the debt is paid")
	}
}
Test("clipboard debt lifecycle: a paid debt stops its retries", _CBD_SettledDebtStopsRetrying)





; =================================
; =================================
; ======= 2/ Refusals named =======
; =================================
; =================================

_CBD_RefusalsNameTheirReason() {
	_CBT_Isolate(_Body)
	_Body() {
		Err := _MWT_Thrown(() => CB_TryBeginOwnedTransaction(""))
		AssertEqual("A clipboard transaction source is required.", Err.Message)
		Err := _MWT_Thrown(() => CB_RestoreOwnedAllEventually("x", 0, 0, " "))
		AssertEqual("A clipboard restore-debt source is required.", Err.Message)
		Err := _MWT_Thrown(() => CB_RestoreOwnedAllEventually("x", 501, 98765, "cbd_case"))
		AssertEqual("Clipboard restore debt requires a live transaction owner.", Err.Message)
		State := _CBT_DebtState(false, 501)
		AssertFalse(_CBT_Debt(State), "control: a debt is kept")
		Err := _MWT_Thrown(() => _CBT_Debt(_CBT_DebtState(true, 501)))
		AssertEqual("A clipboard restore debt is already active.", Err.Message)
		CBClipboardOwner.restore_debt := 0
		CBClipboardOwner.paste_transaction := 4242
		Err := _MWT_Thrown(CB_IsPasteTransactionActive)
		AssertEqual("Clipboard paste transaction ownership is inconsistent.", Err.Message)
	}
}
Test("clipboard debt lifecycle: each refused debt or transaction names its reason", _CBD_RefusalsNameTheirReason)

_CBD_LostOwnerIsRefusedLoudly() {
	_CBT_Isolate(_Body)
	_Body() {
		Token := CB_TryBeginPasteTransaction("cbd_paste")
		State := _CBT_DebtState(false, 501)
		AssertFalse(_CBT_Debt(State, 501, true, false, Token), "control: the debt is kept")
		CBClipboardOwner.active.Delete(Token)
		State.Accept := true
		Err := _MWT_Thrown(CB_RetryRestoreDebt)
		AssertTrue(Err is Error, "a debt whose owner vanished is corrupt state")
		AssertEqual("Clipboard restore debt lost its transaction owner.", Err.Message)
	}
}
Test("clipboard debt lifecycle: a debt whose owner vanished is refused loudly", _CBD_LostOwnerIsRefusedLoudly)
