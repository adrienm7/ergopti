; tests/unit/apps/test_app_picker_gaps.ahk

; ==============================================================================
; MODULE: Application Picker Receipts and Window (Windows)
; DESCRIPTION:
; Which answer of apps/engine/picker.ahk may still be saved: a selection is
; compared as a set, a receipt is spent once, a durable save that wrote nothing
; may be retried, and the window keeps applications that are not running.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with fresh picker ownership, then restores it.
_APK_With(Body) {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Saved := [_AppPickerOwnerEpochs, _AppPickerActiveReceipts]
	_AppPickerOwnerEpochs := Map(), _AppPickerActiveReceipts := Map()
	try
		Body.Call()
	finally {
		_AppPickerOwnerEpochs := Saved[1], _AppPickerActiveReceipts := Saved[2]
	}
}

TestAppPickerGaps_Selections() {
	Set := AppPicker_NormalizeSelection([" A.exe ", "a.EXE", "", "  ", 7])
	AssertTrue(Set.Count == 2 && Set.Has("a.exe") && Set.Has("7"))
	Set := AppPicker_NormalizeSelection(Map(" B.exe", true, "c.exe", false, " ", true))
	AssertTrue(Set.Count == 1 && Set.Has("b.exe"))
	AssertEqual(0, AppPicker_NormalizeSelection("a.exe"))
	AssertEqual(0, AppPicker_NormalizeSelection([{}]), "a value with no text")
	AssertTrue(AppPicker_SelectionsEqual(["a", "B"], Map("b", 1, "A", 1)))
	AssertFalse(AppPicker_SelectionsEqual(["a"], ["a", "b"]))
	AssertFalse(AppPicker_SelectionsEqual(["a", "b"], ["a"]))
	AssertFalse(AppPicker_SelectionsEqual(["a"], ["b"]))
	AssertFalse(AppPicker_SelectionsEqual("a", []))
	AssertFalse(AppPicker_SelectionsEqual([], "a"))
}
Test("app picker gaps: selections are compared as sets (bundled-apps)", TestAppPickerGaps_Selections)

TestAppPickerGaps_Receipts() {
	Check() {
		AssertEqual(0, AppPicker_IssueReceipt("", []))
		AssertEqual(0, AppPicker_IssueReceipt(3, []))
		AssertEqual(0, AppPicker_IssueReceipt("o", "x"))
		AssertFalse(AppPicker_AdvanceOwner(""))
		AssertFalse(AppPicker_AdvanceOwner(3))
		First := AppPicker_IssueReceipt("o", [])
		Second := AppPicker_IssueReceipt("o", [])
		AssertTrue(First["epoch"] == 1 && Second["epoch"] == 2 && Second["state"] == "open")
		AssertTrue(AppPicker_AdvanceOwner("o"))
		AssertEqual("retired", Second["state"])
		AssertFalse(AppPicker_ClaimReceipt(Second, []))
		AssertTrue(AppPicker_AdvanceOwner("other"), "an owner with no window")
		Receipt := AppPicker_IssueReceipt("o", ["a"])
		for Key in ["owner", "epoch", "base"] {
			Damaged := Receipt.Clone()
			Damaged.Delete(Key)
			AssertFalse(AppPicker_ClaimReceipt(Damaged, ["a"]), "without its " . Key)
		}
		AssertFalse(AppPicker_ClaimReceipt(Receipt.Clone(), ["a"]), "a copy is not the receipt")
		AssertFalse(AppPicker_ClaimReceipt("x", ["a"]))
		AssertFalse(AppPicker_ClaimReceipt(Receipt, ["b"]), "the setting changed meanwhile")
		AssertTrue(AppPicker_ClaimReceipt(Receipt, ["A"]))
		AssertEqual("claimed", Receipt["state"])
		AssertTrue(AppPicker_RetireReceipt(Receipt))
		AssertEqual("claimed", Receipt["state"], "a spent receipt stays spent")
		Receipt["durable_mode"] := true
		AssertTrue(AppPicker_RetireReceipt(Receipt))
		AssertEqual("retired", Receipt["state"])
		AssertFalse(AppPicker_RetireReceipt("x"))
		AssertFalse(AppPicker_RetireReceipt(Map()))
		Open := AppPicker_IssueReceipt("o", [])
		AssertTrue(AppPicker_RetireReceipt(Open))
		AssertEqual("retired", Open["state"])
	}
	_APK_With(Check)
}
Test("app picker gaps: a receipt is spent or retired once (bundled-apps)", TestAppPickerGaps_Receipts)

