; tests/unit/tray/test_menu_style.ahk

; ==============================================================================
; MODULE: Native Menu Style Tests
; DESCRIPTION:
; Drives tray/adapters/menu_style.ahk: the Windows version gate (dark menus from
; 1903, rounded corners from Windows 11), a paired initialisation that refuses a
; second call and retires its WinEvent hook and callback, a real popup menu
; opened by TrackPopupMenu that the hook reaches and rounds, a window of another
; class left alone, and the reading-font rows of menu_font.ahk painted with the
; dark popup menu's theme class while the menus are dark.
;
; ROOT CAUSE ENCODED: AutoHotkey's CreatePopupMenu menus were drawn square and
; light on Windows 11, whatever the desktop's theme: a popup menu window is not
; rounded by default and the process never opted into dark mode.
; ==============================================================================

#Requires AutoHotkey v2.0

; DWM's answer when no composition runs in the session (a service session).
global _TMS_DWM_E_COMPOSITIONDISABLED := 0x80263001

; Runs Body with a fresh module state, then retires what it installed and
; restores the previous state.
_TMS_With(OsVersion, Body) {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := 0
	try {
		AssertTrue(TrayMenuStyle_Init(OsVersion), "the native menu style initialises once")
		AssertFalse(TrayMenuStyle_Init(OsVersion), "a second initialisation is refused")
		Body()
	} finally {
		Retired := TrayMenuStyle_Shutdown()
		_TrayMenuStyle := Saved
	}
	AssertTrue(Retired, "the shutdown retires the hook")
}

_TMS_GateFollowsTheBuild() {
	Win10 := TrayMenuStyle_Support("10.0.19045")
	AssertTrue(Win10.Dark, "Windows 10 22H2 has dark menus")
	AssertFalse(Win10.Corners, "Windows 10 has no menu corner attribute")
	Old := TrayMenuStyle_Support("10.0.17763")
	AssertFalse(Old.Dark, "Windows 10 1809 has no SetPreferredAppMode")
	AssertFalse(Old.Corners, "nor corners")
	Win11 := TrayMenuStyle_Support("10.0.22000")
	AssertTrue(Win11.Dark && Win11.Corners, "Windows 11 has both")
	AssertThrows(() => TrayMenuStyle_Support("11"), "a malformed version is refused")
}
Test("menu style: dark menus from Windows 10 1903, rounded corners from Windows 11", _TMS_GateFollowsTheBuild)

_TMS_Windows10InstallsNoHook() {
	_TMS_With("10.0.19045", _TMS_Windows10InstallsNoHookBody)
}
_TMS_Windows10InstallsNoHookBody() {
	AssertEqual(0, _TrayMenuStyle.Hook, "Windows 10 installs no corner hook")
	AssertEqual(0, _TrayMenuStyle.Callback, "nor a callback")
}
Test("menu style: Windows 10 keeps square corners without a hook", _TMS_Windows10InstallsNoHook)

_TMS_ShutdownRetiresTheHook() {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := 0
	try {
		AssertTrue(TrayMenuStyle_Init("10.0.22000"), "the native menu style initialises")
		AssertTrue(_TrayMenuStyle.Hook != 0, "Windows 11 installs the corner hook")
		AssertTrue(_TrayMenuStyle.Callback != 0, "with its callback")
		AssertTrue(TrayMenuStyle_Shutdown(), "the shutdown unhooks")
		AssertEqual(0, _TrayMenuStyle.Hook, "the hook is retired")
		AssertEqual(0, _TrayMenuStyle.Callback, "the callback is freed")
		AssertTrue(TrayMenuStyle_Shutdown(), "a second shutdown has nothing left to retire")
	} finally {
		if IsObject(_TrayMenuStyle) && _TrayMenuStyle.Hook
			TrayMenuStyle_Shutdown()
		_TrayMenuStyle := Saved
	}
}
Test("menu style: the shutdown unhooks the popup hook and frees its callback", _TMS_ShutdownRetiresTheHook)

