; platform/system/game_chat_ports.ahk

; ==============================================================================
; MODULE: Game Chat Ports (Windows)
; DESCRIPTION:
; The native calls of the game chat mode (modules/keymap/keylayout/
; game_chat_mode.ahk), the twin of macos/platform/system/game_chat_ports.lua:
; the letters a keyboard layout types, the resync chord's hotkey, the session
; lock notice, the chat badge (the driver's notice banner, which is never
; activated, so the keys keep reaching the game), and for the chat detection
; the game window's frame, whether it covers its monitor and the saved
; reference image. The owner keeps the rules; this file only calls the OS and
; AutoHotkey's binding API.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\core\ui\adapters\notice_banner.ahk

; MAPVK_VSC_TO_VK: a scan code to the virtual key the layout gives it.
global GAME_CHAT_PORTS_MAPVK_VSC_TO_VK := 1
; WM_WTSSESSION_CHANGE and its lock and unlock codes, NOTIFY_FOR_THIS_SESSION.
global GAME_CHAT_PORTS_WM_WTSSESSION_CHANGE := 0x2B1
global GAME_CHAT_PORTS_WTS_SESSION_LOCK := 0x7
global GAME_CHAT_PORTS_WTS_SESSION_UNLOCK := 0x8
global GAME_CHAT_PORTS_NOTIFY_FOR_THIS_SESSION := 0

/**
 * Calls Callback when this session locks or unlocks: the key releases made
 * meanwhile (Win+L's own Win) never reach the keyboard hook.
 * @param {Func} Callback Called with no argument.
 * @throws {OSError} When Windows refuses the session notifications.
 */
GameChatPorts_WatchSessionLock(Callback) {
	global GAME_CHAT_PORTS_WM_WTSSESSION_CHANGE, GAME_CHAT_PORTS_NOTIFY_FOR_THIS_SESSION
	if !DllCall("Wtsapi32\WTSRegisterSessionNotification", "Ptr", A_ScriptHwnd,
			"UInt", GAME_CHAT_PORTS_NOTIFY_FOR_THIS_SESSION, "Int")
		throw OSError(A_LastError, -1, "WTSRegisterSessionNotification")
	OnMessage(GAME_CHAT_PORTS_WM_WTSSESSION_CHANGE, _GameChatPorts_OnSession.Bind(Callback))
}

; Hands a lock or an unlock to the owner. It returns nothing, so the other
; listeners of the message (the keystats watchers) still receive it.
_GameChatPorts_OnSession(Callback, WParam, *) {
	global GAME_CHAT_PORTS_WTS_SESSION_LOCK, GAME_CHAT_PORTS_WTS_SESSION_UNLOCK
	if (WParam == GAME_CHAT_PORTS_WTS_SESSION_LOCK || WParam == GAME_CHAT_PORTS_WTS_SESSION_UNLOCK)
		Callback.Call()
}

/**
 * The chat badge: one banner, made at its first use.
 * @param {Boolean} Visible Shows the line, or takes it down.
 * @param {String} Text The translated line, read when shown.
 * @param {Integer} Hwnd The game window whose monitor shows it.
 */
GameChatPorts_Badge(Visible, Text := "", Hwnd := 0) {
	static Banner := 0
	if !Visible {
		if IsObject(Banner)
			Banner.Close()
		return
	}
	if !IsObject(Banner)
		Banner := NoticeBanner()
	Banner.Show(Text, Hwnd)
}

/**
 * The virtual key a layout gives a scan code.
 * @param {Integer} Hkl The layout; 0 is refused by the caller.
 * @param {Integer} Sc The scan code.
 * @returns {Integer} The virtual key, 0 when the layout maps none.
 */
GameChatPorts_ScanToVk(Hkl, Sc) {
	global GAME_CHAT_PORTS_MAPVK_VSC_TO_VK
	return DllCall("MapVirtualKeyExW", "UInt", Sc, "UInt", GAME_CHAT_PORTS_MAPVK_VSC_TO_VK, "Ptr", Hkl, "UInt")
}

/**
 * Binds one AltGr chord under its own criterion, then gives the global
 * context back so a later binding never inherits this criterion.
 * @param {String} Sc The chord's key, "SC029".
 * @param {Func} Criterion Whether the chord is live, given the hotkey name.
 * @param {Func} Callback What the chord does.
 */
GameChatPorts_BindAltGrChord(Sc, Criterion, Callback) {
	try {
		HotIf(Criterion)
		Hotkey("SC138 & " . Sc, Callback, "I2")
	} finally {
		HotIf()
	}
}

/**
 * A window's rectangle in screen pixels (the chat detection's game window).
 * @param {Integer} Hwnd
 * @returns {Map|Integer} x, y, width, height; 0 when it is gone or minimised.
 */
GameChatPorts_WindowFrame(Hwnd) {
	if !Hwnd || !WinExist("ahk_id " . Hwnd) || WinGetMinMax("ahk_id " . Hwnd) == -1
		return 0
	WinGetPos(&X, &Y, &Width, &Height, "ahk_id " . Hwnd)
	return Map("x", X, "y", Y, "width", Width, "height", Height)
}

/**
 * Whether a window covers its whole monitor, as an exclusive-fullscreen game does.
 * @param {Integer} Hwnd
 * @returns {Boolean}
 */
GameChatPorts_CoversMonitor(Hwnd) {
	; MONITOR_DEFAULTTONEAREST and the MONITORINFO size.
	static NEAREST := 2, INFO_SIZE := 40
	Frame := GameChatPorts_WindowFrame(Hwnd)
	if !IsObject(Frame)
		return false
	Monitor := DllCall("MonitorFromWindow", "Ptr", Hwnd, "UInt", NEAREST, "Ptr")
	Info := Buffer(INFO_SIZE, 0)
	NumPut("UInt", INFO_SIZE, Info)
	if !Monitor || !DllCall("GetMonitorInfoW", "Ptr", Monitor, "Ptr", Info)
		return false
	Left := NumGet(Info, 4, "Int"), Top := NumGet(Info, 8, "Int")
	Right := NumGet(Info, 12, "Int"), Bottom := NumGet(Info, 16, "Int")
	return Frame["x"] <= Left && Frame["y"] <= Top && Frame["x"] + Frame["width"] >= Right
		&& Frame["y"] + Frame["height"] >= Bottom
}

/**
 * Copies a captured PNG into the chat references' folder.
 * @param {String} Source
 * @param {String} Target
 * @returns {Boolean}
 */
GameChatPorts_SaveReference(Source, Target) {
	SplitPath(Target, , &Folder)
	DirCreate(Folder)
	FileCopy(Source, Target, true)
	return true
}

/**
 * Runs Fn once after a delay (the chat detection's next look).
 * @param {Integer} DelayMs At least one millisecond.
 * @param {Func} Fn
 */
GameChatPorts_Arm(DelayMs, Fn) {
	SetTimer(Fn, -Max(1, DelayMs))
}

/**
 * Cancels a look GameChatPorts_Arm scheduled.
 * @param {Func} Fn
 */
GameChatPorts_Disarm(Fn) {
	SetTimer(Fn, 0)
}

/**
 * Brings a game window to the front for its chat reference capture.
 * @param {Integer} Hwnd
 */
GameChatPorts_Activate(Hwnd) {
	WinActivate("ahk_id " . Hwnd)
}
