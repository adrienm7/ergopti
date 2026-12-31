; tests/unit/hotstrings/engine/expander/test_transient_specs.ahk

; ==============================================================================
; MODULE: Edits Made As Hotstrings
; DESCRIPTION:
; The result of a sum and the space after the magic key are typed by the hotstring
; dispatcher, as a hotstring no list holds: what each hands over, how its use is
; counted, and Enter when the field typed in is no longer known.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the dispatcher and the statistics read of an edit.
_ETS_Read(Spec) {
	Read := _ResolveFireHType(Spec)
	for Name in ["Star", "InWord", "CaseSensitive", "OnlyText", "FinalResult", "KeepsUndo", "IsPrivate"]
		Read .= " " . Name . "=" . Spec.%Name%
	return Read
}

_ETS_HandedOver() {
	global HSE_Buffer
	Sum(Screen) {
		HSE_Buffer := "2*3="
		AssertExact("star Star=1 InWord=1 CaseSensitive=1 OnlyText=1 FinalResult=0 KeepsUndo=1 IsPrivate=0", _ETS_Read(TypedSum_Spec("=")),
			"typed at once, inside a word, as written, and nothing private")
	}
	_TypedSumWith(Sum)
	Space(Screen) {
		HSE_Buffer := "Facebook ,"
		AssertExact("star Star=1 InWord=1 CaseSensitive=1 OnlyText=1 FinalResult=0 KeepsUndo=0 IsPrivate=0", _ETS_Read(MagicKeySpace_Spec(",")),
			"the same, and Backspace gives nothing back")
	}
	_MagicSpaceWith(Space)
}
Test("(transient-specs) what an edit made as a hotstring hands over", _ETS_HandedOver)

_ETS_EnterElsewhere() {
	Check(Screen) {
		Screen.Type("fb★")
		Sent := _Stub_RecordedSends.Length
		Owned := _HUI_With([[WIGetFocusedControlToken, () => 0]], () => HotstringCompleteEndKey("`n"))
		AssertExact(0, Owned, "Enter is the application's when the field is unknown")
		AssertExact(Sent, _Stub_RecordedSends.Length, "and nothing is typed there")
	}
	_MagicSpaceWith(Check)
}
Test("(transient-specs) Enter reaches a field the driver no longer knows", _ETS_EnterElsewhere)
