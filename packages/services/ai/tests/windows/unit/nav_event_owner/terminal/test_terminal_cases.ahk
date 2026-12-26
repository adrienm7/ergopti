; tests/unit/ai/nav_event_owner/terminal/test_terminal_cases.ahk

; ==============================================================================
; MODULE: Terminal Registration Cases
; DESCRIPTION:
; The terminal registration cases of one private child: what a refresh publishes
; and retires, which candidate is witnessed, which receipt still steps, and what
; a stop or a foreign change leaves. Each row counts the cases of its file.
; It needs no library, hook or layout of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LNTD_Row in [["withdrawn_steps/35", "a changed owner stops every step"], ["refresh_outcomes/14", "a refresh publishes what is acknowledged"],
	["candidate_witness/8", "a candidate is witnessed whole"], ["historical_steps/9", "a receipt steps its own row"],
	["stop_scope/8", "a stop releases what it proves"], ["registration_authority/5", "one owner registers"]]
	Test("terminal registration cases: " . _LNTD_Row[2] . " (nav-owner-terminal)",
		_LOCH_Verdict.Bind(_LNTD_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\terminal_body.ahk"))
