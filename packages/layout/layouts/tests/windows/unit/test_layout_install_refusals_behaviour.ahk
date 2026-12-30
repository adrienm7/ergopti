; tests/unit/layouts/test_layout_install_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Layout Install Refusals Behavior
; DESCRIPTION:
; The input profile port asks Windows' own input.dll, and a held image whose
; removal Windows refuses to queue is reported, never counted as removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Input profile =======
; ================================
; ================================

_LIRB_InputProfile() {
	Previous := A_RegView
	Answer := "", Failure := 0
	try {
		Ports := LayoutInstallSystemPorts(8, (Dll) => Dll)
		; An empty profile list names nothing to add or remove; 1 is ILOT_UNINSTALL.
		try Answer := Ports["install_tip"].Call("", 1)
		catch Error as Caught
			Failure := Caught
		if !IsObject(Failure) {
			AssertTrue(Answer is Integer, "Windows answers whether it applied the list")
		} else {
			AssertEqual("", FileExist(A_WinDir . "\System32\input.dll"), "only a machine without input.dll fails")
			AssertEqual("Input", Failure.Extra, "and it is input.dll that is missing")
		}
	} finally SetRegView(Previous)
}
Test("layout install refusals: the input profile call reaches input.dll", _LIRB_InputProfile)






; ==================================
; ==================================
; ======= 2/ Refused removal =======
; ==================================
; ==================================

; The raw bytes of the pending rename queue: its empty entries survive no other read.
_LIRB_Queue(Saved := unset) {
	static HKLM := 0x80000002, ACCESS := 0x20019 | 0x20006 | 0x100, NAME := "PendingFileRenameOperations"
	Key := 0
	Status := DllCall("Advapi32\RegOpenKeyExW", "Ptr", HKLM, "WStr", "SYSTEM\CurrentControlSet\Control\Session Manager",
		"UInt", 0, "UInt", ACCESS, "Ptr*", &Key)
	if Status
		throw OSError(Status)
	try {
		if IsSet(Saved) {
			if IsObject(Saved)
				DllCall("Advapi32\RegSetValueExW", "Ptr", Key, "WStr", NAME, "UInt", 0, "UInt", Saved["type"],
					"Ptr", Saved["data"], "UInt", Saved["data"].Size)
			else
				DllCall("Advapi32\RegDeleteValueW", "Ptr", Key, "WStr", NAME)
			return
		}
		Type := 0, Size := 0
		if DllCall("Advapi32\RegQueryValueExW", "Ptr", Key, "WStr", NAME, "Ptr", 0, "UInt*", &Type,
				"Ptr", 0, "UInt*", &Size)
			return 0
		Data := Buffer(Size)
		DllCall("Advapi32\RegQueryValueExW", "Ptr", Key, "WStr", NAME, "Ptr", 0, "UInt*", &Type,
			"Ptr", Data, "UInt*", &Size)
		return Map("type", Type, "data", Data)
	} finally DllCall("Advapi32\RegCloseKey", "Ptr", Key)
}

_LIRB_Refused() {
	Previous := A_RegView
	Dir := _LAB_TempDir()
	Path := Dir . "held_refused.dll"
	Saved := _LIRB_Queue()
	Handle := 0, Answer := "", Failure := 0
	try {
		Ports := LayoutInstallSystemPorts(8, (Dll) => Dll)
		FileAppend("AAAA", Path, "UTF-8-RAW")
		Handle := FileOpen(Path, "r -d")
		; A queue that is not a list: Windows cannot append to it.
		RegWrite("broken", "REG_SZ", "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager",
			"PendingFileRenameOperations")
		try Answer := Ports["delete_file"].Call(Path, false)
		catch OSError as Caught
			Failure := Caught
		AssertTrue(FileExist(Path) != "", "the held image is still there")
		if IsObject(Failure) {
			AssertEqual("MoveFileExW " . Path, Failure.Extra, "the refusal names the call and the image")
			AssertEqual("_LayoutInstallDeleteFile", Failure.What)
		} else {
			AssertEqual("at_reboot", Answer, "a system that accepts it queues the removal")
		}
	} finally {
		if IsObject(Handle)
			Handle.Close()
		_LIRB_Queue(Saved)
		SetRegView(Previous)
		DirDelete(Dir, true)
	}
}
Test("layout install refusals: a removal Windows cannot queue is an error", _LIRB_Refused)
