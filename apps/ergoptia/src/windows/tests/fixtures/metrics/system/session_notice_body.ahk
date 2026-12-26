; tests/fixtures/metrics/system/session_notice_body.ahk

; ==============================================================================
; MODULE: Session Notice Cases
; DESCRIPTION:
; What Windows is asked, word for word, to announce locks and unlocks, and what
; the watcher answers when it refuses. The calls to Windows are recorded.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk

class Keystats {
	static initialized := false, _shutting_down := false, lifecycle_generation := 1
}
#Include ../../../../metrics/engine/system/watchers.ahk

DllCall(Target, Args*) {
	; The harness arms its own limit through the system
	if Target == "SetTimer"
		return 0
	return Called(Target, Args*)
}
SetTimer(Callback, Period := 0) => Called("timer", Period)
OnMessage(Message, Callback, Count := 1) => Called("message", Message, Callback, Count)
KL_NowTimestamp() => "now"
KL_CaptureHeld() => false

Reset() {
	KLWatch.wts_registered := false, KLWatch.wts_retry_timer := false, KLWatch.wts_failure_reported := false
}
global ASK := "Wtsapi32\WTSRegisterSessionNotification Ptr " . A_ScriptHwnd . " UInt 0 Int"
global LEAVE := "Wtsapi32\WTSUnRegisterSessionNotification Ptr " . A_ScriptHwnd . " Int"

Case_Asked() {
	Same("1 1", _KL_Watchers_TryRegisterWts() . " " . _KL_Watchers_TryRegisterWts())
	Same("1 1", _KL_Watchers_TryUnregisterWts() . " " . _KL_Watchers_TryUnregisterWts())
	Same(ASK . ", " . LEAVE, Calls())
	Child.answers["GetTickCount64"] := 77
	Clock := _KL_SystemEventClock()
	Same("77 now GetTickCount64 UInt64", Clock["tick"] . " " . Clock["timestamp"] . " " . Calls())
}

Case_Refused() {
	Child.answers[StrSplit(ASK, " ")[1]] := 0
	Same("0", String(_KL_Watchers_TryRegisterWts()))
	Same(ASK . ", timer -30000", Calls())
	Same("warn Keystats WTS session notification registration was refused; retrying.", Logs())
}

; Windows keeps the notice: the watcher says so and asks again the next time.
Case_Kept() {
	KL_Watchers_Start(), Calls()
	Child.answers[StrSplit(LEAVE, " ")[1]] := 0
	Same("0 1", KL_Watchers_Stop() . " " . KLWatch.wts_registered)
	Same("error Keystats WTS session notification unregistration was refused.", Logs())
	Same("timer 0, " . LEAVE . ", message 689 KL_Watchers_OnSessionChange 0, message 536 KL_Watchers_OnPowerBroadcast 0, GetTickCount64 UInt64", Calls())
	Child.answers.Clear()
	Same("1 0 " . LEAVE, KL_Watchers_Stop() . " " . KLWatch.wts_registered . " " . Calls())
}

Child_RunCases(Reset, Case_Asked, Case_Refused, Case_Kept)
