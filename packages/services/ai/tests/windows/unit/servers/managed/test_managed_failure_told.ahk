; packages/services/ai/tests/windows/unit/servers/managed/test_managed_failure_told.ahk

; ==============================================================================
; MODULE: Managed Ollama Failure Told
; DESCRIPTION:
; A managed start that failed says so, whatever runs while its failure is being
; logged: the poll, a server that exits, an answer that arrives late.
;
; ROOT CAUSE ENCODED:
; The failure was marked, then logged. The poll due in that moment found a failed
; flow and canceled it, and a canceled flow tells nobody: on a busy computer the
; reason was lost and the menu kept waiting. Two older tests went red that way,
; from time to time.
; ==============================================================================

#Requires AutoHotkey v2.0

; What can run between the mark and the news, one name per step of the flow.
_MFT_Steps(Rig) {
	Flow := Rig.Flow
	return Map(
		"the poll", (*) => Flow._Tick(),
		"a withdrawn consent", (*) => Flow._Declined(),
		"a late version", (*) => Flow._VersionReceived(Map("ok", false)),
		"a late model list", (*) => Flow._ModelsReceived(Map("ok", false)),
		"a late pull", (*) => Flow._PullResult(1),
		"a late completion", (*) => Flow._Complete())
}

_MFT_Told() {
	global _LLM_Deps_State
	Names := []
	Listing := _NBF_Rig()
	try {
		for Name in _MFT_Steps(Listing)
			Names.Push(Name)
	} finally Listing.Close()
	for Name in Names {
		Rig := _NBF_Rig()
		try {
			Step := _MFT_Steps(Rig)[Name], Ran := 0
			LoggerSetTestSink((Line) => InStr(Line, "Managed bootstrap failed") ? (Ran += 1, Step.Call()) : 0)
			Rig.Flow._Fail("fixture")
			AssertEqual(1, Ran, Name . " runs while the failure is logged")
			AssertEqual(1, Rig.Failures.Length, Name . ": the failure is told once")
			AssertEqual("failed", _LLM_Deps_State, Name . ": and stays the state of the install")
			AssertTrue(Rig.Flow.Cancelled, Name . ": the flow is canceled once it is told")
		} finally Rig.Close()
	}
}
Test("managed failure: what runs while it is logged never hides it (managed-failure-untold)", _MFT_Told)

; Only the telling is protected: the listener may keep a dialog open, and the
; runtime must not go on behind it.
_MFT_ListenerDoesNotHoldTheRuntime() {
	Rig := _NBF_Rig()
	try {
		Rig.Runtime.Owned := true, Stopped := -1
		Rig.Flow.OnFailed := (*) => (Rig.Flow._Tick(), Stopped := Rig.Runtime.Stops)
		Rig.Flow._Fail("fixture")
		AssertEqual(1, Stopped, "the poll stops the runtime while the listener is still busy")
	} finally Rig.Close()
}
Test("managed failure: a busy listener does not keep the runtime (managed-failure-untold)", _MFT_ListenerDoesNotHoldTheRuntime)

_MFT_WithoutModel(Rig) {
	Rig.Flow._Fail("fixture", "ollama.pull_error.disk_full")
	AssertEqual(1, Rig.Failures.Length)
	AssertEqual(StrReplace(t("ollama.pull_error.disk_full"), "%s", ""), Rig.Failures[1])
}
Test("managed failure: a failure that knows no model names none", _NBF_With.Bind(_MFT_WithoutModel))

; A failure that cannot be logged must not keep the flow either.
_MFT_LogRefused() {
	Rig := _NBF_Rig()
	try {
		Rig.Flow.UiShown := false
		_LTSO_With([[LoggerError, (Self, *) => _NFS_Throw("log refused")]], _Body)
		_Body() {
			AssertThrows(() => Rig.Flow._Fail("fixture"))
		}
		Rig.Flow._Tick()
		AssertTrue(Rig.Flow.Cancelled, "the next poll ends the flow")
	} finally Rig.Close()
}
Test("managed failure: a refused log leaves the flow to the poll (managed-failure-untold)", _MFT_LogRefused)
