; tests/unit/shortcuts/engine/desktop/test_workflow_runner_cancel.ahk

; ==============================================================================
; MODULE: Workflow Runner Cancellation
; DESCRIPTION:
; Drives the WorkflowRunner of shortcuts/engine/workflows/runner.ahk over ports
; that keep every callback: each effect is answered once, a late answer or
; timer changes nothing, a deadline or an abort cancels the pending effect at
; once, and the end is logged and told once.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

_TWRC_World() {
	World := { Effects: [], Dones: [], Timers: [], Canceled: [], Ends: [], Lines: [], OnPerform: 0,
		OnStep: 0, OnCancel: 0,
		OnStop: 0, Runner: 0 }
	World.Runner := WorkflowRunner(Map("catalogue", WorkflowCatalogue(),
		"timeouts", Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30,
			"wait_for_poll_ms", 5),
		"after", _TWRC_After.Bind(World),
		"perform", _TWRC_Perform.Bind(World),
		"cancel", _TWRC_Cancel.Bind(World),
		"approval", (Id) => "",
		"on_step", (Workflow, Effect) => IsObject(World.OnStep) ? World.OnStep.Call(Effect) : 0,
		"on_end", (Workflow, Outcome) => World.Ends.Push(Outcome)))
	return World
}

_TWRC_After(World, Ms, Fn) {
	Timer := { Fn: Fn, Stops: 0 }
	World.Timers.Push(Timer)
	return () => (Timer.Stops += 1, IsObject(World.OnStop) ? World.OnStop.Call() : 0)
}

_TWRC_Perform(World, Effect, Done, Workflow) {
	World.Effects.Push(Effect)
	World.Dones.Push(Done)
	if IsObject(World.OnPerform)
		World.OnPerform.Call(Effect, Done)
}

_TWRC_Cancel(World, Effect) {
	World.Canceled.Push(Effect)
	if IsObject(World.OnCancel)
		World.OnCancel.Call(Effect)
}

_TWRC_Workflow(Steps, Id := "w") {
	return Map("id", Id, "origin", "local", "steps", Steps)
}

_TWRC_Set(Text) {
	return Map("kind", "clipboard_set", "text", Text)
}

; Runs Body with a captured log.
_TWRC_Logged(Body) {
	World := _TWRC_World()
	LoggerSetTestSink((Line) => World.Lines.Push(Line))
	try Body.Call(World)
	finally LoggerClearTestSink()
}

_TWRC_Count(World, Needle) {
	Count := 0
	for Line in World.Lines
		if InStr(Line, Needle, true)
			Count++
	return Count
}

_TWRC_Test(Name, Body) {
	Test("workflow runner: " . Name . " (workflow-runner-cancel)", _TWRC_Logged.Bind(Body))
}

_TWRC_Build(Ports) {
	return WorkflowRunner(Ports)
}

_TWRC_Construction() {
	Full := Map("catalogue", Map(), "timeouts", Map())
	for Name in ["after", "perform", "cancel", "approval", "on_step", "on_end"]
		Full[Name] := (*) => 0
	Partial := Full.Clone()
	Partial.Delete("on_end")
	_TWST_Raises(_TWRC_Build.Bind(Partial), "ValueError", "A workflow runner needs the port on_end.", "__New")
	for Name in ["catalogue", "timeouts"] {
		Partial := Full.Clone()
		Partial.Delete(Name)
		_TWST_Raises(_TWRC_Build.Bind(Partial), "ValueError",
			"A workflow runner needs the step catalogue and the registry deadlines.", "__New")
	}
}
Test("workflow runner: a runner without a port or its rules is refused (workflow-runner-cancel)", _TWRC_Construction)




; ============================================
; ============================================
; ======= 2/ Answers and deadlines ===========
; ============================================
; ============================================

