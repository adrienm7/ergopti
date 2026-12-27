; tests/unit/shortcuts/engine/test_auto_click_ports.ahk

; ==============================================================================
; MODULE: Auto-Click Windows Ports
; DESCRIPTION:
; What the ports of shortcuts/engine/auto_click.ahk ask Windows: the foreground
; window, the lock, pause and secure-field state, and the click that puts the
; pointer back. They run in a child AutoHotkey of their own, which includes the
; real module and replaces each OS call with a recorder: no real click is sent.
;
; ROOT CAUSE ENCODED:
; A state read that failed open would click into a password field, and a click
; that left the pointer on the button would steal the user's mouse.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Child process =======
; ================================
; ================================

; The recorders the child puts in place of the OS. World chooses what they answer.
_TACX_Stubs() {
	return "
	(
global World := Map()
Note(Line) => FileAppend(Line "``n", A_Args[1], "UTF-8-RAW")
WIGetForegroundHwnd() => World["hwnd"]
WIGetProcessName(Hwnd) => World["exe"]
SFD_IsInputDesktopLocked() => World["locked"]
SFD_IsSecureField() {
	if World["secure"] = "unreadable"
		throw Error("no field")
	return World["secure"]
}
CoordMode(Kind, Relative) => Note("coord " Kind " " Relative)
MouseGetPos(&X, &Y) {
	X := 640, Y := 480
	Note("read pointer")
}
Click(X, Y) => Note("click " X " " Y)
MouseMove(X, Y, Speed) => Note("move " X " " Y " " Speed)
Front() {
	Got := _AutoClickForeground()
	Note("front " (IsObject(Got) ? Got["window"] " " Got["app_id"] : "none"))
}
State() {
	Got := _AutoClickState()
	Note("state " Got["locked"] " " Got["paused"] " " Got["secure_field"])
}
	)"
}

; Runs Body against the real auto_click.ahk with the recorders; returns their lines.
_TACX_Run(Body) {
	global _SharedDir
	Source := ""
	; Found by name, so that moving the module does not break the test.
	Loop Files, _SharedDir . "\..\windows\*", "FR" {
		if A_LoopFileName = "auto_click.ahk"
			Source := A_LoopFileFullPath
	}
	AssertTrue(Source != "", "the driver keeps the auto-click module")
	Base := A_Temp . "\ergopti_tacx_" . A_TickCount . "_" . Random(1000, 9999)
	Script := Base . ".ahk", Output := Base . ".txt"
	Code := "#Requires AutoHotkey v2.0`n#Warn All, Off`n#Include " . Source . "`n" . _TACX_Stubs()
		. "`n" . Body . "`n" . 'Note("done")' . "`nExitApp(0)`n"
	Quote := Chr(34), Pid := 0
	try {
		FileAppend(Code, Script, "UTF-8")
		Run(Quote . A_AhkPath . Quote . " /ErrorStdOut " . Quote . Script . Quote . " " . Quote . Output . Quote,
			A_Temp, "Hide", &Pid)
		if ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) {
			ProcessClose(Pid)
			throw Error("The child did not end in time.")
		}
		Text := FileExist(Output) ? FileRead(Output, "UTF-8") : ""
	} finally {
		for Path in [Script, Output]
			if FileExist(Path)
				FileDelete(Path)
	}
	AssertEqual("done`n", SubStr(Text, -5), "the child finished: " . Text)
	return SubStr(Text, 1, -5)
}





; ========================
; ========================
; ======= 2/ Ports =======
; ========================
; ========================

_TACX_Click() {
	Got := _TACX_Run('Note("sent " _AutoClickClick(12, 34))')
	AssertEqual("coord Mouse Screen`nread pointer`nclick 12 34`nmove 640 480 0`nsent 1`n", Got)
}
Test("auto-click ports: a click is sent at screen coordinates and the pointer goes back", _TACX_Click)

_TACX_Foreground() {
	Got := _TACX_Run('
	(
World["hwnd"] := 0, World["exe"] := "a.exe"
Front()
World["hwnd"] := 9, World["exe"] := ""
Front()
World["exe"] := "a.exe"
Front()
	)')
	AssertEqual("front none`nfront none`nfront 9 a.exe`n", Got)
}
Test("auto-click ports: the foreground is its window and executable, or none", _TACX_Foreground)

_TACX_State() {
	Got := _TACX_Run('
	(
World["locked"] := 0, World["secure"] := 0
State()
World["locked"] := 1, World["secure"] := 1
State()
World["locked"] := 0, World["secure"] := "unreadable"
State()
World["secure"] := 0
Suspend(true)
State()
	)')
	AssertEqual("state 0 0 0`nstate 1 0 1`nstate 0 0 1`nstate 0 1 0`n", Got)
}
Test("auto-click ports: lock, pause and secure field are read, an unreadable field counts as secure", _TACX_State)

; Only a fresh process shows what the owner holds before anything ran.
_TACX_Idle() {
	Got := _TACX_Run('
	(
Note(AutoClickOwner.clicks " " AutoClickOwner.vision_started " <" AutoClickOwner.last_refusal ">")
Note("running " AutoClickRunning())
	)')
	AssertEqual("0 0 <>`nrunning 0`n", Got)
}
Test("auto-click ports: before anything ran, no click is counted and nothing runs", _TACX_Idle)