_APK_Durable() {
	Receipt := AppPicker_IssueReceipt("o", [])
	Receipt["durable_mode"] := true
	return Receipt
}

; A durable callback reporting Status and Committed.
_APK_Report(Status, Committed, Selected, Receipt) {
	Result := AppPicker_BeginDurableSave(Receipt)
	Result["status"] := Status, Result["committed"] := Committed
	return "returned"
}

TestAppPickerGaps_Durable() {
	Check() {
		global _AppPickerActiveReceipts
		AssertEqual(0, AppPicker_BeginDurableSave("x"))
		AssertEqual(0, AppPicker_BeginDurableSave(AppPicker_IssueReceipt("o", [])), "not durable")
		for Key in ["owner", "epoch", "base"] {
			Damaged := _APK_Durable()
			Damaged.Delete(Key)
			AssertEqual(0, AppPicker_BeginDurableSave(Damaged))
		}
		AssertEqual(0, AppPicker_DurableResult("x"))
		AssertEqual(0, AppPicker_DurableResult(Map()))
		Result := AppPicker_BeginDurableSave(_APK_Durable())
		AssertTrue(Result["status"] == "not_started" && !Result["committed"] && !Result["applied"])
		for Row in [["not_started", false, true], ["refused", false, true], ["refused", true, false],
				["unknown", false, false], ["committed", true, false]] {
			Receipt := _APK_Durable()
			AssertEqual("returned", AppPicker_InvokeSave(_APK_Report.Bind(Row[1], Row[2]), [], Receipt))
			Name := Row[1] . " " . Row[2]
			AssertEqual(Row[3] ? "open" : "retired", Receipt["state"], Name)
			AssertEqual(Row[3] ? 0 : 1, Receipt["close_after_save"] ? 1 : 0, "the window closes: " . Name)
			AssertFalse(Receipt["saving"] ? true : false, Name)
			AssertEqual(Row[3] ? 1 : 0, _AppPickerActiveReceipts.Has("o") ? 1 : 0, "retry possible: " . Name)
		}
	}
	_APK_With(Check)
}
Test("app picker gaps: only a save that wrote nothing may be retried (bundled-apps)", TestAppPickerGaps_Durable)

TestAppPickerGaps_DurableEdges() {
	Check() {
		global _AppPickerActiveReceipts
		Receipt := _APK_Durable()
		AssertThrows(() => AppPicker_InvokeSave((*) => true, [], Receipt), "a callback must report its outcome")
		AssertEqual("retired", Receipt["state"])
		Receipt := _APK_Durable()
		AssertFalse(AppPicker_InvokeSave("nothing", [], Receipt))
		AssertEqual("retired", Receipt["state"])
		Throwing(Selected, Own) {
			AppPicker_BeginDurableSave(Own)
			throw Error("writer failed, by the test")
		}
		Receipt := _APK_Durable()
		AssertThrows(() => AppPicker_InvokeSave(Throwing, [], Receipt))
		AssertEqual("open", Receipt["state"], "a throw before any commit keeps the choice")
		Nested := []
		Again(Selected, Own) {
			Nested.Push(AppPicker_InvokeSave((*) => Nested.Push("ran twice"), Selected, Own))
			return _APK_Report("refused", false, Selected, Own)
		}
		AppPicker_InvokeSave(Again, [], Receipt)
		AssertTrue(Nested.Length == 1 && Nested[1] == 0, "a second click while saving does nothing")
		Newer(Selected, Own) {
			AppPicker_IssueReceipt("o", [])
			return _APK_Report("refused", false, Selected, Own)
		}
		AppPicker_InvokeSave(Newer, [], Receipt)
		AssertEqual("retired", Receipt["state"], "a newer window wins over a refused save")
		Calls := []
		Stale := _APK_Durable()
		AppPicker_IssueReceipt("o", [])
		AssertFalse(AppPicker_InvokeSave((*) => Calls.Push(1), [], Stale))
		AssertTrue(Calls.Length == 0 && Stale["close_after_save"], "a superseded window saves nothing")
		Plain := AppPicker_IssueReceipt("p", [])
		AssertEqual(2, AppPicker_InvokeSave((Selected, Own) => Selected.Length, ["a", "b"], Plain))
		AssertEqual("retired", Plain["state"])
		AssertFalse(AppPicker_InvokeSave("nothing", [], AppPicker_IssueReceipt("p", [])))
	}
	_APK_With(Check)
}
Test("app picker gaps: a stale or repeated save does nothing (bundled-apps)", TestAppPickerGaps_DurableEdges)

