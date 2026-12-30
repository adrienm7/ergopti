; tests/unit/shortcuts/engine/workflows/test_runner_fired_deadline.ahk

; ==============================================================================
; MODULE: Workflow Deadline That Fired
; DESCRIPTION:
; The runner gives each step a deadline timer and stops the one of a step that
; answered. A timer that fired is over: the runner must not stop it again, since
; its owner may have handed the same timer to somebody else.
; ==============================================================================

#Requires AutoHotkey v2.0



; ============================================
; ============================================
; ======= 1/ A deadline is used once ========
; ============================================
; ============================================

; Keeps the timer the runner asks for; the answer counts the times it is stopped.
_WRFD_After(Timers, Ms, Fn) {
	Timer := { Fn: Fn, Stops: 0 }
	Timers.Push(Timer)
	return () => Timer.Stops += 1
}

_WRFD_Runner(Timers, Dones, Ends) {
	return WorkflowRunner(Map("catalogue", WorkflowCatalogue(),
		"timeouts", Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30,
			"wait_for_poll_ms", 5),
		"after", _WRFD_After.Bind(Timers),
		"perform", (Effect, Done, Workflow) => Dones.Push(Done),
		"cancel", (Effect) => 0,
		"approval", (Id) => "",
		"on_step", (Workflow, Effect) => 0,
		"on_end", (Workflow, Outcome) => Ends.Push(Outcome)))
}

_WRFD_Workflow() {
	return Map("id", "w", "origin", "local", "steps", [Map("kind", "clipboard_set", "text", "a")])
}

_WRFD_Fired() {
	Timers := [], Dones := [], Ends := []
	_WRFD_Runner(Timers, Dones, Ends).Start(_WRFD_Workflow())
	Timers[1].Fn.Call()
	AssertEqual("timeout", Ends[1]["reason"], "the late step ends the run")
	AssertEqual(0, Timers[1].Stops, "a deadline that fired is not stopped again")
}
Test("workflow runner: a deadline that fired is not stopped again (workflow-fired-deadline)", _WRFD_Fired)

_WRFD_Answered() {
	Timers := [], Dones := [], Ends := []
	_WRFD_Runner(Timers, Dones, Ends).Start(_WRFD_Workflow())
	Dones[1].Call(Map("ok", true))
	AssertEqual("done", Ends[1]["op"], "the step in time ends the run")
	AssertEqual(1, Timers[1].Stops, "the deadline of a step that answered is stopped once")
}
Test("workflow runner: the deadline of a step in time is stopped once (workflow-fired-deadline)", _WRFD_Answered)
