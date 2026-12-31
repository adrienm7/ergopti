; tests/unit/tray/test_menu_style_calls.ahk

; ==============================================================================
; MODULE: Native Menu Style Calls
; DESCRIPTION:
; What tray/adapters/menu_style.ahk asks of Windows and says about each answer,
; recorded at the DllCall boundary: the DWM attributes and colors of a popup,
; the window event hook, the high contrast query, the uxtheme entries, and every
; refusal Windows can give, with the log line it leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body while every call of the built-in Fn is recorded and returns the
; argument lists. Answer(Args) may return { Value } to answer instead of Windows;
; it must not call Fn itself.
_MSC_Recorded(Fn, Body, Answer := 0) {
	Calls := []
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Recorder(Self, Args*) {
		Calls.Push(Args)
		if HasMethod(Answer) {
			Faked := Answer(Args)
			if IsObject(Faked)
				return Faked.Value
		}
		return Native(Self, Args*)
	}
	Fn.DefineProp("Call", { Call: Recorder })
	try Body()
	finally Fn.DeleteProp("Call")
	return Calls
}

; A DllCall target: AutoHotkey resolves a literal name to its address at load time.
_MSC_Target(Dll, Name) {
	Module := DllCall("LoadLibraryW", "str", Dll, "ptr")
	return { Name: Name, Address: Module ? DllCall("GetProcAddress", "ptr", Module, "astr", Name, "ptr") : -1 }
}

; Whether recorded DllCall arguments call Target.
_MSC_Is(Args, Target) {
	First := Args[1]
	if First is Integer
		return First == Target.Address
	return First = Target.Name || RegExMatch(First, "i)\\" . Target.Name . "$")
}

_MSC_Only(Calls, Target) {
	Found := []
	for Args in Calls
		if _MSC_Is(Args, Target)
			Found.Push(Args)
	return Found
}

; The recorded OnMessage calls for WM_SETTINGCHANGE.
_MSC_SettingChanges(Calls) {
	Found := []
	for Args in Calls
		if Args[1] == 0x1A
			Found.Push(Args)
	return Found
}

; Runs Body with a fresh module, retired afterwards.
_MSC_Fresh(Body) {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := 0
	try Body()
	finally {
		if IsObject(_TrayMenuStyle) && _TrayMenuStyle.Hook
			TrayMenuStyle_Shutdown()
		_TrayMenuStyle := Saved
	}
}

; Runs Body with a window of the popup menu class.
_MSC_WithPopup(Body) {
	Hwnd := _MWS_PopupWindow()
	if !Hwnd
		TestNotExecuted("This host does not create a window of the menu class directly.")
	try Body(Hwnd)
	finally DllCall("DestroyWindow", "ptr", Hwnd)
}





; ===================================
; ===================================
; ======= 2/ Popup attributes =======
; ===================================
; ===================================

_MSC_PopupIsAskedCornersAndBorder(Count, Key) {
	_MSC_WithPopup(_Body)
	_Body(Hwnd) {
		global _TrayMenuStyle
		Dwm := _MSC_Target("dwmapi", "DwmSetWindowAttribute")
		Accept := (Args) => _MSC_Is(Args, Dwm) ? { Value: 0 } : 0
		for Dark in [false, true] {
			_TrayMenuStyle.Dark := Dark
			Styled := _TrayMenuStyle.Styled
			Result := ""
			All := _MSC_Recorded(DllCall, () => Result := TrayMenuStyle_StylePopup(Hwnd), Accept)
			Calls := _MSC_Only(All, Dwm)
			ClassRead := _MSC_Only(All, _MSC_Target("user32", "GetClassNameW"))[1]
			AssertEqual(ClassRead[5].Size, ClassRead[7] * 2, "Windows is told the whole class buffer, and no more")
			AssertTrue(Result, "both attributes are applied")
			AssertEqual(Styled + 1, _TrayMenuStyle.Styled)
			AssertEqual(0, _TrayMenuStyle.LastResult)
			AssertEqual(2, Calls.Length, "the corner, then the border")
			for Index, Expected in [[33, 3], [34, Dark ? 0x3C3C3C : 0xE5E5E5]] {
				AssertEqual(Hwnd, Calls[Index][3])
				AssertEqual(Expected[1], Calls[Index][5], "DWMWA attribute " . Expected[1])
				AssertEqual(Expected[2], NumGet(Calls[Index][7], 0, "uint"), "its value")
				AssertEqual(4, Calls[Index][9], "a 4-byte attribute")
			}
		}
	}
}
Test("menu style calls: a popup is asked small rounded corners and the border of its theme",
	(*) => _TMST_With(_MSC_PopupIsAskedCornersAndBorder))