_APK_List(Window) {
	for Hwnd, Control in Window
		if Control.Type == "ListView"
			return Control
}

TestAppPickerGaps_Ok() {
	Check() {
		Window := Gui()
		List := Window.AddListView("Checked", ["app", "process"])
		List.Add("Check", "One", " ONE.exe ")
		List.Add("", "Two", "two.exe")
		List.Add("Check", "Blank", "  ")
		List.Add("Check", "Three", "three.exe")
		Saved := []
		Receipt := AppPicker_IssueReceipt("o", [])
		Receipt["saving"] := true
		AssertFalse(AppPicker_OnOK(Window, List, (Selected, *) => Saved.Push(Selected), Receipt))
		Receipt["saving"] := false
		AssertEqual(1, AppPicker_OnOK(Window, List, (Selected, *) => (Saved.Push(Selected), 1), Receipt))
		AssertTrue(Saved.Length == 1 && Saved[1].Length == 2)
		AssertTrue(Saved[1][1] == "one.exe" && Saved[1][2] == "three.exe", "the ticked process names")
		AssertThrows(() => Window.Show("Hide"), "the window is closed")
		for Outcome in ["refused", "committed"] {
			Window := Gui()
			List := Window.AddListView("Checked", ["app", "process"])
			Receipt := _APK_Durable()
			AppPicker_OnOK(Window, List, _APK_Report.Bind(Outcome, Outcome == "committed"), Receipt)
			Alive := true
			try
				Window.Show("Hide")
			catch
				Alive := false
			AssertEqual(Outcome == "refused" ? 1 : 0, Alive ? 1 : 0, "the window stays for a retry: " . Outcome)
			if Alive
				AppPicker_OnCancel(Window, Receipt)
			AssertEqual("retired", Receipt["state"])
		}
	}
	_APK_With(Check)
}
Test("app picker gaps: OK hands over the ticked process names (bundled-apps)", TestAppPickerGaps_Ok)

TestAppPickerGaps_Show() {
	Check() {
		AssertEqual("", AppPicker_Show("x"))
		Save := (*) => 0
		AssertFalse(AppPicker_Show(Map("owner", "o")))
		AssertFalse(AppPicker_Show(Map("on_save", Save)))
		AssertFalse(AppPicker_Show(Map("on_save", Save, "owner", 4)))
		AssertThrows(() => AppPicker_Show(Map("on_save", Save, "owner", "o", "durable", "yes")))
		AssertThrows(() => AppPicker_Show(Map("on_save", Save, "owner", "o", "durable", 2)))
		Seen := {}
		Refuse(Window, Receipt) {
			Seen.window := Window, Seen.receipt := Receipt
			return false
		}
		AssertFalse(AppPicker_Show(Map("on_save", Save, "owner", "o", "on_open", Refuse)))
		AssertEqual("retired", Seen.receipt["state"])
		Superseded(Window, Receipt) {
			Seen.receipt := Receipt
			AppPicker_AdvanceOwner("o")
			return true
		}
		AssertFalse(AppPicker_Show(Map("on_save", Save, "owner", "o", "on_open", Superseded)))
		AssertThrows(() => AppPicker_Show(Map("on_save", Save, "owner", "o", "on_open", "x")))
		Admit(Window, Receipt) {
			Seen.window := Window
			return true
		}
		Receipt := AppPicker_Show(Map("on_save", Save, "owner", "o", "title", "Apk title", "durable", true,
			"initial", ["APK_Stopped.exe"], "on_open", Admit))
		try {
			AssertTrue(Receipt["state"] == "open" && Receipt["durable_mode"] && Receipt["base"].Has("apk_stopped.exe"))
			AssertContains(Seen.window.Title, "Apk title")
			List := _APK_List(Seen.window)
			Found := 0
			loop List.GetCount()
				if List.GetText(A_Index, 2) == "apk_stopped.exe" {
					Found := A_Index
					AssertEqual("apk_stopped.exe" . t("dialog.app_picker.stopped_suffix"), List.GetText(A_Index, 1))
				}
			AssertTrue(Found > 0, "an application that is not running stays listed")
			AssertEqual(Found, List.GetNext(Found - 1, "Checked"), "and ticked")
		} finally AppPicker_OnCancel(Seen.window, Receipt)
		AssertEqual("retired", Receipt["state"])
		Plain := AppPicker_Show(Map("on_save", Save, "owner", "o", "on_open", Admit))
		AssertFalse(Plain.Has("durable_mode"))
		AppPicker_OnCancel(Seen.window, Plain)
	}
	_APK_With(Check)
}
Test("app picker gaps: the window opens only when admitted (bundled-apps)", TestAppPickerGaps_Show)

