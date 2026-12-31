; tests/unit/shortcuts/engine/desktop/test_workflow_cost_and_escape.ahk

; ==============================================================================
; MODULE: Workflow Empty Loops and Escape During a Timeout
; DESCRIPTION:
; Two behaviors of the workflow engine no single answer shows: a repeat with
; no step costs the same whatever its count, so a run never freezes the
; keyboard driver on it; and Escape landing while a deadline cancels its step
; ends the run with nothing more performed.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Empty loops =====================
; ============================================
; ============================================

global _TWCE_OUTER_ROUNDS := 50
global _TWCE_INNER_LOOPS := 90
; The catalogue's repeat_max: the largest count a checked workflow may hold.
global _TWCE_LARGE_COUNT := 1000
; Running empty loops round by round takes seconds; the slack covers a busy
; host and the 16 ms step of A_TickCount.
global _TWCE_SLACK_MS := 700
global _TWCE_SLACK_FACTOR := 4

; A repeat of empty repeats, each of the given count.
_TWCE_Workflow(Count) {
	global _TWCE_OUTER_ROUNDS, _TWCE_INNER_LOOPS
	Inner := []
	loop _TWCE_INNER_LOOPS
		Inner.Push(Map("kind", "repeat", "count", Count, "steps", []))
	return Map("id", "empty_loops", "name", "Loops", "origin", "local",
		"steps", [Map("kind", "repeat", "count", _TWCE_OUTER_ROUNDS, "steps", Inner)])
}

; @returns {Integer} The milliseconds one whole run takes.
_TWCE_RunMs(Workflow) {
	Run := WorkflowRun(Map("workflow", Workflow, "catalogue", WorkflowCatalogue(),
		"timeouts", Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30)))
	Started := A_TickCount
	Outcome := Run.Next()
	Elapsed := A_TickCount - Started
	AssertEqual("done", Outcome["op"])
	return Elapsed
}

_TWCE_EmptyLoops() {
	global _TWCE_LARGE_COUNT, _TWCE_SLACK_MS, _TWCE_SLACK_FACTOR
	Large := _TWCE_Workflow(_TWCE_LARGE_COUNT)
	AssertEqual(true, WorkflowValidate(Large, WorkflowCatalogue(), Map("wait_max_ms", 1000))["ok"],
		"the checker admits these loops")
	Once := _TWCE_RunMs(_TWCE_Workflow(1))
	Many := _TWCE_RunMs(Large)
	AssertTrue(Many <= Once * _TWCE_SLACK_FACTOR + _TWCE_SLACK_MS,
		"a thousand empty rounds took " . Many . " ms where one took " . Once . " ms")
}
Test("workflow: an empty repeat costs the same whatever its count (workflow-empty-loop)", _TWCE_EmptyLoops)




; ============================================
; ============================================
; ======= 2/ Escape during a timeout =========
; ============================================
; ============================================

; The first cancel is the deadline's, during which Escape lands; the abort
; cancels again, and the effect then answers as done.
_TWCE_Cancel(World, Effect) {
	World.Cancels += 1
	if World.Cancels == 1
		World.Runner.Abort("w")
	else if World.Cancels == 2
		World.Dones[1].Call(Map("ok", true))
}

_TWCE_After(World, Ms, Fn) {
	World.Deadlines.Push(Fn)
	return () => 0
}

_TWCE_EscapeDuringTimeout() {
	World := { Cancels: 0, Dones: [], Deadlines: [], Ends: [], Runner: 0 }
	World.Runner := WorkflowRunner(Map("catalogue", WorkflowCatalogue(),
		"timeouts", Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30),
		"after", _TWCE_After.Bind(World),
		"perform", (Effect, Done, Workflow) => World.Dones.Push(Done),
		"cancel", _TWCE_Cancel.Bind(World),
		"approval", (Id) => "",
		"on_step", (Workflow, Effect) => 0,
		"on_end", (Workflow, Outcome) => World.Ends.Push(Outcome)))
	World.Runner.Start(Map("id", "w", "origin", "local", "steps", [
		Map("kind", "clipboard_set", "text", "a"), Map("kind", "clipboard_set", "text", "b")]))
	World.Deadlines[1].Call()
	AssertEqual(1, World.Dones.Length, "no step is performed after Escape")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("aborted", World.Ends[1]["op"])
	AssertFalse(World.Runner.IsRunning())
}
Test("workflow: Escape while a timeout cancels its step performs nothing more (workflow-escape-timeout)",
	_TWCE_EscapeDuringTimeout)
