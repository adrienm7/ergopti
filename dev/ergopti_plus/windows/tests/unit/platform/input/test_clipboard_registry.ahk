; tests/unit/platform/input/test_clipboard_registry.ahk

; ==============================================================================
; MODULE: Clipboard Ownership Registry Behaviour
; DESCRIPTION:
; The registry decides who may snapshot the clipboard, which changes belong to
; the driver and whether exit may proceed. Every case starts from an idle
; registry, holds Critical so no timer can interleave, and drops only the state
; it created.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on the idle process registry and restores what the case changed.
_CBT_Isolate(Body) {
	AssertEqual(0, CBClipboardOwner.active.Count, "the case requires an idle owner registry")
	AssertEqual(0, CBClipboardOwner.paste_transaction, "the case refuses a foreign paste slot")
	AssertFalse(CBClipboardOwner.restore_debt is Map, "the case refuses inherited restore debt")
	PreviousCritical := Critical("On")
	Saved := {Pending: CBClipboardOwner.pending, Observer: CBClipboardOwner.observer_active,
		Hook: CBClipboardOwner.settle_hook}
	CBClipboardOwner.pending := [], CBClipboardOwner.observer_active := false
	CBClipboardOwner.settle_hook := 0
	try {
		Body.Call()
	} finally {
		SetTimer(CB_RetryRestoreDebt, 0)
		CBClipboardOwner.restore_debt := 0
		CBClipboardOwner.active := Map()
		CBClipboardOwner.paste_transaction := 0
		CBClipboardOwner.pending := Saved.Pending
		CBClipboardOwner.observer_active := Saved.Observer
		CBClipboardOwner.settle_hook := Saved.Hook
		Critical(PreviousCritical)
	}
}

; That this process holds the clipboard no more. Another program of the desktop may
; have it open at the same instant, and its window is then the one Windows names.
_CBT_AssertReleased(Message) {
	AssertTrue(DllCall("User32\GetOpenClipboardWindow", "Ptr") != A_ScriptHwnd, Message)
}

; Publishes one restore debt whose OS boundaries are recorded, not performed.
_CBT_Debt(State, Expected := 501, Release := true, Force := false, Token := 0) {
	return CB_RestoreOwnedAllEventually("original", Expected, Token, "registry_case",
		Release, Force, (Saved) => (State.Restores += 1, State.Restored := Saved, State.Accept),
		() => State.Sequence)
}

_CBT_DebtState(Accept := false, Sequence := 501) {
	return {Accept: Accept, Sequence: Sequence, Restores: 0, Restored: ""}
}

_CBT_SourceIsRequired() {
	_CBT_Isolate(_Body)
	_Body() {
		for Source in ["", "   ", 7] {
			Thrown := 0
			try CB_TryBeginOwnedTransaction(Source)
			catch as Err
				Thrown := Err
			AssertEqual("ValueError", Type(Thrown), "an unnamed producer cannot own the clipboard")
			AssertThrows(CB_TryBeginPasteTransaction.Bind(Source))
		}
		AssertEqual(0, CBClipboardOwner.active.Count, "a refused source admits nothing")
	}
}
Test("clipboard registry: a transaction requires a named source (clipboard-registry)", _CBT_SourceIsRequired)

