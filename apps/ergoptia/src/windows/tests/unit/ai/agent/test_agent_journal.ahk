; tests/unit/ai/agent/test_agent_journal.ahk

; ==============================================================================
; MODULE: Agent Journal (Windows)
; DESCRIPTION:
; What the journal says of the AI agent: why a pause was not triaged, what a
; flow sent and ran, and which setting changed. The scenes are those of the
; agent tests in unit/ai/actions.
;
; ROOT CAUSE ENCODED:
; An automatic mode that stays silent looks broken: only its journal tells which
; gate held it back, and it must never hold the text itself.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The Pause =======
; ============================
; ============================

; One refusal is told once, with its reason.
_LAGJ_Told(Lines, Level, Reason) {
	AssertEqual(1, _LPP_LinesWith(Lines, Level, Reason), "the journal says: " . Reason)
}

_LAGJ_PauseGates() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		_LLM_Menu["agent_system2"] := ""
		_LAAZ_Refused(Fx, "without a System 2")
		_LAGJ_Told(Lines, "DEBUG", "a system is not usable (off)")
		_LLM_Menu["agent_system2"] := "cerebras"
		Fx.Secure := true
		_LAAZ_Refused(Fx, "in a secure field")
		_LAGJ_Told(Lines, "INFO", "no triage in a secure field")
		Fx.Secure := false
		_LLM_Menu["agent_disabled_apps"] := ["mail"]
		_LAAZ_Refused(Fx, "in an excluded application")
		_LAGJ_Told(Lines, "DEBUG", "the application is excluded")
		_LLM_Menu["agent_disabled_apps"] := []
		_LAFC_Is(true, _LAAZ_Pause(LAAA_SENTENCE), "a pause nothing holds")
		_LAGJ_Told(Lines, "INFO", "triage of 12 character(s) by System 1 'cerebras'")
		_LAFC_Is(false, _LAAZ_Pause(LAAA_SENTENCE), "the same sentence")
		_LAGJ_Told(Lines, "DEBUG", "this sentence was already triaged")
	}
}
Test("LLM agent journal: a pause tells which gate held it back", _LAGJ_PauseGates)





; ============================
; ============================
; ======= 2/ The Flows =======
; ============================
; ============================

_LAGJ_Flow() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Flow := _LAFC_Flow()
		Flow["context"] := _LAFC_Context()
		_LAFC_Is(true, LLM_Agent_Ask(Flow, "Bonjour"), "asked")
		_LAGJ_Told(Lines, "START", "7 character(s) of selection to System 2 'cerebras' (m)")
		AssertEqual(0, _LPP_LinesWith(Lines, "START", "Bonjour"), "never the text itself")
		_LLM_Agent_OnSelection(_LLM_Agent_Generation, Flow["backend"], "  ")
		_LAGJ_Told(Lines, "INFO", "nothing is selected")
	}
}
Test("LLM agent journal: a flow tells what it sent, never the text", _LAGJ_Flow)

_LAGJ_Connector() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_ConnectorFn
		Saved := _LLM_Agent_ConnectorFn
		_LLM_Agent_ConnectorFn := (*) => Map("ok", true)
		try {
			Flow := _LAFC_Flow()
			Flow["config"] := LLM_Agent_Config()
			_LAFC_Is(true, _LLM_Agent_Accept(Flow, Map("type", "mail", "body", "x")), "accepted")
		} finally {
			_LLM_Agent_ConnectorFn := Saved
		}
		_LAGJ_Told(Lines, "START", "running the mail connector")
	}
}
Test("LLM agent journal: an accepted action tells its connector", _LAGJ_Connector)





; ==============================
; ==============================
; ======= 3/ The Setting =======
; ==============================
; ==============================

_LAGJ_Settings() {
	_LASB_Run("action", "cerebras", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		_LAFC_Is(true, LLM_Agent_SetMode("off"), "turned off")
		_LAGJ_Told(Lines, "INFO", "mode set to 'off'")
		_LLM_Agent_ApplyCommitted("agent_mode", "off", Map("agent_mode", "off"))
		AssertTrue(_LPP_LinesWith(Lines, "DEBUG", "setting 'agent_mode' committed") > 0, "a committed setting is told")
		_LLM_Menu["agent_system2"] := ""
		_LAFC_Is(false, LLM_Agent_SetMode("auto"), "without a System 2")
		_LAGJ_Told(Lines, "INFO", "refused: System 2 is not usable (off)")
		_LLM_Menu["agent_system1"] := ""
		_LAFC_Is(false, LLM_Agent_SetMode("auto"), "without a System 1")
		_LAGJ_Told(Lines, "INFO", "refused: System 1 is not usable (off)")
	}
}
Test("LLM agent journal: a mode tells its change, or what it lacks", _LAGJ_Settings)

_LAGJ_Learning() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		_LALS_Reload(Fx, Map("word", _LALS_Entry(1)))
		_LAFC_Is(true, _LLM_Agent_SaveLearning(), "written")
		_LAGJ_Told(Lines, "DEBUG", "learned thresholds of 1 application(s) written")
	}
}
Test("LLM agent journal: written thresholds are counted", _LAGJ_Learning)

; Neither the registry nor the clock knows the time zone.
_LAGJ_Zone(Clock) {
	Zone := "unasked"
	_AAG_WithFn(Reg_TryRead, (*) => false, () => Zone := _LLM_Agent_TimeZone(Clock))
	return Zone
}
class _LAGJ_BrokenClock {
	OffsetMinutesEast() {
		throw OSError("no clock")
	}
}
_LAGJ_Zones() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		AssertEqual("", _LAGJ_Zone(_LAGJ_BrokenClock()), "a clock that fails is no failure of the agent")
		_LAGJ_Told(Lines, "DEBUG", "neither a Windows time zone id nor an offset is available")
		AssertEqual("UTC+01:00", _LAGJ_Zone(_LAAZ_Clock(60)))
		_LAGJ_Told(Lines, "DEBUG", "the UTC offset stands in")
	}
}
Test("LLM agent journal: a time zone tells where it comes from", _LAGJ_Zones)





; =============================
; =============================
; ======= 4/ The Screen =======
; =============================
; =============================

_LAGJ_Transcribed() {
	_LVAN_Run(_Body)
	_Body(Flow, Calls, Lines, Fx) {
		_LLM_Vision_OnRead(Flow, "SCREEN: See you")
		_LAGJ_Told(Lines, "INFO", "7 character(s) transcribed")
	}
}
Test("LLM screen journal: a transcription is counted, never quoted", _LAGJ_Transcribed)

_LAGJ_Captured() {
	_LVCP_Run(_Body)
	_Body(Calls, Lines, Fx) {
		global _LLM_Vision_CaptureFn
		Saved := _LLM_Vision_CaptureFn
		_LLM_Vision_CaptureFn := (*) => 0
		try _LAFC_Is(true, _LLM_Vision_BeginCapture("region", Map("backend", "openai"), "m", LLM_Vision_Config(),
			"answers", Map("format", "openai"), LLM_AuxGeneration()), "started")
		finally _LLM_Vision_CaptureFn := Saved
		_LAGJ_Told(Lines, "START", "region capture for 'openai' (m), answers.")
	}
}
Test("LLM screen journal: a capture tells what it reads and for whom", _LAGJ_Captured)
