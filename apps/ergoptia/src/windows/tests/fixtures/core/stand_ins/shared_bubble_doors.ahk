; tests/fixtures/core/stand_ins/shared_bubble_doors.ahk

; ==============================================================================
; MODULE: The Shared Bubble And Its Neighbours
; DESCRIPTION:
; The stand-ins of the shared bubble, with the words watched, the navigation keys
; and the predictions it tells what it does.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include shared_bubble_windows.ahk

HotstringPrefixWatcherDecisionItemsStillCurrent(Items) => Story.Ask("current", 1, Items.Length)
HotstringPrefixWatcherPublishVisibleDecisions(Items) => Story.Ask("publish", 1, Items.Length)
HotstringPrefixWatcherOnSurfacePresented(Items, Surface) => Story.Ask("presented", 1, Items.Length)
HotstringPrefixWatcherClearVisibleDecisions(Now) => Story.Ask("clear", {}, Now)
HotstringPrefixWatcherEmitDismissedRecord(Record) => Story.Ask("dismiss", 1)
LLM_NavEventOwner_LifecycleBarrierActive() => Story.Ask("barrier", 0)
LLM_NavEventOwner_BeginSurfaceSwap(Old, New) => Story.Ask("swap", Map("retry", false), IsObject(Old) . "," . IsObject(New))
LLM_NavEventOwner_CommitSurfaceSwap(Swap) => Story.Ask("swapped", 1)
LLM_NavEventOwner_AbortSurfaceSwap(Swap) => Story.Ask("abort", 1)
LLM_NavEventOwner_ReleaseSurface(Surface) => Story.Ask("free", 1)
_LLM_TooltipPresentedFromSurface(Surface) => IsObject(Surface) ? Surface.LlmPresented : 0
_LLM_TooltipRetireSurfaceRecord(Surface, Next := "none") => Story.Say("retire(" . IsObject(Surface) . "," . (IsObject(Next) ? "life" : Next) . ")")
_LLM_TooltipMarkSurfaceSuggested(Surface) => Story.Say("suggested")
_LLM_TooltipScheduleMetricDrain() => Story.Say("drain")
