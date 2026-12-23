; tests/fixtures/clipboard/update_reader.ahk

; ==============================================================================
; MODULE: Clipboard Reader Woken By A Write
; DESCRIPTION:
; Stands in for the readers Windows wakes after every clipboard change
; (explorer.exe, cbdhsvc, msrdc.exe, clipboard managers): a clipboard format
; listener that, on the change carrying the expected payload, opens the lock,
; holds it until the parent releases it, then closes it. That open is what makes a target's
; single paste open fail. It never changes clipboard data.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, StdOut

global _CUR := {Root: "", HoldMs: 0, SettleMs: 0, Payload: "", Held: false, Failure: 0}

; Opens the lock, bounded by the parent's settle bound: the desktop's own
; readers may hold it when the change arrives.
_CUR_Open() {
	global _CUR
	SettleMs := _CUR.SettleMs
	Started := A_TickCount
	while !DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int") {
		if A_TickCount - Started >= SettleMs
			throw Error("the woken reader could not open the clipboard")
		Sleep(1)
	}
}

; Holds the lock until the parent publishes "release", then HoldMs more: the
; parent decides when the reader lets go, so no test compares two clocks.
_CUR_HoldUntilReleased(Root, HoldMs, SettleMs) {
	Started := A_TickCount
	while !FileExist(Root . "\release") {
		if A_TickCount - Started >= 2 * SettleMs
			throw Error("the parent never released the reader")
		DllCall("Kernel32\Sleep", "UInt", 1)
	}
	DllCall("Kernel32\Sleep", "UInt", HoldMs)
}

_CUR_ReadText() {
	Handle := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
	if !Handle
		return ""
	Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
	if !Pointer
		return ""
	try return StrGet(Pointer, "UTF-16")
	finally DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
}

; WM_CLIPBOARDUPDATE: only the parent's payload wakes the hold, so a change
; made by another program first does not spend it.
_CUR_OnUpdate(*) {
	global _CUR
	if _CUR.Held || IsObject(_CUR.Failure)
		return 0
	try {
		_CUR_Open()
		try {
			if _CUR_ReadText() != _CUR.Payload
				return 0
			FileAppend(String(A_ScriptHwnd), _CUR.Root . "\held.pending", "UTF-8-RAW")
			FileMove(_CUR.Root . "\held.pending", _CUR.Root . "\held")
			_CUR_HoldUntilReleased(_CUR.Root, _CUR.HoldMs, _CUR.SettleMs)
			_CUR.Held := true
		} finally {
			if !DllCall("User32\CloseClipboard", "Int")
				throw Error("the woken reader must close its own lock")
		}
	} catch as Err {
		_CUR.Failure := Err
	}
	return 0
}

_CUR_Main() {
	global _CUR
	if A_Args.Length != 3
		throw Error("a root, a hold time and the settle bound are required")
	_CUR.Root := A_Args[1], _CUR.HoldMs := Integer(A_Args[2])
	; This process does not load the test framework, so the parent passes its
	; TEST_NATIVE_SETTLE_TIMEOUT_MS to bound the waits.
	SettleMs := Integer(A_Args[3])
	if SettleMs <= 0
		throw Error("the parent must pass its positive settle bound")
	_CUR.SettleMs := SettleMs
	_CUR.Payload := FileRead(_CUR.Root . "\payload", "UTF-8")
	OnMessage(0x031D, _CUR_OnUpdate)
	if !DllCall("User32\AddClipboardFormatListener", "Ptr", A_ScriptHwnd, "Int")
		throw OSError(A_LastError, "AddClipboardFormatListener")
	try {
		FileAppend("ready", _CUR.Root . "\ready.pending", "UTF-8-RAW")
		FileMove(_CUR.Root . "\ready.pending", _CUR.Root . "\ready")
		Started := A_TickCount
		while !_CUR.Held && !IsObject(_CUR.Failure) {
			if A_TickCount - Started >= 2 * SettleMs
				throw Error("the parent never published its payload")
			Sleep(5)
		}
	} finally DllCall("User32\RemoveClipboardFormatListener", "Ptr", A_ScriptHwnd, "Int")
	if IsObject(_CUR.Failure)
		throw _CUR.Failure
	FileAppend("PASS clipboard update reader", "*")
}

try {
	_CUR_Main()
	ExitApp(0)
} catch as Err {
	FileAppend(Err.Message . "`n" . Err.Stack, "**")
	ExitApp(1)
}
