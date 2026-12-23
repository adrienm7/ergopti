; core/ui/adapters/page_background.ahk

; ==============================================================================
; MODULE: Page Window Appearance Adapter
; DESCRIPTION:
; Gives the windows that hold a page the page's own appearance: the colour shown
; until the page is drawn, the title bar and the few native controls beside a
; page. The pages follow the system's light or dark appearance; a window that
; kept one flashed white or black before its page, under a white title bar.
;
; FEATURES & RATIONALE:
; 1. The same switch as the page: WebView2 answers prefers-color-scheme from the
;    apps' Personalize value read here.
; 2. The page's own colours, generated from the shared colour scale.
; 3. The browser's blank canvas is white whatever the page. Its colour is given
;    through the environment variable Microsoft documents for this flash, before
;    any browser is created (setting it on the controller still flickers).
; 4. Live: the open windows change with the system, as their pages do.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\_generated\page_background.ahk

; The first build whose windows take a dark title bar: Windows 10 2004. Earlier
; ones keep the light one.
global WEBVIEW_DARK_CAPTION_BUILD := "10.0.19041"
global WEBVIEW_DWMWA_USE_IMMERSIVE_DARK_MODE := 20
; The canvas WebView2 shows before a page's first paint, 0xAARRGGBB.
global WEBVIEW_CANVAS_VARIABLE := "WEBVIEW2_DEFAULT_BACKGROUND_COLOR"
global WEBVIEW_WM_SETTINGCHANGE := 0x001A
; The windows dressed so far, by handle; a closed one leaves at the next change.
global _WebView_DressedWindows := Map()

/**
 * Whether the apps are dark. Windows without the value (before its dark mode) is
 * light, as WebView2 has it.
 * @param {Func} Read (Key, Name, Default) => value, for a test; the registry otherwise.
 * @returns {Boolean}
 */
WebView_AppsAreDark(Read := RegRead) {
	return Read("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) = 0
}

/**
 * Gives a page's window the system's appearance, now and at each change of it.
 * Called before the window is shown, after its native controls are added.
 * @param {Gui} Window
 * @param {Boolean} Dark The appearance, for a test; the system's otherwise.
 */
WebView_DressWindow(Window, Dark := WebView_AppsAreDark()) {
	global _WebView_DressedWindows
	_WebView_DressedWindows[Window.Hwnd] := true
	Window.BackColor := PageBackgroundOf(Dark)
	for Control in Window {
		if (Control.Type == "Text")
			Control.SetFont("c" . SubStr(PageInkOf(Dark), 3))
		else if (Control.Type == "Button")
			_WebView_SetControlTheme(Control.Hwnd, Dark)
	}
	_WebView_SetDarkCaption(Window.Hwnd, Dark)
}

/**
 * Follows the system's appearance from boot: the canvas of the browsers to come
 * and every window already open.
 */
WebView_WatchAppearance() {
	global WEBVIEW_WM_SETTINGCHANGE
	_WebView_PublishCanvas(WebView_AppsAreDark())
	OnMessage(WEBVIEW_WM_SETTINGCHANGE, _WebView_OnSettingChange)
	LoggerInfo("WebView", "The page windows follow the system's appearance.")
}

; Stops following at exit, before the driver's variables are freed
; (MenuPopulation_Shutdown explains why an exit can still dispatch messages).
WebView_StopWatchingAppearance() {
	global WEBVIEW_WM_SETTINGCHANGE
	OnMessage(WEBVIEW_WM_SETTINGCHANGE, _WebView_OnSettingChange, 0)
}

/**
 * Dresses the open windows again in the system's appearance.
 * @param {Boolean} Dark The appearance, for a test; the system's otherwise.
 * @returns {Integer} The windows dressed.
 */
WebView_RefreshAppearance(Dark := WebView_AppsAreDark()) {
	global _WebView_DressedWindows
	_WebView_PublishCanvas(Dark)
	Open := []
	for Hwnd in _WebView_DressedWindows
		if Window := GuiFromHwnd(Hwnd)
			Open.Push(Window)
	_WebView_DressedWindows := Map()
	for Window in Open
		WebView_DressWindow(Window, Dark)
	return Open.Length
}

; A handler must return at once: the windows change on a fresh timer turn.
_WebView_OnSettingChange(wParam, lParam, Msg, Hwnd) {
	if lParam && (StrGet(lParam, "UTF-16") == "ImmersiveColorSet")
		SetTimer(_WebView_FollowSystemChange, -1)
}

_WebView_FollowSystemChange() {
	try LoggerInfo("WebView", "The appearance changed: {1} page window(s) follow it.", WebView_RefreshAppearance())
	catch as Err
		LoggerError("WebView", "The page windows could not follow the appearance: {1}.", Err.Message)
}

_WebView_PublishCanvas(Dark) {
	global WEBVIEW_CANVAS_VARIABLE
	EnvSet(WEBVIEW_CANVAS_VARIABLE, "0xFF" . SubStr(PageBackgroundOf(Dark), 3))
}

; A title bar has no part in the page: a refusal is logged and the window opens.
_WebView_SetDarkCaption(Hwnd, Dark) {
	global WEBVIEW_DARK_CAPTION_BUILD, WEBVIEW_DWMWA_USE_IMMERSIVE_DARK_MODE
	if VerCompare(A_OSVersion, WEBVIEW_DARK_CAPTION_BUILD) < 0
		return
	Value := Buffer(4, 0)
	NumPut("int", Dark ? 1 : 0, Value)
	Result := DllCall("dwmapi\DwmSetWindowAttribute", "ptr", Hwnd, "uint", WEBVIEW_DWMWA_USE_IMMERSIVE_DARK_MODE,
		"ptr", Value, "uint", Value.Size, "int")
	if (Result != 0)
		LoggerWarn("WebView", "Windows refused the title bar's appearance (0x{1:08X}).", Result & 0xFFFFFFFF)
}

; Windows draws a dark button from its own dark theme class, a light one without.
_WebView_SetControlTheme(Hwnd, Dark) {
	Result := DllCall("uxtheme\SetWindowTheme", "ptr", Hwnd, "ptr", Dark ? StrPtr("DarkMode_Explorer") : 0,
		"ptr", 0, "int")
	if (Result != 0)
		LoggerWarn("WebView", "Windows refused a button's appearance (0x{1:08X}).", Result & 0xFFFFFFFF)
}
