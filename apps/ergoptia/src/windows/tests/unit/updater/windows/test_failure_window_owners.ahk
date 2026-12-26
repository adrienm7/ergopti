; tests/unit/updater/windows/test_failure_window_owners.ahk

; ==============================================================================
; MODULE: Failure Window Owner Tests
; DESCRIPTION:
; Whom the failure window still listens to: a page whose time is over and a
; request another one replaced have no say, and are not even asked. A window
; that has just been made shows nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_failure_window.ahk
#Include %A_LineFile%\..\test_failure_window_page.ahk
#Include %A_LineFile%\..\test_terminal_failure.ahk

; The failure window of a driver that has just started.
global UFO_WINDOW_AT_START := ManagedDownloadFailureWindow.Current

_UFO_AtStart() {
	AssertEqual(0, UFO_WINDOW_AT_START)
}
Test("failure window owners: a driver that has just started shows no failure", _UFO_AtStart)

_UFO_TooLate(State, Browser) {
	Timed := _UFP_Timed(State, Browser)
	Host := Timed.Host
	Admitted() => Host._PresentationAdmission(Host.Epoch, Host.WebView, State["owner"], Host.Failure.Epoch)
	AssertEqual(true, Admitted(), "the page may act while its time runs")
	_UFP_Later(State, 60000)
	AssertEqual(false, Admitted(), "and no more once it is over")
	_UFP_AssertNotice(State, Host, Browser, "too late")
}
Test("failure window owners: a page whose time is over may not act", (*) => _UTF_Scope(_UFO_TooLate))

_UFO_Replaced(State, Browser) {
	Asked := []
	Ask(Name) => {CurrentFn: () => (Asked.Push(Name), true)}
	Former := Ask("former"), Current := Ask("current")
	ManagedNetworkTerminalFailure.Owners["check"] := Current
	AssertEqual(false, ManagedNetworkTerminalFailure.Current("check", Former))
	AssertEqual(0, Asked.Length, "a request that was replaced is not asked whether it still runs")
	AssertEqual(true, ManagedNetworkTerminalFailure.Current("check", Current))
	AssertEqual("current", Asked[1])
}
Test("failure window owners: a replaced request is not asked", (*) => _UTF_Scope(_UFO_Replaced))
