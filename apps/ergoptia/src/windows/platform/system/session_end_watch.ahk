; platform/system/session_end_watch.ahk

; ==============================================================================
; MODULE: Session End Watch (Windows)
; DESCRIPTION:
; Calls back when the session locks or the PC goes to sleep, whether the metrics,
; which watch both for themselves, run or not. The unlock is reported too: what
; follows only forgets.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\game_chat_ports.ahk

; WM_POWERBROADCAST and the notice Windows sends before a sleep.
global SESSION_END_WM_POWERBROADCAST := 0x218
global SESSION_END_PBT_APMSUSPEND := 0x4

; @param {Func} Callback Called with no argument.
SessionEnd_Watch(Callback) {
	global SESSION_END_WM_POWERBROADCAST
	OnMessage(SESSION_END_WM_POWERBROADCAST, _SessionEnd_OnPower.Bind(Callback))
	try GameChatPorts_WatchSessionLock(Callback)
	catch as Err
		LoggerError("SessionEnd", "A session lock is not watched: {1}.", Err.Message)
}

; It returns nothing, so the other listeners of the message still receive it.
_SessionEnd_OnPower(Callback, WParam, *) {
	global SESSION_END_PBT_APMSUSPEND
	if (WParam == SESSION_END_PBT_APMSUSPEND)
		Callback.Call()
}