_MSC_RefusedAttributeIsSaid(Count, Key) {
	_MSC_WithPopup(_Body)
	_Body(Hwnd) {
		global _TrayMenuStyle
		Dwm := _MSC_Target("dwmapi", "DwmSetWindowAttribute")
		Asked := { N: 0, Refused: 0 }
		Answer(Args) {
			if !_MSC_Is(Args, Dwm)
				return 0
			Asked.N += 1
			return { Value: Asked.N == Asked.Refused ? -2147467259 : 0 }
		}
		for Refused in [1, 2] {
			Asked.N := 0, Asked.Refused := Refused
			Result := ""
			Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Result := TrayMenuStyle_StylePopup(Hwnd), Answer))
			AssertFalse(Result, "a refused attribute is reported")
			AssertEqual(Refused, Asked.N, "no border is asked after a refused corner")
			AssertEqual(-2147467259, _TrayMenuStyle.LastResult)
			AssertEqual(0, _TrayMenuStyle.Styled)
			AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]",
				"DwmSetWindowAttribute refused a menu window (0x80004005); it keeps square corners."))
		}
	}
}
Test("menu style calls: a refused corner or border is said with its HRESULT",
	(*) => _TMST_With(_MSC_RefusedAttributeIsSaid))





; =====================================
; =====================================
; ======= 3/ Hook and lifecycle =======
; =====================================
; =====================================

_MSC_HookIsThisProcessesPopupStart() {
	_MSC_Fresh(_Body)
	_Body() {
		global _TrayMenuStyle
		Hook := _MSC_Target("user32", "SetWinEventHook")
		Messages := [], Calls := [], Freed := []
		Lines := _MWT_Logged(() => Messages := _MSC_Recorded(OnMessage,
			() => Calls := _MSC_Recorded(DllCall, () => TrayMenuStyle_Init("10.0.22000"))))
		Asked := _MSC_Only(Calls, Hook)
		AssertEqual(1, Asked.Length)
		Args := Asked[1]
		AssertEqual(6, Args[3], "EVENT_SYSTEM_MENUPOPUPSTART from")
		AssertEqual(6, Args[5], "to EVENT_SYSTEM_MENUPOPUPSTART")
		AssertEqual(0, Args[7], "no module: the callback lives in this process")
		AssertEqual(_TrayMenuStyle.Callback, Args[9])
		AssertEqual(DllCall("GetCurrentProcessId", "uint"), Args[11], "this process only")
		AssertEqual(0, Args[13], "every thread")
		AssertEqual(0, Args[15], "WINEVENT_OUTOFCONTEXT")
		Messages := _MSC_SettingChanges(Messages)
		AssertEqual(1, Messages.Length, "the theme change is watched")
		AssertTrue(Messages[1][2] == _TrayMenuStyle_OnSettingChange && Messages[1].Length == 2)
		AssertEqual(1, _MWT_Count(Lines, "[START] [TrayMenuStyle]", "Styling the native menus for Windows 10.0.22000"))
		AssertEqual(1, _MWT_Count(Lines, "[SUCCESS] [TrayMenuStyle]", "Native menus styled (dark mode ",
			"rounded corners on, theme "))
		Lines := _MWT_Logged(() => TrayMenuStyle_Init("10.0.22000"))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "twice; the second call is refused."))
		Callback := _TrayMenuStyle.Callback
		Messages := _MSC_Recorded(OnMessage, () => Freed := _MSC_Recorded(CallbackFree, TrayMenuStyle_Shutdown))
		AssertEqual(1, Freed.Length, "the shutdown frees the hook's callback")
		AssertEqual(Callback, Freed[1][1])
		Messages := _MSC_SettingChanges(Messages)
		AssertEqual(1, Messages.Length)
		AssertEqual(0, Messages[1][3], "and stops watching the theme")
	}
}
Test("menu style calls: the hook watches this process's popups and the shutdown retires it",
	_MSC_HookIsThisProcessesPopupStart)

