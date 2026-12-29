; hotstrings/engine/matcher/quiet_typing.ahk

; ==============================================================================
; MODULE: Quiet Typing (« leave my text alone »)
; DESCRIPTION:
; One switch, for a name, a foreign sentence or a line of code: while it is on,
; nothing changes what was typed unless the magic key asks for it. The Windows
; twin of _shared/hotstrings/engine/matcher/quiet_typing.lua, which says what
; stays out and why; both replay
; _shared/tests/corpus/hotstrings/quiet_typing_vectors.json.
;
; FEATURES & RATIONALE:
; 1. In memory only: each start begins with the switch off, as on the phones.
; 2. A change retires the previews decided under the other state.
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether the text is left alone.
global HSE_QuietTyping := false

/**
 * Whether the text is left alone.
 * @returns {Boolean}
 */
QuietTyping_IsOn() {
	global HSE_QuietTyping
	return HSE_QuietTyping
}

/**
 * Turns the switch over, tells the user and redraws the menu.
 * @param {Func} NotifyFn Optional seam, called with the localized notice.
 * @param {Func} RebuildFn Optional seam in place of the tray menu's rebuild.
 * @returns {Boolean} The new state.
 */
QuietTyping_Toggle(NotifyFn := 0, RebuildFn := 0) {
	global HSE_QuietTyping
	HSE_QuietTyping := !HSE_QuietTyping
	HSE_AdvanceRuntimeDecisionGeneration()
	LoggerInfo("HSE", "Quiet typing: {1}.", HSE_QuietTyping ? "on" : "off")
	Text := t(HSE_QuietTyping ? "notify.leave_text_alone_on" : "notify.leave_text_alone_off")
	HasMethod(NotifyFn, "Call") ? NotifyFn.Call(Text) : NotifierSend(Text, Map("level", "info"))
	HasMethod(RebuildFn, "Call") ? RebuildFn.Call() : RebuildTrayMenu()
	return HSE_QuietTyping
}

/**
 * Whether a hotstring stays out: the switch is on and the magic key does not end
 * its trigger. Without case, as a letter magic key completes an uppercase trigger.
 * @param {Object} Spec A registered entry.
 * @returns {Boolean}
 */
QuietTyping_Silences(Spec) {
	global HSE_QuietTyping, ScriptInformation
	if !HSE_QuietTyping
		return false
	MagicKey := ScriptInformation["MagicKey"]
	return SubStr(Spec.Trigger, -StrLen(MagicKey)) != MagicKey
}
