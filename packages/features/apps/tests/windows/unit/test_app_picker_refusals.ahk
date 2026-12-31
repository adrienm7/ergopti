; tests/unit/apps/test_app_picker_refusals.ahk

; ==============================================================================
; MODULE: App Picker Refusals (Windows)
; DESCRIPTION:
; What apps/engine/picker.ahk does not do: build a window for a call it refuses,
; list a hidden window, read a file it was given no path to, or take something
; else than a selection for one. And the plainest call, which passes no opener.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs AppPicker_Show on these options. Built holds each window it created.
_APF_Show(Options, Built) {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Saved := [_AppPickerOwnerEpochs, _AppPickerActiveReceipts]
	_AppPickerOwnerEpochs := Map(), _AppPickerActiveReceipts := Map()
	Create(Style, Title) {
		Window := Gui(Style, Title)
		Built.Push(Window)
		return Window
	}
	Seams := _TXM_Seams()
	try {
		Seams.Stub(Gui_Create, Create)
		Seams.Stub(AppPicker_BuildRows, (*) => [{ process: "a.exe", display: "Alpha", checked: true }])
		return AppPicker_Show(Options)
	} finally {
		Seams.Restore()
		_AppPickerOwnerEpochs := Saved[1], _AppPickerActiveReceipts := Saved[2]
	}
}

TestAppPickerRefusals_NoWindow() {
	Save := (*) => 0
	for Name, Options in Map("no owner", Map("on_save", Save), "an empty owner", Map("on_save", Save, "owner", ""),
		"an owner that is no name", Map("on_save", Save, "owner", 4), "nothing to save with", Map("owner", "o")) {
		Built := []
		AssertEqual(false, _APF_Show(Options, Built), Name)
		AssertEqual(0, Built.Length, "no window is built only to be destroyed: " . Name)
	}
}
Test("app picker refusals: a call that may write nothing builds no window (bundled-apps)",
	TestAppPickerRefusals_NoWindow)

TestAppPickerRefusals_PlainOpening() {
	Built := []
	Receipt := _APF_Show(Map("owner", "o", "on_save", (*) => 0), Built)
	try {
		AssertTrue(Receipt is Map, "the window opens without anyone watching its opening")
		AssertEqual("open", Receipt["state"])
		AssertEqual(1, Built.Length)
		AssertTrue(DllCall("IsWindowVisible", "Ptr", Built[1].Hwnd))
	} finally {
		for Window in Built
			AppPicker_OnCancel(Window, Receipt)
	}
}
Test("app picker refusals: a caller that does not follow the opening gets its window (bundled-apps)",
	TestAppPickerRefusals_PlainOpening)

; Detecting hidden windows is a setting of the thread that asks for the rows.
TestAppPickerRefusals_HiddenWindow() {
	Previous := DetectHiddenWindows(true)
	try Rows := _APO_Rows([["hidden.exe", "Hidden", "w", false], ["shown.exe", "Shown", "w", true]])
	finally DetectHiddenWindows(Previous)
	AssertEqual("shown.exe=Shown|", Rows)
}
Test("app picker refusals: a hidden window is not listed, even when it is detected (bundled-apps)",
	TestAppPickerRefusals_HiddenWindow)

TestAppPickerRefusals_NoPath() {
	Read := []
	Denied(*) {
		throw OSError(5)
	}
	Seams := _TXM_Seams()
	try {
		Seams.Stub(WinGetProcessName, (*) => "elevated.exe")
		Seams.Stub(WinGetProcessPath, Denied)
		Seams.Stub(AppPicker_FileDescription, (Path) => (Read.Push(Path), "Another program"))
		AssertEqual("elevated.exe", AppPicker_FriendlyName(1))
	} finally Seams.Restore()
	AssertEqual(0, Read.Length, "no file is read in place of the one that is out of reach")
}
Test("app picker refusals: a program whose path is out of reach reads no file (bundled-apps)",
	TestAppPickerRefusals_NoPath)

; The file can disappear, or be locked, between the size and the content.
TestAppPickerRefusals_LostFile() {
	Asked := "", Answers := [64, 0]
	; Only a question about the file starts with its path, a text.
	Answer(Args*) {
		Asked .= Args[2] . " "
		return Answers.Length ? Answers.RemoveAt(1) : 0
	}
	Seams := _TXM_Seams()
	try {
		Seams.Stub(DllCall, Answer)
		Description := AppPicker_FileDescription("C:\lost.exe")
	} finally Seams.Restore()
	AssertEqual("", Description)
	AssertEqual("Str Str ", Asked, "nothing is looked for in a block that was never filled")
}
Test("app picker refusals: a file lost while it is read has no description (bundled-apps)",
	TestAppPickerRefusals_LostFile)

; Only a list or a table is a selection: anything else would be saved as one.
TestAppPickerRefusals_NotASelection() {
	Pairs := { __Enum: (*) => Map("a.exe", true).__Enum(2) }
	Read := 0
	for Name, Enabled in Pairs
		Read += Enabled
	AssertEqual(1, Read, "the fixture can be listed like a table")
	AssertEqual(false, AppPicker_NormalizeSelection(Pairs))
	AssertEqual(false, AppPicker_SelectionsEqual(Pairs, ["a.exe"]))
}
Test("app picker refusals: something else than a selection is not read as one (bundled-apps)",
	TestAppPickerRefusals_NotASelection)

; A receipt that lost its owner is judged under the empty name, all along one
; attempt: it neither passes for another setting's nor loses its second try.
TestAppPickerRefusals_NamelessReceipt() {
	global _AppPickerOwnerEpochs, _AppPickerActiveReceipts
	Saved := [_AppPickerOwnerEpochs, _AppPickerActiveReceipts]
	Receipt := Map("epoch", 1, "base", Map(), "state", "open", "durable_mode", true)
	Calls := 0
	Refuse(Selected, Own) {
		Calls += 1
		Own["durable_result"] := Map("status", "refused")
		return "heard"
	}
	try {
		_AppPickerOwnerEpochs := Map("", 1), _AppPickerActiveReceipts := Map("", Receipt)
		AssertEqual("heard", AppPicker_InvokeSave(Refuse, [], Receipt))
		AssertEqual(1, Calls)
		AssertEqual(false, Receipt["close_after_save"], "a refused save can be tried again")
		_AppPickerActiveReceipts := Map()
		AssertEqual(false, AppPicker_InvokeSave(Refuse, [], Receipt), "without its place it writes nothing")
		AssertEqual(1, Calls)
	} finally _AppPickerOwnerEpochs := Saved[1], _AppPickerActiveReceipts := Saved[2]
}
Test("app picker refusals: a receipt without an owner is judged as such (bundled-apps)",
	TestAppPickerRefusals_NamelessReceipt)