_TMS_OtherWindowsAreLeftAlone() {
	_TMS_With("10.0.22000", _TMS_OtherWindowsAreLeftAloneBody)
}
_TMS_OtherWindowsAreLeftAloneBody() {
	AssertFalse(TrayMenuStyle_StylePopup(A_ScriptHwnd), "the script's own window is not a popup menu")
	AssertEqual(0, _TrayMenuStyle.Seen, "no popup menu was reached")
}
Test("menu style: a window of another class keeps its corners", _TMS_OtherWindowsAreLeftAlone)

; A real popup menu opened by TrackPopupMenu: the hook reaches its #32768
; window while the menu loop runs. No timer runs in that loop, but WM_ENTERIDLE
; is sent from it, and a bounded count ends the menu whatever happens. The loop
; sends it once each time it has nothing left to read: without a message to read
; next, a hook that had not answered yet left the menu open for good.
_TMS_RealPopupIsRounded() {
	_TMS_With(A_OSVersion, _TMS_RealPopupIsRoundedBody)
}
_TMS_RealPopupIsRoundedBody() {
	global _TMS_DWM_E_COMPOSITIONDISABLED
	static WM_NULL := 0
	Root := Menu()
	Root.Add("first row", (*) => 0)
	Root.Add("second row", (*) => 0)
	Idles := 0
	OnIdle(*) {
		Idles += 1
		if (Idles > 200) || (_TrayMenuStyle.Seen > 0)
			DllCall("EndMenu")
		else
			PostMessage(WM_NULL, 0, 0, , A_ScriptHwnd)
	}
	OnMessage(0x121, OnIdle)
	try Root.Show(0, 0)
	finally OnMessage(0x121, OnIdle, 0)
	if !TrayMenuStyle_Support(A_OSVersion).Corners {
		AssertEqual(0, _TrayMenuStyle.Seen, "before Windows 11 no hook styles a menu")
		return
	}
	AssertTrue(_TrayMenuStyle.Seen > 0, "the popup hook reached the menu's window")
	if ((_TrayMenuStyle.LastResult & 0xFFFFFFFF) == _TMS_DWM_E_COMPOSITIONDISABLED)
		TestNotExecuted("DWM composition does not run in this session; the corners need a desktop session.")
	AssertEqual(0, _TrayMenuStyle.LastResult, "DWM took the corner and border attributes")
	AssertTrue(_TrayMenuStyle.Styled > 0, "the menu window was rounded")
}
Test("menu style: a real popup menu is rounded by the popup hook", _TMS_RealPopupIsRounded)

; The reading-font rows follow the menus' theme: the dark popup menu's class
; while dark, MENU otherwise, reopened when the theme changes.
_TMS_OwnerDrawFollowsTheTheme() {
	global _TrayMenuStyle, _TrayMenuFont
	SavedStyle := _TrayMenuStyle, SavedFont := _TrayMenuFont
	_TrayMenuStyle := { Dark: false }
	_TrayMenuFont := { Theme: 0, ThemeOpened: false, ThemeDark: false, DarkRefused: false }
	try {
		Themed := DllCall("uxtheme\IsThemeActive", "int")
		_TrayMenuFont_Theme()
		AssertFalse(_TrayMenuFont.ThemeDark, "a light menu paints with MENU")
		AssertTrue(!Themed || _TrayMenuFont.Theme != 0, "the MENU class opens with visual styles")
		_TrayMenuStyle.Dark := true
		_TrayMenuFont_Theme()
		AssertTrue(_TrayMenuFont.ThemeDark, "a dark menu reopens the theme for the dark rows")
		AssertTrue(!Themed || _TrayMenuFont.Theme != 0, "a dark theme handle, or MENU after a logged refusal")
		_TrayMenuStyle.Dark := false
		_TrayMenuFont_Theme()
		AssertFalse(_TrayMenuFont.ThemeDark, "back to light, the theme is reopened again")
		AssertEqual(0xFFFFFF, TrayMenuStyle_DarkTextColor(false), "a dark row's text is white")
		AssertTrue(TrayMenuStyle_DarkTextColor(true) != TrayMenuStyle_DarkTextColor(false),
			"a disabled dark row is greyed")
	} finally {
		_TrayMenuFont_ReleaseTheme()
		_TrayMenuStyle := SavedStyle, _TrayMenuFont := SavedFont
	}
}
Test("menu style: reading-font rows paint with the dark menu's theme while the menus are dark",
	_TMS_OwnerDrawFollowsTheTheme)
