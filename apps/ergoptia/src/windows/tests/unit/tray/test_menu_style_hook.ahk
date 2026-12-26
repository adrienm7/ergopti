; tests/unit/tray/test_menu_style_hook.ahk

; ==============================================================================
; MODULE: Native Menu Style Hook And Mode Tests
; DESCRIPTION:
; What tray/adapters/menu_style.ahk asks of Windows: the fresh state, the window
; event it hooks (sent here with NotifyWinEvent), the app mode it hands to the
; uxtheme entry it resolved, and the popup event before initialization.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with a module initialized for OsVersion, then retires it.
_MWS_With(OsVersion, Body) {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := 0
	try {
		TrayMenuStyle_Init(OsVersion)
		Body()
	} finally {
		TrayMenuStyle_Shutdown()
		_TrayMenuStyle := Saved
	}
}

; A hidden window of the popup menu class, 0 when this host creates none.
_MWS_PopupWindow() {
	return DllCall("CreateWindowExW", "uint", 0, "str", "#32768", "ptr", 0, "uint", 0x80000000,
		"int", 0, "int", 0, "int", 10, "int", 10, "ptr", 0, "ptr", 0, "ptr", 0, "ptr", 0, "ptr")
}





; =========================
; =========================
; ======= 2/ State ========
; =========================
; =========================

_MWS_FreshState() {
	global _TrayMenuStyle
	AssertEqual(0, _TrayMenuStyle.Seen, "no popup was reached yet")
	AssertEqual(0, _TrayMenuStyle.Styled, "none was styled")
	AssertEqual(0, _TrayMenuStyle.LastResult)
}
Test("menu style hook: initialization starts with no popup counted (menu-style-hook)",
	(*) => _MWS_With("10.0.22000", _MWS_FreshState))

; EVENT_SYSTEM_MENUPOPUPSTART (6) is what Windows raises as a popup opens.
_MWS_PopupStartIsHooked() {
	global _TrayMenuStyle
	Hwnd := _MWS_PopupWindow()
	if !Hwnd
		TestNotExecuted("This host does not create a window of the menu class directly.")
	try {
		DllCall("NotifyWinEvent", "uint", 6, "ptr", Hwnd, "int", 0, "int", 0)
		Started := A_TickCount
		while _TrayMenuStyle.Seen == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertEqual(1, _TrayMenuStyle.Seen, "a popup that starts is reached once")
	} finally DllCall("DestroyWindow", "ptr", Hwnd)
}
Test("menu style hook: a popup menu's start event reaches the styler (menu-style-hook)",
	(*) => _MWS_With("10.0.22000", _MWS_PopupStartIsHooked))

_MWS_EventBeforeInitIsIgnored() {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	Hwnd := _MWS_PopupWindow()
	if !Hwnd
		TestNotExecuted("This host does not create a window of the menu class directly.")
	_TrayMenuStyle := 0
	try {
		_TrayMenuStyle_OnPopupStart(0, 6, Hwnd, 0, 0, 0, 0)
		AssertFalse(IsObject(_TrayMenuStyle), "an event before initialization changes nothing")
	} finally {
		_TrayMenuStyle := Saved
		DllCall("DestroyWindow", "ptr", Hwnd)
	}
}
Test("menu style hook: a popup event before initialization is ignored (menu-style-hook)", _MWS_EventBeforeInitIsIgnored)





; ============================
; ============================
; ======= 3/ App mode ========
; ============================
; ============================

; SetPreferredAppMode and FlushMenuThemes have no name, only an ordinal.
; GetProcAddress takes a name pointer in the same argument, so uxtheme exports
; stand in for them: SetThemeAppProperties records the mode it is handed, and
; IsThemeActive is a flush that changes nothing.
_MWS_WithEntries(Mode, Flush, Body) {
	global TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE, TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES
	SavedMode := TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE
	SavedFlush := TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES
	ModeName := Buffer(64, 0), FlushName := Buffer(64, 0)
	StrPut(Mode, ModeName, "CP0")
	StrPut(Flush, FlushName, "CP0")
	TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE := ModeName.Ptr
	TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES := FlushName.Ptr
	try Body()
	finally {
		TRAY_MENU_STYLE_ORDINAL_SET_PREFERRED_APP_MODE := SavedMode
		TRAY_MENU_STYLE_ORDINAL_FLUSH_MENU_THEMES := SavedFlush
	}
}

_MWS_DarkModeIsAllowed() {
	Module := DllCall("LoadLibraryW", "str", "uxtheme.dll", "ptr")
	AssertTrue(Module != 0, "setup: uxtheme loads")
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	Followed := { Flush: 0 }
	Read() {
		global _TrayMenuStyle
		Followed.Flush := _TrayMenuStyle.FlushMenuThemes
	}
	try {
		DllCall("uxtheme\SetThemeAppProperties", "uint", 6)
		AssertEqual(6, DllCall("uxtheme\GetThemeAppProperties", "uint"), "control: the entry records its argument")
		_MWS_WithEntries("SetThemeAppProperties", "IsThemeActive", () => _MWS_With("10.0.19045", Read))
		AssertEqual(1, DllCall("uxtheme\GetThemeAppProperties", "uint"), "the process asks for AllowDark")
		AssertTrue(Followed.Flush != 0, "and keeps the flush entry to follow theme changes")
	} finally DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
}
Test("menu style hook: dark mode is asked with the AllowDark app mode (menu-style-hook)", _MWS_DarkModeIsAllowed)

_MWS_MissingEntryStaysLight() {
	global _TrayMenuStyle
	Body() {
		AssertEqual(0, _TrayMenuStyle.FlushMenuThemes, "no dark menus without the entry")
		AssertFalse(TrayMenuStyle_IsDark())
	}
	Lines := _MWT_Logged(() => _MWS_WithEntries("NoSuchUxthemeEntry", "IsThemeActive",
		() => _MWS_With("10.0.19045", Body)))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "exports no ordinal", "the menus stay light"))
}
Test("menu style hook: a uxtheme without the entry is said and stays light (menu-style-hook)",
	_MWS_MissingEntryStaysLight)
