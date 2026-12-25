; tests/fixtures/ai/live_config_body.ahk

; ==============================================================================
; MODULE: Live Mode Settings Cases
; DESCRIPTION:
; Reads live.json for the first time, which one process does once: a private
; child holds the module beside stand-ins for the file and its decoder.
; ==============================================================================

#Requires AutoHotkey v2.0

global _SharedDir := "C:\shared"
global _LLCF_File := ""

FSReadStrict(Path) => (_LOCH_Note("read " . Path), "text")
JsonParse(Text) => (_LOCH_Note("decode " . Text), _LLCF_File)
LLM_Option_TryNormalize(Key, Value, &Normalized) => (Normalized := Value, Value <= 1000)

_LLCF_FirstReads() {
	global _LLCF_File
	Path := "C:\shared\ai\data\live.json"
	_LLCF_File := ""
	_LOCH_Throws(LLM_Live_Config, ValueError, Path . ": live.json is missing or not JSON.", "no table")
	_LLCF_File := Map("debounce_ms", 1001, "min_words", 3)
	_LOCH_Throws(LLM_Live_Config, ValueError, Path . ": debounce_ms must be an integer the debounce setting accepts.",
		"a debounce past the setting's bounds")
	_LOCH_Take()
	_LLCF_File := Map("debounce_ms", 90, "min_words", 3, "note", "more")
	Config := LLM_Live_Config()
	_LOCH_Equal("read " . Path . " | decode text", _LOCH_Take(), "a refused file is read again")
	_LOCH_Equal(90, Config["debounce_ms"], "the debounce")
	_LOCH_Equal(3, Config["min_words"], "the word floor")
	_LOCH_Equal(2, Config.Count, "and nothing else of the file")
	_LOCH_Equal(ObjPtr(Config), ObjPtr(LLM_Live_Config()), "then the same table serves")
	_LOCH_Equal("", _LOCH_Take(), "without the file")
}
_LOCH_Case("reads", _LLCF_FirstReads)

_LLCF_AtRest() {
	global _LLM_Live
	_LOCH_Equal(false, _LLM_Live["active"], "live mode is off until it is asked for")
	_LOCH_Equal("|0", _LLM_Live["profile_id"] . "|" . _LLM_Live["num_predictions"], "with no prompt and no count")
}
_LOCH_Case("rest", _LLCF_AtRest)

_LOCH_RunAll()
