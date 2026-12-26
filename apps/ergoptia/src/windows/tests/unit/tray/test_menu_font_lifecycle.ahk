; tests/unit/tray/test_menu_font_lifecycle.ahk

; ==============================================================================
; MODULE: Tray Menu Font Lifecycle Tests
; DESCRIPTION:
; Drives the state tray/adapters/menu_font.ahk keeps between openings: what a
; rebuild forgets, which popups an opening converts, how a change of font
; remeasures and gives rows back, how a refused face is remembered, and which
; handlers answer before and after uninstalling.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with a fresh module state and the given reading font.
_TMFL_With(Font, Body) {
	global _TrayMenuFont, _ReadingPrefsValues
	SavedState := _TrayMenuFont, SavedPrefs := _ReadingPrefsValues
	_TrayMenuFont := 0
	_TMFL_SetFont(Font)
	try {
		TrayMenuFont_Init()
		Body()
	} finally {
		TrayMenuFont_Uninstall()
		if IsObject(_TrayMenuFont) && _TrayMenuFont.Font
			DllCall("gdi32\DeleteObject", "ptr", _TrayMenuFont.Font)
		_TrayMenuFont := SavedState
		_ReadingPrefsValues := SavedPrefs
	}
}

_TMFL_SetFont(Font) {
	global _ReadingPrefsValues
	_ReadingPrefsValues := Map(ConfigLeaf.READING_FONT, Font,
		ConfigLeaf.READING_SPACING, ReadingPrefs_Default(ConfigLeaf.READING_SPACING))
}

_TMFL_Menu() {
	M := Menu()
	M.Add("&One", (*) => 0)
	M.Add("A && &Two", (*) => 0)
	return M
}

_TMFL_OwnerDrawn(M, Position := 0) {
	return (_TrayMenuFont_ReadItem(M.Handle, Position).Type & 0x100) != 0
}

_TMFL_Open(Handle) {
	global TRAY_MENU_FONT_WM_INITMENUPOPUP
	return TrayMenuFont_OnInitPopup(Handle, 0, TRAY_MENU_FONT_WM_INITMENUPOPUP, A_ScriptHwnd)
}





; ==================================
; ==================================
; ======= 2/ Opening a popup =======
; ==================================
; ==================================

_TMFL_TraySubmenuIsConverted() {
	Sub := _TMFL_Menu()
	A_TrayMenu.Add("tmfl parent", Sub)
	try {
		_TMFL_Open(Sub.Handle)
		AssertTrue(_TMFL_OwnerDrawn(Sub), "a submenu of the tray is drawn in the reading font")
		AssertTrue(_TrayMenuFont.Font != 0)
		; A submenu attached after the tree was walked is found on the next opening.
		Late := _TMFL_Menu()
		Sub.Add("late", Late)
		_TMFL_Open(Late.Handle)
		AssertTrue(_TMFL_OwnerDrawn(Late), "a deferred submenu is drawn alike")
		_TMFL_SetFont(ReadingPrefs_Default(ConfigLeaf.READING_FONT))
		_TMFL_Open(Sub.Handle)
		AssertFalse(_TMFL_OwnerDrawn(Sub), "back to the default font, the rows are Windows' again")
		AssertFalse(_TrayMenuFont.MenuTokens.Has(Sub.Handle))
		AssertFalse(_TrayMenuFont.MenuFaces.Has(Sub.Handle))
		AssertTrue(_TrayMenuFont.MenuTokens.Has(Late.Handle), "another popup waits for its own opening")
	} finally A_TrayMenu.Delete("tmfl parent")
}
Test("tray menu font: opening a tray popup converts it and the default gives it back",
	(*) => _TMFL_With("dyslexic", _TMFL_TraySubmenuIsConverted))

_TMFL_DefaultFontReadsNothing() {
	global _TrayMenuFont
	Sub := _TMFL_Menu()
	_TrayMenuFont.TrayHandles := Map()
	_TMFL_Open(Sub.Handle)
	AssertEqual(0, _TrayMenuFont.TrayHandles.Count, "the tray tree is not even walked")
	AssertFalse(_TMFL_OwnerDrawn(Sub))
}
Test("tray menu font: the default font costs no menu read",
	(*) => _TMFL_With("default", _TMFL_DefaultFontReadsNothing))

