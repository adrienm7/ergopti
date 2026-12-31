; tests/unit/shortcuts/engine/workflows/test_runner_raising.ahk

; ==============================================================================
; MODULE: Workflow Ports That Raise (Windows)
; DESCRIPTION:
; Drives shortcuts/engine/workflows/runner.ahk with ports that raise, as
; workflow_runner_edges_contract.lua and workflow_owner_edges_contract.lua drive
; the shared runner on macOS and Linux: the step fails at once with its notice, a
; step that waits for another workflow is answered, and nothing that cannot be
; stopped keeps a workflow running.
;
; ROOT CAUSE ENCODED:
; The runner let the error out and kept the run: a step then waited for its
; deadline, and one that runs another workflow, which has none, until Escape.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Ports ===========================
; ============================================
; ============================================

_TWFP_Raise(*) {
	throw Error("port down")
}

; A step port that raises while World.Down is true, and says yes otherwise.
_TWFP_StepPort(World, Args*) {
	if World.Down
		throw Error("port down")
	Args[Args.Length].Call(true)
}

; A timer port that raises while World.Down is true.
_TWFP_TimerPort(World, Ms, Fn) {
	if World.Down
		throw Error("port down")
	return () => 0
}

; Starts wf_1 and returns the lines it logged.
_TWFP_Run(H, Listener := 0) {
	return TestCaptureLog(() => AssertTrue(H.Owner.Start("wf_1", Listener), "the workflow starts"))
}

_TWFP_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}




; ============================================
; ============================================
; ======= 2/ A step ==========================
; ============================================
; ============================================

_TWFP_StepFailsAtOnce() {
	for Name in ["perform", "after", "on_step"] {
		World := { Down: true }
		Overrides := Map()
		if Name == "perform"
			Overrides["type_text"] := _TWFP_StepPort.Bind(World)
		if Name == "after"
			Overrides["after"] := _TWFP_TimerPort.Bind(World)
		Listener := Name == "on_step" ? Map("on_step", _TWFP_Raise) : 0
		H := _TWFR_Harness(_TWFR_File("[" . _TWFR_Typed("a") . "," . _TWFR_Typed("b") . "]"), Overrides)
		Lines := _TWFP_Run(H, Listener)
		AssertFalse(H.Owner.IsRunning(), Name . ": the workflow ended")
		AssertEqual(1, H.World.Notices.Length, Name . ": it is told once")
		AssertContains(H.World.Notices[1], "<workflows.notice.failed>Mine|1|<workflows.step.type_text>", Name)
		AssertContains(H.World.Notices[1], "<workflows.reason.step_failed>", Name)
		AssertEqual(1, _TWFP_Count(Lines, "[ERROR] [Workflows] Workflow wf_1 raised at step 1: port down."), Name)
		for Timer in H.World.Timers
			AssertFalse(Timer.Live, Name . ": its deadline is released")
		World.Down := false
		AssertTrue(H.Owner.Start("wf_1"), Name . ": it starts again")
		AssertFalse(H.Owner.IsRunning(), Name . ": and finishes")
		AssertEqual(1, H.World.Notices.Length, Name . ": without another notice")
	}
}
Test("workflows: a port that raises fails its step and frees the workflow (workflow-raising)", _TWFP_StepFailsAtOnce)

_TWFP_AnyValueRaised(*) {
	throw "a text"
}

_TWFP_RaisedTextFailsTheStep() {
	H := _TWFR_Harness(_TWFR_File("[" . _TWFR_Typed("a") . "]"), Map("type_text", _TWFP_AnyValueRaised))
	Lines := _TWFP_Run(H)
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(1, _TWFP_Count(Lines, "[ERROR] [Workflows] Workflow wf_1 raised at step 1: a value of type String."))
}
Test("workflows: a port that raises a value that is no error fails its step (workflow-raising)", _TWFP_RaisedTextFailsTheStep)

