; tests/unit/platform/clipboard/test_clipboard_adapter_logs.ahk

; ==============================================================================
; MODULE: Clipboard Adapter Logs
; DESCRIPTION:
; What the Windows clipboard adapter (clipboard.ahk) and its native editor
; output (editor_replace.ahk) tell the log when they keep the user's clipboard
; safe: a refused snapshot or restore, a restore debt that yields or retires, a
; failed transient publication, and a failed native editor service. A support
; report is read from these lines alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Snapshots ========
; =============================
; =============================

_CBL_SentinelIsNeverRestored() {
	_CBT_Isolate(_Body)
	_Body() {
		Result := ""
		Lines := _MWT_Logged(() => Result := CB_RestoreAll("__CB_SAVE_ERROR__"))
		AssertFalse(Result, "a failed snapshot is never written back")
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]", "CB_RestoreAll: skipping restore"))
		Lines := _MWT_Logged(() => Result := CB_RestoreOwnedAllEventually("__CB_SAVE_ERROR__", 0, 0, "cbl_case"))
		AssertFalse(Result)
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]",
			"Restore debt from cbl_case rejected an invalid snapshot sentinel."))
	}
}
Test("clipboard adapter logs: a failed snapshot is never restored, and it is said", _CBL_SentinelIsNeverRestored)

_CBL_BlockedDebtRefusesTheSnapshot() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false, 0)
		AssertFalse(_CBT_Debt(State, 0, true, true), "control: the forced restore is refused")
		Saved := ""
		Lines := _MWT_Logged(() => Saved := CB_SaveAll())
		AssertEqual("__CB_SAVE_ERROR__", Saved, "no new snapshot over an unrestored one")
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]",
			"CB_SaveAll refused while an earlier clipboard restore remains blocked."))
	}
}
Test("clipboard adapter logs: a blocked restore refuses a new snapshot, and it is said",
	_CBL_BlockedDebtRefusesTheSnapshot)





; =================================
; =================================
; ======= 2/ Restore debts ========
; =================================
; =================================

_CBL_DebtOutcomesAreSaid() {
	_CBT_Isolate(_Retired)
	_Retired() {
		State := _CBT_DebtState(false, 777)
		Lines := _MWT_Logged(() => _CBT_Debt(State))
		AssertEqual(1, _MWT_Count(Lines, "[DEBUG] [Clipboard]",
			"Restore debt from registry_case retired because a newer clipboard sequence won."))
	}
	_CBT_Isolate(_Yielded)
	_Yielded() {
		State := _CBT_DebtState(false, 777)
		Lines := _MWT_Logged(() => _CBT_Debt(State, 0, true, true))
		AssertEqual(0, State.Restores, "an unfenced restore never overwrites a later copy")
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]",
			"Unfenced restore debt from registry_case yielded to observable clipboard content."))
	}
}
Test("clipboard adapter logs: a debt that retires or yields to a newer copy says so", _CBL_DebtOutcomesAreSaid)

_CBL_DebtFailuresAreSaid() {
	_CBT_Isolate(_Unreadable)
	_Unreadable() {
		Lines := _MWT_Logged(() => CB_RestoreOwnedAllEventually("original", 501, 0, "cbl_case", true, false,
			(Saved) => true, () => _CBL_Throw("injected sequence")))
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]",
			"Restore debt from cbl_case could not read clipboard ownership: injected sequence."))
		AssertTrue(CBClipboardOwner.restore_debt is Map, "the debt is kept")
	}
	_CBT_Isolate(_Thrown)
	_Thrown() {
		Lines := _MWT_Logged(() => CB_RestoreOwnedAllEventually("original", 501, 0, "cbl_case", true, false,
			(Saved) => _CBL_Throw("injected restore"), () => 501))
		AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]", "Restore debt from cbl_case threw: injected restore."))
		AssertTrue(CBClipboardOwner.restore_debt is Map, "the debt is kept")
	}
}
Test("clipboard adapter logs: a debt that cannot read or restore says why and is kept", _CBL_DebtFailuresAreSaid)

_CBL_Throw(Message) {
	throw Error(Message)
}





; ==================================
; ==================================
; ======= 3/ Publications ==========
; ==================================
; ==================================

; The text is allocated, then each transient marker: the first marker refused.
_CBL_RefusedMarkerIsSaid() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Alloc := _MSC_Target("kernel32", "GlobalAlloc")
		Refuse := (Args) => _MSC_Is(Args, Alloc) && Args[5] == 4 ? { Value: 0 } : 0
		Result := ""
		Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Result := CB_WriteTextWithReceipt("hello"), Refuse))
		AssertFalse(Result, "a payload without its transient markers is no publication")
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]", "The transient text publication failed:",
			"The transient clipboard marker allocation failed"))
		AssertEqual(0, DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd, "the lease is closed")
	}
}
Test("clipboard adapter logs: a refused transient marker fails the publication, and it is said",
	_CBL_RefusedMarkerIsSaid)

_CBL_NativeServiceFaultIsSaid() {
	Told := []
	Owner := { Faulted: false, Failure: "", CallbackPublished: false, Opts: Map("commit_failure", (Failure) => 0),
		Callback: (Ok, Message) => Told.Push([Ok, Message]) }
	Lines := _MWT_Logged(() => _TextSenderFaultNative(Owner, "injected fault"))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TextSender]", "Native editor service failed: injected fault."))
	AssertEqual(1, Told.Length)
	AssertEqual(false, Told[1][1])
	AssertEqual("injected fault", Told[1][2])
}
Test("clipboard adapter logs: a failed native editor service is said", _CBL_NativeServiceFaultIsSaid)
