; tests/unit/apps/test_app_picker_window.ahk

; ==============================================================================
; MODULE: App Picker Window (Windows)
; DESCRIPTION:
; The real window of apps/engine/picker.ahk: what it shows, what each way of
; closing it does, when it refuses to open, and the order of its rows.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Seams) on fresh picker tables with these rows instead of the running
; applications.
_APW_With(Rows, Body) {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Saved := [_AppPickerOwnerEpochs, _AppPickerActiveReceipts]
	_AppPickerOwnerEpochs := Map(), _AppPickerActiveReceipts := Map()
	Seams := _TXM_Seams()
	try {
		if Rows is Array
			Seams.Stub(AppPicker_BuildRows, (Initial) => Rows)
		Body.Call(Seams)
	} finally {
		Seams.Restore()
		_AppPickerOwnerEpochs := Saved[1], _AppPickerActiveReceipts := Saved[2]
	}
}

_APW_Rows() => [{ process: "b.exe", display: "Beta", checked: true }, { process: "a.exe", display: "Alpha", checked: false },
	{ process: "c.exe", display: "Gamma", checked: true }]

; Opens the picker; Given.window receives its Gui.
_APW_Open(Given, Options*) {
	Keep(Window, Receipt) {
		Given.window := Window
		return true
	}
	return AppPicker_Show(Map("owner", "o", "on_save", (Selected, *) => Given.saved := Selected, "on_open", Keep, Options*))
}

_APW_Alive(Window) {
	try return Window.Hwnd != 0
	catch
		return false
}

_APW_Controls(Window) {
	Found := Map("Text", [], "Button", [], "ListView", [])
	for Hwnd, Control in Window
		if Found.Has(Control.Type)
			Found[Control.Type].Push(Control)
	return Found
}





; ================================
; ================================
; ======= 1/ What it shows =======
; ================================
; ================================

_APW_Texts(Seams) {
	for Row in [
		[[], t("dialog.app_picker.title"), t("dialog.app_picker.prompt"), t("common.ok")],
		[["title", "Own title", "prompt", "Own prompt", "ok_label", "Own OK"], "Own title", "Own prompt", "Own OK"]
	] {
		Given := { window: 0, saved: 0 }
		Receipt := _APW_Open(Given, Row[1]*)
		Window := Given.window
		try {
			Shown := _APW_Controls(Window)
			AssertEqual(WindowTitle(Row[2]), Window.Title)
			AssertEqual(Row[3], Shown["Text"][1].Value)
			AssertEqual(StrReplace(t("dialog.app_picker.running_count"), "{n}", 3), Shown["Text"][2].Value)
			AssertEqual(Row[4], Shown["Button"][1].Text)
			AssertEqual(t("common.cancel"), Shown["Button"][2].Text)
			List := Shown["ListView"][1]
			AssertEqual(t("dialog.app_picker.column_application"), List.GetText(0, 1))
			AssertEqual(t("dialog.app_picker.column_process"), List.GetText(0, 2))
			Lines := ""
			loop List.GetCount()
				Lines .= List.GetText(A_Index, 1) . "|" . List.GetText(A_Index, 2) . "|"
					. (List.GetNext(A_Index - 1, "Checked") == A_Index) . "`n"
			AssertEqual("Beta|b.exe|1`nAlpha|a.exe|0`nGamma|c.exe|1`n", Lines)
			AssertTrue(DllCall("IsWindowVisible", "Ptr", Window.Hwnd))
		} finally AppPicker_OnCancel(Window, Receipt)
	}
}
Test("app picker window: its texts are the caller's, or the shared ones (bundled-apps)",
	_APW_With.Bind(_APW_Rows(), _APW_Texts))

