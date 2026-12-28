; tests/unit/core/lifecycle/engine/steps/test_lifecycle_moments.ahk

; ==============================================================================
; MODULE: Lifecycle Moments
; DESCRIPTION:
; What the boot, the exit, the reload, the pause and the tray promise, one moment
; at a time, each in a process of its own (tests/fixtures/core/lifecycle/moments).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_LifecycleMoments_First() {
	AssertChildReport([
		"a resume at boot starts keep-awake", "0 |",
		"the first toggle pauses", "1 |",
		"the first exit, over a log flush", "1 named=1 waits=1 ahead=1 |",
		"four more, a mouse button held", "1110 |",
		"a quit waits twelve seconds for a writer", "1 |"
	], TestReportOfChild("fixtures\core\lifecycle\moments\lifecycle_first_moments_body.ahk"))
}
Test("lifecycle: a driver that just started pauses, quits and refuses as on any later day (lifecycle-moments)", _LifecycleMoments_First)

_LifecycleMoments_Exits() {
	AssertChildReport([
		"a key the reload interrupted", "1 asked again=1 |",
		"a key already taken", "1 asked again=1 |",
		"an interrupted key, no wait left", "1 an OnExit gate refused the close request (a key it may have interrupted is not served yet) |",
		"a taken key, no wait left", "1 an OnExit gate refused the close request (a key already taken is not served yet) |",
		"a commit that refuses", "1 an OnExit gate refused the close request (the reload terminal commit failed before teardown) |",
		"a taken key past the last veto", "1 |",
		"a reload request that claims nothing", "0 stopped=0 leased=1 |",
		"a modifier still down", "1 released later=1 |",
		"a keystats flush", "1 over=1 said=1 |",
		"a log flush", "1 over=1 said=1 |",
		"a file read", "1 over=1 said=1 |",
		"a successor slow to stop", "1 exits=1 answers the quit=1 |",
		"a commit that raises", "1 logged=1 |",
		"a successor that cannot be retired", "1 logged=1 |",
		"a finalization that raises", "0 logged=1 after teardown=1 |"
	], TestReportOfChild("fixtures\core\lifecycle\moments\lifecycle_exit_moments_body.ahk"))
}
Test("lifecycle: a refused exit is asked again, says which gate refused and survives a failing step (lifecycle-moments)", _LifecycleMoments_Exits)

_LifecycleMoments_Neighbors() {
	AssertChildReport([
		"a resume with a rebuild owed and no index", "1 |",
		"an intent published and withdrawn", "11 live=1 pending=0 other kept=11 withdrawn=10 |",
		"an intent canceled", "11 10 |",
		"a marker without a locator", "<> |",
		"a lent bundle that owns another path", "0 released=0 |",
		"an owned bundle when the launch raises", "no authority released=1 |",
		"a quit layout that switches", "1 logged=0 |",
		"a quit layout that does not", "0 logged=1 |",
		"a pause with a step that failed", "1 |",
		"a tray published", "owner=0 left=0 |",
		"a tray refused", "0 1 |",
		"the AI submenu while the AI is off", "1 |",
		"the AI submenu of the api backend", "1 |",
		"the pause row is ticked while paused", "10 |",
		"a resume by hand ends a timed pause", "1 1 |"
	], TestReportOfChild("fixtures\core\lifecycle\moments\lifecycle_neighbour_moments_body.ahk"))
}
Test("lifecycle: the pause, the reload and the tray keep their promises to their neighbors (lifecycle-moments)", _LifecycleMoments_Neighbors)

_LifecycleMoments_Arguments() {
	AssertChildReport([
		"the poll of a held key", " | I<Suspend toggle requested by Somebody (currently active).> timer(25) W<Suspend deferred until custom-combination prefix keys are released (held: SC11D).>",
		"the app an exit was asked from", "1 | I<Exit requested: reason=Exit code=0 by=an ExitApp that named no requester; last hotkey ''  ms ago, active app 'active.exe'.>",
		"a worker that was not there", "1 guarded=1 left=0 |"
	], TestReportOfChild("fixtures\core\lifecycle\moments\lifecycle_bare_body.ahk"))
}
Test("lifecycle: it reads its own timing, names the active app and reads a worker unbroken (lifecycle-moments)", _LifecycleMoments_Arguments)