_MSC_RefusedUnhookKeepsTheCallback() {
	_MSC_Fresh(_Body)
	_Body() {
		global _TrayMenuStyle
		TrayMenuStyle_Init("10.0.22000")
		Unhook := _MSC_Target("user32", "UnhookWinEvent")
		Result := ""
		Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Result := TrayMenuStyle_Shutdown(),
			(Args) => _MSC_Is(Args, Unhook) ? { Value: 0 } : 0))
		AssertFalse(Result, "a refused unhook is reported")
		AssertTrue(_TrayMenuStyle.Hook != 0 && _TrayMenuStyle.Callback != 0, "the hook may still call its callback")
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "UnhookWinEvent refused the menu popup hook (error"))
		AssertTrue(TrayMenuStyle_Shutdown(), "a later unhook retires it")
	}
}
Test("menu style calls: a refused unhook keeps the callback and says so", _MSC_RefusedUnhookKeepsTheCallback)

_MSC_RefusedHookFreesItsCallback() {
	_MSC_Fresh(_Body)
	_Body() {
		global _TrayMenuStyle
		Hook := _MSC_Target("user32", "SetWinEventHook")
		Refuse := (Args) => _MSC_Is(Args, Hook) ? { Value: 0 } : 0
		Freed := []
		Lines := _MWT_Logged(() => Freed := _MSC_Recorded(CallbackFree,
			() => _MSC_Recorded(DllCall, () => AssertTrue(TrayMenuStyle_Init("10.0.22000")), Refuse)))
		AssertEqual(0, _TrayMenuStyle.Hook)
		AssertEqual(0, _TrayMenuStyle.Callback, "the refused hook's callback is freed")
		AssertEqual(1, Freed.Length)
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "SetWinEventHook refused the menu popup hook (error",
			"the menus keep square corners."))
		Installed := ""
		_MSC_Recorded(DllCall, () => Installed := _TrayMenuStyle_InstallHook(), Refuse)
		AssertFalse(Installed, "a refused hook answers false")
		AssertTrue(_TrayMenuStyle_InstallHook(), "an installed hook answers true")
	}
}
Test("menu style calls: a refused hook frees its callback and says so", _MSC_RefusedHookFreesItsCallback)

_MSC_OldWindowsSaysWhatItLacks() {
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	try _MWS_WithEntries("SetThemeAppProperties", "IsThemeActive", () => _MSC_Fresh(_Body))
	finally DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
	_Body() {
		global _TrayMenuStyle
		Lines := _MWT_Logged(() => TrayMenuStyle_Init("10.0.17763"))
		AssertEqual(0, _TrayMenuStyle.FlushMenuThemes, "1809 is not opted into dark mode")
		AssertEqual(1, _MWT_Count(Lines, "[INFO] [TrayMenuStyle]",
			"Dark menus need Windows 10 1903 or later; the menus stay light."))
		AssertEqual(1, _MWT_Count(Lines, "[INFO] [TrayMenuStyle]",
			"Rounded menus need Windows 11; the menus keep square corners."))
		AssertEqual(1, _MWT_Count(Lines, "Native menus styled (dark mode off, rounded corners off, theme light)."))
		TrayMenuStyle_Shutdown()
	}
}
Test("menu style calls: an older Windows says what its menus lack", _MSC_OldWindowsSaysWhatItLacks)