_APW_Layout(Seams) {
	Given := { window: 0, saved: 0 }
	Receipt := _APW_Open(Given)
	Window := Given.window
	try {
		Shown := _APW_Controls(Window)
		List := Shown["ListView"][1], Ok := Shown["Button"][1], Cancel := Shown["Button"][2]
		Prompt := Shown["Text"][1], Count := Shown["Text"][2]
		Prompt.GetPos(&PromptX, &PromptY, &PromptW)
		List.GetPos(&ListX, &ListY, &ListW, &ListH)
		Count.GetPos(&CountX, &CountY, &CountW)
		Ok.GetPos(&OkX, &OkY, &OkW)
		Cancel.GetPos(&CancelX, &CancelY, &CancelW)
		AssertTrue(PromptX == 14 && PromptY == 14, "the content keeps clear of the frame")
		AssertEqual(400, PromptW)
		AssertEqual(480, ListW)
		AssertTrue(CountX == ListX && CountY == ListY + ListH + 10 && CountW == 300, "the count is under the list")
		AssertTrue(OkX == CountX + CountW + 10 && OkY == CountY - 4)
		AssertTrue(CancelX >= OkX + 5 && CancelY == OkY, "the buttons are on one line")
		AssertEqual(OkW, CancelW, "both buttons have the same width")
		Widths := []
		loop 2
			Widths.Push(Round(SendMessage(0x101D, A_Index - 1, 0, List) * 96 / A_ScreenDPI))
		AssertEqual(320, Widths[1])
		AssertEqual(160, Widths[2])
		Extended := SendMessage(0x1037, 0, 0, List)
		AssertTrue((Extended & 0x5) == 0x5, "each row has its box and its lines")
		AssertTrue(ControlGetStyle(List) & 0x4, "one row is selected at a time")
		AssertTrue(WinGetStyle("ahk_id " . Window.Hwnd) & 0x40000, "the window can be resized")
		Window.Move(, , 100, 100)
		Window.GetClientPos(, , &Width, &Height)
		AssertTrue(Width == 400 && Height == 500, "and never below its smallest size, got " . Width . "x" . Height)
		Font := Buffer(92, 0)
		DllCall("Gdi32\GetObjectW", "Ptr", SendMessage(0x31, 0, 0, Prompt), "Int", 92, "Ptr", Font)
		AssertEqual(10, Round(-NumGet(Font, 0, "Int") * 72 / A_ScreenDPI))
	} finally AppPicker_OnCancel(Window, Receipt)
}
Test("app picker window: everything is laid out in its place (bundled-apps)",
	_APW_With.Bind(_APW_Rows(), _APW_Layout))





; ================================
; ================================
; ======= 2/ How it closes =======
; ================================
; ================================

; @param Act {Func} (Window, Shown) => closes the window as a user would.
_APW_Leaves(Act, Saves, Seams) {
	Given := { window: 0, saved: 0 }
	Receipt := _APW_Open(Given)
	Window := Given.window
	PreviousCritical := Critical("Off")
	try {
		Act.Call(Window, _APW_Controls(Window))
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while _APW_Alive(Window) && A_TickCount < Deadline
			Sleep(10) ; host-bound: the event runs as its own thread
		AssertFalse(_APW_Alive(Window), "the window is gone")
		AssertEqual("retired", Receipt["state"])
	} finally {
		Critical(PreviousCritical)
		if _APW_Alive(Window)
			AppPicker_OnCancel(Window, Receipt)
	}
	if !Saves
		return AssertEqual(0, Given.saved, "nothing is chosen")
	AssertEqual(2, Given.saved.Length)
	AssertTrue(Given.saved[1] == "b.exe" && Given.saved[2] == "c.exe", "the ticked applications are handed over")
}
_APW_Click(Index, Window, Shown) => SendMessage(0xF5, 0, 0, Shown["Button"][Index])
_APW_Key(Key, Window, Shown) => PostMessage(0x100, Key, 0, Shown["ListView"][1])
for _APW_Row in [
	["OK", _APW_Click.Bind(1), true],
	["Cancel", _APW_Click.Bind(2), false],
	["the close button", (Window, *) => PostMessage(0x10, 0, 0, , "ahk_id " . Window.Hwnd), false],
	["Escape", _APW_Key.Bind(0x1B), false],
	["Enter", _APW_Key.Bind(0x0D), true]
]
	Test("app picker window: leaving it with " . _APW_Row[1] . " (bundled-apps)",
		_APW_With.Bind(_APW_Rows(), _APW_Leaves.Bind(_APW_Row[2], _APW_Row[3])))





