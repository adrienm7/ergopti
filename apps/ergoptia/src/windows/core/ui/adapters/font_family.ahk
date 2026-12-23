; core/ui/adapters/font_family.ahk

; ==============================================================================
; MODULE: Painted Font Family
; DESCRIPTION:
; Names the family a Text control really paints with.
;
; FEATURES & RATIONALE:
; 1. Gui.SetFont ignores a family that is not installed and keeps the default GUI
;    font, while CreateFont takes any name and lets GDI substitute another. A
;    text measured with that one was cut where the painted font is wider.
; 2. The question asked to GDI is the one SetFont asks, so both agree.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Font family =======
; ==============================
; ==============================

; @param {String} FontName The family given to Gui.SetFont.
; @returns {String} FontName when it is installed, else the default GUI family.
FontFamily_Painted(FontName) {
	static DEFAULT_CHARSET := 1, DEFAULT_GUI_FONT := 17
	static LOGFONT_BYTES := 92, CHARSET_OFFSET := 23, FACE_OFFSET := 28, FACE_CHARS := 32
	LogFont := Buffer(LOGFONT_BYTES, 0)
	NumPut("UChar", DEFAULT_CHARSET, LogFont, CHARSET_OFFSET)
	StrPut(SubStr(FontName, 1, FACE_CHARS - 1), LogFont.Ptr + FACE_OFFSET, FACE_CHARS, "UTF-16")
	Installed := false
	OnFamily(*) {
		Installed := true
		return 0
	}
	DeviceContext := DllCall("User32\GetDC", "Ptr", 0, "Ptr")
	if !DeviceContext
		return FontName
	Callback := CallbackCreate(OnFamily, "F", 4)
	try DllCall("Gdi32\EnumFontFamiliesExW", "Ptr", DeviceContext, "Ptr", LogFont,
		"Ptr", Callback, "Ptr", 0, "UInt", 0, "Int")
	finally {
		CallbackFree(Callback)
		DllCall("User32\ReleaseDC", "Ptr", 0, "Ptr", DeviceContext, "Int")
	}
	if Installed
		return FontName
	StockFont := DllCall("Gdi32\GetStockObject", "Int", DEFAULT_GUI_FONT, "Ptr")
	if DllCall("Gdi32\GetObjectW", "Ptr", StockFont, "Int", LOGFONT_BYTES, "Ptr", LogFont, "Int") != LOGFONT_BYTES
		return FontName
	return StrGet(LogFont.Ptr + FACE_OFFSET, FACE_CHARS, "UTF-16")
}
