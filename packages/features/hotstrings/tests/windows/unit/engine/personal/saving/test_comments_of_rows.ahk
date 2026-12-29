; tests/unit/hotstrings/engine/personal/saving/test_comments_of_rows.ahk

; ==============================================================================
; MODULE: The Comments A Changed Or Removed Row Leaves
; DESCRIPTION:
; Only what follows the value of a hotstring is its comment. A text that holds
; no hotstring gives none: its words never reach the user's file a second time.
; ==============================================================================

#Requires AutoHotkey v2.0

; Texts that assign nothing, each with a number sign.
_PCR_NoRows() => ["# note", "word # note", "[[a]] # note"]

_PCR_Removed() {
	AssertExact(" # note", _PersonalTomlRetiredRowComment(_PSV_Line("x") . " # note"), "a removed row leaves its comment")
	for Text in _PCR_NoRows()
		AssertExact("", _PersonalTomlRetiredRowComment(Text), "a text that is no row has no comment to leave: " . Text)
}
Test("personal save: only a row leaves a comment when it is removed (personal-comments-of-rows)", _PCR_Removed)

_PCR_Changed() {
	Changed(Text) => _PersonalTomlRenderEntry(_PSV_Row("x", "z"), { Text: Text, Value: Map() })
	AssertExact(_PSV_Line("x", "z") . " # note", Changed(_PSV_Line("x") . " # note"), "a changed row keeps its comment")
	for Text in _PCR_NoRows()
		AssertExact(_PSV_Line("x", "z"), Changed(Text), "nothing is copied from a text that is no row: " . Text)
}
Test("personal save: a changed row copies only its own comment (personal-comments-of-rows)", _PCR_Changed)
