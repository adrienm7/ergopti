; tests/unit/layouts/test_layout_install_elevated_behaviour.ahk

; ==============================================================================
; MODULE: Layout Install Elevated Side Behavior
; DESCRIPTION:
; How the elevated launch starts its process (a quoted path, a hidden window),
; what the switch request carries, the registry view the elevated side selects,
; and what happens to an image that is still loaded when it is removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Elevated launch =======
; ==================================
; ==================================

; The child exits with the show-window command its parent asked for.
_LIE_Hidden() {
	Dir := _LAB_TempDir() . "with space\"
	DirCreate(Dir)
	Script := Dir . "shown.ahk"
	Source := "#NoTrayIcon`n"
		. "Info := Buffer(A_PtrSize == 8 ? 104 : 68, 0)`n"
		. 'DllCall("Kernel32\GetStartupInfoW", "Ptr", Info)`n'
		. 'Flags := NumGet(Info, A_PtrSize == 8 ? 60 : 44, "UInt")`n'
		. 'ExitApp((Flags & 1) ? 10 + NumGet(Info, A_PtrSize == 8 ? 64 : 48, "UShort") : 99)`n'
	try {
		FileAppend(Source, Script, "UTF-8")
		Image := Dir . "runtime.exe"
		FileCopy(A_AhkPath, Image)
		Command := Map("executable", Image, "arguments", '"' . Script . '"')
		AssertEqual(10, LayoutInstallElevate(Command), "the process starts hidden, from its quoted path")
	} finally {
		DirDelete(Dir . "..", true)
	}
}
Test("layout install elevation: a path with a space starts, with no window shown", _LIE_Hidden)





; =============================
; =============================
; ======= 2/ Activation =======
; =============================
; =============================

_LIE_Record(Seen, WParam, LParam, Msg, Hwnd) {
	Seen.Push(WParam)
	return 0
}

_LIE_Request() {
	static KLID := "00000409", WM_INPUTLANGCHANGEREQUEST := 0x50
	Seen := []
	Record := _LIE_Record.Bind(Seen)
	Window := Gui()
	OnMessage(WM_INPUTLANGCHANGEREQUEST, Record)
	try {
		Window.Show("w120 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0,
			"the test window takes the foreground")
		AssertEqual(true, LayoutInstallActivate(KLID))
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Seen.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Seen.Length, "one switch request")
		AssertEqual(0, Seen[1], "with no system-character-set or direction flag")
	} finally {
		OnMessage(WM_INPUTLANGCHANGEREQUEST, Record, 0)
		Window.Destroy()
	}
}
Test("layout install activation: the switch request carries no flag", _LIE_Request)





; ================================
; ================================
; ======= 3/ Elevated side =======
; ================================
; ================================

_LIE_View() {
	Previous := A_RegView
	try {
		SetRegView(32)
		LayoutInstallSystemPorts(8, (Dll) => "remove " . Dll)
		AssertEqual(64, A_RegView, "the elevated side selects the 64-bit view itself")
	} finally SetRegView(Previous)
}
Test("layout install ports: the 64-bit registry view is selected", _LIE_View)

_LIE_Loaded() {
	static KEY := "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager"
	Dir := _LAB_TempDir()
	Path := Dir . "held_" . A_TickCount . ".dll"
	Previous := A_RegView
	Handle := 0
	try {
		SetRegView(64)
		FileAppend("AAAA", Path, "UTF-8-RAW")
		; Denies deletion, as a process that loaded the image does.
		Handle := FileOpen(Path, "r -d")
		AssertEqual("at_reboot", LayoutInstallSystemPorts(8, (Dll) => Dll)["delete_file"].Call(Path, false))
		AssertTrue(FileExist(Path) != "", "a held image stays until then")
		Pending := RegRead(KEY, "PendingFileRenameOperations", "")
		; Windows writes the full path, whatever short folder (RUNNER~1) it was given, and
		; Wine the path as given: both end with this test's own folder and file.
		AssertContains(Pending, SubStr(Path, StrLen(A_Temp) + 1), "and is queued for removal at the next start")
	} finally {
		if IsObject(Handle)
			Handle.Close()
		SetRegView(Previous)
		DirDelete(Dir, true)
	}
}
Test("layout install ports: a held image is removed at the next start", _LIE_Loaded)
