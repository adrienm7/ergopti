; shortcuts/engine/sequences/layout_switch.ahk

; ==============================================================================
; MODULE: The System's Layout Switch Hotkey
; DESCRIPTION:
; Reads which modifiers Windows switches the keyboard layout or the input
; language with (Settings, « Switch between input languages »). Many people who
; keep AZERTY beside Ergopti have it on Ctrl+Shift, the very keys a release
; shortcut uses.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Reading the hotkey =======
; =====================================
; =====================================

; Where Windows keeps the choice, one value per hotkey ("1" Left Alt+Shift, "2"
; Ctrl+Shift, "3" none, "4" the key above Tab). "Hotkey" is the older name of the
; language one.
global LAYOUT_SWITCH_REGISTRY_KEY := "HKCU\Keyboard Layout\Toggle"
global LAYOUT_SWITCH_CTRL_SHIFT := "2"

/**
 * Whether Ctrl+Shift switches the layout or the language.
 * @param {Func} ReadFn Test seam: ReadFn(Name) gives a value of the registry key, "" when absent.
 * @returns {String} "ctrl_shift", or "" when Ctrl+Shift does nothing.
 */
LayoutSwitchHotkey(ReadFn := 0) {
	global LAYOUT_SWITCH_REGISTRY_KEY, LAYOUT_SWITCH_CTRL_SHIFT
	if !IsObject(ReadFn)
		ReadFn := (Name) => RegRead(LAYOUT_SWITCH_REGISTRY_KEY, Name, "")
	for Name in ["Layout Hotkey", "Language Hotkey", "Hotkey"] {
		if String(ReadFn.Call(Name)) == LAYOUT_SWITCH_CTRL_SHIFT
			return "ctrl_shift"
	}
	return ""
}

; The pairs of keys the hotkey switches the layout with, in the order of
; shortcut_sequences.json release_keys.
LayoutSwitchPairs(Hotkey) {
	return Hotkey == "ctrl_shift" ? [["left_ctrl", "left_shift"], ["left_ctrl", "right_shift"]] : []
}

; Whether the hotkey switches the layout with a pair.
LayoutSwitchUsesPair(Hotkey, Pair) {
	for Own in LayoutSwitchPairs(Hotkey)
		if Own[1] == Pair[1] && Own[2] == Pair[2]
			return true
	return false
}

; Whether a running release shortcut is on keys Windows switches the layout with.
ShortcutSequencesMeetLayoutSwitch() {
	global SHORTCUT_SEQUENCES_RUNTIME
	if SHORTCUT_SEQUENCES_RUNTIME == ""
		return false
	for Pair in SHORTCUT_SEQUENCES_RUNTIME["engine"].ReleasePairs()
		if LayoutSwitchUsesPair(SHORTCUT_SEQUENCES_RUNTIME["layout_switch"], Pair)
			return true
	return false
}
