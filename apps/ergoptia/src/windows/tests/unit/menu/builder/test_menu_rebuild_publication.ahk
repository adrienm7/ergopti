; tests/unit/menu/builder/test_menu_rebuild_publication.ahk

; ==============================================================================
; MODULE: Tray Publication Replaces the Root and Says Why It Refuses
; DESCRIPTION:
; A published stage replaces every row the tray held before, and each refusal
; of the staging and of the boot projection carries the reason the log reads.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRBP_Refusal(Body) {
	try {
		Body.Call()
	} catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_TMRBP_Replaces() {
	A_TrayMenu.Delete()
	try {
		A_TrayMenu.Add("Retired probe row", (*) => 0)
		TrayMenuStage_Begin()
		TrayMenuStage_AddAction("Published probe row", (*) => 0)
		AssertEqual(true, TrayMenuStage_Publish(() => 1))
		AssertEqual(1, TrayMenuItemCount(A_TrayMenu), "the retired row is gone")
		AssertEqual("Published probe row", _CTC_LabelAt(A_TrayMenu, 0))
	} finally A_TrayMenu.Delete()
}
Test("tray staging: a publication replaces every row the tray held", _TMRB_Idle.Bind(_TMRBP_Replaces))

_TMRBP_StagingReasons() {
	AssertEqual("Error: Tray-menu publication requires an active stage", _TMRBP_Refusal(() => TrayMenuStage_Publish()))
	TrayMenuStage_Begin()
	try {
		AssertEqual("Error: Tray-menu staging is already active", _TMRBP_Refusal(TrayMenuStage_Begin))
		AssertEqual("Error: Tray-menu publication adapter refused the staged tree",
			_TMRBP_Refusal(() => TrayMenuStage_Publish(0, (*) => 0)))
	} finally TrayMenuStage_Abort()
}
Test("tray staging: each refusal says why", _TMRB_Idle.Bind(_TMRBP_StagingReasons))

_TMRBP_ProjectionReasons() {
	Armed := []
	Request() => 0
	Schedule(Fn, Delay) => Armed.Push(Delay)
	AssertEqual("TypeError: Boot tray projection requires callable request and scheduler owners",
		_TMRBP_Refusal(_TrayRootScheduleBootProjectionIfDisabled.Bind(false, 0, Schedule, 5)))
	AssertEqual("ValueError: Boot tray projection delay must be a positive integer",
		_TMRBP_Refusal(_TrayRootScheduleBootProjectionIfDisabled.Bind(false, Request, Schedule, 0)))
	AssertTrue(_TrayRootScheduleBootProjectionIfDisabled(false, Request, Schedule, 1), "one millisecond is a delay")
	AssertEqual(-1, Armed[1], "armed once, after it")
}
Test("tray root: the boot projection refuses its owners and delay by name", _TMRBP_ProjectionReasons)
