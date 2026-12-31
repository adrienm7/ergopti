; tests/fixtures/keyboard/key_world_tab.ahk

; ==============================================================================
; MODULE: What Else Waits For A Tab
; DESCRIPTION:
; Added to key_file_world.ahk for Tab: the AI prediction and the dictionary
; completion a press accepts, and the Alt it holds for the window switcher.
;
; SETUP: prediction=<text>   an AI prediction shows this text
;        on=empty            a prediction is on screen with nothing to accept
;        on=completion       a dictionary completion is on screen
;        deny=accept         the prediction refuses; deny=complete: the completion
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\key_world_end_key.ahk

global _TH_TabAltOwner := 0

LLM_Tooltip_GetText() => KeySetting("prediction", "")
LLM_Tooltip_ReportTabRefusal(Gate) {
	if (Gate == "")
		throw ValueError("A refused Tab must name the gate that refused it.")
	return KeyListed("on", "empty") ? KeyNote("refusal") : false
}
LLM_Tooltip_TryAcceptTab(TabProvenance := false, Modifiers := []) => KeyNote(
	"accept(" . (TabProvenance ? "physical" : "synthetic") . "," . Modifiers.Length . ")")
LLM_Engine_CancelTimer() => KeyNote("cancel_timer")
DictionaryLayer_CompletionVisible() => KeyListed("on", "completion")
DictionaryLayer_CompletionTryAccept() => DictionaryLayer_CompletionVisible() ? KeyNote("complete") : false
TypedSumOffer_Visible() => KeyListed("on", "sum")
TypedSumOffer_TryAccept() => TypedSumOffer_Visible() ? KeyNote("take_sum") : false

; Gives back the Alt a Tab still holds, as its key-up does.
_TapHoldReleaseTabAltOwner() => IsObject(_TH_TabAltOwner)
	? _TapHoldReleaseOwnedModifier("LAlt", _TH_TabAltOwner) : KeyNote("nothing_held")
