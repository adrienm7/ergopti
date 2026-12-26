; tests/unit/metrics/engine/perf/test_short_segments.ahk

; ==============================================================================
; MODULE: Short Segment Tests
; DESCRIPTION:
; The driver closes a short segment by a quicker way than the others. What is
; waiting for that segment's name is told all the same.
; ==============================================================================

#Requires AutoHotkey v2.0

_PHQ_Waiting() {
	global _HOTPATH_SLOW_MS_BY_SEGMENT, _LOGGER_TEST_SINK
	Stack := _HotPathNestingOwner().Tracker, Limits := _HOTPATH_SLOW_MS_BY_SEGMENT, Sink := _LOGGER_TEST_SINK
	try {
		LoggerSetTestSink((*) => 0)
		; Every time is over the part's limit, and none over the whole's
		_HOTPATH_SLOW_MS_BY_SEGMENT := Map("Short.Part", -1, "Short.Whole", 1000000)
		Stack.Sweep()
		loop 20 {
			Whole := HotPath_Now(), Part := HotPath_Now()
			HotPath_LogIfSlow("Short.Part", Part)
			AssertEqual("1 1", Stack.Depth . " " . (Stack.Pending[1] is Array ? Stack.Pending[1].Length : 0), "the part waits for its whole")
			HotPath_LogIfSlow("Short.Whole", Whole)
			AssertEqual("0 <>", Stack.Depth . " <" . (Stack.Pending[1] is Array ? "waiting" : Stack.Pending[1]) . ">", "nothing waits any more")
		}
	} finally {
		Stack.Sweep(), _HOTPATH_SLOW_MS_BY_SEGMENT := Limits, LoggerSetTestSink(Sink)
	}
}
Test("Short segments: a slow part of a short whole is told (short-segment-waiting)", _PHQ_Waiting)
