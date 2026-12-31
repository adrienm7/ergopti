; packages/services/ai/tests/windows/unit/servers/managed/test_managed_quiet_answers.ahk

; ==============================================================================
; MODULE: Managed Ollama Quiet Answers
; DESCRIPTION:
; What the managed runtime says when there is nothing to say: a download whose
; output ended shows no percentage, a cancellation without a menu pull reports
; none, a refusal that crosses a failure being told settles nothing, and the
; choices of the menu are captured as they are when the flow is built.
; ==============================================================================

#Requires AutoHotkey v2.0

_MQA_NoOutput() {
	for Text in [0, Map(), ["45%"]]
		AssertEqual("", LLM_OllamaPullPercent(Text), Type(Text) . " holds no percentage")
	AssertEqual(45, LLM_OllamaPullPercent("pulling 6a07:  45% done"))
}
Test("managed quiet answers: an output that ended shows no percentage", _MQA_NoOutput)

_MQA_CancelWithoutPull() {
	Rig := _NBF_Rig()
	try {
		Rig.Flow.Cancel()
		for Line in Rig.Lines
			AssertFalse(InStr(Line, "Managed menu model download settled"), "no menu download was running: " . Line)
		AssertTrue(Rig.Flow.Cancelled)
	} finally Rig.Close()
}
Test("managed quiet answers: a cancellation without a menu download reports none", _MQA_CancelWithoutPull)

_MQA_DeclinedWhileTold() {
	global _LLM_Deps_State
	Rig := _NBF_Rig(), Answers := []
	try {
		LoggerSetTestSink((Line) => InStr(Line, "Managed bootstrap failed") ? Answers.Push(Rig.Flow._Declined()) : 0)
		Rig.Flow._Fail("fixture")
		AssertEqual(1, Answers.Length, "the refusal came while the failure was told")
		AssertEqual(false, Answers[1], "it settles nothing")
		AssertEqual("failed", _LLM_Deps_State, "and the failure stays told")
	} finally Rig.Close()
}
Test("managed quiet answers: a refusal that crosses a failure settles nothing", _MQA_DeclinedWhileTold)

_MQA_MenuOn(Path, Lines) {
	global _LLM_Menu
	_LLM_Menu := Map("backend", "ollama", "model", "qwen3:0.6b", "enabled", true, "api_entry_id", "entry")
	Flow := OllamaManagedBootstrap("", 7401, 0, 0)
	try _NFP_AssertMap(_LLM_Menu, Flow.MenuIntent, "the menu as it is when the flow is built")
	finally Flow.Cancel()
}
_MQA_MenuOnCase() {
	_MFE_WithTimers((Timers) => _NBP_WithBoot(_MQA_MenuOn))
}
Test("managed quiet answers: a flow captures the choices of the menu", _MQA_MenuOnCase)
