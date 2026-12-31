; tests/unit/tray/test_menu_font_answers.ahk

; ==============================================================================
; MODULE: Tray Menu Font Answers
; DESCRIPTION:
; What tray/adapters/menu_font.ahk registers, says and refuses: the four menu
; messages it handles and gives back, the lines of its initialization, the theme
; a rebuild closes, the font it asks of GDI and every refusal on the way, and a
; popup whose font cannot be made, which keeps the system font.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================================
; ==============================================
; ======= 1/ Messages and initialization =======
; ==============================================
; ==============================================

; The recorded OnMessage calls of one message.
_MFA_Of(Calls, Message) {
	Found := []
	for Args in Calls
		if Args[1] == Message
			Found.Push(Args)
	return Found
}

_MFA_MessagesAreHandledAndGivenBack() {
	global _TrayMenuFont, _ReadingPrefsValues
	SavedState := _TrayMenuFont, SavedPrefs := _ReadingPrefsValues
	_TrayMenuFont := 0
	_TMFL_SetFont(ReadingPrefs_Default(ConfigLeaf.READING_FONT))
	try {
		Lines := []
		Calls := _MSC_Recorded(OnMessage, () => Lines := _MWT_Logged(TrayMenuFont_Init))
		for Pair in [[0x2C, TrayMenuFont_OnMeasureItem], [0x2B, TrayMenuFont_OnDrawItem],
				[0x120, TrayMenuFont_OnMenuChar]] {
			Found := _MFA_Of(Calls, Pair[1])
			AssertEqual(1, Found.Length, Format("message 0x{:X} is handled", Pair[1]))
			AssertTrue(Found[1][2] == Pair[2])
		}
		Popup := _MFA_Of(Calls, 0x117)
		AssertEqual(2, Popup.Length, "the popup handler is removed, then added last")
		AssertEqual(0, Popup[1][3])
		AssertEqual(1, Popup[2][3], "after the others, one thread at a time")
		AssertEqual(1, _MWT_Count(Lines, "[START] [TrayMenuFont]", "Preparing the tray menu's reading font"))
		AssertEqual(1, _MWT_Count(Lines, "[SUCCESS] [TrayMenuFont]", "Tray menu font ready ("))
		Lines := _MWT_Logged(() => AssertFalse(TrayMenuFont_Init()))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuFont]", "twice; the second call is refused."))
		Calls := _MSC_Recorded(OnMessage, TrayMenuFont_Uninstall)
		for Message in [0x117, 0x2C, 0x2B, 0x120] {
			Found := _MFA_Of(Calls, Message)
			AssertEqual(1, Found.Length, Format("message 0x{:X} is given back", Message))
			AssertEqual(0, Found[1][3])
		}
	} finally {
		TrayMenuFont_Uninstall()
		_TrayMenuFont := SavedState
		_ReadingPrefsValues := SavedPrefs
	}
}
Test("tray menu font answers: the four menu messages are handled, then given back, and said",
	_MFA_MessagesAreHandledAndGivenBack)

_MFA_RebuildClosesTheTheme() {
	global _TrayMenuFont
	_TrayMenuFont.Theme := 0x7777, _TrayMenuFont.ThemeOpened := true
	_TrayMenuFont.MenuTokens[0x1] := [987654]
	Close := _MSC_Target("uxtheme", "CloseThemeData")
	Calls := _MSC_Recorded(DllCall, TrayMenuFont_Install, (Args) => _MSC_Is(Args, Close) ? { Value: 0 } : 0)
	Closed := _MSC_Only(Calls, Close)
	AssertEqual(1, Closed.Length, "a rebuild closes the theme it opened")
	AssertEqual(0x7777, Closed[1][3])
	AssertEqual(0, _TrayMenuFont.Theme)
	AssertFalse(_TrayMenuFont.ThemeOpened, "the next row opens the theme again")
	AssertFalse(_TrayMenuFont.MenuTokens.Has(0x1), "a destroyed menu whose rows were never kept is forgotten")
}
Test("tray menu font answers: a rebuild closes the theme and forgets a destroyed menu",
	(*) => _TMFL_With("dyslexic", _MFA_RebuildClosesTheTheme))





