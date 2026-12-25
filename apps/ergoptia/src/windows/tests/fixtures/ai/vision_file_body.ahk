; tests/fixtures/ai/vision_file_body.ahk

; ==============================================================================
; MODULE: Screen Reading File Cases
; DESCRIPTION:
; Reads the screen actions' shared file for the first time, which one process
; does once: a private child holds the module beside stand-ins for the file
; and its decoder.
; ==============================================================================

#Requires AutoHotkey v2.0

global _SharedDir := "C:\shared"
global _LVFB_File := ""

FSReadStrict(Path) => (_LOCH_Note(Path), "text")
JsonParse(Text) => _LVFB_File

_LVFB_FirstReads() {
	global _LVFB_File
	Path := "C:\shared\ai\data\vision.json"
	_LOCH_Throws(LLM_Vision_Config, ValueError, Path . ": the root must be an object.", "no table")
	_LVFB_File := Map()
	_LOCH_Throws(LLM_Vision_Config, ValueError, Path . ": screen_tag must be a non-empty string.", "an empty table")
	Answer := Map("id", "a", "prompt", "P")
	_LVFB_File := Map("screen_tag", "S:", "answer_tag", "A:", "image_mime", "image/png", "read_prompt", "R", "max_image_edge", 1,
		"read_max_tokens", 1, "answer_max_tokens", 1, "default_models", Map(), "answers", [Answer], "error_answers", [Answer])
	_LOCH_Take()
	_LOCH_Equal(ObjPtr(_LVFB_File), ObjPtr(LLM_Vision_Config()), "a refused file is read again")
	Kept := _LVFB_File, _LVFB_File := Map()
	_LOCH_Equal(ObjPtr(Kept), ObjPtr(LLM_Vision_Config()), "an accepted one is kept")
	_LOCH_Equal(Path, _LOCH_Take(), "and read once")
}
_LOCH_Case("reads", _LVFB_FirstReads)

_LOCH_RunAll()
