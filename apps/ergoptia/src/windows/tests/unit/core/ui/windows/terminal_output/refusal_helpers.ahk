; tests/unit/core/ui/windows/terminal_output/refusal_helpers.ahk

; ==============================================================================
; MODULE: Terminal Output Refusal Helpers
; DESCRIPTION:
; Changes one field of a terminal output receipt at a time and tells the exact
; refusal it gets, on the recorded native boundary of the custody tests.
; ==============================================================================

#Requires AutoHotkey v2.0

; The message of the error Action throws, "" when it throws none.
_TCRJ_Refusal(Action) {
	try Action()
	catch as Err
		return Err.Message
	return ""
}

; Changes Target[Path...] to Value, runs Action, restores it and returns the refusal.
_TCRJ_Changed(Target, Path, Value, Action) {
	Loop Path.Length - 1
		Target := Target[Path[A_Index]]
	Name := Path[Path.Length], Had := Target.Has(Name), Saved := Had ? Target[Name] : 0
	if (Value == "missing")
		Target.Delete(Name)
	else
		Target[Name] := Value
	try return _TCRJ_Refusal(Action)
	finally {
		if Had
			Target[Name] := Saved
		else
			Target.Delete(Name)
	}
}

_TCRJ_Planned() {
	State := _LNTOC_PacketState("surrogate")
	Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none", State.Port)
	return { State: State, Handle: Handle, Record: _LLM_TerminalOutputRecord(Handle) }
}