; ===========================
; ===========================
; ======= 2/ The font =======
; ===========================
; ===========================

_MFA_FontIsTheMenuFontInTheFace() {
	global _TrayMenuFont
	Spi := _MSC_Target("user32", "SystemParametersInfoW")
	Handle := 0
	All := _MSC_Recorded(DllCall, () => Handle := _TrayMenuFont_Handle("Tahoma"))
	Calls := _MSC_Only(All, Spi), Copies := _MSC_Only(All, _MSC_Target("kernel32", "RtlMoveMemory"))
	AssertEqual(92, Copies[1][7], "a LOGFONTW is copied, and no more")
	AssertEqual(1, Calls.Length)
	AssertEqual(0x29, Calls[1][3], "SPI_GETNONCLIENTMETRICS")
	AssertEqual(504, Calls[1][5], "the Vista NONCLIENTMETRICSW size")
	AssertEqual(504, NumGet(Calls[1][7], 0, "uint"), "cbSize is set")
	Metrics := Calls[1][7]
	LogFont := Buffer(92, 0)
	AssertTrue(DllCall("gdi32\GetObjectW", "ptr", Handle, "int", 92, "ptr", LogFont, "int") > 0)
	AssertEqual("Tahoma", StrGet(LogFont.Ptr + 28, 32, "UTF-16"), "the face's family")
	AssertEqual(NumGet(Metrics, 224, "int"), NumGet(LogFont, 0, "int"), "the menu font's height")
	AssertEqual(NumGet(Metrics, 224 + 16, "int"), NumGet(LogFont, 16, "int"), "and its weight")
}
Test("tray menu font answers: the font is the system menu font in the face's family",
	(*) => _TMFL_With("dyslexic", _MFA_FontIsTheMenuFontInTheFace))

_MFA_FontRefusalsSayWhy() {
	global _TrayMenuFont
	Spi := _MSC_Target("user32", "SystemParametersInfoW")
	Create := _MSC_Target("gdi32", "CreateFontIndirectW")
	Err := 0
	_MSC_Recorded(DllCall, () => Err := _MWT_Thrown(() => _TrayMenuFont_Handle("Tahoma")),
		(Args) => _MSC_Is(Args, Spi) ? { Value: 0 } : 0)
	AssertTrue(Err is OSError)
	AssertEqual("SystemParametersInfo gave no menu font", Err.Extra)
	AssertEqual("_TrayMenuFont_Handle", Err.What)
	_MSC_Recorded(DllCall, () => Err := _MWT_Thrown(() => _TrayMenuFont_Handle("Verdana")),
		(Args) => _MSC_Is(Args, Create) ? { Value: 0 } : 0)
	AssertTrue(Err is OSError)
	AssertEqual("CreateFontIndirect refused Verdana", Err.Extra)
	AssertEqual("_TrayMenuFont_Handle", Err.What)
	AssertTrue(_TrayMenuFont.FontKey != "Verdana", "a refused font is not kept")
}
Test("tray menu font answers: each refusal of the font names its step",
	(*) => _TMFL_With("dyslexic", _MFA_FontRefusalsSayWhy))

; A tray popup whose face loads but whose font GDI refuses keeps the system font.
_MFA_RefusedFontKeepsTheSystemFont() {
	global _TrayMenuFont
	Create := _MSC_Target("gdi32", "CreateFontIndirectW")
	A_TrayMenu.Delete()
	A_TrayMenu.Add("row", (*) => 0)
	try {
		AssertTrue(IsObject(_TrayMenuFont_Face("dyslexic")), "setup: the face loads")
		Lines := []
		_MSC_Recorded(DllCall, () => Lines := _MWT_Logged(() => _TMFL_Open(A_TrayMenu.Handle)),
			(Args) => _MSC_Is(Args, Create) ? { Value: 0 } : 0)
		AssertFalse(_TMFL_OwnerDrawn(A_TrayMenu), "Windows still draws the row")
		AssertTrue(_TrayMenuFont.Refused.Has("dyslexic"), "the refusal is remembered")
		AssertContains(_TrayMenuFont.Refused["dyslexic"], "CreateFontIndirect refused")
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuFont]", "The tray menu keeps the system font:"))
		AssertEqual("", _TMFL_Open(A_TrayMenu.Handle), "a refused font is not asked again")
	} finally {
		A_TrayMenu.Delete()
		try MenuDispatcher_Reset()
	}
}
Test("tray menu font answers: a popup whose font is refused keeps the system font",
	(*) => _TMFL_With("dyslexic", _MFA_RefusedFontKeepsTheSystemFont))