_MSC_SupportEdges() {
	AssertTrue(TrayMenuStyle_Support("10.0.18362").Dark, "1903 itself has dark menus")
	AssertTrue(TrayMenuStyle_Support("10.0.22000").Corners, "the first Windows 11 build has corners")
	Err := _MWT_Thrown(() => TrayMenuStyle_Support("11"))
	AssertTrue(Err is ValueError)
	AssertEqual("Not a Windows version: '11'", Err.Message)
	AssertEqual("TrayMenuStyle_Support", Err.What)
	AssertEqual(0x7A7A7A, TrayMenuStyle_DarkTextColor(true), "a disabled dark row's gray")
}
Test("menu style calls: the first builds of each part and a refused version", _MSC_SupportEdges)

_MSC_PopupEventIsCounted() {
	Before := HotPathWinEvents.count
	_TrayMenuStyle_OnPopupStart(0, 6, 0, 0, 0, 0, 0)
	AssertEqual(Before + 1, HotPathWinEvents.count, "each window event is counted for the hot path report")
}
Test("menu style calls: each popup event is counted by the hot path profiler", _MSC_PopupEventIsCounted)





; ========================
; ========================
; ======= 4/ Theme =======
; ========================
; ========================

_MSC_AllowDarkAnswers() {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	Load := _MSC_Target("kernel32", "LoadLibraryW")
	try {
		_TrayMenuStyle := { FlushMenuThemes: 0 }
		Result := ""
		Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Result := _TrayMenuStyle_AllowDark(),
			(Args) => _MSC_Is(Args, Load) && Args[3] = "uxtheme.dll" ? { Value: 0 } : 0))
		AssertFalse(Result, "no uxtheme, no dark mode")
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "uxtheme.dll could not be loaded (error",
			"the menus stay light."))
		AssertEqual(0, _MWT_Count(Lines, "exports no ordinal"), "nothing is asked of a module that did not load")
		Resolve := _MSC_Target("kernel32", "GetProcAddress")
		Asked := []
		for Args in _MSC_Only(_MSC_Recorded(DllCall, _TrayMenuStyle_AllowDark), Resolve)
			Asked.Push(Args[5])
		AssertEqual("135 136", Asked.Length == 2 ? Asked[1] . " " . Asked[2] : Asked.Length,
			"SetPreferredAppMode and FlushMenuThemes are resolved by their ordinals")
		_TrayMenuStyle.FlushMenuThemes := 0
		_MWS_WithEntries("NoSuchUxthemeEntry", "IsThemeActive", () => Result := _TrayMenuStyle_AllowDark())
		AssertFalse(Result, "a missing entry is refused")
		Calls := []
		_MWS_WithEntries("SetThemeAppProperties", "IsThemeActive",
			() => Calls := _MSC_Recorded(DllCall, () => Result := _TrayMenuStyle_AllowDark()))
		AssertTrue(Result, "both entries are taken")
		Flushed := 0
		for Args in Calls
			Flushed += Args.Length == 1 && Args[1] == _TrayMenuStyle.FlushMenuThemes
		AssertEqual(1, Flushed, "the menu themes are flushed once")
	} finally {
		DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
		_TrayMenuStyle := Saved
	}
}
Test("menu style calls: dark mode needs uxtheme and its two entries, then flushes", _MSC_AllowDarkAnswers)

; SystemParametersInfoW(SPI_GETHIGHCONTRAST) answered with the given flags.
_MSC_Contrast(Flags, Ok := 1) {
	Spi := _MSC_Target("user32", "SystemParametersInfoW")
	Answer(Args) {
		if !_MSC_Is(Args, Spi) || Args[3] != 0x42
			return 0
		NumPut("uint", Flags, Args[7], 4)
		return { Value: Ok }
	}
	return { Target: Spi, Answer: Answer }
}