_TWRC_AnsweredOnce(World) {
	Flow := _TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b"), _TWRC_Set("c")])
	AssertEqual(true, World.Runner.Start(Flow))
	AssertEqual(1, _TWRC_Count(World, "[Workflows] Running workflow w"))
	AssertTrue(World.Runner.IsRunning(), "some workflow runs")
	AssertTrue(World.Runner.IsRunning("w"))
	AssertFalse(World.Runner.IsRunning("other"))
	AssertEqual(false, World.Runner.Start(Flow), "a running workflow is not started again")
	AssertEqual(1, _TWRC_Count(World, "Workflow w is already running; the new start is ignored."))
	AssertEqual(1, World.Effects.Length)
	World.Dones[1].Call(Map("ok", true))
	AssertEqual(1, World.Timers[1].Stops, "an answered step stops its deadline, once")
	World.Dones[1].Call(Map("ok", true))
	AssertEqual(2, World.Effects.Length, "a second answer of a step advances nothing")
	World.Timers[1].Fn.Call()
	AssertEqual(0, World.Canceled.Length, "a late deadline cancels nothing")
	World.Dones[2].Call(Map("ok", true))
	World.Dones[3].Call(Map("ok", true))
	World.Dones[3].Call(Map("ok", false))
	World.Timers[3].Fn.Call()
	AssertEqual(1, World.Ends.Length, "the end is told once")
	AssertEqual("done", World.Ends[1]["op"])
	AssertEqual(1, _TWRC_Count(World, "Workflow w finished."))
	AssertFalse(World.Runner.IsRunning())
	for Timer in World.Timers
		AssertEqual(1, Timer.Stops)
}
_TWRC_Test("each effect is answered once and the end told once", _TWRC_AnsweredOnce)

_TWRC_Deadline(World) {
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	World.Timers[1].Fn.Call()
	AssertEqual(1, World.Canceled.Length, "the pending effect is canceled")
	AssertTrue(World.Canceled[1] == World.Effects[1])
	AssertEqual("timeout", World.Ends[1]["reason"])
	AssertEqual(1, _TWRC_Count(World, "[WARNING] [Workflows] Workflow w failed at step 1 (clipboard_set): timeout."))
	World.Dones[1].Call(Map("ok", true))
	World.Timers[1].Fn.Call()
	AssertEqual(1, World.Ends.Length)
	AssertEqual(1, World.Effects.Length)
}
_TWRC_Test("a deadline cancels the effect and fails the run", _TWRC_Deadline)

; A port may answer the effect from inside the cancel that stops it.
_TWRC_AnswerFromCancel(World) {
	World.OnCancel := (Effect) => World.Dones[1].Call(Map("ok", true))
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	World.Timers[1].Fn.Call()
	AssertEqual(1, World.Effects.Length, "no step follows one past its deadline")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("failed", World.Ends[1]["op"])
	AssertEqual("timeout", World.Ends[1]["reason"])
	AssertEqual("1", World.Ends[1]["path"])
	AssertFalse(World.Runner.IsRunning())
}
_TWRC_Test("an answer given while the deadline cancels is ignored", _TWRC_AnswerFromCancel)

_TWRC_UnreadableAnswer(World) {
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	World.Dones[1].Call("nonsense")
	AssertEqual("failed", World.Ends[1]["op"])
	AssertEqual("step_failed", World.Ends[1]["reason"])
	AssertEqual(1, World.Effects.Length)
}
_TWRC_Test("an answer that is no result fails the step", _TWRC_UnreadableAnswer)

_TWRC_PollInterval(World) {
	World.Runner.Start(_TWRC_Workflow([Map("kind", "wait_for", "target", Map("type", "text", "text", "x"),
		"timeout_ms", 100), _TWRC_Set("a")]))
	AssertEqual(5, World.Effects[1]["poll_ms"], "wait_for polls at the registry interval")
	World.Dones[1].Call(Map("ok", true))
	AssertFalse(World.Effects[2].Has("poll_ms"))
}
_TWRC_Test("only wait_for is given the poll interval", _TWRC_PollInterval)

; Held is how many perform calls are on the stack when each one starts.
_TWRC_AnswerAtOnce(Held, Effect, Done) {
	static Open := 0
	Open += 1
	Held.Push(Open)
	try Done.Call(Map("ok", true))
	finally Open -= 1
}

_TWRC_Synchronous(World) {
	Held := []
	World.OnPerform := _TWRC_AnswerAtOnce.Bind(Held)
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b"), _TWRC_Set("c"), _TWRC_Set("d")]))
	AssertEqual(4, Held.Length)
	for Count in Held
		AssertEqual(1, Count, "a port that answers at once does not nest the next step in itself")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("done", World.Ends[1]["op"])
}
_TWRC_Test("synchronous answers run as a trampoline", _TWRC_Synchronous)




