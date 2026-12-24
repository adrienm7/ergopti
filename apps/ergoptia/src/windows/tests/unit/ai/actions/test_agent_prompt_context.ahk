; tests/unit/ai/actions/test_agent_prompt_context.ahk

; ==============================================================================
; MODULE: AI Agent Prompt Context (Windows)
; DESCRIPTION:
; The context a System 2 prompt is given: the focused application and window,
; the local time and the time zone, read from replaced system readers.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The context =======
; ==============================
; ==============================

_LAAA_Context() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_AgentConnector_ListFn, _LLM_AgentConnector_Tools
		_LLM_AgentConnector_Tools := ""
		_LLM_AgentConnector_ListFn := (Dir) => ["C:\t\Mode focus.cmd"]
		AssertEqual("", _LVS_DeepEqual(Map("app", "Mail", "window", "Re: devis", "now", "2026-09-29T14:05",
			"weekday", "Tuesday", "timezone", "Europe/Paris", "language", "fr", "tools", ["Mode focus"]),
			_LLM_Agent_Context(LLM_Agent_Config())), "the screen, the time, the language and the user's tools")
	}
}
Test("LLM agent context: everything the System 2 prompt names", _LAAA_Context)

_LAAA_SystemContext() {
	global LLM_AGENT_WEEKDAYS
	Days := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
	AssertEqual("", _LVS_DeepEqual(Days, LLM_AGENT_WEEKDAYS), "English days, Sunday first")
	Probe := _LAAA_Clock(60)
	for Row in [[Map("appId", "Slack.EXE", "windowTitle", "Équipe"), "Slack", "Équipe"],
		[Map("appId", "notes.exe.bak", "windowTitle", ""), "notes.exe.bak", ""], [Map(), "", ""]] {
		Context := 0
		Before := A_Now
		_AAG_WithFn(WIGetFocused, _LAAA_Answer.Bind(Row[1]), _Read)
		After := A_Now
		AssertEqual(Row[2], Context["app"], "the application without its extension")
		AssertEqual(Row[3], Context["window"], "its window")
		Written := [_LAAA_Written(Before), _LAAA_Written(After)]
		AssertTrue(Context["now"] == Written[1] || Context["now"] == Written[2], "the local time to the minute")
		AssertTrue(Context["weekday"] == Days[A_WDay], "and its day")
		AssertEqual("UTC+01:00", Context["timezone"], "in its time zone")
	}
	_Read() {
		Context := _LLM_Agent_SystemContext(Probe, "HKCU\Software\AgentNoSuchKey")
	}
}
; A window reader that answers what it is given to answer.
_LAAA_Answer(Answer, Self) {
	return Answer
}
; A YYYYMMDDHH24MISS stamp as the prompt writes a local time.
_LAAA_Written(Stamp) {
	return SubStr(Stamp, 1, 4) . "-" . SubStr(Stamp, 5, 2) . "-" . SubStr(Stamp, 7, 2) . "T" . SubStr(Stamp, 9, 2)
		. ":" . SubStr(Stamp, 11, 2)
}
; A clock that only knows its offset from UTC, "" when it cannot tell.
class _LAAA_Clock {
	__New(Minutes) {
		this.Minutes := Minutes
	}
	OffsetMinutesEast() {
		return this.Minutes
	}
}
Test("LLM agent context: the focused application, its window and the local time", _LAAA_SystemContext)

_LAAA_TimeZones() {
	Read := []
	; What the registry answers and holds, the offset, then the time zone written
	for Row in [[true, "Romance Standard Time", 0, "Romance Standard Time"], [true, "", 60, "UTC+01:00"],
		[true, 5, 60, "UTC+01:00"], [false, "Romance Standard Time", 60, "UTC+01:00"], [false, "", 0, "UTC+00:00"],
		[false, "", 1, "UTC+00:01"], [false, "", -1, "UTC-00:01"], [false, "", 59, "UTC+00:59"],
		[false, "", 330, "UTC+05:30"], [false, "", -210, "UTC-03:30"], [false, "", 840, "UTC+14:00"],
		[false, "", "", ""], [false, "", 60.0, ""]]
		AssertEqual(Row[4], _LAAA_ZoneOf(Row, Read), "zone " . A_Index)
	AssertEqual("HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation|TimeZoneKeyName", Read[1],
		"Windows' own zone is asked first")
}
; The time zone the agent writes when the registry and the clock answer Row.
_LAAA_ZoneOf(Row, Read) {
	Zone := 0
	_AAG_WithFn(Reg_TryRead, Registry, _Ask)
	return Zone
	Registry(Self, Key, Name, &Value) {
		Read.Push(Key . "|" . Name)
		Value := Row[2]
		return Row[1]
	}
	_Ask() {
		Zone := _LLM_Agent_TimeZone(_LAAA_Clock(Row[3]))
	}
}
Test("LLM agent context: the Windows time zone, else the offset from UTC", _LAAA_TimeZones)
