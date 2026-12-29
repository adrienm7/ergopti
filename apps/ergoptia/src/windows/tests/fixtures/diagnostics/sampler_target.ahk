; tests/fixtures/diagnostics/sampler_target.ahk

; ==============================================================================
; MODULE: Fake Sampled Script
; DESCRIPTION:
; Stands for a running AutoHotkey script in front of the line sampler. Its hidden
; main window answers the « view executed lines » command by showing the next
; prepared view (the last one repeats) and logs every request it received.
;
; Arguments: <window title> <ready file> <request log> <view file>...
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
DetectHiddenWindows(true)

global TargetViews := [], TargetServed := 0, TargetLog := A_Args[3]
Loop A_Args.Length - 3
	TargetViews.Push(FileRead(A_Args[A_Index + 3], "UTF-8"))

TargetAnswer(WParam, LParam, Message, Hwnd) {
	global TargetServed
	if Hwnd != A_ScriptHwnd
		return
	FileAppend(WParam . " " . LParam . "`n", TargetLog)
	if WParam != 65406
		return
	TargetServed += 1
	ControlSetText(TargetViews[Min(TargetServed, TargetViews.Length)], "Edit1", "ahk_id " . A_ScriptHwnd)
	return 1
}

OnMessage(0x111, TargetAnswer)
WinSetTitle(A_Args[1], "ahk_id " . A_ScriptHwnd)
; Ahead of any other script whose title matches, such as the suite itself.
WinSetAlwaysOnTop(true, "ahk_id " . A_ScriptHwnd)
FileAppend("ready", A_Args[2])
; A case that dies must not leave the fake behind.
SetTimer(() => ExitApp(), -60000)
Persistent()
