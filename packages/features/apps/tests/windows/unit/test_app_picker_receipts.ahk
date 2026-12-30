; tests/unit/apps/test_app_picker_receipts.ahk

; ==============================================================================
; MODULE: App Picker Receipts (Windows)
; DESCRIPTION:
; Which window may write a setting (apps/engine/picker.ahk): each part of a
; receipt that no longer matches refuses it alone, and what the callback of a
; durable choice finds and leaves.
;
; FEATURES & RATIONALE:
; 1. A receipt is damaged in the picker's own tables, not on a copy: a copy is
;    already refused as a copy, whatever else is wrong with it.
; ==============================================================================

#Requires AutoHotkey v2.0

; A receipt whose save cannot even begin leaves no window behind it.
TestAppPickerReceipts_Broken() {
	global _AppPickerActiveReceipts
	Window := Gui(), List := Window.AddListView("Checked", ["app", "process"]), Handle := Window.Hwnd
	Receipt := Map("owner", "o", "state", "open", "durable_mode", true)
	_AppPickerActiveReceipts["o"] := Receipt
	AssertThrows(() => AppPicker_OnOK(Window, List, (*) => 1, Receipt), "a receipt without its epoch")
	AssertFalse(DllCall("IsWindow", "Ptr", Handle), "the window is closed")
}
Test("app picker receipts: a save that cannot begin closes the window (bundled-apps)",
	_APK_With.Bind(TestAppPickerReceipts_Broken))

; Runs Body on fresh picker tables, then puts the driver's back.
_APX_With(Body) {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Saved := [_AppPickerOwnerEpochs, _AppPickerActiveReceipts]
	_AppPickerOwnerEpochs := Map(), _AppPickerActiveReceipts := Map()
	try Body.Call()
	finally _AppPickerOwnerEpochs := Saved[1], _AppPickerActiveReceipts := Saved[2]
}

_APX_Durable(Selection := []) {
	Receipt := AppPicker_IssueReceipt("o", Selection)
	Receipt["durable_mode"] := true
	return Receipt
}

_APX_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "no error"
}

; What can go wrong with an open window's receipt, each fault alone.
_APX_Faults() {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Register(Owner, Receipt) {
		_AppPickerActiveReceipts[Owner] := Receipt, _AppPickerOwnerEpochs[Owner] := 1
		Receipt["owner"] := Owner
	}
	return Map(
		"no epoch", (Receipt) => Receipt.Delete("epoch"),
		"an owner that is no name", (Receipt) => Register(3, Receipt),
		"already claimed", (Receipt) => Receipt["state"] := "claimed",
		"no state", (Receipt) => Receipt.Delete("state"),
		"no active window", (Receipt) => _AppPickerActiveReceipts.Delete("o"),
		"another active window", (Receipt) => _AppPickerActiveReceipts["o"] := Receipt.Clone(),
		"a newer version", (Receipt) => _AppPickerOwnerEpochs["o"] += 1,
		"no known version", (Receipt) => _AppPickerOwnerEpochs.Delete("o"))
}





; =========================
; =========================
; ======= 1/ Claims =======
; =========================
; =========================

_APX_Claims() {
	global _AppPickerActiveReceipts
	Faults := _APX_Faults()
	Faults["no base"] := (Receipt) => Receipt.Delete("base")
	for Name, Damage in Faults {
		Receipt := AppPicker_IssueReceipt("o", ["a"])
		Reset := _AppPickerOwnerEpochs["o"]
		Receipt["epoch"] := 1, _AppPickerOwnerEpochs["o"] := 1
		AssertTrue(Reset >= 1)
		Damage.Call(Receipt)
		AssertEqual(false, AppPicker_ClaimReceipt(Receipt, ["a"]), Name)
	}
	Receipt := AppPicker_IssueReceipt("o", ["a"])
	AssertEqual(true, AppPicker_ClaimReceipt(Receipt, ["a"]))
	AssertFalse(_AppPickerActiveReceipts.Has("o"), "a claimed window is no longer the active one")
	AssertEqual(false, AppPicker_ClaimReceipt(Receipt, ["a"]), "one claim only")
}
Test("app picker receipts: any fault refuses the claim (bundled-apps)", _APX_With.Bind(_APX_Claims))

_APX_Owners() {
	global _AppPickerActiveReceipts, _AppPickerOwnerEpochs
	AssertEqual(true, AppPicker_AdvanceOwner("o"), "a setting changed before any window")
	Older := AppPicker_IssueReceipt("o", ["a"])
	AssertEqual(2, Older["epoch"], "each change of the setting counts once")
	Newer := AppPicker_IssueReceipt("o", ["a"])
	AssertEqual(true, AppPicker_RetireReceipt(Older))
	AssertEqual(true, AppPicker_ClaimReceipt(Newer, ["a"]), "closing an older window leaves the newer one")
	; A receipt already spent keeps its state when the setting changes again.
	Spent := AppPicker_IssueReceipt("o", [])
	Spent["state"] := "claimed"
	AssertEqual(true, AppPicker_AdvanceOwner("o"))
	AssertEqual("claimed", Spent["state"])
	AssertFalse(_AppPickerActiveReceipts.Has("o"))
	_AppPickerActiveReceipts["o"] := 0
	AssertEqual(true, AppPicker_AdvanceOwner("o"), "a place that holds no receipt is cleared")
	AssertFalse(_AppPickerActiveReceipts.Has("o"))
}
Test("app picker receipts: a setting's changes are counted one by one (bundled-apps)", _APX_With.Bind(_APX_Owners))





