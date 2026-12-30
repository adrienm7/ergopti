; tests/unit/apps/test_app_picker_rows.ahk

; ==============================================================================
; MODULE: Application Picker Rows (Windows)
; DESCRIPTION:
; Which applications the picker lists, under which name and in which order, when
; its window closes, and who may rearm a spent receipt.
;
; FEATURES & RATIONALE:
; 1. Real, visible windows stand for the running applications; which program
;    owns each one is answered by a seam.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; =========================
; =========================
; ======= 1/ Rows =========
; =========================
; =========================

_APR_Process(Names, Target) {
	if !Names.Has(Target)
		throw TargetError("no such window: " . Target)
	return Names[Target]
}

; Body receives the handles of three shown windows: two of « b.exe » (Beta) and
; one of « a.exe » (Alpha), listed in that order.
_APR_World(Focused, Body) {
	Windows := [], Handles := []
	loop 3 {
		Window := Gui("+ToolWindow", "Picker rows " . A_Index)
		Window.Show("NoActivate x-2000 y0 w100 h50")
		Windows.Push(Window), Handles.Push(Window.Hwnd)
	}
	Programs := ["b.exe", "a.exe", "b.exe"], Titles := ["Beta", "Alpha", "Beta again"]
	Names := Map(), Captions := Map()
	for Index, Hwnd in Handles
		Names["ahk_id " . Hwnd] := Programs[Index], Captions[Hwnd] := Titles[Index]
	Seams := _TXM_Seams()
	try {
		Seams.Stub(WinGetID, (*) => Focused ? Handles[Focused] : 0)
		Seams.Stub(WinGetList, (*) => Handles.Clone())
		Seams.Stub(WinGetProcessName, _APR_Process.Bind(Names))
		Seams.Stub(AppPicker_FriendlyName, (Hwnd) => Captions[Hwnd])
		Body.Call()
	} finally {
		Seams.Restore()
		for Window in Windows
			Window.Destroy()
	}
}

_APR_Sorted() {
	Rows := AppPicker_BuildRows(Map("a.exe", true))
	AssertEqual(2, Rows.Length, "one row per application, however many windows it has")
	AssertEqual("a.exe", Rows[1].process, "applications are listed by name")
	AssertEqual("Alpha", Rows[1].display)
	AssertTrue(Rows[1].checked)
	AssertEqual("b.exe", Rows[2].process)
	AssertFalse(Rows[2].checked)
}
Test("app picker rows: running applications are listed once each, by name (bundled-apps)",
	_APR_World.Bind(0, _APR_Sorted))

_APR_Pinned() {
	Rows := AppPicker_BuildRows(Map())
	AssertEqual(2, Rows.Length)
	AssertEqual("b.exe", Rows[1].process, "the application in use comes first")
	AssertEqual("Beta" . t("dialog.app_picker.active_suffix"), Rows[1].display, "and is marked so")
}
Test("app picker rows: the application in use is pinned and marked (bundled-apps)",
	_APR_World.Bind(1, _APR_Pinned))





; =====================================
; =====================================
; ======= 2/ Window and receipt =======
; =====================================
; =====================================

_APR_PlainClose() {
	Window := Gui()
	List := Window.AddListView("Checked", ["app", "process"])
	Open := []
	Save(Selected, Receipt) {
		Alive := true
		try Window.Show("Hide")
		catch
			Alive := false
		Open.Push(Alive)
		return 1
	}
	AppPicker_OnOK(Window, List, Save, AppPicker_IssueReceipt("o", []))
	AssertEqual(1, Open.Length)
	AssertFalse(Open[1], "a plain choice closes the window before it is applied")
}
Test("app picker rows: a plain choice is applied with the window closed (bundled-apps)",
	_APK_With.Bind(_APR_PlainClose))

_APR_Rearm() {
	Receipt := AppPicker_IssueReceipt("o", [])
	Attempt := { receipt: Receipt, owner: "o", epoch: Receipt["epoch"] }
	AssertFalse(_AppPicker_RearmReceipt(Receipt.Clone(), Attempt), "a copy is not the claimed receipt")
	AssertFalse(_AppPicker_RearmReceipt(Receipt, 0), "no attempt, no admission")
	AssertTrue(_AppPicker_RearmReceipt(Receipt, Attempt))
}
Test("app picker rows: only its own attempt rearms a receipt (bundled-apps)", _APK_With.Bind(_APR_Rearm))





; ======================================
; ======================================
; ======= 3/ Application names =========
; ======================================
; ======================================

; Rewrites the FileDescription of a copied executable to a single letter. Units is
; the length it declares, which counts the final zero or not.
_APR_ShortDescription(Path, Letter, Units := 2) {
	Bytes := FileRead(Path, "RAW")
	Key := "FileDescription"
	loop (Bytes.Size - 64) // 4 {
		Start := (A_Index - 1) * 4 + 6
		if NumGet(Bytes, Start, "UShort") != Ord("F") || StrGet(Bytes.Ptr + Start, StrLen(Key), "UTF-16") !== Key
			continue
		Value := (Start + (StrLen(Key) + 1) * 2 + 3) & ~3
		NumPut("UShort", Units, Bytes, Start - 4)
		NumPut("UShort", Ord(Letter), "UShort", 0, Bytes, Value)
		File := FileOpen(Path, "w")
		File.RawWrite(Bytes, Bytes.Size)
		File.Close()
		return true
	}
	return false
}

_APR_OneLetter() {
	Path := TestLongTemp() . "\ergopti_apr_" . A_ScriptHwnd . "_" . A_TickCount . ".exe"
	try {
		FileCopy(A_AhkPath, Path, true)
		AssertTrue(_APR_ShortDescription(Path, "R"), "the copy carries a description to shorten")
		AssertEqual("R", AppPicker_FileDescription(Path), "a one letter name is a name")
		FileCopy(A_AhkPath, Path, true)
		AssertTrue(_APR_ShortDescription(Path, "R", 1))
		AssertEqual("", AppPicker_FileDescription(Path), "a name without its end is not read")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("app picker rows: a one letter application name is read (bundled-apps)", _APR_OneLetter)
