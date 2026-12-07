; platform/system/game_chat_ports.ahk

; ==============================================================================
; MODULE: Game Chat Ports (Windows)
; DESCRIPTION:
; The native calls of the game chat mode (modules/keymap/keylayout/
; game_chat_mode.ahk), the twin of macos/platform/system/game_chat_ports.lua:
; the letters a keyboard layout types and the resync chord's hotkey. The owner
; keeps the rules; this file only calls the OS and AutoHotkey's binding API.
; ==============================================================================

#Requires AutoHotkey v2.0

; MAPVK_VSC_TO_VK: a scan code to the virtual key the layout gives it.
global GAME_CHAT_PORTS_MAPVK_VSC_TO_VK := 1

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
