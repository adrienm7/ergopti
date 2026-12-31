; tests/unit/tray/test_menu_style_theme.ahk

; ==============================================================================
; MODULE: Native Menu Style Theme Tests
; DESCRIPTION:
; Drives the theme half of tray/adapters/menu_style.ahk: the apps' theme read
; from a private registry key, the flush recorded through a callback standing in
; for uxtheme, the settings-change message and the popup-class check on a window
; of the menu class.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with a module state whose flush is counted and whose theme comes
; from a private registry key.
_TMST_With(Body) {
	global _TrayMenuStyle, TRAY_MENU_STYLE_PERSONALIZE_KEY
	SavedState := _TrayMenuStyle, SavedKey := TRAY_MENU_STYLE_PERSONALIZE_KEY
	Count := { N: 0 }
	Flush := CallbackCreate(() => (Count.N += 1, 0))
	TRAY_MENU_STYLE_PERSONALIZE_KEY := "HKCU\Software\TrayThemeProbe_" . DllCall("GetCurrentProcessId")
	_TrayMenuStyle := { FlushMenuThemes: Flush, Dark: false, Seen: 0, Styled: 0, LastResult: 0, Hook: 0, Callback: 0 }
	try Body(Count, TRAY_MENU_STYLE_PERSONALIZE_KEY)
	finally {
		SetTimer(TrayMenuStyle_ApplyTheme, 0)
		try RegDeleteKey(TRAY_MENU_STYLE_PERSONALIZE_KEY)
		TRAY_MENU_STYLE_PERSONALIZE_KEY := SavedKey
		_TrayMenuStyle := SavedState
		CallbackFree(Flush)
	}
}





; ========================
; ========================
; ======= 2/ Theme =======
; ========================
; ========================

_TMST_FollowsTheAppsTheme(Count, Key) {
	AssertFalse(TrayMenuStyle_ApplyTheme(), "an absent value is the light theme")
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	AssertTrue(TrayMenuStyle_ApplyTheme(), "apps in dark mode")
	AssertTrue(TrayMenuStyle_IsDark())
	AssertEqual(2, Count.N, "every application of the theme flushes the menu themes")
	RegWrite(1, "REG_DWORD", Key, "AppsUseLightTheme")
	AssertFalse(TrayMenuStyle_ApplyTheme())
	AssertFalse(TrayMenuStyle_IsDark())
}
Test("menu style theme: the menus follow the apps' theme", (*) => _TMST_With(_TMST_FollowsTheAppsTheme))

_TMST_NoDarkSupportStaysLight(Count, Key) {
	global _TrayMenuStyle
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	_TrayMenuStyle.FlushMenuThemes := 0
	_TrayMenuStyle.Dark := true
	AssertFalse(TrayMenuStyle_ApplyTheme(), "without dark mode the menus are light whatever the theme")
	AssertFalse(TrayMenuStyle_IsDark())
}
Test("menu style theme: without dark mode a dark theme leaves the menus light",
	(*) => _TMST_With(_TMST_NoDarkSupportStaysLight))

_TMST_UnreadableThemeKeepsTheLast(Count, Key) {
	global _TrayMenuStyle, TRAY_MENU_STYLE_PERSONALIZE_KEY
	_TrayMenuStyle.Dark := true
	TRAY_MENU_STYLE_PERSONALIZE_KEY := "NOT_A_ROOT\nowhere"
	try {
		AssertTrue(TrayMenuStyle_ApplyTheme(), "a failed read keeps the current look")
		AssertTrue(TrayMenuStyle_IsDark())
		AssertEqual(0, Count.N)
	} finally TRAY_MENU_STYLE_PERSONALIZE_KEY := Key
}
Test("menu style theme: an unreadable theme keeps the current look",
	(*) => _TMST_With(_TMST_UnreadableThemeKeepsTheLast))

_TMST_UninitialisedIsLight() {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := 0
	try {
		AssertFalse(TrayMenuStyle_IsDark())
		AssertFalse(TrayMenuStyle_ApplyTheme())
		AssertTrue(TrayMenuStyle_Shutdown(), "nothing to retire")
		AssertFalse(IsObject(_TrayMenuStyle))
	} finally _TrayMenuStyle := Saved
}
Test("menu style theme: before initialisation the menus are light", _TMST_UninitialisedIsLight)

