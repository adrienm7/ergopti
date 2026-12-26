; tests/unit/metrics/engine/system/test_system_answers.ahk

; ==============================================================================
; MODULE: System Watcher Answer Tests
; DESCRIPTION:
; What the watchers of the session, of the system and of the exit answer, exactly,
; and the first state of the modules no other test starts from. Each child body
; runs in a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/../metrics/engine/capture/sensors.ahk

Test("System answers: a session's keys, clicks, looks and locks (system-answers-session)",
	ChildCases_Run.Bind("system\session_answers_body.ahk", 18))
Test("System answers: the rows an exit writes for an accepted session (system-answers-closing)",
	ChildCases_Run.Bind("system\close_receipts_body.ahk", 7))
Test("System answers: locks, sleeps, keep-awake times and exits (system-answers-system)",
	ChildCases_Run.Bind("system\system_answers_body.ahk", 15))
Test("System answers: Windows is asked for locks once and told when to stop (system-answers-notice)",
	ChildCases_Run.Bind("system\session_notice_body.ahk", 3))

; A module says 1 when it starts, 0 when it runs already, 1 when all is stopped.
_SYA_Probes() {
	for Group in [[KL_Net_Start, KL_Net_Stop], [KL_AV_Start, KL_AV_Stop], [KL_Sensors_Start, KL_Sensors_Stop]] {
		Timer := (Callback, Period) => 0
		Text := Group[1](Timer) . " " . Group[1](Timer)
		AssertEqual("1 0 1", Text . " " . Group[2](Timer), "module " . A_Index)
	}
}
Test("System answers: the probes say whether they started (system-answers-probes)", _SYA_Probes)
