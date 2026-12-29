; packages/services/ai/tests/windows/unit/profiles/test_profiles_bare_record.ahk

; ==============================================================================
; MODULE: LLM Profile Bare Record Tests
; DESCRIPTION:
; Reads a profile text that starts at its very first character with a record,
; without the surrounding list.
; ==============================================================================

#Requires AutoHotkey v2.0

_LPJB_FirstCharacter() {
	Profiles := LLM_ParseProfilesJSON('{"id":"a","label":"One"}')
	AssertEqual(1, Profiles.Length, "a record that opens the text is kept")
	AssertEqual("a", Profiles[1]["id"])
	AssertEqual("One", Profiles[1]["label"])
	Two := LLM_ParseProfilesJSON('{"id":"a"},{"id":"b"}')
	AssertEqual(2, Two.Length, "and so is the next one")
	AssertEqual("a", Two[1]["id"])
	AssertEqual("b", Two[2]["id"])
}
Test("LLM_ParseProfilesJSON: a record at the first character is read", _LPJB_FirstCharacter)