TestAppPickerGaps_Superseded() {
	Check() {
		global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
		Receipt := AppPicker_IssueReceipt("o", ["a"])
		_AppPickerOwnerEpochs["o"] += 1
		AssertFalse(AppPicker_ClaimReceipt(Receipt, ["a"]), "an answer of an earlier opening is not saved")
		AssertEqual("open", Receipt["state"], "and is not spent either")
		Receipt := AppPicker_IssueReceipt("p", [])
		Attempt := { receipt: Receipt, owner: "p", epoch: Receipt["epoch"] }
		Newer := Map()
		_AppPickerActiveReceipts["p"] := Newer
		AssertFalse(_AppPicker_RearmReceipt(Receipt, Attempt))
		AssertTrue(_AppPickerActiveReceipts["p"] == Newer, "a failed save never takes the place of a newer window")
		_AppPickerActiveReceipts["p"] := 0
		AssertTrue(_AppPicker_RearmReceipt(Receipt, Attempt), "control: an empty place is taken back")
	}
	_APK_With(Check)
}
Test("app picker gaps: an earlier window neither saves nor comes back over a newer one (bundled-apps)",
	TestAppPickerGaps_Superseded)

TestAppPickerGaps_Escape() {
	Check() {
		Saved := [], Seen := {}
		Options := Map("on_save", (*) => Saved.Push(1), "owner", "o",
			"on_open", (Window, *) => (Seen.window := Window, true))
		Windows := WinGetCount("ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist())
		_LMDB_Watching(Map("AppPicker_IssueReceipt", (*) => 0), (Log) => AssertFalse(AppPicker_Show(Options)))
		AssertEqual(Windows, WinGetCount("ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist()),
			"a window that could not be told apart is not left on the screen")
		Receipt := AppPicker_Show(Options)
		PreviousCritical := Critical("Off")
		try {
			; IDCANCEL is what a dialog sends for the Escape key.
			SendMessage(0x111, 2, 0, , "ahk_id " . Seen.window.Hwnd)
			Started := A_TickCount
			while Receipt["state"] == "open" && TickElapsed64(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
				Sleep(5) ; host-bound: the Escape handler runs as its own thread
		} finally Critical(PreviousCritical)
		AssertEqual("retired", Receipt["state"], "Escape gives up the choice")
		AssertThrows(() => Seen.window.Show("Hide"), "and closes the window")
		AssertEqual(0, Saved.Length)
	}
	_APK_With(Check)
}
Test("app picker gaps: Escape closes the window and saves nothing (bundled-apps)", TestAppPickerGaps_Escape)

TestAppPickerGaps_Untitled() {
	Window := Gui("+ToolWindow", "")
	try {
		Window.Show("NA w50 h50")
		Rows(Title) {
			Found := []
			_LMDB_Watching(Map("WinGetID", (*) => 0, "WinGetList", (*) => [Window.Hwnd], "WinGetTitle", (*) => Title),
				(Log) => Found := AppPicker_BuildRows(Map()))
			return Found.Length
		}
		AssertEqual(0, Rows(""), "a window with no title is no application to choose")
		AssertEqual(1, Rows("Named"), "control: the same window with a title is one")
		Window.Hide()
		Previous := DetectHiddenWindows(true)
		try AssertEqual(0, Rows("Named"), "a window nobody sees is not one either")
		finally DetectHiddenWindows(Previous)
	} finally Window.Destroy()
}
Test("app picker gaps: a window with no title is not offered (bundled-apps)", TestAppPickerGaps_Untitled)

TestAppPickerGaps_Description() {
	; The description of the interpreter, when Windows refuses the call numbered Refused.
	Described(Refused) {
		Calls := [], Found := ""
		Answer(Args*) {
			Calls.Push(1)
			return Calls.Length == Refused ? 0 : (Func.Prototype.Call)(DllCall, Args*)
		}
		_LMDB_Watching(Map("DllCall", Answer), (Log) => Found := AppPicker_FileDescription(A_AhkPath))
		return Found
	}
	AssertContains(Described(0), "AutoHotkey", "control: the interpreter names itself")
	for Call in ["size", "resource", "language", "text"]
		AssertEqual("", Described(A_Index), "no name is invented when Windows refuses the " . Call)
}
Test("app picker gaps: an unreadable version resource gives no name (bundled-apps)", TestAppPickerGaps_Description)
