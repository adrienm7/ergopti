; tests/unit/shortcuts/engine/desktop/test_pointer_bounds.ahk

; ==============================================================================
; MODULE: Pointer Position and Monitor Bounds
; DESCRIPTION:
; Drives shortcuts/adapters/mouse_control.ahk on the desktop of the run: a
; position written is the position read, a position that cannot be written is
; logged and leaves the pointer where it was, and a monitor answers its
; rectangle, zeros when it does not exist. The pointer is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Position ========================
; ============================================
; ============================================

; Runs Body and puts the pointer back where it was.
_TPTR_Restoring(Body) {
	Saved := MCGetPosStrict()
	try Body.Call()
	finally MCSetPos(Saved["x"], Saved["y"])
}

_TPTR_RoundTrip() {
	for Point in [[37, 53], [211, 119]] {
		MCSetPos(Point[1], Point[2])
		for Read in [MCGetPos(), MCGetPosStrict()] {
			AssertEqual(2, Read.Count, "a position is an x and a y")
			AssertEqual(Point[1], Read["x"])
			AssertEqual(Point[2], Read["y"])
		}
	}
}
Test("pointer: a written position is read back (pointer-bounds)", () => _TPTR_Restoring(_TPTR_RoundTrip))

_TPTR_RefusedWrite() {
	MCSetPos(61, 67)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try MCSetPos("no number", 5)
	finally LoggerClearTestSink()
	AssertEqual(61, MCGetPos()["x"], "a refused position moves nothing")
	AssertEqual(67, MCGetPos()["y"])
	AssertEqual(1, Lines.Length, "and it is logged once")
	AssertContains(Lines[1], "[WARNING] [MouseControl] MCSetPos failed for (no number, 5)")
}
Test("pointer: a position that cannot be written is logged, not raised (pointer-bounds)",
	() => _TPTR_Restoring(_TPTR_RefusedWrite))

_TPTR_Unread() {
	Zero := _MCZeroPos()
	AssertEqual(2, Zero.Count)
	AssertEqual(0, Zero["x"], "the answer for a pointer that cannot be read")
	AssertEqual(0, Zero["y"])
}
Test("pointer: an unreadable position is the origin (pointer-bounds)", _TPTR_Unread)




; ============================================
; ============================================
; ======= 2/ Monitors ========================
; ============================================
; ============================================

_TPTR_PrimaryBounds() {
	AssertTrue(MCGetMonitorCount() >= 1, "a desktop has a monitor")
	AssertEqual(MonitorGetCount(), MCGetMonitorCount())
	Primary := MCGetMonitorBounds(MonitorGetPrimary())
	AssertEqual(4, Primary.Count, "a rectangle has four sides")
	; The primary monitor is where the screen coordinates start.
	AssertEqual(0, Primary["left"])
	AssertEqual(0, Primary["top"])
	AssertEqual(A_ScreenWidth, Primary["right"])
	AssertEqual(A_ScreenHeight, Primary["bottom"])
}
Test("pointer: the primary monitor answers the screen rectangle (pointer-bounds)", _TPTR_PrimaryBounds)

_TPTR_AbsentMonitor() {
	Bounds := MCGetMonitorBounds(MonitorGetCount() + 98)
	AssertEqual(4, Bounds.Count)
	for Side in ["left", "top", "right", "bottom"]
		AssertEqual(0, Bounds[Side], Side . " of a monitor that does not exist")
}
Test("pointer: an absent monitor answers an empty rectangle (pointer-bounds)", _TPTR_AbsentMonitor)

_TPTR_Port() {
	AssertEqual(4, ADAPTER_MOUSE_CONTROL.Count)
	AssertTrue(ADAPTER_MOUSE_CONTROL["setPos"] == MCSetPos)
	AssertTrue(ADAPTER_MOUSE_CONTROL["getPos"] == MCGetPos)
	AssertTrue(ADAPTER_MOUSE_CONTROL["getMonitorCount"] == MCGetMonitorCount)
	AssertTrue(ADAPTER_MOUSE_CONTROL["getMonitorBounds"] == MCGetMonitorBounds)
}
Test("pointer: the port names each of its four methods (pointer-bounds)", _TPTR_Port)