_TWFP_LateErrorIsNoFailure() {
	Texts := []
	Raising(Text, Done) {
		Texts.Push(Text)
		Done.Call(true)
		if Text == "a"
			throw Error("port down")
	}
	H := _TWFR_Harness(_TWFR_File("[" . _TWFR_Typed("a") . "," . _TWFR_Typed("b") . "]"), Map("type_text", Raising))
	_TWFP_Run(H)
	AssertEqual(2, Texts.Length, "the next step runs")
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(0, H.World.Notices.Length, "a step that answered did not fail")
}
Test("workflows: a port that raises after its answer does not fail the next step (workflow-raising)", _TWFP_LateErrorIsNoFailure)

_TWFP_StoppedByItsListener() {
	H := _TWFR_Harness(_TWFR_File("[" . _TWFR_Typed("never") . "]"))
	_TWFP_Run(H, Map("on_step", (*) => H.Owner.Abort("wf_1")))
	AssertEqual("", _TWFR_Names(H.World), "the step of a stopped run is not performed")
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(1, H.World.Notices.Length)
	AssertContains(H.World.Notices[1], "<workflows.notice.aborted>")
}
Test("workflows: a run stopped as its step is announced does not perform it (workflow-raising)", _TWFP_StoppedByItsListener)




; ============================================
; ============================================
; ======= 3/ An effect to stop ===============
; ============================================
; ============================================

; A harness whose shell step stays pending and is stopped by Cancel.
_TWFP_Pending(Cancel) {
	return _TWFR_Harness(_TWFR_File('[{"kind":"shell","command":"ver"}]'), Map("shell", (Args*) => Cancel))
}

; Ends the pending step of wf_1 by an abort or by its deadline.
_TWFP_Stop(H, Stop) {
	if Stop == "abort"
		AssertTrue(H.Owner.Abort("wf_1"), "the abort answers that it stopped a run")
	else
		_TWFR_Fire(H.World, 30)
}

_TWFP_CancelThatRaises() {
	for Stop in ["deadline", "abort"] {
		H := _TWFP_Pending(_TWFP_Raise)
		_TWFP_Run(H)
		AssertTrue(H.Owner.IsRunning("wf_1"), Stop)
		Lines := TestCaptureLog(_TWFP_Stop.Bind(H, Stop))
		AssertFalse(H.Owner.IsRunning(), Stop . ": the workflow ended")
		AssertEqual(1, H.World.Notices.Length, Stop)
		AssertContains(H.World.Notices[1], Stop == "abort" ? "<workflows.notice.aborted>" : "<workflows.reason.timeout>")
		AssertEqual(1, _TWFP_Count(Lines,
			"[ERROR] [Workflows] The pending effect of workflow wf_1 could not be stopped: port down."), Stop)
	}
}
Test("workflows: a cancel that raises stops neither a deadline nor an abort (workflow-raising)", _TWFP_CancelThatRaises)

_TWFP_StoppedAsAsked() {
	Stops := []
	H := _TWFP_Pending(() => Stops.Push(1))
	_TWFP_Run(H)
	Lines := TestCaptureLog(() => H.Owner.Abort("wf_1"))
	AssertEqual(1, Stops.Length, "the pending effect is stopped once")
	AssertEqual(0, _TWFP_Count(Lines, "[ERROR]"), "an effect that stops as asked is no error")
}
Test("workflows: an effect that stops as asked is no error (workflow-raising)", _TWFP_StoppedAsAsked)

_TWFP_NestedStoppedAsAsked() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Runs("wf_2") . "]", '[{"kind":"wait","duration_ms":5}]'))
	_TWFP_Run(H)
	Lines := TestCaptureLog(() => H.Owner.Abort("wf_1"))
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(0, _TWFP_Count(Lines, "[ERROR]"), "a nested workflow that stops with its parent is no error")
}
Test("workflows: a nested workflow stopped by its parent is no error (workflow-raising)", _TWFP_NestedStoppedAsAsked)