; Runs Body while Windows answers Value to each call of Name in Dll, and returns those calls.
_MFA_Refused(Dll, Name, Value, Body) {
	Target := _MSC_Target(Dll, Name)
	return _MSC_Only(_MSC_Recorded(DllCall, Body, (Args) => _MSC_Is(Args, Target) ? { Value: Value } : 0), Target)
}

_MFA_FaceRefused() {
	global _TrayMenuFont
	Face := ""
	Lines := CoreCapturedLog(() => _MFA_Refused("gdi32", "AddFontResourceExW", 0,
		() => Face := _TrayMenuFont_Face("dyslexic")))
	AssertEqual(0, Face, "the menu keeps the system font")
	AssertContains(_TrayMenuFont.Refused["dyslexic"], "AddFontResourceEx refused")
	AssertEqual(0, _TrayMenuFont.Loaded.Count)
	AssertEqual(1, CoreCapturedLogCount(Lines, "ERROR", "The tray menu keeps the system font: "))
}
Test("tray menu font answers: a face Windows refuses leaves the system font", (*) => _TMFL_With("dyslexic", _MFA_FaceRefused))

_MFA_NoVisualStyle() {
	global _TrayMenuFont
	Theme := "", Active := _MSC_Target("uxtheme", "IsThemeActive")
	Calls := _MSC_Recorded(DllCall, () => Theme := _TrayMenuFont_Theme(), (Args) => _MSC_Is(Args, Active) ? { Value: 0 } : 0)
	AssertEqual(0, Theme)
	AssertEqual(0, _MSC_Only(Calls, _MSC_Target("uxtheme", "OpenThemeData")).Length)
	AssertTrue(_TrayMenuFont.ThemeOpened, "and Windows is not asked again for each row")
}
Test("tray menu font answers: without visual styles Windows is asked only once", (*) => _TMFL_With("dyslexic", _MFA_NoVisualStyle))

_MFA_RowRefused() {
	global _TrayMenuFont
	M := _TMFL_Menu(), Handle := M.Handle
	Face := _TrayMenuFont_Face("dyslexic")
	AssertEqual(0, _TrayMenuFont_ReadItem(Handle, 99), "a row that is not there is not read")
	Lines := CoreCapturedLog(() => _MFA_Refused("user32", "SetMenuItemInfoW", 0,
		() => TrayMenuFont_ConvertPopup(Handle, Face)))
	AssertTrue(CoreCapturedLogCount(Lines, "ERROR", "could not be owner-drawn", "Windows draws it.") > 0)
	AssertEqual(0, _TrayMenuFont.Items.Count, "a row Windows still draws is not ours to paint")
	AssertFalse(_TMFL_OwnerDrawn(M))
}
Test("tray menu font answers: a row that cannot be converted stays Windows' own", (*) => _TMFL_With("dyslexic", _MFA_RowRefused))

_MFA_ForgottenRow() {
	global _TrayMenuFont
	M := _TMFL_Menu(), Handle := M.Handle
	TrayMenuFont_ConvertPopup(Handle, _TrayMenuFont_Face("dyslexic"))
	Tokens := _TrayMenuFont.MenuTokens[Handle]
	Item := _TrayMenuFont.Items[Tokens[1]]
	Key := SubStr(Item.Text, InStr(Item.Text, "&") + 1, 1)
	AssertEqual(Item.Position, TrayMenuFont_MnemonicPosition(Handle, Key), "control: « " . Key . " » in « " . Item.Text . " »")
	Tokens.InsertAt(1, 999999)
	AssertEqual(Item.Position, TrayMenuFont_MnemonicPosition(Handle, Key), "a row already forgotten hides none of the others")
}
Test("tray menu font answers: a forgotten row does not hide the keys of the others",
	(*) => _TMFL_With("dyslexic", _MFA_ForgottenRow))