; ============================================
; ============================================
; ======= 3/ Abort ===========================
; ============================================
; ============================================

_TWRC_Abort(World) {
	AssertEqual(false, World.Runner.Abort("w"), "nothing to stop")
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	AssertEqual(true, World.Runner.Abort("w"))
	AssertTrue(World.Canceled[1] == World.Effects[1], "the pending effect is canceled")
	AssertEqual("aborted", World.Ends[1]["op"])
	AssertEqual(1, _TWRC_Count(World, "Workflow w stopped at step 1."))
	World.Dones[1].Call(Map("ok", true))
	World.Timers[1].Fn.Call()
	AssertEqual(1, World.Ends.Length, "a canceled run reports nothing more")
	AssertEqual(1, World.Effects.Length)
}
_TWRC_Test("an abort cancels the pending effect and ends the run once", _TWRC_Abort)

_TWRC_AbortInside(World, Seen, Effect, Done) {
	World.Runner.Abort("w")
	Seen.Push(World.Runner.IsRunning("w"), World.Ends.Length)
}

_TWRC_AbortWhileDriving(World) {
	Seen := []
	World.OnPerform := _TWRC_AbortInside.Bind(World, Seen)
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	AssertEqual(false, Seen[1], "an abort from inside a step ends the run at once")
	AssertEqual(1, Seen[2])
	AssertEqual(1, World.Ends.Length)
	AssertEqual(1, World.Effects.Length)
}
_TWRC_Test("an abort from inside a step takes effect at once", _TWRC_AbortWhileDriving)

; Escape can land while the editor is told that a step starts.
_TWRC_AbortOnStep(World) {
	World.OnStep := (Effect) => World.Runner.Abort("w")
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	AssertEqual(0, World.Effects.Length, "the step of a canceled run is not performed")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("aborted", World.Ends[1]["op"])
	AssertEqual("aborted", World.Ends[1]["reason"])
	AssertFalse(World.Runner.IsRunning())
	AssertEqual(1, World.Timers[1].Stops)
}
_TWRC_Test("an abort as a step starts performs nothing", _TWRC_AbortOnStep)

_TWRC_DeadlineOnStep(World) {
	World.OnStep := (Effect) => World.Timers[World.Timers.Length].Fn.Call()
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	AssertEqual(0, World.Effects.Length, "an effect already past its deadline is not performed")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("timeout", World.Ends[1]["reason"])
}
_TWRC_Test("a deadline as a step starts performs nothing", _TWRC_DeadlineOnStep)

; A run whose first step raises holds no effect: its abort has none to cancel.
_TWRC_AbortWithoutEffect(World) {
	AssertThrows(() => World.Runner.Start(_TWRC_Workflow([Map("kind", "no_such_kind")])), "an unchecked step raises")
	AssertEqual(true, World.Runner.Abort("w"))
	AssertEqual(0, World.Canceled.Length, "no effect was pending")
	AssertFalse(World.Runner.IsRunning())
}
_TWRC_Test("an abort of a run without an effect cancels nothing", _TWRC_AbortWithoutEffect)

; An abort from inside the timer port, then the cancel port answering: the answer
; given a moment before must not count again.
_TWRC_AbortFromTimerStop(World) {
	World.OnStop := () => (World.OnStop := 0, World.Runner.Abort("w"))
	World.OnCancel := (Effect) => World.Dones[1].Call(Map("ok", true))
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a"), _TWRC_Set("b")]))
	World.Dones[1].Call(Map("ok", true))
	AssertEqual(1, World.Effects.Length, "no step follows an abort")
	AssertEqual(1, World.Ends.Length)
	AssertEqual("aborted", World.Ends[1]["op"])
	AssertFalse(World.Runner.IsRunning())
}
_TWRC_Test("an answer repeated while an abort cancels is ignored", _TWRC_AbortFromTimerStop)

_TWRC_AbortEverything(World) {
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a")], "one"))
	World.Runner.Start(_TWRC_Workflow([_TWRC_Set("a")], "two"))
	AssertEqual(2, World.Runner.AbortAll())
	AssertFalse(World.Runner.IsRunning())
	AssertEqual(0, World.Runner.AbortAll())
}
_TWRC_Test("abort all stops every run and counts them", _TWRC_AbortEverything)
