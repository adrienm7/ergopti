; tests/fixtures/core/ui/prediction_alone_body.ahk

; ==============================================================================
; MODULE: The Predictions Without The Navigation Keys
; DESCRIPTION:
; Loads the bubble of the predictions without the owner of the navigation keys:
; an offer is committed, read, claimed and refused all the same. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

class TooltipLlmStaleRenderError extends Error {
}
class TooltipLlmTerminalOutcomeError extends Error {
}
class TooltipNavOwnerRetryError extends Error {
}
SetTimer(Fn, Period := "") => Story.Say("timer(" . Fn.Name . "," . Period . ")")
HotPath_Now() => 3
TooltipHide(Why, Rest*) => Story.Ask("hide", 1, Why)
; The first thing a panel asks for: whether it can be drawn is the story's to say.
_TooltipMeasureText(Text, Bold := false) => Story.Ask("measure", { W: 1, H: 1 })
#Include ..\..\..\..\core\ui\ui\tooltip\llm.ahk

global _TooltipActiveSurface := 0, _TooltipGeneration := 10, _TooltipTimerGeneration := 0, _TooltipTimerFn := Waited
global _TooltipDequeueItems := 0, _TooltipDequeueActive := false, _TooltipDequeueDeadlineTimer := 0
global _TooltipPendingRequest := 0, _TooltipRequestSerial := 20
global LLM_TOOLTIP_TAB_SUFFIX := "", _TOOLTIP_FONT_SIZE := 10, LLM_TOOLTIP_PLACEHOLDER := "…", UI_LLM_SLOT_PLACEHOLDER := "", _LLM_Tooltip_PredIndent := 0
global UI_LLM_ACTIVE_PREFIX := "> ", UI_LLM_INACTIVE_ALIGN_CHAR := "~"
Waited() => 0

Offered() {
	global _TooltipActiveSurface
	Surface := { Generation: _TooltipGeneration }
	Kept := _LLM_TooltipCommitSurfaceState(["one", "two"], 2, _TooltipGeneration, Map(), Surface, 0)
	_TooltipActiveSurface := Surface
	Claimed := LLM_TooltipClaimAcceptance(Surface.LlmPresented, Surface, 2)
	return Kept . " " . LLM_TooltipGetText() . " " . Claimed.Outcome
}
Story.One("an offer", Offered)
Story.One("a panel put off", () => LLM_TooltipShow(["one"], 1, true, Map("timeout_ms", 0)),
	Map("measure1", TooltipNavOwnerRetryError("later")))
ExitApp(0)
