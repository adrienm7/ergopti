; tests/unit/ai/ui_mutation/browser/test_browser_message_without_action.ahk

; ==============================================================================
; MODULE: Model browser message without an action
; DESCRIPTION:
; A page message that names no action is refused like any unknown one. Reading
; the key raised in the deferred timer, outside the handler's try.
; ==============================================================================

#Requires AutoHotkey v2.0

_BRWNA_Refused() {
	global _LLM_MBW_SessionEpoch, _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED
	Saved := [_LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED]
	Lines := []
	try {
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		_LOGGER_REPEAT_ENABLED := false
		Raised := ""
		try
			_LLM_MBW_RunAction(Map("name", "brwna-unknown"), _LLM_MBW_SessionEpoch)
		catch Error as Caught
			Raised := Type(Caught) . ": " . Caught.Message
		AssertEqual("", Raised, "a message without an action must not raise")
		Refusals := 0
		for Line in Lines {
			if InStr(Line, "Refused model selector action '' for an unknown row.")
				Refusals += 1
		}
		AssertEqual(1, Refusals, "it is refused and said so")
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_REPEAT_ENABLED := Saved[2]
	}
}

Test("model browser: a page message without an action is refused", _BRWNA_Refused)
