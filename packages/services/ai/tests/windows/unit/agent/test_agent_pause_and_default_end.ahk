; packages/services/ai/tests/windows/unit/agent/test_agent_pause_and_default_end.ahk

; ==============================================================================
; MODULE: Agent Pause And Default End (Windows)
; DESCRIPTION:
; Two silent ends of the AI agent: a typing pause held back by what already shows on
; screen, and a meeting whose end the agent computes past the last date it can write.
; The scenes are those of the agent tests in unit/ai/actions.
;
; ROOT CAUSE ENCODED:
; A pause held back without a word in the journal looks like a broken automatic mode,
; and a refusal that does not name its field cannot be understood from the journal.
; ==============================================================================

#Requires AutoHotkey v2.0





; Each surface that holds a pause back, by itself: the journal drops a repeated line,
; so each one gets a run of its own.
_LKP_SurfaceTold() {
	for Surface in ["live mode", "another AI tooltip", "a hotstring tooltip"]
		_LAAZ_Run(_Body.Bind(Surface))
	_Body(Surface, Fx, Lines, Sent) {
		global _LLM_Live, _Stub_LlmTooltipVisible, _TooltipActiveSurface
		Told := () => _LPP_LinesWith(Lines, "DEBUG", "no triage, live mode or another tooltip holds the surface")
		AssertEqual(0, Told(), Surface . ": nothing is told before the pause")
		Live := _LLM_Live["active"], Shown := _TooltipActiveSurface
		try {
			switch Surface {
				case "live mode":
					_LLM_Live["active"] := true
				case "another AI tooltip":
					_Stub_LlmTooltipVisible := true
				case "a hotstring tooltip":
					_TooltipActiveSurface := {}
			}
			_LAAZ_Refused(Fx, "under " . Surface)
		} finally {
			_LLM_Live["active"] := Live, _TooltipActiveSurface := Shown
			_Stub_LlmTooltipVisible := false
		}
		AssertEqual(1, Told(), Surface . ": the journal says why nothing was triaged")
	}
}
Test("LLM agent journal: a pause held back by a surface is told", _LKP_SurfaceTold)

_LKP_DefaultEndOutOfDates() {
	Meeting := (Start) => '{"type":"calendar","title":"T","start":"' . Start . '"}'
	AssertEqual("9999-12-31T23:59", _LAVA_Accept(JsonParse(Meeting("9999-12-31T22:59")))["end"],
		"the last meeting an hour long")
	_LAVA_Refuse(Meeting("9999-12-31T23:00"), "end is not a local time")
	_LAVA_Refuse(Meeting("9999-12-31T23:59"), "end is not a local time")
}
Test("LLM agent validation: a default end past the last date is refused by its name", _LKP_DefaultEndOutOfDates)