; The theme has no color for the row: the text keeps one that can be read on it.
_MFA_NoThemeColor(Tokens) {
	global _TrayMenuFont
	Colors(Dark) {
		Answers := Map("IsThemeActive", 1, "OpenThemeData", 0x77, "DrawThemeBackground", 0, "CloseThemeData", 0,
			"GetThemeColor", 1)
		Targets := []
		for Name, Value in Answers
			Targets.Push({ Target: _MSC_Target("uxtheme", Name), Value: Value })
		Answer(Args) {
			for Each in Targets
				if _MSC_Is(Args, Each.Target)
					return { Value: Each.Value }
			return 0
		}
		SetColor := _MSC_Target("gdi32", "SetTextColor"), Seen := []
		Paint() {
			for State in [0, 2]
				Seen.Push(_MSC_Only(_MSC_Recorded(DllCall, _TMFS_Draw.Bind(Tokens[1], State), Answer), SetColor)[1][5])
			_MSC_Recorded(DllCall, _TrayMenuFont_ReleaseTheme, Answer)
		}
		_TrayMenuFont_ReleaseTheme()
		_LMDB_Watching(Map("TrayMenuStyle_IsDark", (*) => Dark), (Log) => Paint())
		return Seen
	}
	Dark := Colors(true)
	AssertEqual(TRAY_MENU_STYLE_DARK_TEXT, Dark[1])
	AssertEqual(TRAY_MENU_STYLE_DARK_TEXT_DISABLED, Dark[2], "a grayed row of a dark menu")
	Light := Colors(false)
	AssertEqual(DllCall("GetSysColor", "int", 7, "uint"), Light[1])
	AssertEqual(DllCall("GetSysColor", "int", 17, "uint"), Light[2], "a grayed row of a light menu")
}
Test("tray menu font answers: a theme without a text color keeps a readable one", (*) => _TMFS_With(_MFA_NoThemeColor))

_MFA_LostBitmap(Tokens) {
	global _TrayMenuFont
	_TrayMenuFont.Items[Tokens[1]].Bitmap := 0x1234
	Blend := _MSC_Target("msimg32", "AlphaBlend")
	Calls := _MSC_Recorded(DllCall, () => _TMFS_Draw(Tokens[1], 0))
	AssertTrue(_MSC_Only(Calls, _MSC_Target("gdi32", "GetObjectW")).Length > 0, "setup: the icon is asked")
	AssertEqual(0, _MSC_Only(Calls, Blend).Length, "an icon that no longer exists paints nothing")
}
Test("tray menu font answers: an icon that is gone is not painted", (*) => _TMFS_With(_MFA_LostBitmap))

; Without visual styles nothing is themed, whatever the menus' look.
_MFA_NoVisualStylesNoTheme() {
	global _TrayMenuFont, _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := { Dark: true }
	_TrayMenuFont_ReleaseTheme()
	Active := _MSC_Target("uxtheme", "IsThemeActive"), Theme := 1, Lines := 0, Calls := 0
	try Lines := _MWT_Logged(() => Calls := _MSC_Recorded(DllCall, () => Theme := _TrayMenuFont_Theme(),
		(Args) => _MSC_Is(Args, Active) ? { Value: 0 } : 0))
	finally {
		_TrayMenuStyle := Saved
		_TrayMenuFont_ReleaseTheme()
	}
	AssertEqual(0, Theme)
	AssertEqual(0, _MSC_Only(Calls, _MSC_Target("uxtheme", "OpenThemeData")).Length, "no theme is asked for")
	AssertEqual(0, _MWT_Count(Lines, "[ERROR]"), "and none is missed")
}
Test("tray menu font answers: without visual styles no theme is opened",
	(*) => _TMFL_With("dyslexic", (*) => _MFA_NoVisualStylesNoTheme()))
