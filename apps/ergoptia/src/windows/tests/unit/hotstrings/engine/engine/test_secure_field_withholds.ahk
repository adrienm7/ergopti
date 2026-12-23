; tests/unit/hotstrings/engine/engine/test_secure_field_withholds.ahk

; ==============================================================================
; MODULE: No Expansion in a Password Field (Windows)
; DESCRIPTION:
; A hotstring used to expand inside a password on Windows, where macOS and Linux
; withhold it. The gate is asked when an expansion fires: a password manager, a
; password field and a control whose last field read was one withhold it; a field
; nobody read yet does not (secure-field-withholds).
; ==============================================================================

#Requires AutoHotkey v2.0

_SFW_Never(Self, *) {
	return false
}

_SFW_Always(Self, *) {
	return true
}

_SFW_Unknown(Self, Hwnd, &Conclusive) {
	Conclusive := false
	return false
}

; A native edit field, with or without ES_PASSWORD.
_SFW_Native(Password, Self, Hwnd, &Conclusive) {
	Conclusive := true
	return Password
}

; Runs Body with the detector's three reads replaced and its state restored.
_SFW_With(SecureApp, Detect, Body) {
	global SFD_PASSWORD_LATCH
	SavedLatch := SFD_PASSWORD_LATCH
	SFD_PASSWORD_LATCH := 0
	WithDetect() => _AAG_WithFn(SFD_DetectNative, Detect, Body)
	WithLater() => _AAG_WithFn(SFD_ReadFieldLater, _SFW_Never, WithDetect)
	try _AAG_WithFn(SFD_IsSecureAppWindow, SecureApp, WithLater)
	finally SFD_PASSWORD_LATCH := SavedLatch
}

_SFW_KnownFields() {
	_SFW_With(_SFW_Never, _SFW_Native.Bind(true),
		() => AssertTrue(SFD_WithholdsExpansion(4242), "a password edit withholds"))
	_SFW_With(_SFW_Never, _SFW_Native.Bind(false),
		() => AssertFalse(SFD_WithholdsExpansion(4242), "an ordinary edit does not"))
	_SFW_With(_SFW_Always, _SFW_Native.Bind(false),
		() => AssertTrue(SFD_WithholdsExpansion(4242), "a password manager withholds in every field"))
	_SFW_With(_SFW_Never, _SFW_Native.Bind(true),
		() => AssertFalse(SFD_WithholdsExpansion(0), "no focused control is no password field"))
}
Test("secure field: a known password field or application withholds an expansion (secure-field-withholds)",
	_SFW_KnownFields)

_SFW_UnknownFields() {
	Check() {
		Generation := SFD_FocusSnapshot().Generation
		AssertFalse(SFD_WithholdsExpansion(4242), "an unread field keeps the hotstrings working")
		SFD_CommitFieldVerdict(4242, true, Generation, "")
		AssertFalse(SFD_WithholdsExpansion(4242), "the fail-closed verdict of the AI is no reading")
		SFD_CommitFieldVerdict(4242, true, Generation, "fixture:password")
		AssertTrue(SFD_WithholdsExpansion(4242), "a password read by the worker withholds")
		AssertFalse(SFD_WithholdsExpansion(4343), "but not in another control")
		SFD_InvalidateFocus()
		AssertTrue(SFD_WithholdsExpansion(4242),
			"another field of that control is unread: the last one read was a password")
		SFD_CommitFieldVerdict(4242, false, SFD_FocusSnapshot().Generation, "fixture:text")
		AssertFalse(SFD_WithholdsExpansion(4242), "until it is read as ordinary text")
		SFD_InvalidateFocus()
	}
	_SFW_With(_SFW_Never, _SFW_Unknown, Check)
}
Test("secure field: an unread field expands unless the last one read was a password (secure-field-withholds)",
	_SFW_UnknownFields)

_SFW_DispatchRefuses() {
	global _HSE_SecureFieldProbe, _SendHook, HSE_Buffer
	SavedProbe := _HSE_SecureFieldProbe
	SavedHook := _SendHook
	SavedBuffer := HSE_Buffer
	Sent := []
	try {
		_SendHook := (Name, *) => (Sent.Push(Name), true)
		_HSE_SecureFieldProbe := () => true
		HSE_Buffer := "tst"
		Called := false
		Raw := {RawCallback: true, Trigger: "tst", Category: "fixture", Section: "fixture",
			Callback: (*) => (Called := true, {Ok: true, Bs: 3, Ins: "x"})}
		AssertFalse(HSE_DispatchMatch(Raw, ""), "a raw entry is refused")
		AssertFalse(Called, "before its callback runs")
		Plain := {Trigger: "tst", Replacement: "test", Length: 3, OnlyText: true}
		AssertFalse(HSE_DispatchMatch(Plain, ""), "a plain entry is refused")
		AssertEqual(0, Sent.Length, "nothing is typed into the password")
		AssertEqual("tst", HSE_Buffer, "and the typed text is left as it is")
	} finally {
		_HSE_SecureFieldProbe := SavedProbe
		_SendHook := SavedHook
		HSE_Buffer := SavedBuffer
	}
}
Test("secure field: the dispatcher refuses every kind of expansion there (secure-field-withholds)",
	_SFW_DispatchRefuses)
