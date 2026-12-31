; tray/adapters/menu_style.ahk

; ==============================================================================
; MODULE: Native Menu Style (AutoHotkey)
; DESCRIPTION:
; Gives the script's Win32 popup menus (#32768, the tray tree and every other
; menu of the process) the Windows 11 look: small rounded corners and a thin
; border in the menu's theme, and a dark menu when Windows is in dark mode.
; A popup menu window is not rounded by default (Microsoft, « Apply rounded
; corners in desktop apps »): AutoHotkey creates plain CreatePopupMenu menus,
; which Windows 11 draws square and light, whatever the desktop theme.
;
; FEATURES & RATIONALE:
; 1. Rounded corners: a WinEvent hook on EVENT_SYSTEM_MENUPOPUPSTART, limited
;    to this process, sets DWMWA_WINDOW_CORNER_PREFERENCE (DWMWCP_ROUNDSMALL,
;    the radius Microsoft gives menus) and DWMWA_BORDER_COLOR on each popup
;    window as it opens, submenus included. A preference set at the window's
;    creation is lost by the time the menu shows (System Informer), so the
;    popup's own start event is the moment.
; 2. Dark mode: uxtheme's SetPreferredAppMode(AllowDark) and FlushMenuThemes
;    (exported by ordinal only, 135 and 136, from Windows 10 1903) let Windows
;    draw the menus dark when the apps use the dark theme; a change of theme
;    (WM_SETTINGCHANGE « ImmersiveColorSet ») flushes the menu themes again.
;    tray/adapters/menu_font.ahk reads TrayMenuStyle_IsDark to owner-draw its
;    rows in the matching theme class.
; 3. Windows 10: the DWM corner and border attributes exist from Windows 11
;    (build 22000); before it the hook is not installed and the boot logs that
;    the menus keep square corners. Before 1903 the menus stay light, logged
;    the same way. High contrast keeps the system's own colours.
; 4. Explicit failure: an ordinal, a hook or a DWM call Windows refuses is
;    logged as an error with its code; the menu then keeps the look Windows
;    gave it.
; ==============================================================================

#Requires AutoHotkey v2.0

; First builds that carry each part of the style.
global TRAY_MENU_STYLE_DARK_BUILD := "10.0.18362"     ; Windows 10 1903: SetPreferredAppMode
global TRAY_MENU_STYLE_CORNER_BUILD := "10.0.22000"   ; Windows 11: corner and border attributes

; uxtheme ordinals (no exported names) and the PreferredAppMode it takes.
global TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE := 135
global TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES := 136
global TRAY_MENU_STYLE_APP_MODE_ALLOW_DARK := 1

; DWM window attributes and the corner preference of a menu.
global TRAY_MENU_STYLE_DWMWA_WINDOW_CORNER_PREFERENCE := 33
global TRAY_MENU_STYLE_DWMWA_BORDER_ATTRIBUTE := 34
global TRAY_MENU_STYLE_DWMWCP_ROUNDSMALL := 3

