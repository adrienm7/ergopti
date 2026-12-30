; tests/unit/ai/nav_event_owner/terminal/test_terminal_capture_steps.ahk

; ==============================================================================
; MODULE: Terminal Capture Steps
; DESCRIPTION:
; What the capture of a registration refuses: a malformed number row, a layout
; that changes while it is read, a step taken after that change and a frame over
; rows another owner still holds. A private child holds the owner alone.
; It needs no library, hook or layout of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LNKV_Row in [["mode", "the number row has three choices"], ["rows", "ten digit keys are bound whole"],
	["issuance", "a frame needs the current layout"], ["controlled", "a controlled table answers without a library"],
	["early", "an early frame follows the library that loads"],
	["custody", "a frame needs the owner of the registered rows"],
	["captured", "the number row is captured once"], ["sealed", "a candidate changed while it is read is refused"],
	["selected", "no step follows a changed layout"], ["completed", "a recipe identity serves once"],
	["extended", "an extended key keeps its code"], ["neighbour", "a digit binding takes its own key only"], ["closed", "a scope closes once"]]
	Test("terminal capture: " . _LNKV_Row[2] . " (nav-owner-capture)",
		_LOCH_Verdict.Bind(_LNKV_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\capture_body.ahk"))