_CBT_OwnerRecordsItsPolicy() {
	_CBT_Isolate(_Body)
	_Body() {
		First := CB_TryBeginOwnedTransaction("generic_default")
		AssertTrue(First > 0)
		Record := CBClipboardOwner.active[First]
		AssertEqual("generic_default", Record["source"])
		AssertEqual(0, Record["suppress_paste"], "a generic owner hides no physical paste by default")
		AssertEqual(1, Record["preserve_provenance"], "a temporary dance preserves provenance by default")
		AssertEqual(0, CBClipboardOwner.paste_transaction, "a generic owner claims no paste slot")
		AssertFalse(CB_IsPasteTransactionActive())
		AssertFalse(CB_IsDriverPasteActive())
		AssertEqual(0, CB_TryBeginOwnedTransaction("contender"), "one owner at a time")
		AssertFalse(CB_PrepareShutdown(), "a generic owner still holds a snapshot")
		AssertTrue(CB_EndOwnedTransaction(First))
		AssertFalse(CB_EndOwnedTransaction(First), "a retired token cannot retire twice")
		Second := CB_TryBeginOwnedTransaction("replacing", 5, false)
		AssertEqual(First + 1, Second, "every admission mints a new identity")
		AssertEqual(1, CBClipboardOwner.active[Second]["suppress_paste"])
		AssertEqual(0, CBClipboardOwner.active[Second]["preserve_provenance"])
		AssertTrue(CB_IsDriverPasteActive(), "a suppressing owner hides the injected paste")
		AssertFalse(CB_IsPasteTransactionActive(), "suppression alone is not the paste slot")
		AssertTrue(CB_EndOwnedTransaction(Second))
		Paste := CB_TryBeginPasteTransaction("paste")
		AssertEqual(Paste, CBClipboardOwner.paste_transaction)
		AssertEqual(1, CBClipboardOwner.active[Paste]["suppress_paste"])
		AssertEqual(1, CBClipboardOwner.active[Paste]["preserve_provenance"])
		AssertTrue(CB_IsPasteTransactionActive())
		AssertTrue(CB_IsDriverPasteActive())
		AssertFalse(CB_EndOwnedTransaction(Paste + 100), "an unknown token releases nothing")
		AssertEqual(Paste, CBClipboardOwner.paste_transaction)
		AssertTrue(CB_EndOwnedTransaction(Paste))
		AssertEqual(0, CBClipboardOwner.paste_transaction)
		AssertFalse(CB_IsDriverPasteActive())
		AssertTrue(CB_PrepareShutdown())
	}
}
Test("clipboard registry: each owner keeps the policy it was admitted with (clipboard-registry)", _CBT_OwnerRecordsItsPolicy)

_CBT_InconsistentOwnershipFails() {
	_CBT_Isolate(_Body)
	_Body() {
		CBClipboardOwner.paste_transaction := 12345
		AssertThrows(CB_IsPasteTransactionActive, "a paste slot without its owner is corrupt state")
		AssertEqual(0, CB_TryBeginOwnedTransaction("contender"), "a claimed slot refuses admission")
		AssertFalse(CB_PrepareShutdown(), "a claimed slot refuses exit")
	}
}
Test("clipboard registry: a paste slot without owner is refused loudly (clipboard-registry)", _CBT_InconsistentOwnershipFails)

_CBT_MutationClassification() {
	_CBT_Isolate(_Body)
	_Body() {
		AssertTrue(CB_SetOwnershipObserverActive(true))
		AssertEqual(1, CBClipboardOwner.observer_active)
		AssertFalse(CB_ConsumeOwnedChange() is String, "an empty FIFO is a genuine user change")
		First := CB_ExpectOwnedChange()
		Preserving := CB_TryBeginOwnedTransaction("temporary", false, true)
		Second := CB_ExpectOwnedChange()
		Other := CB_TryBeginOwnedTransaction("refused")
		AssertEqual(0, Other)
		CB_EndOwnedTransaction(Preserving)
		Replacing := CB_TryBeginOwnedTransaction("replacing", false, false)
		Third := CB_ExpectOwnedChange()
		AssertEqual(First + 1, Second, "each mutation has its own identity")
		AssertEqual(Second + 1, Third)
		AssertEqual("replace", CB_ConsumeOwnedChange(), "an unowned write replaces provenance")
		AssertEqual("temporary", CB_ConsumeOwnedChange())
		AssertEqual("replace", CB_ConsumeOwnedChange(), "a non-preserving owner replaces provenance")
		AssertFalse(CB_ConsumeOwnedChange() is String)
	}
}
Test("clipboard registry: notifications are classified in mutation order (clipboard-registry)", _CBT_MutationClassification)