_TMFL_ForeignRowsAndRemeasure() {
	global _TrayMenuFont
	M := _TMFL_Menu()
	_TrayMenuFont_WriteItem(M.Handle, 0, _TrayMenuFont_ReadItem(M.Handle, 0).Type, 999999)
	Face := _TrayMenuFont_Face("dyslexic")
	AssertEqual(1, TrayMenuFont_ConvertPopup(M.Handle, Face), "a row carrying foreign data is left to Windows")
	AssertFalse(_TMFL_OwnerDrawn(M, 0))
	AssertEqual(999999, _TrayMenuFont_ReadItem(M.Handle, 0).Data)
	Token := _TrayMenuFont_ReadItem(M.Handle, 1).Data
	Items := _TrayMenuFont.Items.Count
	Other := _TrayMenuFont_Face("hyperlegible")
	AssertEqual(1, TrayMenuFont_ConvertPopup(M.Handle, Other))
	AssertEqual(Other.Family, _TrayMenuFont.MenuFaces[M.Handle], "the rows are remembered in the new face")
	AssertEqual(Token, _TrayMenuFont_ReadItem(M.Handle, 1).Data, "an owned row keeps its token")
	AssertEqual(Items, _TrayMenuFont.Items.Count)
	M.Delete("2&")
	AssertEqual(0, TrayMenuFont_ConvertPopup(M.Handle, Other))
	AssertFalse(_TrayMenuFont.Items.Has(Token), "a removed row is forgotten")
}
Test("tray menu font: foreign rows are left alone and a new face remeasures owned rows",
	(*) => _TMFL_With("dyslexic", _TMFL_ForeignRowsAndRemeasure))

_TMFL_Mnemonics() {
	M := _TMFL_Menu()
	AssertEqual("", TrayMenuFont_OnMenuChar(Ord("o"), M.Handle, 0x120, 0), "an unconverted popup is Windows'")
	TrayMenuFont_ConvertPopup(M.Handle, _TrayMenuFont_Face("dyslexic"))
	AssertEqual(1, TrayMenuFont_MnemonicPosition(M.Handle, "t"), "an escaped && is no mnemonic")
	AssertEqual(-1, TrayMenuFont_MnemonicPosition(M.Handle, " "))
	AssertEqual("", TrayMenuFont_OnMenuChar(Ord("z"), M.Handle, 0x120, 0), "an unknown key is left to Windows")
	AssertEqual((2 << 16) | 0, TrayMenuFont_OnMenuChar(0x20000 | Ord("o"), M.Handle, 0x120, 0),
		"the key is the low word of wParam")
}
Test("tray menu font: a mnemonic skips escaped ampersands and unknown keys",
	(*) => _TMFL_With("dyslexic", _TMFL_Mnemonics))





; =====================================
; =====================================
; ======= 3/ Rebuild and faces ========
; =====================================
; =====================================

_TMFL_InstallForgets() {
	global _TrayMenuFont
	Kept := _TMFL_Menu(), Gone := Menu()
	Gone.Add("row", (*) => 0)
	Face := _TrayMenuFont_Face("dyslexic")
	_TrayMenuFont_Handle(Face.Family)
	TrayMenuFont_ConvertPopup(Kept.Handle, Face)
	TrayMenuFont_ConvertPopup(Gone.Handle, Face)
	GoneHandle := Gone.Handle
	GoneToken := _TrayMenuFont.MenuTokens[GoneHandle][1]
	_TrayMenuFont.TrayHandles[1] := true
	Gone := 0
	AssertTrue(TrayMenuFont_Install())
	AssertEqual(0, _TrayMenuFont.TrayHandles.Count)
	AssertEqual("", _TrayMenuFont.FontKey, "the font is rebuilt at the next opening")
	AssertFalse(_TrayMenuFont.MenuTokens.Has(GoneHandle), "a destroyed menu is forgotten")
	AssertFalse(_TrayMenuFont.MenuFaces.Has(GoneHandle))
	AssertFalse(_TrayMenuFont.Items.Has(GoneToken))
	AssertTrue(_TrayMenuFont.MenuTokens.Has(Kept.Handle), "a living menu is kept")
	AssertEqual(2, _TrayMenuFont.Items.Count)
}
Test("tray menu font: a rebuild forgets destroyed menus, the tree and the font",
	(*) => _TMFL_With("dyslexic", _TMFL_InstallForgets))

_TMFL_UninitialisedAnswersNothing() {
	global _TrayMenuFont
	Saved := _TrayMenuFont
	_TrayMenuFont := 0
	try {
		AssertFalse(TrayMenuFont_Install())
		AssertEqual("", _TMFL_Open(A_TrayMenu.Handle))
		AssertEqual("", TrayMenuFont_OnMenuChar(Ord("a"), A_TrayMenu.Handle, 0x120, 0))
		Data := Buffer(64, 0)
		NumPut("uint", 1, Data)
		AssertEqual("", TrayMenuFont_OnMeasureItem(0, Data.Ptr, 0x2C, 0))
		AssertEqual("", TrayMenuFont_OnDrawItem(0, Data.Ptr, 0x2B, 0))
	} finally _TrayMenuFont := Saved
}
Test("tray menu font: before initialisation every message is left alone", _TMFL_UninitialisedAnswersNothing)