_MSC_HighContrastStaysLight(Count, Key) {
	global _TrayMenuStyle
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Contrast := _MSC_Contrast(1)
	Dark := ""
	Calls := _MSC_Only(_MSC_Recorded(DllCall, () => Dark := TrayMenuStyle_ApplyTheme(), Contrast.Answer),
		Contrast.Target)
	AssertFalse(Dark, "high contrast keeps the system's colors")
	AssertEqual(1, Calls.Length)
	AssertEqual(0x42, Calls[1][3], "SPI_GETHIGHCONTRAST")
	AssertEqual(Calls[1][7].Size, Calls[1][5], "the structure's own size")
	AssertEqual(Calls[1][7].Size, NumGet(Calls[1][7], 0, "uint"), "cbSize is set")
	AssertEqual(0, Calls[1][9], "no profile update")
	_MSC_Recorded(DllCall, () => Dark := TrayMenuStyle_ApplyTheme(), _MSC_Contrast(0).Answer)
	AssertTrue(Dark, "control: without high contrast the dark theme is followed")
}
Test("menu style calls: high contrast keeps the menus light", (*) => _TMST_With(_MSC_HighContrastStaysLight))

_MSC_UnreadableContrastIsSaid(Count, Key) {
	global _TrayMenuStyle
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Refused := _MSC_Contrast(0, 0)
	Dark := ""
	Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Dark := TrayMenuStyle_ApplyTheme(), Refused.Answer))
	AssertFalse(Dark, "the current look is kept")
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "The menus could not follow the theme change:"))
	Err := 0
	_MSC_Recorded(DllCall, () => Err := _MWT_Thrown(_TrayMenuStyle_ReadDark), Refused.Answer)
	AssertTrue(Err is OSError)
	AssertEqual("SystemParametersInfo gave no high contrast state", Err.Extra)
	AssertEqual("_TrayMenuStyle_ReadDark", Err.What)
}
Test("menu style calls: an unreadable high contrast state is said", (*) => _TMST_With(_MSC_UnreadableContrastIsSaid))

_MSC_ThemeChangeIsSaidOnce(Count, Key) {
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Lines := _MWT_Logged(TrayMenuStyle_ApplyTheme)
	AssertEqual(1, _MWT_Count(Lines, "[INFO] [TrayMenuStyle]", "The menus now follow the dark theme."))
	Lines := _MWT_Logged(TrayMenuStyle_ApplyTheme)
	AssertEqual(0, _MWT_Count(Lines, "The menus now follow"), "an unchanged theme says nothing")
	RegWrite(1, "REG_DWORD", Key, "AppsUseLightTheme")
	Lines := _MWT_Logged(TrayMenuStyle_ApplyTheme)
	AssertEqual(1, _MWT_Count(Lines, "The menus now follow the light theme."))
}
Test("menu style calls: a change of theme is said once", (*) => _TMST_With(_MSC_ThemeChangeIsSaidOnce))

_MSC_DefaultKeyIsWindowsOwn() {
	global _TrayMenuStyle
	Saved := _TrayMenuStyle
	_TrayMenuStyle := { FlushMenuThemes: 1 }
	Dark := ""
	try {
		Expected := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
			"AppsUseLightTheme", 1) == 0
		_MSC_Recorded(DllCall, () => Dark := _TrayMenuStyle_ReadDark(), _MSC_Contrast(0).Answer)
		AssertEqual(Expected, Dark, "the apps' theme is read where Windows records it")
	} finally _TrayMenuStyle := Saved
}
Test("menu style calls: the theme is read from Windows' own personalization key", _MSC_DefaultKeyIsWindowsOwn)

_MSC_InitFollowsTheDarkTheme(Count, Key) {
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	try _MWS_WithEntries("SetThemeAppProperties", "IsThemeActive", () => _MSC_Fresh(_Body))
	finally DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
	_Body() {
		TrayMenuStyle_Init("10.0.19045")
		AssertTrue(TrayMenuStyle_IsDark(), "the apps' dark theme is read at initialization")
		TrayMenuStyle_Shutdown()
	}
}
Test("menu style calls: initialization reads the apps' dark theme", (*) => _TMST_With(_MSC_InitFollowsTheDarkTheme))

