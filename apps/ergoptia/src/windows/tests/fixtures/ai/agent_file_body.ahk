; tests/fixtures/ai/agent_file_body.ahk

; ==============================================================================
; MODULE: Agent File Cases
; DESCRIPTION:
; Reads the agent's shared file for the first time, which one process does
; once: a private child holds the module beside stand-ins for the file and
; its decoder.
; ==============================================================================

#Requires AutoHotkey v2.0

global _SharedDir := "C:\shared"
global _LAFB_File := ""

FSReadStrict(Path) => (_LOCH_Note(Path), "text")
JsonParse(Text) => _LAFB_File

; The smallest file the agent accepts.
_LAFB_Smallest() {
	return Map("intents", ["a"], "default_models", Map("local", "m"),
		"system1", Map("pause_ms", 1, "min_chars", 1, "max_tokens", 1, "threshold", 0.5, "prompt", "P",
			"jev", Map("question_id", "q", "instructions", "I", "criteria", Map("a", "A"))),
		"system2", Map("max_actions", 1, "max_tokens", 1, "tag", "T", "user_prefix", "U", "prompt", "P"),
		"actions", Map("note", Map("text", Map("type", "text", "max", 1))),
		"source_kinds", Map("selection", "s", "command", "c", "typing", "t"),
		"default_duration_minutes", 1, "max_tools", 1,
		"learning", Map("step", 0.1, "min_threshold", 0.1, "max_threshold", 0.9), "ics", Map("prodid", "p"))
}

_LAFB_FirstReads() {
	global _LAFB_File
	Path := "C:\shared\ai\data\agent.json"
	_LOCH_Throws(LLM_Agent_Config, ValueError, Path . ": the root must be an object.", "no table")
	_LAFB_File := Map()
	_LOCH_Throws(LLM_Agent_Config, ValueError, Path . ": intents must be a non-empty array.", "an empty table")
	Kept := _LAFB_File := _LAFB_Smallest()
	_LOCH_Take()
	_LOCH_Equal(ObjPtr(Kept), ObjPtr(LLM_Agent_Config()), "a refused file is read again")
	_LAFB_File := Map()
	_LOCH_Equal(ObjPtr(Kept), ObjPtr(LLM_Agent_Config()), "an accepted one is kept")
	_LOCH_Equal(Path, _LOCH_Take(), "and read once")
}
_LOCH_Case("reads", _LAFB_FirstReads)

_LOCH_RunAll()
