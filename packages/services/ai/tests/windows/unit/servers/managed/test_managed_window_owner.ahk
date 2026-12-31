; tests/unit/ai/servers/managed/test_managed_window_owner.ahk

; ==============================================================================
; MODULE: Managed Ollama Window Owner
; DESCRIPTION:
; The cancel button of the installation window ends the check that opened it, and
; a page that fails while it is told that its pull ended stops nothing. The rig
; and the recorded window are those of test_ollama_managed_window.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_NBWO_CancelButton(Rig, Native) {
	global _LLM_Deps_Epoch
	Rig.Flow._Ui("ollama.deps_step_installing")
	Native.Shown()
	Before := _LLM_Deps_Epoch
	Native.OnCancel.Call()
	AssertTrue(_LLM_Deps_Epoch > Before, "the button ends the check in progress")
	Native.Shown()
	Rig.Flow._Ui("ollama.deps_step_starting")
	AssertEqual("", Native.Shown(), "a canceled check shows no further step")
}
Test("managed window: its cancel button ends the check", _NBW_With.Bind(_NBWO_CancelButton))

_NBWO_PageFailsAtTheEnd(Rig, Native) {
	global LLM_PULL_PERCENT_LISTENER
	Told := []
	LLM_PULL_PERCENT_LISTENER := (Tag, Percent) => (Told.Push(Tag . "=" . Percent), _NFS_Throw("page gone"))
	AssertEqual(false, Rig.Flow._PollMenuPullPercent(Map("tag", "qwen3:0.6b"), Map(), 40), "the poll of an ended pull stops")
	AssertEqual(1, Told.Length)
	AssertEqual("qwen3:0.6b=", Told[1], "the page is told that the pull ended")
	AssertEqual(1, Rig.Logged("Pull percentage observer raised: page gone.", "WARNING"), "and its failure is logged once")
}
Test("managed window: a page that fails at the end of its pull is only logged", _NBW_With.Bind(_NBWO_PageFailsAtTheEnd))