_CBT_MixedOwnersReplace() {
	_CBT_Isolate(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		CBClipboardOwner.active[1] := Map("source", "a", "suppress_paste", false, "preserve_provenance", true)
		CBClipboardOwner.active[2] := Map("source", "b", "suppress_paste", false, "preserve_provenance", false)
		CB_ExpectOwnedChange()
		AssertEqual("replace", CB_ConsumeOwnedChange(), "one non-preserving owner decides")
		AssertFalse(CB_IsDriverPasteActive())
		CBClipboardOwner.active[2]["suppress_paste"] := true
		AssertTrue(CB_IsDriverPasteActive(), "any suppressing owner counts")
	}
}
Test("clipboard registry: every live owner is consulted (clipboard-registry)", _CBT_MixedOwnersReplace)

_CBT_CancelAndDiscard() {
	_CBT_Isolate(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		A := CB_ExpectOwnedChange()
		B := CB_ExpectOwnedChange()
		C := CB_ExpectOwnedChange()
		CB_CancelExpectedChange(B)
		AssertEqual(2, CBClipboardOwner.pending.Length)
		AssertEqual(A, CBClipboardOwner.pending[1]["id"], "only the cancelled record leaves")
		AssertEqual(C, CBClipboardOwner.pending[2]["id"])
		CB_CancelExpectedChange(B)
		AssertEqual(2, CBClipboardOwner.pending.Length, "an unknown id cancels nothing")
		Owner := CB_TryBeginOwnedTransaction("survivor")
		CB_DiscardOwnedNotifications()
		AssertEqual(0, CBClipboardOwner.pending.Length)
		AssertTrue(CBClipboardOwner.active.Has(Owner), "live owners survive an observer restart")
		CB_ExpectOwnedChange()
		CB_SetOwnershipObserverActive(true)
		AssertEqual(0, CBClipboardOwner.pending.Length, "a new observer inherits no record")
		CB_SetOwnershipObserverActive(0)
		AssertEqual(0, CBClipboardOwner.observer_active)
	}
}
Test("clipboard registry: cancellation and restart drop only their own records (clipboard-registry)", _CBT_CancelAndDiscard)

_CBT_InvalidRestoreRequest() {
	_CBT_Isolate(_Body)
	_Body() {
		for Source in ["", "  ", 3]
			AssertThrows(CB_RestoreOwnedAllEventually.Bind("x", 1, 0, Source))
		Token := CB_TryBeginPasteTransaction("sentinel")
		AssertFalse(CB_RestoreOwnedAllEventually("__CB_SAVE_ERROR__", 1, Token, "sentinel", false))
		AssertTrue(CBClipboardOwner.active.Has(Token), "a caller-kept owner survives the refusal")
		AssertFalse(CB_RestoreOwnedAllEventually("__CB_SAVE_ERROR__", 1, Token, "sentinel"))
		AssertEqual(0, CBClipboardOwner.active.Count, "a released owner does not leak on refusal")
		AssertFalse(CBClipboardOwner.restore_debt is Map, "a failed snapshot is never owed")
		State := _CBT_DebtState()
		AssertThrows(() => _CBT_Debt(State, 501, true, false, 999), "a dead owner cannot carry a debt")
		AssertFalse(CBClipboardOwner.restore_debt is Map)
		AssertFalse(_CBT_Debt(State), "an ownerless debt is retained while restore fails")
		AssertTrue(CBClipboardOwner.restore_debt is Map)
		AssertThrows(() => _CBT_Debt(State), "a second debt cannot replace the retained snapshot")
		AssertEqual(1, State.Restores)
		AssertFalse(CB_HasRestoreDebtForOwner(999))
		AssertTrue(CB_HasRestoreDebtForOwner(0))
		AssertEqual(0, CB_TryBeginOwnedTransaction("contender"), "debt refuses new owners")
		AssertFalse(CB_PrepareShutdown(), "exit would destroy the only snapshot")
		State.Accept := true
		AssertTrue(CB_PrepareShutdown(), "exit retries the debt first")
		AssertEqual(3, State.Restores)
		AssertEqual("original", State.Restored)
		AssertFalse(CB_HasRestoreDebtForOwner(0), "no debt, no owner match")
	}
}
Test("clipboard registry: restore debt validates its request (clipboard-registry)", _CBT_InvalidRestoreRequest)