; The menu border, as COLORREF (0x00BBGGRR): the Windows 11 flyout stroke over
; the light (#F9F9F9) and dark (#2C2C2C) menu surfaces.
global TRAY_MENU_STYLE_BORDER_LIGHT := 0xE5E5E5
global TRAY_MENU_STYLE_BORDER_DARK := 0x3C3C3C

; The theme class the dark popup menu is drawn with, for owner-drawn rows.
global TRAY_MENU_STYLE_DARK_THEME_CLASS := "DarkMode_ImmersiveStart::Menu"
; The dark menu's text, as COLORREF, for an owner-drawn row whose dark theme
; class gives no text colour (the system colours are the light menu's).
global TRAY_MENU_STYLE_DARK_TEXT := 0xFFFFFF
global TRAY_MENU_STYLE_DARK_TEXT_DISABLED := 0x7A7A7A

; Window events, messages and the popup menu window class.
global TRAY_MENU_STYLE_EVENT_SYSTEM_MENUPOPUPSTART := 0x0006
global TRAY_MENU_STYLE_WINEVENT_OUTOFCONTEXT := 0x0000
global TRAY_MENU_STYLE_WM_SETTINGCHANGE := 0x001A
global TRAY_MENU_STYLE_POPUP_CLASS := "#32768"

; Where Windows records the apps' light or dark theme.
global TRAY_MENU_STYLE_PERSONALIZE_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"

; The module's state: 0 until TrayMenuStyle_Init.
global _TrayMenuStyle := 0





; =================================
; =================================
; ======= 1/ Initialisation =======
; =================================
; =================================

; What a Windows version supports: dark menus from 1903, rounded corners and a
; border from Windows 11.
; @param OsVersion {String} As A_OSVersion gives it ("10.0.22631").
; @returns {Object} { Dark, Corners }.
TrayMenuStyle_Support(OsVersion) {
	global TRAY_MENU_STYLE_DARK_BUILD, TRAY_MENU_STYLE_CORNER_BUILD
	if !RegExMatch(OsVersion, "^\d+\.\d+\.\d+$")
		throw ValueError("Not a Windows version: '" . OsVersion . "'", -1)
	return { Dark: VerCompare(OsVersion, TRAY_MENU_STYLE_DARK_BUILD) >= 0,
		Corners: VerCompare(OsVersion, TRAY_MENU_STYLE_CORNER_BUILD) >= 0 }
}

; Opts the process's menus into dark mode and installs the popup hook. Called
; at boot, before the tray is first shown.
; @param OsVersion {String} The Windows version to style for (A_OSVersion).
; @returns {Boolean} False when called twice.
TrayMenuStyle_Init(OsVersion := A_OSVersion) {
	global _TrayMenuStyle, TRAY_MENU_STYLE_WM_SETTINGCHANGE
	if IsObject(_TrayMenuStyle) {
		LoggerError("TrayMenuStyle", "The native menu style was initialised twice; the second call is refused.")
		return false
	}
	LoggerStart("TrayMenuStyle", "Styling the native menus for Windows {1}…", OsVersion)
	Support := TrayMenuStyle_Support(OsVersion)
	_TrayMenuStyle := {
		Support: Support,
		FlushMenuThemes: 0,  ; uxtheme ordinal 136 once dark mode is on
		Dark: false,         ; the apps use the dark theme, outside high contrast
		Hook: 0,
		Callback: 0,
		Seen: 0,             ; popup menu windows the hook reached
		Styled: 0,           ; popup windows given the corners and border
		LastResult: 0        ; HRESULT of the last DWM call
	}
	if Support.Dark
		_TrayMenuStyle_AllowDark()
	else
		LoggerInfo("TrayMenuStyle", "Dark menus need Windows 10 1903 or later; the menus stay light.")
	; An unread theme costs the dark look until the next change of theme, never the start.
	try _TrayMenuStyle.Dark := _TrayMenuStyle_ReadDark()
	catch as Err
		LoggerError("TrayMenuStyle", "The theme of the menus could not be read at the start: {1} {2}.", Err.Message, Err.Extra)
	OnMessage(TRAY_MENU_STYLE_WM_SETTINGCHANGE, _TrayMenuStyle_OnSettingChange)
	if Support.Corners
		_TrayMenuStyle_InstallHook()
	else
		LoggerInfo("TrayMenuStyle", "Rounded menus need Windows 11; the menus keep square corners.")
	LoggerSuccess("TrayMenuStyle", "Native menus styled (dark mode {1}, rounded corners {2}, theme {3}).",
		_TrayMenuStyle.FlushMenuThemes ? "followed" : "off", _TrayMenuStyle.Hook ? "on" : "off",
		_TrayMenuStyle.Dark ? "dark" : "light")
	return true
}

; Removes the popup hook and the theme watch when the driver exits, before its
; variables are freed (MenuPopulation_Shutdown explains why an exit can meet an
; open menu).
; @returns {Boolean} False when Windows refused to unhook; the callback is then
;          kept, since the hook may still call it.
TrayMenuStyle_Shutdown() {
	global _TrayMenuStyle, TRAY_MENU_STYLE_WM_SETTINGCHANGE
	OnMessage(TRAY_MENU_STYLE_WM_SETTINGCHANGE, _TrayMenuStyle_OnSettingChange, 0)
	if !IsObject(_TrayMenuStyle)
		return true
	if _TrayMenuStyle.Hook {
		if !DllCall("UnhookWinEvent", "ptr", _TrayMenuStyle.Hook) {
			LoggerError("TrayMenuStyle", "UnhookWinEvent refused the menu popup hook (error {1}).", A_LastError)
			return false
		}
		_TrayMenuStyle.Hook := 0
	}
	if _TrayMenuStyle.Callback {
		CallbackFree(_TrayMenuStyle.Callback)
		_TrayMenuStyle.Callback := 0
	}
	return true
}

; SetPreferredAppMode(AllowDark), then FlushMenuThemes so menus already themed
; light take the mode.
_TrayMenuStyle_AllowDark() {
	global _TrayMenuStyle, TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE
	global TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES, TRAY_MENU_STYLE_APP_MODE_ALLOW_DARK
	Uxtheme := DllCall("LoadLibraryW", "str", "uxtheme.dll", "ptr")
	if !Uxtheme {
		LoggerError("TrayMenuStyle", "uxtheme.dll could not be loaded (error {1}); the menus stay light.", A_LastError)
		return false
	}
	SetMode := DllCall("GetProcAddress", "ptr", Uxtheme, "ptr", TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE, "ptr")
	Flush := DllCall("GetProcAddress", "ptr", Uxtheme, "ptr", TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES, "ptr")
	if !SetMode || !Flush {
		LoggerError("TrayMenuStyle", "uxtheme exports no ordinal {1} or {2}; the menus stay light.",
			TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE, TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES)
		return false
	}
	DllCall(SetMode, "int", TRAY_MENU_STYLE_APP_MODE_ALLOW_DARK, "int")
	DllCall(Flush)
	_TrayMenuStyle.FlushMenuThemes := Flush
	return true
}

_TrayMenuStyle_InstallHook() {
	global _TrayMenuStyle, TRAY_MENU_STYLE_EVENT_SYSTEM_MENUPOPUPSTART, TRAY_MENU_STYLE_WINEVENT_OUTOFCONTEXT
	_TrayMenuStyle.Callback := CallbackCreate(_TrayMenuStyle_OnPopupStart, , 7)
	_TrayMenuStyle.Hook := DllCall("SetWinEventHook",
		"uint", TRAY_MENU_STYLE_EVENT_SYSTEM_MENUPOPUPSTART,
		"uint", TRAY_MENU_STYLE_EVENT_SYSTEM_MENUPOPUPSTART,
		"ptr", 0,
		"ptr", _TrayMenuStyle.Callback,
		"uint", DllCall("GetCurrentProcessId", "uint"),
		"uint", 0,
		"uint", TRAY_MENU_STYLE_WINEVENT_OUTOFCONTEXT,
		"ptr")
	if !_TrayMenuStyle.Hook {
		CallbackFree(_TrayMenuStyle.Callback)
		_TrayMenuStyle.Callback := 0
		LoggerError("TrayMenuStyle", "SetWinEventHook refused the menu popup hook (error {1}); the menus keep square corners.",
			A_LastError)
		return false
	}
	return true
}





; ========================
; ========================
; ======= 2/ Theme =======
; ========================
; ========================

; Whether the menus are drawn dark: dark mode followed, the apps' theme dark,
; and no high contrast theme.
; @returns {Boolean}
TrayMenuStyle_IsDark() {
	global _TrayMenuStyle
	return IsObject(_TrayMenuStyle) && _TrayMenuStyle.Dark
}

; The text colour of a dark menu row.
; @param Disabled {Boolean} Whether the row is disabled.
; @returns {Integer} COLORREF.
TrayMenuStyle_DarkTextColor(Disabled) {
	global TRAY_MENU_STYLE_DARK_TEXT, TRAY_MENU_STYLE_DARK_TEXT_DISABLED
	return Disabled ? TRAY_MENU_STYLE_DARK_TEXT_DISABLED : TRAY_MENU_STYLE_DARK_TEXT
}

; Reads the apps' theme now. An absent value is Windows' default, the light theme.
_TrayMenuStyle_ReadDark() {
	global _TrayMenuStyle, TRAY_MENU_STYLE_PERSONALIZE_KEY
	static SPI_GETHIGHCONTRAST := 0x42, HCF_HIGHCONTRASTON := 0x1
	if !_TrayMenuStyle.FlushMenuThemes
		return false
	Contrast := Buffer(8 + A_PtrSize, 0)
	NumPut("uint", Contrast.Size, Contrast, 0)
	if !DllCall("SystemParametersInfoW", "uint", SPI_GETHIGHCONTRAST, "uint", Contrast.Size, "ptr", Contrast, "uint", 0)
		throw OSError(A_LastError, -1, "SystemParametersInfo gave no high contrast state")
	if (NumGet(Contrast, 4, "uint") & HCF_HIGHCONTRASTON)
		return false
	return RegRead(TRAY_MENU_STYLE_PERSONALIZE_KEY, "AppsUseLightTheme", 1) == 0
}

; WM_SETTINGCHANGE: a change of the apps' theme re-reads it and flushes the
; menu themes, on a fresh timer turn (a WM_SETTINGCHANGE handler must return
; at once).
_TrayMenuStyle_OnSettingChange(wParam, lParam, Msg, Hwnd) {
	if lParam && (StrGet(lParam, "UTF-16") == "ImmersiveColorSet")
		SetTimer(TrayMenuStyle_ApplyTheme, -1)
}

; Follows the apps' theme: re-reads it and flushes the menu themes.
; @returns {Boolean} Whether the menus are now drawn dark.
TrayMenuStyle_ApplyTheme() {
	global _TrayMenuStyle
	if !IsObject(_TrayMenuStyle)
		return false
	try {
		Dark := _TrayMenuStyle_ReadDark()
		if _TrayMenuStyle.FlushMenuThemes
			DllCall(_TrayMenuStyle.FlushMenuThemes)
	} catch as Err {
		LoggerError("TrayMenuStyle", "The menus could not follow the theme change: {1}.", Err.Message)
		return _TrayMenuStyle.Dark
	}
	if (Dark != _TrayMenuStyle.Dark)
		LoggerInfo("TrayMenuStyle", "The menus now follow the {1} theme.", Dark ? "dark" : "light")
	_TrayMenuStyle.Dark := Dark
	return Dark
}





; =====================================
; =====================================
; ======= 3/ Corners and Border =======
; =====================================
; =====================================

; EVENT_SYSTEM_MENUPOPUPSTART: a popup menu of this process opened.
_TrayMenuStyle_OnPopupStart(HWinEventHook, Event, Hwnd, IdObject, IdChild, IdEventThread, EventTime) {
	HotPath_NoteWinEvent()
	if !IsObject(_TrayMenuStyle) || !Hwnd
		return
	TrayMenuStyle_StylePopup(Hwnd)
}

; Rounds a popup menu window's corners and colours its border.
; @param Hwnd {Integer} The window; one of another class is left alone.
; @returns {Boolean} Whether both attributes were applied.
TrayMenuStyle_StylePopup(Hwnd) {
	global _TrayMenuStyle, TRAY_MENU_STYLE_POPUP_CLASS, TRAY_MENU_STYLE_DWMWA_WINDOW_CORNER_PREFERENCE
	global TRAY_MENU_STYLE_DWMWA_BORDER_ATTRIBUTE, TRAY_MENU_STYLE_DWMWCP_ROUNDSMALL
	global TRAY_MENU_STYLE_BORDER_LIGHT, TRAY_MENU_STYLE_BORDER_DARK
	ClassName := Buffer(64, 0)
	if !DllCall("GetClassNameW", "ptr", Hwnd, "ptr", ClassName, "int", ClassName.Size // 2, "int")
		|| (StrGet(ClassName, "UTF-16") != TRAY_MENU_STYLE_POPUP_CLASS)
		return false
	_TrayMenuStyle.Seen += 1
	Result := _TrayMenuStyle_SetAttribute(Hwnd, TRAY_MENU_STYLE_DWMWA_WINDOW_CORNER_PREFERENCE,
		TRAY_MENU_STYLE_DWMWCP_ROUNDSMALL)
	if (Result == 0)
		Result := _TrayMenuStyle_SetAttribute(Hwnd, TRAY_MENU_STYLE_DWMWA_BORDER_ATTRIBUTE,
			_TrayMenuStyle.Dark ? TRAY_MENU_STYLE_BORDER_DARK : TRAY_MENU_STYLE_BORDER_LIGHT)
	_TrayMenuStyle.LastResult := Result
	if (Result != 0) {
		LoggerError("TrayMenuStyle", "DwmSetWindowAttribute refused a menu window (0x{1:08X}); it keeps square corners.",
			Result & 0xFFFFFFFF)
		return false
	}
	_TrayMenuStyle.Styled += 1
	return true
}

; One 4-byte DWM attribute. @returns {Integer} The HRESULT, 0 on success.
_TrayMenuStyle_SetAttribute(Hwnd, Attribute, Value) {
	Data := Buffer(4, 0)
	NumPut("uint", Value, Data)
	return DllCall("dwmapi\DwmSetWindowAttribute", "ptr", Hwnd, "uint", Attribute, "ptr", Data, "uint", 4, "int")
}
