; tests/unit/platform/focus/test_secure_field_detector_verdicts.ahk

; ==============================================================================
; MODULE: Secure-Field Verdicts As The User Meets Them
; DESCRIPTION:
; What platform/focus/secure_field_detector.ahk answers for a field, when it
; withholds an expansion, which applications it keeps secure and what a focus
; change tells. A wrong answer sends a password to the AI or the metrics, so
; each refusal is stated. The windows are recorded in a child process
; (fixtures/platform_child_secure_field_verdicts.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_SFV_Desktop() {
	PlatformChildExpect("secure_field_verdicts.ahk", "desktop", "OpenInputDesktop(UInt 0 Int 0 UInt 256 Ptr)",
		"CloseDesktop(Ptr 55)", "-> <0>", "OpenInputDesktop(UInt 0 Int 0 UInt 256 Ptr)", "-> <1>",
		"OpenInputDesktop(UInt 0 Int 0 UInt 256 Ptr)", "-> <1>")
}
Test("secure field: a locked or secure input desktop is recognized and fails closed (secure-field-verdicts)",
	_SFV_Desktop)

_SFV_ChangingWindow() {
	Text := PlatformChildRun("secure_field_verdicts.ahk", "changing")
	AssertContains(Text, "-> <1>", "a password manager in front is secure")
	AssertFalse(InStr(Text, "-> <0>"), "whoever asks while it comes to the front: " . Text)
}
Test("secure field: a password manager coming to the front is never a plain window (secure-field-verdicts)",
	_SFV_ChangingWindow)

_SFV_Applications() {
	PlatformChildExpect("secure_field_verdicts.ahk", "applications", "-> <0>", "-> <0>",
		"FileRead(shared\data\secure_apps.json UTF-8)", "JsonParse(the list)", "-> <1>", "-> <1>", "-> <0>",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetProcessName(ahk_id 700)", "-> <1>", "GetAncestor(ptr 600 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "-> <1>", "GetAncestor(ptr 600 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetProcessName(ahk_id 700)", "-> <0>",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 600 uint* &)",
		"WinGetProcessName(ahk_id 600)", "-> <0>", "GetAncestor(ptr 601 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 601 uint* &)", "WinGetProcessName(ahk_id 601)", "-> <1>",
		"GetAncestor(ptr 601 uint 2 ptr)", "GetWindowThreadProcessId(ptr 601 uint* &)",
		"WinGetProcessName(ahk_id 601)", "-> <0>", "GetAncestor(ptr 602 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 602 uint* &)", "WinGetProcessName(ahk_id 602)",
		"debug SecureField: No process name for window 602: WinGetProcessName failed.", "-> <0>",
		"WinGetProcessName(ahk_id 602)",
		"debug SecureField: No process name for window 602: WinGetProcessName failed.", "-> <>")
}
Test("secure field: a password manager is secure, read once per window and process (secure-field-verdicts)",
	_SFV_Applications)

_SFV_Unreadable() {
	PlatformChildExpect("secure_field_verdicts.ahk", "unreadable", "FileRead(shared\data\secure_apps.json UTF-8)",
		"error SecureField: The secure applications cannot be read (FileRead failed); every application is treated as secure.",
		"-> <0>", "-> <1>", "-> <1>", "-> <0>")
}
Test("secure field: an unreadable application list makes every application secure (secure-field-verdicts)",
	_SFV_Unreadable)

_SFV_Field() {
	PlatformChildExpect("secure_field_verdicts.ahk", "field", "-> <1>", "-> <1>", "-> <1>",
		"cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0", "GetAncestor(ptr 1 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetProcessName(ahk_id 700)",
		"FileRead(shared\data\secure_apps.json UTF-8)", "JsonParse(the list)",
		"CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "WinGetClass(ahk_id 1)",
		"SetTimer( -1)", "-> <1>", "cache 1 1  2 2  88 9000 1 1 2 at=now latch=0 critical=0",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"WinGetStyle(ahk_id 600)", "told public, critical 1", "-> <0>",
		"cache 600 0 hwnd:600 2 2 hwnd:600 88 9000 1 1 2 at=now latch=0 critical=0", "GetAncestor(ptr 1 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 1)", "WinGetStyle(ahk_id 1)",
		"told secure, critical 1", "-> <1>", "cache 1 1 hwnd:1 2 2 hwnd:1 88 9000 1 1 2 at=now latch=1 critical=0",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"WinGetStyle(ahk_id 600)", "told public, critical 1", "-> <0>", "GetAncestor(ptr 600 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"debug SecureField: Native field classification failed for hwnd 600: WinGetClass failed.",
		"expiry of 1000 at now, started just now", "SetTimer( -1)", "-> <1>", "told public, critical 1",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"expiry of 1000 at now, started just now", "-> <0>", "GetAncestor(ptr 600 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetProcessName(ahk_id 700)", "-> <1>")
}
Test("secure field: an unknown field reads secure until it is read (secure-field-verdicts)",
	_SFV_Field)

_SFV_Withholding() {
	PlatformChildExpect("secure_field_verdicts.ahk", "withholding", "-> <0>", "-> <0>", "-> <0>",
		"GetAncestor(ptr 1 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetProcessName(ahk_id 700)", "FileRead(shared\data\secure_apps.json UTF-8)", "JsonParse(the list)",
		"WinGetClass(ahk_id 1)", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "SetTimer( -1)", "-> <0>",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"SetTimer( -1)", "-> <0>", "GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)", "-> <0>", "GetAncestor(ptr 600 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)", "-> <1>",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"-> <1>", "GetAncestor(ptr 601 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetClass(ahk_id 601)", "SetTimer( -1)", "-> <0>", "GetAncestor(ptr 1 uint 2 ptr)",
		"GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetProcessName(ahk_id 700)", "-> <1>", "-> <0>",
		"cache 600 1 uia:1 2 1  88 9000 1 601 2 at=now latch=600 critical=0")
}
Test("secure field: an expansion is withheld from passwords, not from unread fields (secure-field-verdicts)",
	_SFV_Withholding)

_SFV_Later() {
	PlatformChildExpect("secure_field_verdicts.ahk", "later", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "CallbackFree(9000)",
		"error SecureField: Focus tracking hook failed; negative UIA verdicts remain fail-closed.",
		"CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "SetTimer( -1)")
}
Test("secure field: no probe is asked that nothing could invalidate (secure-field-verdicts)",
	_SFV_Later)

_SFV_Listener() {
	PlatformChildExpect("secure_field_verdicts.ahk", "listener", "Error The field verdict listener is already set.",
		"told changed, critical 1", "-> <2>", "cache 0 1  2 0  0 0 0 0 0 at=0 latch=0 critical=0",
		"told secure, critical 1", "told public, critical 1",
		"cache 601 1  2 2  0 0 0 0 0 at=now latch=0 critical=0",
		"cache 602 1 old 2 1  0 0 0 0 0 at=now latch=602 critical=0", "told public, critical 1",
		"cache 603 0 c 2 2 c 0 0 0 0 0 at=now latch=0 critical=0", "told changed, critical 1",
		"cache 0 1  3 0  0 0 0 0 0 at=0 latch=0 critical=0", "cache 604 0  3 3  0 0 0 0 0 at=now latch=0 critical=0",
		"isSecureApp SFD_IsSecureApp", "isSecureField SFD_IsSecureField", "refresh SFD_Refresh")
}
Test("secure field: the one listener hears each focus change and each read field (secure-field-verdicts)",
	_SFV_Listener)

_SFV_Watch() {
	PlatformChildExpect("secure_field_verdicts.ahk", "watch", "TypeError SFD_StartFieldWatch expects a function.",
		"CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "-> <>",
		"Error The field watch is already started.", "cache 0 1  2 0  88 9000 1 0 0 at=0 latch=0 critical=0",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetProcessName(ahk_id 700)", "FileRead(shared\data\secure_apps.json UTF-8)", "JsonParse(the list)",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)",
		"WinGetProcessName(ahk_id 700)", "WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)",
		"GetAncestor(ptr 600 uint 2 ptr)", "GetWindowThreadProcessId(ptr 700 uint* &)", "WinGetClass(ahk_id 600)",
		"SetTimer( -1)", "focus change", "win event noted", "SetTimer(SFD_ReadFocusedField -250)")
	PlatformChildExpect("secure_field_verdicts.ahk", "nowatch", "win event noted",
		"cache 0 1  2 0  0 0 0 0 0 at=0 latch=0 critical=0", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "win event noted",
		"SetTimer(SFD_ReadFocusedField 0)", "error SecureField: Focus invalidation callback failed: SetTimer failed.")
}
Test("secure field: a focus change reads the new field when something wants it (secure-field-verdicts)",
	_SFV_Watch)

_SFV_Native() {
	PlatformChildExpect("secure_field_verdicts.ahk", "native", "WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)",
		"1 conclusive 1", "WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)", "1 conclusive 1",
		"WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)", "1 conclusive 1", "WinGetClass(ahk_id 600)",
		"0 conclusive 0", "WinGetClass(ahk_id 600)", "0 conclusive 0", "WinGetClass(ahk_id 600)",
		"WinGetStyle(ahk_id 600)", "0 conclusive 1", "WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)",
		"debug SecureField: Native field classification failed for hwnd 600: Expected a Number but got a String..",
		"0 conclusive 0", "WinGetClass(ahk_id 600)",
		"debug SecureField: Native field classification failed for hwnd 600: WinGetClass failed.", "0 conclusive 0",
		"WinGetClass(ahk_id 600)", "WinGetStyle(ahk_id 600)",
		"debug SecureField: Native field classification failed for hwnd 600: WinGetStyle failed.", "0 conclusive 0")
}
Test("secure field: only an edit control's password style is conclusive (secure-field-verdicts)",
	_SFV_Native)