; ==================================
; ==================================
; ======= 3/ When it refuses =======
; ==================================
; ==================================

_APW_Refusals(Seams) {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Save := (*) => 0
	Message(Options*) {
		try AppPicker_Show(Map("owner", "o", "on_save", Save, Options*))
		catch as Err
			return Err.Message
		return "opened"
	}
	for Value in ["yes", 2, -1, 1.0]
		AssertEqual("App picker durable contract must be Boolean.", Message("durable", Value))
	AssertEqual("App picker open admission must be callable.", Message("on_open", "x"))
	AssertEqual(false, AppPicker_Show(Map("on_save", Save, "owner", "")))
	; What the opener finds or does when it is offered the window.
	Seen := { window: 0, receipt: 0 }
	Offer(Act, Window, Receipt) {
		Seen.window := Window, Seen.receipt := Receipt
		return Act.Call(Receipt)
	}
	for Name, Act in Map(
		"a text answer", (Receipt) => "1",
		"another number", (Receipt) => 2,
		"the setting changed", (Receipt) => _AppPickerOwnerEpochs["o"] += 1,
		"no known version", (Receipt) => (_AppPickerOwnerEpochs.Delete("o"), true),
		"no place left", (Receipt) => (_AppPickerActiveReceipts.Delete("o"), true),
		"another window took it", (Receipt) => (_AppPickerActiveReceipts["o"] := Receipt.Clone(), true),
		"already claimed", (Receipt) => (Receipt["state"] := "claimed", true),
		"no state", (Receipt) => (Receipt.Delete("state"), true)) {
		_AppPickerOwnerEpochs := Map(), _AppPickerActiveReceipts := Map()
		Answer := AppPicker_Show(Map("owner", "o", "on_save", Save, "on_open", Offer.Bind(Act)))
		AssertEqual(false, Answer, Name)
		AssertFalse(_APW_Alive(Seen.window), "no window is left: " . Name)
	}
	Fail(Receipt) {
		throw Error("the opener's own words")
	}
	AssertEqual("the opener's own words", Message("on_open", Offer.Bind(Fail)))
	AssertFalse(_APW_Alive(Seen.window))
	AssertEqual("retired", Seen.receipt["state"], "a failed opening gives its place back")
	AssertFalse(_AppPickerActiveReceipts.Has("o"))
}
Test("app picker window: a refused opening leaves nothing behind (bundled-apps)",
	_APW_With.Bind(_APW_Rows(), _APW_Refusals))

_APW_NoReceipt(Seams) {
	Built := []
	Create := Gui_Create
	Make(Options, Title) {
		Window := Gui(Options, Title)
		Built.Push(Window)
		return Window
	}
	Seams.Stub(Gui_Create, Make)
	Seams.Stub(AppPicker_IssueReceipt, (*) => false)
	AssertEqual(false, AppPicker_Show(Map("owner", "o", "on_save", (*) => 0)))
	AssertEqual(1, Built.Length)
	AssertFalse(_APW_Alive(Built[1]), "a window that may write nothing is not shown")
}
Test("app picker window: without a receipt nothing opens (bundled-apps)", _APW_With.Bind(_APW_Rows(), _APW_NoReceipt))

; The names already chosen are asked for in lower case; anything but a list is none.
_APW_Initial(Seams) {
	Asked := []
	Seams.Stub(AppPicker_BuildRows, (Initial) => (Asked.Push(Initial), []))
	for Value in [["B.EXE", "a.exe"], "b.exe", 0] {
		Given := { window: 0, saved: 0 }
		Receipt := _APW_Open(Given, "initial", Value, "durable", false)
		AppPicker_OnCancel(Given.window, Receipt)
		AssertFalse(Receipt.Has("durable_mode"))
	}
	AssertTrue(Asked[1].Count == 2 && Asked[1].Has("b.exe") && Asked[1].Has("a.exe"))
	AssertTrue(Asked[1]["b.exe"] == true)
	AssertEqual(0, Asked[2].Count)
	AssertEqual(0, Asked[3].Count)
}
Test("app picker window: the current choice is read as a list of names (bundled-apps)", _APW_With.Bind(0, _APW_Initial))
