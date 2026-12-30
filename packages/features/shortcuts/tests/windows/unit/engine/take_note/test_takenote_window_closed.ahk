; tests/unit/shortcuts/engine/take_note/test_takenote_window_closed.ahk

; ==============================================================================
; MODULE: TakeNote Closed Window Tests
; DESCRIPTION:
; The note's window is looked for among every Notepad window, and the user may
; close one of them meanwhile. The windows are those of private copies of the
; runtime named notepad.exe; no real Notepad is launched.
; ==============================================================================

#Requires AutoHotkey v2.0+

; Starts a private notepad.exe showing Title.
; @returns {Object} { Pid, Hwnd }.
_TNWC_Start(Directory, Title) {
	DirCreate(Directory)
	Exe := Directory . "\notepad.exe", Script := Directory . "\window.ahk", Receipt := Directory . "\hwnd"
	FileCopy(A_AhkPath, Exe, true)
	FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n"
		. 'Window := Gui(, A_Args[1])`nWindow.Show("NA w240 h90")`n'
		. 'FileAppend(Window.Hwnd, A_Args[2] . ".part")`nFileMove(A_Args[2] . ".part", A_Args[2])`n'
		. 'Sleep(60000)`n', Script, "UTF-8")
	Run('"' . Exe . '" /ErrorStdOut "' . Script . '" "' . Title . '" "' . Receipt . '"', Directory, , &Pid)
	Start := A_TickCount
	while !FileExist(Receipt) && A_TickCount - Start < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(20) ; host-bound: polls for the private window receipt
	Assert(FileExist(Receipt), "SETUP: the private window opened")
	return { Pid: Pid, Hwnd: Integer(FileRead(Receipt)) }
}

_TNWC_Stop(Window) {
	ProcessClose(Window.Pid)
	ProcessWaitClose(Window.Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
	WinWaitClose("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
}

_TNWC_ClosedWhileLookedFor() {
	Directory := A_Temp . "\takenote_closed_" . A_TickCount . "_" . Random(1000, 999999)
	Name := "Closed" . Random(100000, 999999) . ".txt"
	Windows := [], Asked := []
	; Refuses the first window and closes the other one before it is looked at.
	Refuse(Hwnd) {
		Asked.Push(Hwnd)
		if Asked.Length == 1
			for Window in Windows
				if Window.Hwnd != Hwnd
					_TNWC_Stop(Window)
		return false
	}
	try {
		for Folder in ["\first", "\second"]
			Windows.Push(_TNWC_Start(Directory . Folder, Name . " - Notepad"))
		AssertEqual(0, _TakeNoteNative.FindWindow(Name, Refuse), "no window is left for the note")
		AssertEqual(1, Asked.Length, "a closed window is never offered as the note's")
		Left := Asked[1]
		AssertEqual(Left, _TakeNoteNative.FindWindow(Name), "the window still open is found")
	} finally {
		for Window in Windows
			_TNWC_Stop(Window)
		loop 50 {
			try {
				DirDelete(Directory, true)
				break
			}
			Sleep(100) ; host-bound: Windows releases the stopped image after its exit
		}
	}
}
Test("take note native: a window closed during the search is passed over (takenote-window-closed)",
	_TNWC_ClosedWhileLookedFor)
