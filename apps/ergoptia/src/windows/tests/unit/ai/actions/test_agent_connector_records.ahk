; tests/unit/ai/actions/test_agent_connector_records.ahk

; ==============================================================================
; MODULE: Agent Connector Records (Windows)
; DESCRIPTION:
; The folder name of a calendar file, the tools list read once, and what both
; write in the log.
;
; ROOT CAUSE ENCODED:
; A folder name built from other bytes than the identity's can meet another
; event's folder, and a list read at each menu opening waits for the disk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ What Is Recorded =======
; ===================================
; ===================================

; The lines Body logs, the detailed ones too.
_LACR_Detailed(Body) {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED
	_LOGGER_DEBUG_ENABLED := true
	try
		return _LACN_Logged(Body)
	finally
		_LOGGER_DEBUG_ENABLED := Saved
}

_LACR_FolderName() {
	Asked := []
	_AAG_WithFn(PLC_CreateGuid, Number_, _AAG_WithFn.Bind(FSWritePrivateRetained,
		(Self, Parent, Folder, File, Text) => (Asked.Push(Folder), "C:\written"), _LLM_AgentConnector_PublishIcs.Bind("event")))
	AssertEqual("ergopti_agent_000102030405060708090a0b0c0d0e0f", Asked[1], "the identity's bytes, first to last")
	Number_(Self, Guid) {
		loop Guid.Size
			NumPut("UChar", A_Index - 1, Guid, A_Index - 1)
		return 0
	}
}
Test("LLM agent connectors: a calendar folder is named by the whole identity", _LACR_FolderName)

_LACR_ReadOnce() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		Config := LLM_Agent_Config()
		Lines := _LACR_Detailed(() => (LLM_AgentConnector_Tools(Config), LLM_AgentConnector_Tools(Config)))
		AssertEqual(1, Fx.Dirs.Length, "the second reader takes the first one's list")
		AssertEqual(1, _LPP_LinesWith(Lines, "DEBUG", "3 tool(s) in the tools folder"), "and the log counts it once")
	}
}
Test("LLM agent tools: a list is not read again unless asked", _LACR_ReadOnce)

_LACR_CarriedOut() {
	_LAG_RunConnectors("", _Body)
	_Body(Fx) {
		Lines := _LACN_Logged(() => _LACN_Run(_LACN_Event(), "ics"))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "calendar carried out through ics"), "the action and its way")
	}
}
Test("LLM agent connectors: the log tells how an action was carried out", _LACR_CarriedOut)
