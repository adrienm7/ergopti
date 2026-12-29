; tests/unit/shortcuts/engine/desktop/test_workflow_failed_start.ahk

; ==============================================================================
; MODULE: Workflow Starts That Raise
; DESCRIPTION:
; A start can raise: the approvals file the runner reads may be broken. The
; WorkflowOwner of shortcuts/engine/workflows/runner.ahk must keep nothing of
; that attempt. The harness is that of test_runner.ahk.
;
; ROOT CAUSE ENCODED:
; The listener, and for a nested run its parent and pending step, were stored
; before the runner started and stayed when it raised: a later run called the
; old listener, the waiting workflow never ended and a later chain was refused
; as a loop.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Failed starts ===================
; ============================================
; ============================================

global _TWFS_APPROVALS := "C:\cfg\workflow_approvals.json"

_TWFS_ListenerDropped() {
	global _TWFS_APPROVALS
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Typed("a") . "]"))
	Seen := []
	H.World.Files[_TWFS_APPROVALS] := "{broken"
	AssertThrows(() => H.Owner.Start("wf_1", _TWOR_Listener(Seen)), "a broken approvals file raises")
	H.World.Files.Delete(_TWFS_APPROVALS)
	AssertEqual(true, H.Owner.Start("wf_1"))
	AssertEqual("a", _TWFR_TypedTexts(H.World))
	AssertEqual("", _TWOR_Seen(Seen), "the failed start's listener is told nothing later")
}
Test("workflow owner: a start that raises keeps no listener (workflow-failed-start)", _TWFS_ListenerDropped)

_TWFS_NestedDropped() {
	global _TWFS_APPROVALS
	H := _TWFR_Harness(_TWFR_Files('[{"kind":"wait","duration_ms":5},' . _TWFR_Runs("wf_2") . ","
		. _TWFR_Typed("never") . "]", "[" . _TWFR_Typed("b") . "]"))
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		H.Owner.Start("wf_1")
		H.World.Files[_TWFS_APPROVALS] := "{broken"
		try _TWFR_Fire(H.World, 5)
		H.World.Files.Delete(_TWFS_APPROVALS)
		AssertFalse(H.Owner.IsRunning(), "the waiting workflow ends")
		AssertEqual(1, H.World.Notices.Length)
		AssertContains(H.World.Notices[1], "<workflows.reason.step_failed>")
		Logged := ""
		for Line in Lines
			Logged .= Line . "`n"
		AssertContains(Logged, "Workflow wf_2 could not start from workflow wf_1: "
			. "The workflow approvals file is not a valid approvals file.")
		; The file changes: the second workflow now runs the first one.
		Changed := _TWFR_Files("[" . _TWFR_Typed("a") . "]", "[" . _TWFR_Runs("wf_1") . "]")
		H.World.Files["C:\cfg\workflows.json"] := Changed["C:\cfg\workflows.json"]
		AssertEqual(true, H.Owner.Start("wf_2"))
		AssertEqual("a", _TWFR_TypedTexts(H.World), "no record of the failed run makes this a loop")
		AssertEqual(1, H.World.Notices.Length)
	} finally LoggerClearTestSink()
}
Test("workflow owner: a nested start that raises fails the step and leaves no parent (workflow-failed-start)",
	_TWFS_NestedDropped)

; A port that raises while the first step is performed: the run has begun.
_TWFS_RaisingTyping() {
	return Map("type_text", (Args*) => _TWFS_Raise())
}

_TWFS_Raise() {
	throw Error("the typing port broke")
}

_TWFS_BegunRunKeepsItsListener() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Typed("a") . "]"), _TWFS_RaisingTyping())
	Seen := []
	AssertThrows(() => H.Owner.Start("wf_1", _TWOR_Listener(Seen)), "the step's port raises through the start")
	AssertTrue(H.Owner.IsRunning("wf_1"), "the run began before its port raised")
	H.Owner.Abort("wf_1")
	AssertContains(_TWOR_Seen(Seen), "end aborted", "the listener of a run that began hears its end")
}
Test("workflow owner: a start that raises once the run began keeps its listener (workflow-failed-start)",
	_TWFS_BegunRunKeepsItsListener)

_TWFS_BegunChildKeepsItsParent() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Runs("wf_2") . "," . _TWFR_Typed("never") . "]",
		"[" . _TWFR_Typed("b") . "]"), _TWFS_RaisingTyping())
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		AssertThrows(() => H.Owner.Start("wf_1"), "the child's port raises through the parent's step")
	finally
		LoggerClearTestSink()
	Logged := ""
	for Line in Lines
		Logged .= Line . "`n"
	AssertFalse(InStr(Logged, "could not start from workflow"), "a child that began is no failed start")
	AssertTrue(H.Owner.IsRunning("wf_2"), "the child runs on")
	AssertEqual(0, H.World.Notices.Length, "the parent's step is not failed under the running child")
}
Test("workflow owner: a nested start that raises once the child began keeps its records (workflow-failed-start)",
	_TWFS_BegunChildKeepsItsParent)
