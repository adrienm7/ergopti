; tests/meta/hotstrings/engine/engine/test_repeat_private_ancestry.ahk

; ==============================================================================
; MODULE: Repeat Private Ancestry Meta Test
; DESCRIPTION:
; Static source guard for URW-001. A nonfinal private output (a programmable
; user-code result) stays in the matcher, so a later magic-key repeat can derive
; its scalar from it. The repeat Spec used to carry no IsPrivate, which published
; that scalar to metrics, the AI context and the queued events as public text.
; The engine now keeps HSE_PrivateAncestry, the repeat Spec inherits from it, and
; every buffer commit and reset owner maintains it.
;
; That a repeat inherits it, and that each output and each refusal keeps it right,
; is checked by running them (test_typed_text_rules.ahk and the owners' tests).
; Only the paths which empty the buffer are read here.
; ==============================================================================

#Requires AutoHotkey v2.0

_RPA_ResetsDropAncestry() {
	for Name, Call in Map("HSE_FeedReset", "_HSE_ForgetText(WordCaret,", "HSE_HardReset", "HSE_FeedReset(false, true)", "_HSE_ForgetFinalOutput", '_HSE_ForgetText("here",')
		Assert(InStr(_DriverFuncBody(Name), Call) > 0, Name . " empties the buffer and must drop the private ancestry with it")
	_HTT_With(() => (_HTT_Set("ab", true, true, "ab"), _HSE_ForgetText("here", false), AssertEqual("|0|0|", _HTT_Shown(), "the one function that empties the buffer drops the ancestry")))
}
Test("repeat: every buffer reset drops the private ancestry (URW-001)", _RPA_ResetsDropAncestry)