_TMST_SettingChange(Count, Key) {
	global _TrayMenuStyle
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Other := Buffer(64, 0), Theme := Buffer(64, 0)
	StrPut("intl", Other, "UTF-16")
	StrPut("ImmersiveColorSet", Theme, "UTF-16")
	_TrayMenuStyle_OnSettingChange(0, Other.Ptr, 0x1A, 0)
	_TrayMenuStyle_OnSettingChange(0, 0, 0x1A, 0)
	Sleep(60)  ; host-bound: a theme change that must not come has no event to wait for
	AssertFalse(TrayMenuStyle_IsDark(), "another setting is not a theme change")
	_TrayMenuStyle_OnSettingChange(0, Theme.Ptr, 0x1A, 0)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !_TrayMenuStyle.Dark && A_TickCount < Deadline
		Sleep(10)
	AssertTrue(TrayMenuStyle_IsDark(), "the theme change is followed on a timer turn")
	AssertEqual(1, Count.N)
}
Test("menu style theme: only the theme setting change is followed", (*) => _TMST_With(_TMST_SettingChange))

_TMST_InitReadsTheTheme(Count, Key) {
	global _TrayMenuStyle
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	_TrayMenuStyle := 0
	try {
		TrayMenuStyle_Init("10.0.17763")
		AssertEqual(0, _TrayMenuStyle.FlushMenuThemes, "1809 has no dark menus")
		AssertFalse(TrayMenuStyle_IsDark())
		AssertEqual(0, _TrayMenuStyle.Hook)
	} finally TrayMenuStyle_Shutdown()
	_TrayMenuStyle := 0
	try {
		TrayMenuStyle_Init("10.0.19045")
		if !_TrayMenuStyle.FlushMenuThemes
			TestNotExecuted("uxtheme exports no dark menu ordinals on this host.")
		AssertTrue(TrayMenuStyle_IsDark(), "the theme is read at initialisation")
	} finally TrayMenuStyle_Shutdown()
}
Test("menu style theme: initialisation follows the theme only from Windows 10 1903",
	(*) => _TMST_With(_TMST_InitReadsTheTheme))





; =====================================
; =====================================
; ======= 3/ Popup window class =======
; =====================================
; =====================================

_TMST_PopupWindow(Count, Key) {
	global _TrayMenuStyle
	Hwnd := DllCall("CreateWindowExW", "uint", 0, "str", "#32768", "ptr", 0, "uint", 0x80000000,
		"int", 0, "int", 0, "int", 10, "int", 10, "ptr", 0, "ptr", 0, "ptr", 0, "ptr", 0, "ptr")
	if !Hwnd
		TestNotExecuted("This host does not create a window of the menu class directly.")
	try {
		_TrayMenuStyle_OnPopupStart(0, 6, Hwnd, 0, 0, 0, 0)
		AssertEqual(1, _TrayMenuStyle.Seen, "a popup menu window is reached")
		AssertEqual(_TrayMenuStyle.LastResult == 0 ? 1 : 0, _TrayMenuStyle.Styled,
			"only a window DWM accepted counts as styled")
		_TrayMenuStyle_OnPopupStart(0, 6, 0, 0, 0, 0, 0)
		AssertEqual(1, _TrayMenuStyle.Seen, "an event without a window is ignored")
	} finally DllCall("DestroyWindow", "ptr", Hwnd)
}
Test("menu style theme: the popup event styles a window of the menu class", (*) => _TMST_With(_TMST_PopupWindow))

_TMST_TheThemeIsReadOnce(Count, Key) {
	Name := Buffer(StrPut("ImmersiveColorSet", "UTF-16"), 0)
	StrPut("ImmersiveColorSet", Name, "UTF-16")
	Delays := _CBB_Timers(TrayMenuStyle_ApplyTheme, () => _TrayMenuStyle_OnSettingChange(0, Name.Ptr, 0x1A, 0))
	AssertEqual("-1", _NIL_Join(Delays), "once, on the very next timer turn")
}
Test("menu style theme: a change of theme is followed on the next timer turn",
	(*) => _TMST_With(_TMST_TheThemeIsReadOnce))
