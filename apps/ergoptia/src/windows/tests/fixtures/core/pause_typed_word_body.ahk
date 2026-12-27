; tests/fixtures/core/pause_typed_word_body.ahk

; ==============================================================================
; MODULE: Typed Word Across a Pause Child
; DESCRIPTION:
; Runs the real suspend and resume reactors with a word half typed. The text on
; screen can change while the driver is paused, so a word kept across the pause
; would later fire a trigger and erase characters of another text.
; ==============================================================================

#Requires AutoHotkey v2.0

global HSE_Buffer := "", HSE_PrivateAncestry := "", HSE_FinalNoOpPending := false
global HSE_StartIsWordBoundary := true, HSE_StartIsLineStart := true, HSE_Suppressed := 0
global HSE_LongerRecord := "", HSE_LongerWin := "", HSE_LongerWaiting := ""
global _PrefixBuffer := ""

Assert(Value, Message := "") => _LCPC_Require(Value, Message)
TypedWord_Leave(Caret) => _LCPC_Pass("typed-word-" . Caret)

; The preview's reset needs the tooltip and the statistics: its state only.
_ResetPrefixBuffer() {
	global _PrefixBuffer
	_PrefixBuffer := ""
	return _LCPC_Pass("prefix-buffer")
}

; Names the owners that refused a transition.
_PTW_Debts(Phase) {
	Owners := ""
	for Debt in LifecycleTransitionDebtSnapshot(Phase)
		Owners .= Debt.owner . " (" . Debt.message . ") "
	return RTrim(Owners)
}

_PTW_Main() {
	global _LCPC_World, HSE_Buffer, HSE_PrivateAncestry, HSE_StartIsWordBoundary, HSE_StartIsLineStart
	global _PrefixBuffer
	_LCPC_World := { Ports: Map() }
	TimingsLoadShared(A_Args[1])
	KeystatsWalkerLoadTimings()
	LoggerSetTestSink((*) => 0)
	HSE_Buffer := "a", HSE_PrivateAncestry := "a", _PrefixBuffer := "a"
	try {
		Suspend(true)
		_LCPC_Require(Ergopti_OnSuspendEnter() == 1, "The pause must settle: " . _PTW_Debts("suspend"))
		_LCPC_Require(HSE_Buffer == "" && HSE_PrivateAncestry == "",
			"The pause must forget the word being typed.")
		_LCPC_Require(!HSE_StartIsWordBoundary && !HSE_StartIsLineStart,
			"What sits left of the caret after a pause is unknown.")
		Suspend(false)
		_LCPC_Require(Ergopti_OnSuspendResume() == 1, "The resume must settle: " . _PTW_Debts("resume"))
		_LCPC_Require(_PrefixBuffer == "", "The preview must forget the word with the engine.")
	} finally {
		Suspend(false)
		ProgramActions_Stop(false)
		LoggerClearTestSink()
	}
}
try {
	_PTW_Main()
	FileAppend("PASS pause-typed-word`n", "*")
	ExitApp(0)
} catch Any as _PTW_Failure {
	FileAppend("FAIL pause-typed-word " . _PTW_Failure.Message . " [" . _PTW_Failure.File . ":" . _PTW_Failure.Line . "]`n", "*")
	ExitApp(1)
}
