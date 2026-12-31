; tests/unit/apps/test_app_picker_order.ahk

; ==============================================================================
; MODULE: App Picker Row Order (Windows)
; DESCRIPTION:
; Which windows make a row of the app picker (apps/engine/picker.ahk) and in
; which order, on real windows whose programs and names the test decides.
; ==============================================================================

#Requires AutoHotkey v2.0

; Programs: one [process, display, caption, visible] per window, in the order
; Windows lists them. An empty process or « gone » stands for a window that
; closes while it is read.
_APO_Rows(Programs, Initial := 0, Focused := 0, ListFails := false) {
	Windows := [], Handles := [], Names := Map(), Displays := Map()
	for Row in Programs {
		Window := Gui("+ToolWindow", Row[3])
		if Row[4]
			Window.Show("NoActivate x-2000 y0 w100 h50")
		Windows.Push(Window), Handles.Push(Window.Hwnd)
		Names["ahk_id " . Window.Hwnd] := Row[1], Displays[Window.Hwnd] := Row[2]
	}
	ProcessName(Title) {
		if !Names.Has(Title) || Names[Title] == "gone"
			throw TargetError("no such window: " . Title)
		return Names[Title]
	}
	; A display of « gone »: the window closes between its process and its name.
	Friendly(Hwnd) {
		if Displays[Hwnd] == "gone"
			throw TargetError("no such window: " . Hwnd)
		return Displays[Hwnd]
	}
	Active(Title) {
		if Title !== "A" || !Focused
			throw TargetError("no active window")
		return Handles[Focused]
	}
	List() {
		if ListFails
			throw OSError(5)
		return Handles.Clone()
	}
	Seams := _TXM_Seams()
	try {
		Seams.Stub(WinGetID, Active)
		Seams.Stub(WinGetList, List)
		Seams.Stub(WinGetProcessName, ProcessName)
		Seams.Stub(AppPicker_FriendlyName, Friendly)
		Rows := AppPicker_BuildRows(Initial is Map ? Initial : Map())
	} finally {
		Seams.Restore()
		for Window in Windows
			Window.Destroy()
	}
	Text := ""
	for Row in Rows
		Text .= Row.process . "=" . Row.display . (Row.checked ? "*" : "") . "|"
	return Text
}

_APO_Order() {
	AssertEqual("a.exe=alpha|b.exe=Beta|c.exe=charlie|d.exe=Delta|e.exe=ECHO|",
		_APO_Rows([["d.exe", "Delta", "w", true], ["b.exe", "Beta", "w", true], ["e.exe", "ECHO", "w", true],
			["a.exe", "alpha", "w", true], ["c.exe", "charlie", "w", true]]), "by name, whatever the case")
	AssertEqual("a.exe=A|z.exe=Same|y.exe=Same|x.exe=same|",
		_APO_Rows([["z.exe", "Same", "w", true], ["y.exe", "Same", "w", true], ["x.exe", "same", "w", true],
			["a.exe", "A", "w", true]]), "one name for several programs keeps the order of their windows")
	AssertEqual("", _APO_Rows([]))
}
Test("app picker order: applications are sorted by name (bundled-apps)", _APO_Order)

_APO_Left() {
	AssertEqual("ok.exe=Shown|", _APO_Rows([["hidden.exe", "Hidden", "w", false], ["untitled.exe", "Untitled", "", true],
		["", "Nameless", "w", true], ["gone", "Gone", "w", true], ["OK.EXE", "Shown", "w", true]]),
		"a window nobody sees, without a title or already closed makes no row")
}
Test("app picker order: only what the user sees running is listed (bundled-apps)", _APO_Left)

; Losing its row would unselect the application when the user confirms.
_APO_ClosedMeanwhile() {
	Active := t("dialog.app_picker.active_suffix"), Stopped := t("dialog.app_picker.stopped_suffix")
	Chosen := Map("b.exe", true)
	Closing := ["b.exe", "gone", "w", true]
	AssertEqual("b.exe=b.exe" . Stopped . "*|", _APO_Rows([Closing], Chosen), "a chosen application stays chosen")
	AssertEqual("b.exe=Beta*|", _APO_Rows([Closing, ["b.exe", "Beta", "w", true]], Chosen), "its other window names it")
	AssertEqual("b.exe=b.exe" . Stopped . "*|", _APO_Rows([Closing], Chosen, 1), "no row without a name")
	AssertEqual("b.exe=Beta" . Active . "*|", _APO_Rows([["b.exe", "Beta", "w", true], Closing], Chosen, 1))
}
Test("app picker order: a window closing while it is read unselects nothing (app-picker-closing)", _APO_ClosedMeanwhile)

_APO_FocusedAndStopped() {
	Active := t("dialog.app_picker.active_suffix"), Stopped := t("dialog.app_picker.stopped_suffix")
	Programs := [["a.exe", "Alpha", "w", true], ["Z.EXE", "Zeta", "w", true]]
	Chosen := Map("z.exe", true, "old.exe", true, "gone.exe", true)
	AssertEqual("z.exe=Zeta" . Active . "*|a.exe=Alpha|gone.exe=gone.exe" . Stopped . "*|old.exe=old.exe" . Stopped . "*|",
		_APO_Rows(Programs, Chosen, 2), "in use first, not running last, each once")
	AssertEqual("a.exe=Alpha|z.exe=Zeta*|gone.exe=gone.exe" . Stopped . "*|old.exe=old.exe" . Stopped . "*|",
		_APO_Rows(Programs, Chosen), "no application is in use")
	AssertEqual("a.exe=Alpha" . Active . "|", _APO_Rows(Programs, , 1, true),
		"without a list of windows the one in use is still offered")
}
Test("app picker order: in use first, not running last (bundled-apps)", _APO_FocusedAndStopped)

_APO_FriendlyName() {
	Seams := _TXM_Seams()
	Paths := Map("ahk_id 1", "C:\one.exe", "ahk_id 2", "C:\two.exe")
	Path(Title) {
		if !Paths.Has(Title)
			throw OSError(5)
		return Paths[Title]
	}
	try {
		Seams.Stub(WinGetProcessName, (Title) => Title . ".exe")
		Seams.Stub(WinGetProcessPath, Path)
		Seams.Stub(AppPicker_FileDescription, (File) => File == "C:\one.exe" ? "The One" : "")
		AssertEqual("The One", AppPicker_FriendlyName(1))
		AssertEqual("ahk_id 2.exe", AppPicker_FriendlyName(2), "a file that declares no name")
		AssertEqual("ahk_id 3.exe", AppPicker_FriendlyName(3), "a program whose file cannot be read")
	} finally Seams.Restore()
}
Test("app picker order: an application without a name shows its process (bundled-apps)", _APO_FriendlyName)
