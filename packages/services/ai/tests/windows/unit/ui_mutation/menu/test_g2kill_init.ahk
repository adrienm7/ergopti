; tests/unit/ai/ui_mutation/menu/test_g2kill_init.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: Deferred Hotkey Retries
; DESCRIPTION:
; The answer of the last deferred activation and the attempt count carried by a
; retried runtime activation.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Retries =======
; ==========================
; ==========================

_G2KN_LastAttemptAnswers() {
	_AIH_Run(true, _Body)
	_Body(Log) {
		global _LLM_Menu_FirstRestoreHotkeysDeferred
		Scheduled := []
		_LLM_Menu_FirstRestoreHotkeysDeferred := true
		Answer := LLM_Menu_ActivateDeferredHotkeys(() => 0, 3,
			(Callback, Delay) => Scheduled.Push(Delay), false)
		AssertEqual(false, Answer, "giving up is not a success")
		AssertEqual(0, Scheduled.Length)
	}
}
Test("[g2kill-init] the last refused deferred activation answers false", _G2KN_LastAttemptAnswers)

_G2KN_RetriesAreCountedOneByOne() {
	_AIH_Runtime(true, _Body)
	_Body(Fx, Log) {
		Calls := {N: 0}
		AssertEqual(false, LLM_Menu_ActivateRuntime(_AIH_RetryThrow.Bind(Calls),
			(*) => 0, (*) => 0))
		AssertEqual(1, Fx.Timers.Length)
		AssertEqual(false, Fx.Timers[1][1].Call(), "the second attempt is retained, not exhausted")
		AssertEqual(2, Fx.Timers.Length)
		AssertEqual("AI runtime activation exhausted its bounded retries: pending-x",
			_AIH_Message(Fx.Timers[2][1]), "the third attempt is the last")
		AssertEqual(3, Calls.N)
		AssertEqual(2, Fx.Timers.Length)
	}
}
Test("[g2kill-init] a pending runtime activation is attempted exactly three times",
	_G2KN_RetriesAreCountedOneByOne)
