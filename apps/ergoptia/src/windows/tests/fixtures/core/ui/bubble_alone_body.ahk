; tests/fixtures/core/ui/bubble_alone_body.ahk

; ==============================================================================
; MODULE: The Bubble Without Its Neighbours
; DESCRIPTION:
; Loads the shared bubble without the words watched nor the predictions: what it
; asks them is then settled by itself. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\shared_bubble_windows.ahk

for Name, Work in Map("the words shown are current", _TooltipDecisionItemsStillCurrent, "the words shown are told", _TooltipPublishVisibleDecisions)
	Story.One(Name, ((Fn) => Shown(Fn([1])) . Shown(Fn([]))).Bind(Work))
Story.One("the bubble shown is told", () => Shown(_TooltipNotifySurfacePresented([1], 0)))
After("draw again", (*) => Shown(_TooltipShowNow(First)), Map("visible1", 1, "visible2", 1))
Run("draw", () => Shown(_TooltipShowNow(First))), Run("ask, then draw", () => (TooltipShow(First), Fire()))
After("hide", (*) => Shown(TooltipHide("reason", true))), After("give back", (Surface) => Shown(_TooltipDisposeRetired(Surface))), After("reusable", (Surface) => IsObject(_TooltipReusableSurface(Surface))), After("visible", (*) => TooltipIsVisible())
Run("wait asked", () => (TooltipShow(First), TooltipCancelPendingRequest()))
ExitApp(0)
