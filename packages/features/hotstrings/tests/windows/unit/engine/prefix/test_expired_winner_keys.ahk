; tests/unit/hotstrings/engine/prefix/test_expired_winner_keys.ahk

; ==============================================================================
; MODULE: A Hotstring Typed Too Slowly, Key by Key (hcd-1-expired-winner)
; DESCRIPTION:
; A hotstring whose delay is over fires nothing, and nothing else rewrites its
; word on that key: neither the reminder nor the dictionary. Typography still
; writes the typed character. Typed through the watcher's real callback.
; ==============================================================================

#Requires AutoHotkey v2.0

; The letters before the end character were typed Ago milliseconds ago.
_XWK_TypedAgo(Letters, Ago) {
	global LastSentCharacterKeyTime, LastSentCharacterKeyComplex
	LastSentCharacterKeyTime := Map(), LastSentCharacterKeyComplex := Map()
	for Letter in StrSplit(Letters)
		LastSentCharacterKeyTime[Letter] := A_TickCount - Ago, LastSentCharacterKeyComplex[Letter] := false
}

; Runs Body, then gives back the typing times it changed.
_XWK_WithTimes(Body) {
	global LastSentCharacterKeyTime, LastSentCharacterKeyComplex
	Times := LastSentCharacterKeyTime, Complex := LastSentCharacterKeyComplex
	try return Body.Call()
	finally LastSentCharacterKeyTime := Times, LastSentCharacterKeyComplex := Complex
}

; What the buffer holds and how many words the word engine is asked about, « tres » typed Ago ms before the space.
_XWK_Typed(Ago, WithHotstring := true) {
	Body(Trial) {
		if WithHotstring
			CreateHotstring("C", "tres", "TRES", Map("TimeActivationSeconds", 0.5))
		_DLT_Type("tres")
		_XWK_TypedAgo("tres", Ago)
		_DLT_Type(" ")
		Result := HSE_Buffer . "|" . (Trial.Corrections.Length + Trial.Learned.Length)
	}
	Result := ""
	_XWK_WithTimes(() => _DLT_With(Body))
	return Result
}

_XWK_Dictionary() {
	AssertExact("TRES |0", _XWK_Typed(0), "in time, the hotstring writes its text")
	AssertExact("tres |0", _XWK_Typed(5000), "too late, the word stays as typed: the dictionary is not asked")
	AssertExact("tres |1", _XWK_Typed(5000, false), "without the hotstring, it is asked")
}
Test("expired winner keys: the dictionary leaves the word of a hotstring typed too slowly (hcd-1-expired-winner)", _XWK_Dictionary)

; What the reminder does of « rendez-vous » when Trigger, typed too slowly, ends it:
; the notices shown, then the edits made.
_XWK_Reminded(Mode, Trigger) {
	Body(World) {
		CreateHotstring("?C", Trigger, "VOUS", Map("TimeActivationSeconds", 0.5))
		_HRT_Type(World, " ")
		ResetHotstringRecorders(), World.Notices.Length := 0
		_HRT_Type(World, "rendez-vous")
		_XWK_TypedAgo("vous", 5000)
		_HRT_Type(World, " ")
		Result := World.Notices.Length . " " . _HRT_Bursts()
	}
	Result := ""
	_XWK_WithTimes(() => _HRT_With(Body, Mode))
	return Result
}

_XWK_Reminder() {
	AssertExact("1 0", _XWK_Reminded("reminder", "zz"), "no hotstring ends here: the short one is named")
	AssertExact("0 0", _XWK_Reminded("reminder", "vous"), "a hotstring typed too slowly ends the word: nothing is named")
}
Test("expired winner keys: the reminder leaves the word of a hotstring typed too slowly (hcd-1-expired-winner)", _XWK_Reminder)

_XWK_StrictReminder() {
	AssertExact("1 1", _XWK_Reminded("strict", "zz"), "no hotstring ends here: the text is erased")
	AssertExact("0 0", _XWK_Reminded("strict", "vous"), "a hotstring typed too slowly ends the word: nothing is erased")
}
Test("expired winner keys: the strict reminder erases no word of a hotstring typed too slowly (hcd-1-expired-winner)", _XWK_StrictReminder)

; The typed apostrophe is written as the typography wants it, hotstring or not.
_XWK_Typography() {
	Body(Screen) {
		CreateHotstring("*?C", "l'", "LE", Map("TimeActivationSeconds", 0.5))
		Screen.Type("l")
		_XWK_TypedAgo("l", 5000)
		AssertExact("l’", Screen.Type("'"), "as on macOS")
	}
	_XWK_WithTimes(() => _TypographyWith(Body))
}
Test("expired winner keys: the typography still writes the typed character (hcd-1-expired-winner)", _XWK_Typography)
