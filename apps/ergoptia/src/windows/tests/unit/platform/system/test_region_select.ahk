; tests/unit/platform/system/test_region_select.ahk

; ==============================================================================
; MODULE: Screen Region Selection Tests
; DESCRIPTION:
; What platform/system/vision/region_select.ahk shows and answers: the overlay
; over the virtual screen, the frame following the drag, the least rectangle,
; and every way to cancel, each answering once. The pointer, the timers and the
; showing are recorded in a child process
; (fixtures/platform_child_region_select.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_RGS_Opened(Extra*) {
	Lines := ["coords Mouse Screen", "listen 0x201 1", "listen 0x204 1", "timer timeout -5000",
		"show overlay x760 y770 w780 h790 NoActivate", "alpha overlay 70", "activate overlay", "1"]
	Lines.Push(Extra*)
	return Lines
}

_RGS_Closed(Answer, Extra*) {
	Lines := ["listen 0x201 0", "listen 0x204 0", "timer track 0", "timer timeout 0", "destroy frame",
		"destroy overlay", Answer]
	Lines.Push(Extra*)
	return Lines
}

_RGS_Concat(Lists*) {
	All := []
	for List in Lists
		All.Push(List*)
	return All
}

_RGS_OneOverlayOverTheVirtualScreen() {
	PlatformChildExpect("region_select.ahk", "opening", "held 00000", _RGS_Opened("start 0", "0", "4",
		"overlay top 1 tool 1 through 0 caption 0 overlay", "frame top 1 tool 1 through 1 caption 0 frame", "owned 1")*)
}
Test("region select: one dimmed overlay over the virtual screen, a click-through frame over it",
	_RGS_OneOverlayOverTheVirtualScreen)

_RGS_ButtonsActOnTheOverlayOnly() {
	PlatformChildExpect("region_select.ahk", "messages", _RGS_Concat(
		_RGS_Opened("returned <>", "returned <>", "timer track 16", "returned <0>", "start 30 40"),
		_RGS_Closed("answer 0 <cancelled>", "returned <0>", "held 00000", "returned <>", "returned <>"))*)
}
Test("region select: a left press starts the drag, a right click cancels, only on the overlay",
	_RGS_ButtonsActOnTheOverlayOnly)

_RGS_FrameFollowsTheDrag() {
	PlatformChildExpect("region_select.ahk", "tracking", _RGS_Concat(["timer track 0"], _RGS_Opened("timer track 0", "timer track 16",
		"returned <0>", "key LButton P", "show frame x100 y190 w10 h10 NoActivate", "alpha frame 90",
		"key LButton P", "show frame x100 y200 w1 h1 NoActivate", "alpha frame 90", "key LButton P",
		"timer track 0"), _RGS_Closed("answer 4 80 200 20 30 <>", "timer track 0"))*)
}
Test("region select: the frame follows the drag and the release answers the rectangle", _RGS_FrameFollowsTheDrag)

_RGS_ADragUnderTheMinimumCancels() {
	Lines := []
	for Answer in ["answer 4 10 10 4 4 <>", "answer 0 <cancelled>", "answer 0 <cancelled>"]
		Lines.Push(_RGS_Concat(_RGS_Opened("timer track 16", "returned <0>", "release", "key LButton P",
			"timer track 0"), _RGS_Closed(Answer))*)
	PlatformChildExpect("region_select.ahk", "sizes", Lines*)
}
Test("region select: four pixels each way is a capture, less is a cancel", _RGS_ADragUnderTheMinimumCancels)

; Its timer used to be armed after the answer, and canceled a later selection.
_RGS_DismissedWhileOpening() {
	Opened := _RGS_Opened(), Opened.Pop()
	PlatformChildExpect("region_select.ahk", "early", _RGS_Concat(Opened, _RGS_Closed("answer 0 <cancelled>", "1",
		"held 00000"))*)
}
Test("region select: a cancel while the overlay opens leaves no timer behind", _RGS_DismissedWhileOpening)

_RGS_TimeoutEscapeAndCloseCancel() {
	Lines := []
	loop 3
		Lines.Push(_RGS_Concat(_RGS_Opened(), _RGS_Closed("answer 0 <cancelled>"))*)
	PlatformChildExpect("region_select.ahk", "dismissals", Lines*)
}
Test("region select: the timeout, Escape and closing the overlay cancel", _RGS_TimeoutEscapeAndCloseCancel)
