; tests/unit/core/lifecycle/engine/test_lifecycle_exit_retries.ahk

; ==============================================================================
; MODULE: Lifecycle Exit Retry Tests
; DESCRIPTION:
; Which refused exits are asked again and until when, what the user is told when a
; retry ends, who a log line says asked, and the facts the tray's Quit reads.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ============================
; ============================
; ======= 1/ The Retry =======
; ============================
; ============================

_LCXR_ArmedRetries() {
	AssertLifecycleReport("ArmedRetries", [
		"Exit=11 Menu=11 Close=11 Single=11 Logoff=11 Shutdown=11 Reload=00 Error=00 SettingChange=00",
		"already 10 updater 10 recovery 10 age9000 1 kept age10500 0 0",
		"000 E *broken*",
		"100 10000 100 TimerArmOneShotMs 0 settled E *file read*10000 ms*"
	])
}
Test("exit: only an exit somebody asked for is retried, for ten seconds (lifecycle-exit-retries)",
	_LCXR_ArmedRetries)

_LCXR_RetryEnds() {
	AssertLifecycleReport("RetryEnds", [
		"exit 4 as Logoff armed=0 by *log flush* then <> 0 owed=0 «ExitApp(4) | NotifyQuitRefused» I *log flush*",
		"exit 4 as Logoff armed=0 by *log flush* then <> 7 owed=1 «ExitApp(4)» I *log flush*",
		"000 «NotifyQuitRefused» E *log flush*10000 ms*",
		"0 «NotifyQuitRefused»",
		"reload 1 8 0 settled 10000 20",
		"abandon_ready1 «ExitApp(2)» *reload*",
		"abandon_ready0 «» ",
		"pending1 «» ",
		"other1 «» "
	])
	AssertLifecycleOrder("RetryEnds", 1, "ExitApp", "NotifyQuitRefused")
}
Test("exit: a retry that ends without an exit answers the user once (lifecycle-exit-retries)",
	_LCXR_RetryEnds)





; ==============================
; ==============================
; ======= 2/ The Request =======
; ==============================
; ==============================

_LCXR_Requesters() {
	AssertLifecycleReport("Requesters", [
		"Close: *WM_CLOSE*",
		"Single: *new instance*",
		"Menu: *tray*",
		"Reload: *reload*",
		"Error: *error*",
		"Logoff: *session ending*",
		"Shutdown: *session ending*",
		"Exit: *no requester*",
		"the user",
		"I *Exit*5*the test*app.exe* | I *Exit*6*no requester*"
	])
}
Test("exit: the log says who asked for it (lifecycle-exit-retries)",
	_LCXR_Requesters)

; The five digits are: owner available, exit pending, reload pending, writer
; active, publication pending.
_LCXR_Quits() {
	AssertLifecycleReport("Quits", [
		"free: 10000 owned=0",
		"busy: 10010 owned=0",
		"output: 10001 owned=0",
		"save: 10001 owned=0",
		"reload: 10100 owned=0",
		"retry: 11000 owned=1",
		"abandoning: 11100 owned=1 0",
		"1«TimerArmOneShotMs(poll,250)» 0E *broken*",
		"by *user's Quit* 0 «ExitApp(0) | NotifyQuitRefused»",
		"1 «TimerArmOneShotMs(250)» W *configuration writer*"
	])
}
Test("exit: the tray's Quit reads its facts from their owners (lifecycle-exit-retries)",
	_LCXR_Quits)