_TMFL_RefusedFaceIsRemembered() {
	global _TrayMenuFont
	AssertEqual(0, _TrayMenuFont_Face("no_such_font"))
	AssertTrue(_TrayMenuFont.Refused.Has("no_such_font"))
	Reason := _TrayMenuFont.Refused["no_such_font"]
	AssertTrue(InStr(Reason, "no_such_font") > 0, "the reason names the font")
	_TrayMenuFont.Faces := 0
	AssertEqual(0, _TrayMenuFont_Face("no_such_font"))
	AssertEqual(0, _TrayMenuFont.Faces, "a refused font is not looked up again")
	_TrayMenuFont.Faces := Map("broken", Map("file", "absent/face.ttf", "family", "Absent"))
	AssertEqual(0, _TrayMenuFont_Face("broken"), "a missing face file")
	AssertContains(_TrayMenuFont.Refused["broken"], "face.ttf", "the reason names the missing file")
	AssertEqual(0, _TrayMenuFont.Loaded.Count)
}
Test("tray menu font: an unknown or missing face is refused once with its reason",
	(*) => _TMFL_With("dyslexic", _TMFL_RefusedFaceIsRemembered))

; The drawing objects this process owns.
_TMFL_GdiObjects() {
	static GR_GDIOBJECTS := 0
	return DllCall("GetGuiResources", "ptr", DllCall("GetCurrentProcess", "ptr"), "uint", GR_GDIOBJECTS, "uint")
}

_TMFL_FontHandles() {
	First := _TrayMenuFont_Handle("Arial")
	AssertEqual(First, _TrayMenuFont_Handle("Arial"), "one font per family")
	Check := _TrayMenuFont.CheckFont
	LogFont := Buffer(92, 0)
	AssertTrue(DllCall("gdi32\GetObjectW", "ptr", Check, "int", 92, "ptr", LogFont, "int") > 0)
	AssertEqual("Marlett", StrGet(LogFont.Ptr + 28, 32, "UTF-16"), "the classic check mark's face")
	AssertEqual(2, NumGet(LogFont, 23, "uchar"), "a symbol font")
	Second := _TrayMenuFont_Handle("Courier New")
	AssertTrue(Second != First)
	; Windows keeps the handle of a deleted font for its own reuse, so its type may still
	; read as a font there: only a leak makes the process own more objects each time.
	Before := _TMFL_GdiObjects()
	AssertTrue(DllCall("gdi32\GetObjectType", "ptr", First, "uint") == 0 || Before > 0,
		"the replaced font is deleted, or its deletion can be counted")
	loop 20
		_TrayMenuFont_Handle("Arial"), _TrayMenuFont_Handle("Courier New")
	AssertTrue(_TMFL_GdiObjects() - Before < 20, "forty replaced fonts are deleted")
	AssertEqual(Check, _TrayMenuFont.CheckFont)
}
Test("tray menu font: a family's font is kept until another replaces it",
	(*) => _TMFL_With("dyslexic", _TMFL_FontHandles))

_TMFL_Send(Handle) {
	global TRAY_MENU_FONT_WM_INITMENUPOPUP
	DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", TRAY_MENU_FONT_WM_INITMENUPOPUP, "ptr", Handle, "ptr", 0)
}

_TMFL_HandlerOrderIsLast() {
	global TRAY_MENU_FONT_WM_INITMENUPOPUP
	Sub := _TMFL_Menu()
	A_TrayMenu.Add("tmfl order", Sub)
	Seen := []
	Population(wParam, lParam, Msg, Hwnd) {
		Seen.Push(_TMFL_OwnerDrawn(Sub))
	}
	OnMessage(TRAY_MENU_FONT_WM_INITMENUPOPUP, Population)
	try {
		TrayMenuFont_Install()
		_TMFL_Send(Sub.Handle)
		AssertEqual(1, Seen.Length)
		AssertFalse(Seen[1], "the handler registered before the install runs before the conversion")
		AssertTrue(_TMFL_OwnerDrawn(Sub))
		TrayMenuFont_Uninstall()
		TrayMenuFont_ConvertPopup(Sub.Handle, 0)
		_TMFL_Send(Sub.Handle)
		AssertFalse(_TMFL_OwnerDrawn(Sub), "uninstalled, an opening converts nothing")
	} finally {
		OnMessage(TRAY_MENU_FONT_WM_INITMENUPOPUP, Population, 0)
		A_TrayMenu.Delete("tmfl order")
	}
}
Test("tray menu font: the popup handler runs last, and not at all once uninstalled",
	(*) => _TMFL_With("dyslexic", _TMFL_HandlerOrderIsLast))