; ==============================
; ==============================
; ======= 2/ Another try =======
; ==============================
; ==============================

_APX_Rearms() {
	global _AppPickerActiveReceipts, _AppPickerOwnerEpochs
	Faults := _APX_Faults()
	; A finished attempt has left the active place: that is what is restored.
	for Allowed in ["already claimed", "no active window"]
		Faults.Delete(Allowed)
	Faults["retired"] := (Receipt) => Receipt["state"] := "retired"
	Faults["no owner"] := (Receipt) => Receipt.Delete("owner")
	Faults["a place that holds no receipt"] := (Receipt) => _AppPickerActiveReceipts["o"] := "0"
	for Name, Damage in Faults {
		Receipt := AppPicker_IssueReceipt("o", [])
		Receipt["epoch"] := 1, _AppPickerOwnerEpochs["o"] := 1
		Attempt := { receipt: Receipt, owner: "o", epoch: 1 }
		Damage.Call(Receipt)
		State := Receipt.Get("state", "none")
		AssertEqual(false, _AppPicker_RearmReceipt(Receipt, Attempt), Name)
		AssertEqual(State, Receipt.Get("state", "none"), "a refusal changes nothing: " . Name)
	}
	Receipt := AppPicker_IssueReceipt("o", [])
	Epoch := Receipt["epoch"]
	for Wrong in [{ receipt: Receipt, owner: "p", epoch: Epoch }, { receipt: Receipt, owner: "o", epoch: Epoch + 1 }]
		AssertEqual(false, _AppPicker_RearmReceipt(Receipt, Wrong), "another attempt")
	for State in ["open", "claimed"] {
		Receipt["state"] := State
		if _AppPickerActiveReceipts.Has("o")
			_AppPickerActiveReceipts.Delete("o")
		AssertEqual(true, _AppPicker_RearmReceipt(Receipt, { receipt: Receipt, owner: "o", epoch: Epoch }), State)
		AssertEqual("open", Receipt["state"])
		AssertEqual(Receipt, _AppPickerActiveReceipts["o"], "the window is the active one again")
	}
}
Test("app picker receipts: only the attempt that failed is allowed again (bundled-apps)", _APX_With.Bind(_APX_Rearms))





; ===================================
; ===================================
; ======= 3/ A durable choice =======
; ===================================
; ===================================

_APX_StaleSaves() {
	for Name, Damage in _APX_Faults() {
		global _AppPickerOwnerEpochs
		Receipt := _APX_Durable()
		Receipt["epoch"] := 1, _AppPickerOwnerEpochs["o"] := 1
		Damage.Call(Receipt)
		Calls := []
		AssertEqual(false, AppPicker_InvokeSave((*) => Calls.Push(1), [], Receipt), Name)
		AssertEqual(0, Calls.Length, "nothing is written: " . Name)
		AssertEqual(true, Receipt["close_after_save"], "the window has nothing left to do: " . Name)
	}
}
Test("app picker receipts: a window that lost its place writes nothing (bundled-apps)",
	_APX_With.Bind(_APX_StaleSaves))

_APX_Attempts() {
	Receipt := _APX_Durable()
	During := []
	Refuse(Selected, Own) {
		During.Push(Own["saving"], Own["close_after_save"], Selected)
		AppPicker_BeginDurableSave(Own)["status"] := "refused"
		return false
	}
	AssertEqual(false, AppPicker_InvokeSave(Refuse, ["a"], Receipt))
	AssertEqual(true, During[1])
	AssertEqual(true, During[2], "a window closes unless its save is refused")
	AssertEqual("a", During[3][1])
	AssertEqual(false, Receipt["close_after_save"], "it was: the choice can be tried again")
	; The second attempt does not inherit the first one's outcome.
	Message := "A durable app-picker callback must report its explicit publication outcome."
	AssertEqual(Message, _APX_Message(() => AppPicker_InvokeSave((*) => true, [], Receipt)))
	AssertEqual("retired", Receipt["state"], "an unknown outcome is never tried again")
	; A callback that fails before it reports is heard as it spoke.
	Fail(*) {
		throw Error("the writer's own words")
	}
	AssertEqual("the writer's own words", _APX_Message(() => AppPicker_InvokeSave(Fail, [], _APX_Durable())))
	; An outcome that says nothing of a commit wrote nothing.
	Bare(Selected, Own) {
		Own["durable_result"] := Map("status", "refused")
	}
	Receipt := _APX_Durable()
	AppPicker_InvokeSave(Bare, [], Receipt)
	AssertEqual("open", Receipt["state"])
	AssertEqual("done", AppPicker_InvokeSave((Selected, Own) => "done", [], "no receipt"),
		"a caller without a receipt is only called")
}
Test("app picker receipts: each attempt stands for itself (bundled-apps)", _APX_With.Bind(_APX_Attempts))
