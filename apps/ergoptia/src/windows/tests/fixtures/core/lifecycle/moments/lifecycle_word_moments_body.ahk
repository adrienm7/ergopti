; tests/fixtures/core/lifecycle/moments/lifecycle_word_moments_body.ahk

; ==============================================================================
; MODULE: Exact Words Of The Lifecycle
; DESCRIPTION:
; An exit reason is matched by its exact word, and a pause its first owner
; refuses still ends its transition. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\stand_ins\lifecycle_moments.ahk

Moment(Label, Work, Said := 0) => Story.One(Label, () => (Fresh(), Answer := Work(), Story.Trace := "", Answer), Said)

; What reads an unfinished pause holds its menu builds until it ends.
LLM_NavEventOwner_QuiesceForLifecycle(Suspended) => Story.Ask("quiesce", 1)
Refusing() => Ergopti_OnSuspendEnter() . " finished=" . _LifecycleLatestTransition.finished
Moment("a pause its first owner refuses", Refusing, Map("quiesce1", 0))

; "Reload" is AutoHotkey's word: any other spelling is an ordinary exit, which supersedes.
Lowered() {
	global SuccessorAlive
	Pending()
	SuccessorAlive := false
	Answer := Ergopti_OnShutdown("reload", 0)
	return Answer . " pending=" . (_ReloadTerminalHandoff is Map)
}
Moment("a reload reason in another case", Lowered)

; Only the exact "Exit" of ExitApp is resumed once the successor has stopped.
Unresumed() {
	global SuccessorAlive
	Pending()
	Answer := Ergopti_OnShutdown("exit", 0)
	Story.Trace := "", SuccessorAlive := false
	Due(500)
	Due(1)
	return Answer . " exits=" . Told("ExitApp(0")
}
Moment("an exit reason in another case", Unresumed)