_MSC_AnUnreadThemeIsNotDark(Count, Key) {
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Refused := _MSC_Contrast(0, 0)
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	try _MWS_WithEntries("SetThemeAppProperties", "IsThemeActive", () => _MSC_Fresh(_Body))
	finally DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
	_Body() {
		Calls := _MSC_Only(_MSC_Recorded(DllCall, () => _MWT_Thrown(() => TrayMenuStyle_Init("10.0.19045")),
			Refused.Answer), Refused.Target)
		AssertEqual(1, Calls.Length, "control: the theme was asked for, and Windows refused")
		AssertFalse(TrayMenuStyle_IsDark(), "a theme nobody could read is not called dark")
		TrayMenuStyle_Shutdown()
	}
}
Test("menu style calls: a theme that cannot be read at initialization is not dark",
	(*) => _TMST_With(_MSC_AnUnreadThemeIsNotDark))

_MSC_AnUnreadThemeDoesNotStopTheStart(Count, Key) {
	RegWrite(0, "REG_DWORD", Key, "AppsUseLightTheme")
	Before := DllCall("uxtheme\GetThemeAppProperties", "uint")
	try _MWS_WithEntries("SetThemeAppProperties", "IsThemeActive", () => _MSC_Fresh(_Body))
	finally DllCall("uxtheme\SetThemeAppProperties", "uint", Before)
	_Body() {
		global _TrayMenuStyle
		Messages := [], Started := ""
		Lines := _MWT_Logged(() => Messages := _MSC_Recorded(OnMessage, () => _MSC_Recorded(DllCall,
			() => Started := TrayMenuStyle_Init("10.0.22000"), _MSC_Contrast(0, 0).Answer)))
		AssertTrue(Started, "the application goes on starting")
		AssertFalse(TrayMenuStyle_IsDark())
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuStyle]", "The theme of the menus could not be read at the start:",
			"SystemParametersInfo gave no high contrast state"))
		AssertTrue(_TrayMenuStyle.Hook != 0, "the menus still get their rounded corners")
		AssertEqual(1, _MSC_SettingChanges(Messages).Length, "a later change of theme is still followed")
		AssertEqual(1, _MWT_Count(Lines, "[SUCCESS] [TrayMenuStyle]", "theme light)."))
		TrayMenuStyle_ApplyTheme()
		AssertTrue(TrayMenuStyle_IsDark(), "once Windows answers, the dark theme is followed")
		TrayMenuStyle_Shutdown()
	}
}
Test("menu style calls: a theme that cannot be read does not stop the start",
	(*) => _TMST_With(_MSC_AnUnreadThemeDoesNotStopTheStart))

_MSC_DarkRowsAskTheDarkClass() {
	global _TrayMenuStyle, _TrayMenuFont
	SavedStyle := _TrayMenuStyle, SavedFont := _TrayMenuFont
	_TrayMenuStyle := { Dark: true }
	_TrayMenuFont := { Theme: 0, ThemeOpened: false, ThemeDark: false, DarkRefused: false }
	Active := _MSC_Target("uxtheme", "IsThemeActive"), Open := _MSC_Target("uxtheme", "OpenThemeData")
	Classes := []
	Answer(Args) {
		if _MSC_Is(Args, Active)
			return { Value: 1 }
		if _MSC_Is(Args, Open)
			return (Classes.Push(Args[5]), { Value: 0 })
		return 0
	}
	try _MSC_Recorded(DllCall, _TrayMenuFont_Theme, Answer)
	finally _TrayMenuStyle := SavedStyle, _TrayMenuFont := SavedFont
	AssertEqual(2, Classes.Length, "the dark class is asked, then MENU after its refusal")
	AssertEqual("DarkMode_ImmersiveStart::Menu", Classes[1], "the dark popup menu's own class")
	AssertEqual("MENU", Classes[2])
}
Test("menu style calls: dark reading-font rows ask the dark popup menu's theme class", _MSC_DarkRowsAskTheDarkClass)
