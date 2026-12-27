; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_multi_tap_runs.ahk

; ==============================================================================
; MODULE: Multi-Tap Counter Runs
; DESCRIPTION:
; What moves or ends a run between two taps: the release the window runs from,
; the auto-repeat of a held key and the last tap a run can hold. The sequences
; and the tap dance lean on each of them, and a run that outlives its key turns
; the next plain press into a double tap.
; ==============================================================================

#Requires AutoHotkey v2.0

_MTCR_ReleaseMovesTheWindow() {
	Counter := MultiTapCounter(300, 3)
	Counter.Tap("a", 1000)
	Counter.Released(1200)
	AssertEqual(1500, Counter.Pending(1450)["deadline"], "the window runs from the release")
	AssertEqual(2, Counter.Tap("a", 1500), "a tap within the window of the release continues the run")
}
Test("multi-tap counter: the window runs from the release of the key", _MTCR_ReleaseMovesTheWindow)

_MTCR_RepeatEndsItsOwnRun() {
	Counter := MultiTapCounter(300, 3)
	Counter.Tap("a", 1000)
	Counter.RepeatSeen("b")
	AssertEqual("a", Counter.Pending(1050)["id"], "the repeat of another key leaves the run")
	AssertEqual(1, Counter.Pending(1050)["count"], "with its count")
	; Another case is another key: ids are compared exactly.
	Counter.RepeatSeen("A")
	AssertEqual("a", Counter.Pending(1050)["id"], "so does an id in another case")
	Counter.RepeatSeen("a")
	AssertEqual("", Counter.Pending(1050)["id"], "a held key ends its run")
	AssertEqual(0, Counter.Pending(1050)["count"], "and nothing is counted any more")
	AssertEqual(1, Counter.Tap("a", 1100), "the next tap is a first tap")
}
Test("multi-tap counter: an auto-repeat ends the run of its own key only", _MTCR_RepeatEndsItsOwnRun)

_MTCR_FullRunWaitsForNothing() {
	Counter := MultiTapCounter(300, 2)
	Counter.Tap("a", 1000)
	AssertEqual("a", Counter.Pending(1100)["id"], "one tap of two can still be followed")
	Counter.Tap("a", 1100)
	Pending := Counter.Pending(1150)
	AssertEqual("", Pending["id"], "a full run waits for no further tap")
	AssertEqual(2, Pending["count"], "it keeps its count")
	AssertEqual("", Pending["deadline"], "and has no deadline")
}
Test("multi-tap counter: a full run is pending no more", _MTCR_FullRunWaitsForNothing)
