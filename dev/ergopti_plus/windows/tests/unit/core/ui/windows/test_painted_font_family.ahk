; tests/unit/core/ui/windows/test_painted_font_family.ahk

; ==============================================================================
; MODULE: Painted Font Family Tests
; DESCRIPTION:
; Gui.SetFont ignores a family that is not installed. The family named for a
; measure must be the one a Text control really holds after that same SetFont,
; read back from the control's own font.
; ==============================================================================

#Requires AutoHotkey v2.0

; The family of the font a hidden Text control holds after SetFont(, FontName).
_PFF_ControlFamily(FontName) {
	Window := Gui()
	try {
		Window.SetFont(, FontName)
		Label := Window.Add("Text", , "sample")
		; WM_GETFONT, then the LOGFONTW it was created from (face name at byte 28).
		Font := SendMessage(0x31, 0, 0, Label.Hwnd)
		LogFont := Buffer(92, 0)
		DllCall("Gdi32\GetObjectW", "Ptr", Font, "Int", 92, "Ptr", LogFont, "Int")
		return StrGet(LogFont.Ptr + 28, 32, "UTF-16")
	} finally Window.Destroy()
}

_PFF_MissingFamilyIsTheDefault() {
	Missing := "Missing Probe Family"
	Painted := FontFamily_Painted(Missing)
	AssertFalse(Painted == Missing, "a family that is not installed is never painted")
	AssertTrue(Painted != "", "the default family has a name")
	AssertEqual(_PFF_ControlFamily(Missing), Painted, "the named family is the one the control paints with")
}
Test("painted font: a missing family names the default GUI family (painted-font-family)", _PFF_MissingFamilyIsTheDefault)

; The first family of the system whose name fits a face name, "@" aliases aside.
_PFF_FirstInstalledFamily() {
	Family := ""
	OnFont(LogFont, *) {
		Face := StrGet(LogFont + 28, 32, "UTF-16")
		if (SubStr(Face, 1, 1) == "@")
			return 1
		Family := Face
		return 0
	}
	Query := Buffer(92, 0)
	NumPut("UChar", 1, Query, 23)
	Screen := DllCall("User32\GetDC", "Ptr", 0, "Ptr")
	Callback := CallbackCreate(OnFont, "F", 4)
	try DllCall("Gdi32\EnumFontFamiliesExW", "Ptr", Screen, "Ptr", Query, "Ptr", Callback, "Ptr", 0, "UInt", 0, "Int")
	finally {
		CallbackFree(Callback)
		DllCall("User32\ReleaseDC", "Ptr", 0, "Ptr", Screen, "Int")
	}
	return Family
}

_PFF_InstalledFamilyIsKept() {
	Family := _PFF_FirstInstalledFamily()
	AssertTrue(Family != "", "the system has at least one family")
	AssertEqual(Family, FontFamily_Painted(Family), "an installed family is painted as asked")
	AssertEqual(Family, _PFF_ControlFamily(Family), "positive control: the control takes it")
}
Test("painted font: an installed family is kept (painted-font-family)", _PFF_InstalledFamilyIsKept)

; A face name holds 31 characters: a longer one is cut, never written past it.
_PFF_LongNameIsCut() {
	Long := "Probe family name longer than thirty-one characters"
	AssertEqual(FontFamily_Painted("Missing Probe Family"), FontFamily_Painted(Long),
		"an overlong unknown name also paints the default family")
}
Test("painted font: an overlong name is not installed either (painted-font-family)", _PFF_LongNameIsCut)
