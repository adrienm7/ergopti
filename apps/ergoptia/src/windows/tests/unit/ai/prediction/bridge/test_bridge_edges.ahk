; tests/unit/ai/prediction/bridge/test_bridge_edges.ahk

; ==============================================================================
; MODULE: LLM Bridge Edges
; DESCRIPTION:
; The bridge's answers when an argument is left out, a context is empty or a
; watch was never armed, and the line each dismissal leaves in the log. The
; fixture is that of test_bridge_initial_state.ahk.
;
; ROOT CAUSE ENCODED:
; « It vanished while I sat still » can only be answered from the log: a
; dismissal that names no cause leaves a support request without an answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ What the log tells =======
; =====================================
; =====================================

_LBE_AssertLine(State, Expected) {
	AssertEqual(1, _LBF_Count(State, "LoggerDebug"), "one line: " . Expected)
	AssertEqual(Expected, _LBF_Line(State, "LoggerDebug"))
}

_LBE_DismissalLines() {
	_LBF_Run(_Body)
	_Body(State) {
		global _Stub_LlmTooltipVisible
		for Row in [
			[() => LLM_Bridge_OnUserActivity(), "DISMISS: user activity (?) — cancelling in-progress generation + tooltip."],
			[() => LLM_Bridge_OnUserActivity("key vk=0x41"), "DISMISS: user activity (key vk=0x41) — cancelling in-progress generation + tooltip."],
			[() => LLM_Bridge_OnPointerActivity(), "DISMISS: user activity (pointer ?) — cancelling in-progress generation + tooltip."],
			[() => LLM_Bridge_ResetPredictions(), "ResetPredictions: cancelling generation + hiding any tooltip."],
		] {
			_Stub_LlmTooltipVisible := true, State.Calls := []
			Row[1].Call()
			_LBE_AssertLine(State, Row[2])
		}
		_Stub_LlmTooltipVisible := false, State.Calls := []
		LLM_Bridge_OnUserActivity(), LLM_Bridge_ResetPredictions()
		AssertEqual(0, _LBF_Count(State, "LoggerDebug"), "nothing shown, nothing dismissed")
	}
}
Test("LLM bridge edge: each dismissal names its cause in the log", _LBE_DismissalLines)

_LBE_TypingLine() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		global _Stub_LlmTooltipVisible := true
		Notify()
		_LBE_AssertLine(State, "DISMISS: typing while a prediction was shown.")
	}
}
Test("LLM bridge edge: a prediction dismissed by typing is logged", _LBE_TypingLine)

_LBE_ChainLine() {
	_LBN_Chain(_Body)
	_Body(State) {
		AssertEqual(1, LLM_Bridge_ScheduleAfterHotstring([{DurationSec: 1}]))
		_LBE_AssertLine(State, "Hotstring chain scheduled in 1.050s.")
	}
}
Test("LLM bridge edge: a chained prediction logs its delay", _LBE_ChainLine)

_LBE_PointerLines() {
	_LBF_Run(_Body)
	_Body(State) {
		AssertEqual(1, _LLM_PointerWatch_Stop(Map()), "a watch never armed needs no port to stop")
		AssertEqual(0, _LBF_Count(State, "LoggerDebug"), "and tells nothing")
		_LLM_PointerWatch_Start(_LPWO_Port([]))
		_LBE_AssertLine(State, "Pointer-dismiss watcher armed.")
		State.Calls := []
		_LLM_PointerWatch_Stop(_LPWO_Port([]))
		_LBE_AssertLine(State, "Pointer-dismiss watcher stopped.")
	}
}
Test("LLM bridge edge: the pointer watch logs what it takes and gives back", _LBE_PointerLines)





; ===================================
; ===================================
; ======= 2/ What is left out =======
; ===================================
; ===================================

_LBE_TabWithoutProvenance() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		AssertEqual(0, LLM_Tooltip_TryAcceptTab(, [], _LARG_Input(), State.Insert), "a Tab that names no key accepts nothing")
		AssertEqual(0, State.Inserted.Length)
		_LBF_Stub(State, "_LLM_Bridge_CaptureAdmissionSeed")
		AssertEqual(1, LLM_Tooltip_TryAcceptTab(true, [], _LARG_Input(), State.Insert))
		AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_CaptureAdmissionSeed"), "an insertion of its own needs no output admission")
	}
}
Test("LLM bridge edge: a Tab without provenance is refused", _LBE_TabWithoutProvenance)

_LBE_FocusWithoutHandle() {
	for Row in [[0, 102], [101, 0], [-1, 102], [101, -1]]
		AssertFalse(_LLM_Accept_FocusMatchesSource(_LARG_Input("current_hwnd", Row[1], "current_control", Row[2]),
			_LARG_Source(Row[1], Row[2])), "two unknown handles are no match: " . Row[1] . "/" . Row[2])
	for Row in [["101", 102], [101, "102"]]
		AssertFalse(_LLM_Accept_FocusMatchesSource(_LARG_Input("current_hwnd", Row[1], "current_control", Row[2]),
			_LARG_Source()), "a handle that is text is not trusted")
	AssertTrue(_LLM_Accept_FocusMatchesSource(_LARG_Input("current_hwnd", 1, "current_control", 1), _LARG_Source(1, 1)), "the smallest handles match")
}
Test("LLM bridge edge: an unknown focus never matches an unknown source", _LBE_FocusWithoutHandle)

_LBE_EmptyContext() {
	_LBP_Running(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer := ""
		AssertEqual(1, _LLM_Bridge_RunPrefixObserver(_LBP_Owner(State)), "a text erased to nothing is still observed")
		AssertEqual(1, _LBF_Count(State, "_LLM_Bridge_NotifyChar"))
		AssertEqual("", _LBF_Args(State, "_LLM_Bridge_NotifyChar")[2])
	}
}
Test("LLM bridge edge: erasing the last character is observed", _LBE_EmptyContext)

_LBE_NotifyWithoutField() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		_LBF_Stub(State, "_LLM_Bridge_ReadTypingPrivacy")
		State.Focus["control"] := 0
		AssertEqual(0, _LLM_Bridge_NotifyChar("b", "older"))
		AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_ReadTypingPrivacy"), "a field nobody knows is not read")
	}
}
Test("LLM bridge edge: typing in an unknown field reads nothing of it", _LBE_NotifyWithoutField)

_LBE_NotifyWithoutGuard() {
	_LBN_Notified(_Body)
	_Body(State, Notify) {
		_LLM_Bridge_NotifyChar("b", "ab", , _LBF_Source(), _LBF_Receipt())
		AssertTrue(_LBF_Args(State, "LLM_Engine_OnKeystroke")[3].Call(), "its field and privacy alone decide")
	}
}
Test("LLM bridge edge: typing without a guard of its own is told to the engine", _LBE_NotifyWithoutGuard)

_LBE_MirrorDeletion() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_AgentBuffer := "abc", _LLM_Bridge_AgentFeeding := true
		AssertEqual(1, LLM_Bridge_MirrorAgentEdit(2))
		AssertEqual("a", _LLM_Bridge_AgentBuffer, "a deletion alone types nothing")
	}
}
Test("LLM bridge edge: a deletion mirrored alone inserts nothing", _LBE_MirrorDeletion)
