; tests/unit/ai/ui_mutation/browser/test_browser_flush_and_retire.ahk

; ==============================================================================
; MODULE: Model Browser Flush And Retirement Tests
; DESCRIPTION:
; The safety flush of an opened page fires once, and a retired host never hides
; another one that still waits for its release.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Safety Flush =======
; ===============================
; ===============================

; A repeating timer of the same period tells how often a flush could have come
; back, so the answer does not depend on how fast this host is.
_BrowserMutFlushOnce(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.Open()
	Beats := 0
	Beat := (*) => Beats += 1
	PreviousCritical := Critical("Off")
	SetTimer(Beat, 1)
	try {
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while Beats < 20 && A_TickCount < Deadline
			Sleep(10)
	} finally {
		SetTimer(Beat, 0)
		Critical(PreviousCritical)
	}
	AssertTrue(Beats >= 20, "the period elapsed many times")
	AssertEqual(1, _BrowserMutCount(_BrowserMutJoin(W.Log), "flush:"), "one opening flushes once")
}
Test("browser mutation: an opened page gets one safety flush", BrowserMutRun.Bind(_BrowserMutFlushOnce))





; ==================================
; ==================================
; ======= 2/ Two Retirements =======
; ==================================
; ==================================

_BrowserMutRetireSecondHost(Scope) {
	global _LLM_MBW_RetiredHosts
	Log := []
	Scope.Spy(_LLM_MBW_RetryRetiredHosts, "retry")
	First := {gui: _BrowserMutPassive(Log), retired: false}
	Second := {gui: _BrowserMutPassive(Log), retired: false}
	_LLM_MBW_RetireSubscriptionHost(First)
	_LLM_MBW_RetireSubscriptionHost(Second)
	AssertEqual(2, _LLM_MBW_RetiredHosts.Length, "each host waits for its own release")
	AssertTrue(_LLM_MBW_RetiredHosts[1] == First)
	AssertTrue(_LLM_MBW_RetiredHosts[2] == Second)
}
Test("browser mutation: a second retired host is queued beside the first",
	BrowserMutRun.Bind(_BrowserMutRetireSecondHost))
