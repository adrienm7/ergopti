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





; ===============================
; ===============================
; ======= 3/ Told By Name =======
; ===============================
; ===============================

; Each step of a swap, as its port entry, its call and the name its failure takes.
_LNTE_Steps() {
	Swap() => Map("native", true, "ticket", 3, "old_token", 0, "new_token", 0)
	return [["commit_profile_swap", () => LLM_NavEventOwner_CommitProfileSwap(Swap()), "Profile hotkey owner commit"],
		["abort_profile_swap", () => LLM_NavEventOwner_AbortProfileSwap(Swap()), "Profile hotkey owner abort"],
		["commit_swap", () => LLM_NavEventOwner_CommitSurfaceSwap(Swap()), "Navigation owner surface commit"],
		["abort_swap", () => LLM_NavEventOwner_AbortSurfaceSwap(Swap()), "Navigation owner surface abort"],
		["begin_swap", () => LLM_NavEventOwner_BeginSurfaceSwap(0, 0), "Navigation owner surface preparation"]]
}

_LNTE_StepFails(Step, Answer, Told, State) {
	_LNAF_Answer(State, Step[1], Answer)
	AssertEqual(false, Step[2].Call(), Step[1] . " is not proved")
	_LNAF_AssertReported(Step[3] . Told, Step[1] . " names itself")
	AssertTrue(_LLM_NavEventOwnerStarted == false, "an ambiguous owner is not trusted")
}
_LNTE_RegisterStep(Step) {
	Test("LLM nav event owner edges: a failing " . Step[1] . " is told by name",
		(*) => _LNAF_WithOwner(_LNTE_StepFails.Bind(Step, Error("step failed"), " raised an error: step failed")))
	Test("LLM nav event owner edges: a refused " . Step[1] . " is told by name",
		(*) => _LNAF_WithOwner(_LNTE_StepFails.Bind(Step, 0, " was not acknowledged")))
}
for Step in _LNTE_Steps()
	_LNTE_RegisterStep(Step)

; A profile key whose selection keeps failing is given up, and says so.
_LNTE_ProfileGivenUp(State) {
	global _LLM_NavEventOwnerProfileOwners
	_LLM_NavEventOwnerProfileOwners[5] := {Order: ["p"], Active: true, Retired: false}
	Receipt := Map("action", 3, "seq", 9, "owner_token", 5, "owner_epoch", 5, "target_idx", 1)
	_LNAF_Answer(State, "complete", 1)
	loop 2
		AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, _LNTE_Throw))
	_LNAF_AssertReported("Profile hotkey selection raised an error: step failed", "a first failure is told")
	AssertEqual(true, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, _LNTE_Throw), "the third one frees the key")
	_LNAF_AssertReported("Profile hotkey selection raised an error: step failed. Retiring the receipt after 3 attempts; "
		. "the profile is unchanged and the key is released", "and tells it")
	AssertEqual(0, _LLM_NavEventOwnerProfileFailures.Count, "its count is over")
}
Test("LLM nav event owner edges: a profile key that cannot be served is released",
	(*) => _LNAF_WithOwner(_LNTE_ProfileGivenUp))

_LNTE_PublishedDefaults() {
	Asked := []
	_LNQF_WhileReplaced(_LLM_Menu_PublishCurrentNativeProfileOwner, (Fn, Resuming) => (Asked.Push(Resuming), 1), () => (
		AssertEqual(true, _LLM_NavEventOwnerPublishCurrentProfileSurface()),
		AssertEqual(true, _LLM_NavEventOwnerPublishCurrentProfileSurface(true))))
	AssertEqual(2, Asked.Length)
	AssertEqual(false, Asked[1], "a publication is no resume unless it says so")
	AssertEqual(true, Asked[2])
}
Test("LLM nav event owner edges: a profile publication says whether it resumes", _LNTE_PublishedDefaults)
