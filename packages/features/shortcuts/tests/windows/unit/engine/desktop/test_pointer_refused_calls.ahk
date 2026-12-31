; tests/unit/shortcuts/engine/desktop/test_pointer_refused_calls.ahk

; ==============================================================================
; MODULE: Pointer Queries the System Refuses
; DESCRIPTION:
; A locked or protected desktop can refuse the pointer and monitor queries of
; shortcuts/adapters/mouse_control.ahk. Each tolerant query then answers its
; documented zero value. The refusals are injected: no desktop state changes.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Refused queries =================
; ============================================
; ============================================

; A refused cursor read returns FALSE, raises nothing and writes no coordinate.
_TPRC_RefusedPosition() {
	Answer := 0
	PreviousCritical := Critical("On")
	try {
		_A4Stub(DllCall, (*) => 0)
		Answer := MCGetPos()
	} finally {
		_A4Unstub()
		Critical(PreviousCritical)
	}
	AssertEqual(0, Answer["x"])
	AssertEqual(0, Answer["y"])
}
Test("pointer: a refused cursor read answers the origin (pointer-refused)", _TPRC_RefusedPosition)

_TPRC_RefusedCount() {
	_A4With(() => (
		_A4Stub(MonitorGetCount, (*) => _A4Raise("monitors unreadable")),
		AssertEqual(0, MCGetMonitorCount())
	))
}
Test("pointer: unreadable monitors are counted as none (pointer-refused)", _TPRC_RefusedCount)
