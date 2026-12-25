; tests/unit/ai/nav_event_owner/test_transition_edges.ahk

; ==============================================================================
; MODULE: Navigation Owner Transition Edges (Windows)
; DESCRIPTION:
; What a start, a stop, a pause and a shutdown do when one of their own steps
; throws, and what a transition must leave to the one that crosses it.
;
; ROOT CAUSE ENCODED:
; A step that throws was taken for a proof: a keyboard hook believed gone kept
; swallowing the navigation keys.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Failing Steps =======
; ================================
; ================================

_LNTE_Throw(*) {
	throw Error("step failed")
}

; A rollback whose stop throws keeps the service that asks for it again.
_LNTE_RollbackStopThrows(State) {
	global _LLM_NavEventOwnerServiceArmed
	_LLM_NavEventOwnerSetServiceTimer(false)
	_AAG_WithFn(LLM_NavEventOwner_Stop, _LNTE_Throw,
		() => AssertEqual(false, _LLM_NavEventOwnerRollbackStart(7, "Start failed.")))
	AssertEqual(true, _LLM_NavEventOwnerServiceArmed, "the stop is still owed")
	AssertEqual("Start failed", _LNAF_OnlyReport("the first failure is the one told"))
}
Test("LLM nav event owner edges: a rollback that cannot stop is asked again",
	(*) => _LNAF_WithOwner(_LNTE_RollbackStopThrows))

; A suspension that throws proves nothing, so the hook is stopped.
_LNTE_SuspendThrows(State) {
	_AAG_WithFn(LLM_NavEventOwner_SetSuspended, _LNTE_Throw,
		() => AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(true), "a proved stop is a pause too"))
	AssertEqual(1, State.StopCalls, "the hook is stopped instead")
	_LNAF_AssertReported("Suspend transition raised an error: step failed", "the failure is told")
	_LNAF_AssertReported("Suspend transition could not be proved; stopping the hook", "and its consequence")
}
Test("LLM nav event owner edges: a suspension that throws stops the hook",
	(*) => _LNAF_WithOwner(_LNTE_SuspendThrows))





; ======================================
; ======================================
; ======= 2/ Crossed Transitions =======
; ======================================
; ======================================

; A resume that starts while the hook is being suspended keeps its own mark.
_LNTE_ResumeCrossesPause(State) {
	global _LLM_NavEventOwnerLifecycleResuming
	State.Port["suspend"] := (Value) => (_LLM_NavEventOwnerLifecycleResuming := true, 1)
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(true))
	AssertEqual(true, _LLM_NavEventOwnerLifecycleResuming, "a pause ends no resume but its own")
	_LLM_NavEventOwnerLifecycleResuming := false
}
Test("LLM nav event owner edges: a pause leaves the resume that crosses it",
	(*) => _LNAF_WithOwner(_LNTE_ResumeCrossesPause))

; A quarantined hook cannot be left behind by an exit, even during a pause.
_LNTE_QuarantinedPause(State) {
	for Name in ["quiesced", "quarantined"]
		_LNAF_Raise(Name)
	AssertEqual(false, LLM_NavEventOwner_PrepareShutdown(), "its hook is not proved gone")
	AssertEqual(0, State.CanStopCalls, "and is not asked")
}
Test("LLM nav event owner edges: a paused quarantine refuses an exit",
	(*) => _LNAF_WithOwner(_LNTE_QuarantinedPause))