_TWFP_AnswerWhileStopping() {
	World := { Done: 0 }
	Shell(Command, Env, Deadline, Done) {
		World.Done := Done
		return () => World.Done.Call(true, "late")
	}
	H := _TWFR_Harness(_TWFR_File('[{"kind":"shell","command":"ver"},' . _TWFR_Typed("never") . "]"), Map("shell", Shell))
	_TWFP_Run(H)
	_TWFR_Fire(H.World, 30)
	AssertEqual("", _TWFR_TypedTexts(H.World), "a step past its deadline does not resume the run")
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(1, H.World.Notices.Length)
	AssertContains(H.World.Notices[1], "<workflows.reason.timeout>")
}
Test("workflows: an effect that answers while its deadline stops it is late (workflow-raising)", _TWFP_AnswerWhileStopping)




; ============================================
; ============================================
; ======= 4/ A nested workflow ===============
; ============================================
; ============================================

_TWFP_NestedStartRaises() {
	Approvals := "C:\cfg\workflow_approvals.json"
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Runs("wf_2") . "," . _TWFR_Typed("never") . "]", "[" . _TWFR_Typed("b") . "]"))
	World := H.World
	; Another program damages the approvals while the first workflow runs.
	Lines := _TWFP_Run(H, Map("on_step", (*) => World.Files[Approvals] := "{"))
	AssertFalse(H.Owner.IsRunning(), "the workflow that waited is over")
	AssertEqual("", _TWFR_TypedTexts(World))
	AssertEqual(1, World.Notices.Length)
	AssertContains(World.Notices[1], "<workflows.notice.failed>W1|1|<workflows.step.run_action>")
	AssertContains(World.Notices[1], "<workflows.reason.step_failed>")
	AssertEqual(1, _TWFP_Count(Lines, "[ERROR] [Workflows] Workflow wf_2 could not start from workflow wf_1: "
		. "The workflow approvals file is not a valid approvals file."))
	World.Files.Delete(Approvals)
	; Nothing remembers wf_2 as the child of wf_1: it runs alone, and may run wf_1.
	World.Files := _TWFR_Files("[" . _TWFR_Typed("a") . "]", "[" . _TWFR_Typed("b") . "," . _TWFR_Runs("wf_1") . "]")
	AssertTrue(H.Owner.Start("wf_2"))
	AssertEqual("b,a", _TWFR_TypedTexts(World))
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(1, World.Notices.Length, "without another notice")
}
Test("workflows: a nested workflow whose start raises fails the step that waits for it (workflow-raising)", _TWFP_NestedStartRaises)

_TWFP_NestedStepRaises() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Runs("wf_2") . "]", "[" . _TWFR_Typed("b") . "]"), Map("type_text", _TWFP_Raise))
	_TWFP_Run(H)
	AssertFalse(H.Owner.IsRunning(), "neither one runs on")
	AssertEqual(2, H.World.Notices.Length, "each one tells its step")
	AssertContains(H.World.Notices[1], "<workflows.notice.failed>W2|1|<workflows.step.type_text>")
	AssertContains(H.World.Notices[2], "<workflows.notice.failed>W1|1|<workflows.step.run_action>")
}
Test("workflows: a nested workflow whose step raises ends the one that waits for it (workflow-raising)", _TWFP_NestedStepRaises)

_TWFP_NoticeRaises() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Runs("wf_2") . "]", '[{"kind":"wait","duration_ms":5},' . _TWFR_Typed("b") . "]"),
		Map("type_text", _TWFP_Raise))
	Ends := []
	AssertTrue(H.Owner.Start("wf_1", Map("on_end", (Outcome) => Ends.Push(Outcome))))
	H.World.Notices := { Push: _TWFP_Raise }
	Lines := TestCaptureLog(() => _TWFR_Fire(H.World, 5))
	AssertFalse(H.Owner.IsRunning(), "neither one runs on")
	AssertEqual(1, Ends.Length)
	AssertEqual("step_failed", Ends[1]["reason"])
	for Id in ["wf_2", "wf_1"]
		AssertEqual(1, _TWFP_Count(Lines, "[ERROR] [Workflows] The end of workflow " . Id . " could not be told: port down."), Id)
}
Test("workflows: a notice that cannot be shown keeps no workflow waiting (workflow-raising)", _TWFP_NoticeRaises)
