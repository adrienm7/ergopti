; keyboard/engine/keys/copilot/copilot_chord.ahk

; ==============================================================================
; MODULE: Tap-Holds — The Copilot Key's Chord
; DESCRIPTION:
; The Copilot key of recent PC keyboards has no scan code of its own. Its
; firmware sends Left Win (SC15B), Left Shift (SC02A), then F23 (SC06E), each
; about a millisecond apart. Most keyboards then hold F23 down until the key is
; let go and release F23, Left Shift and Left Win in that order; some (reported
; on Dell laptops) send the whole chord, releases included, at the press. The
; low-level keyboard hook AutoHotkey installs is the lowest level a user-mode
; program reads, and it only ever sees those three keys: no AutoHotkey version
; and no scan code gives the key an identity of its own. Windows' own « Copilot
; key » setting chooses the app it opens, not what the keyboard sends.
;
; This file holds the chord's logic as named functions with seams, so the unit
; suite evaluates it without hooking the keyboard; copilot.ahk binds the
; hotkeys on F23's scan code.
;
; FEATURES & RATIONALE:
; 1. Recognition: F23 is the Copilot key only while Left Win and Left Shift are
;    physically down. A real F23 key pressed alone stays F23.
; 2. Swallowing: the Win and Shift the key came with reached the system before
;    F23 told them apart. They are released logically before the tap or the
;    hold runs, Win after the menu mask (A_MenuMaskKey), so Start does not open
;    and no Win or Shift stays down under the configured action. A Win or Left
;    Shift tap-hold that took a synthetic hold for that press gives it back;
;    its own tap is cancelled by the key history (F23 was pressed under it).
; 3. Hold: read from F23's release. A press shorter than the timing registry's
;    tap_hold.copilot_instant_release_ms is a keyboard that releases the key at
;    once: no hold can be read there, only the tap works, the driver logs it
;    once as a WARNING and the Copilot key's submenu says so.
; 4. The native tap (no tap action set, a hold set) sends the chord again, so
;    a tap still opens what Windows binds to the key.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The chord =======
; ============================
; ============================

; The two keys the firmware sends before F23, in the order they are released
; logically: Shift first, Win last, after the menu mask.
global COPILOT_CHORD_MODIFIERS := ["LShift", "LWin"]

; The tap-hold keys whose own owner may have taken a synthetic hold for the
; Win and Left Shift of a Copilot press.
global COPILOT_CHORD_TAP_HOLD_KEYS := ["left_shift", "win"]

; Whether F23 is arriving as the Copilot key: Left Win and Left Shift are
; physically down. Read by copilot.ahk's #HotIf, so it is safe at parse time.
; @param IsDownFn {Func} Test seam; production reads KS_IsDown.
; @returns {Boolean}
CopilotChordIsHeld(IsDownFn := 0) {
	if !IsObject(IsDownFn)
		IsDownFn := KS_IsDown
	return IsDownFn.Call("LWin") && IsDownFn.Call("LShift")
}

; The keystrokes that take back the Win and Shift a Copilot press left down:
; the menu mask first, then the release of each one logically down.
; @param IsLogicallyDownFn {Func} Name -> Boolean, the key's logical state.
; @returns {String} The SendInput payload, "" when neither is down.
CopilotChordReleasePayload(IsLogicallyDownFn) {
	global COPILOT_CHORD_MODIFIERS
	Ups := ""
	for _, Name in COPILOT_CHORD_MODIFIERS {
		if IsLogicallyDownFn.Call(Name)
			Ups .= "{" . Name . " up}"
	}
	if (Ups == "")
		return ""
	return "{Blind}{" . A_MenuMaskKey . "}" . Ups
}

; Swallows the Win and Shift of a Copilot press, before its tap or hold runs.
; @param SendFn {Func} Test seam: Payload -> verdict; production sends through
;        the text sender.
; @param RetractFn {Func} Test seam: KeyId -> Boolean; production hands back
;        the hold a tap-hold owner took (TapHoldRetractOwnedModifier).
; @param IsLogicallyDownFn {Func} Test seam: Name -> Boolean.
; @returns {Boolean} False when the release could not be sent: the press then
;          runs nothing, and the error is logged.
CopilotSwallowChord(SendFn := 0, RetractFn := 0, IsLogicallyDownFn := 0) {
	global COPILOT_CHORD_TAP_HOLD_KEYS, _TapHoldModifierIsHeld
	if !IsObject(SendFn)
		SendFn := (Payload) => _TextSenderSendBatch(Payload, "Copilot chord release")
	if !IsObject(RetractFn)
		RetractFn := TapHoldRetractOwnedModifier
	if !IsObject(IsLogicallyDownFn)
		IsLogicallyDownFn := _TapHoldModifierIsHeld
	for _, KeyId in COPILOT_CHORD_TAP_HOLD_KEYS
		RetractFn.Call(KeyId)
	Payload := CopilotChordReleasePayload(IsLogicallyDownFn)
	if (Payload == "")
		return true
	if !SendFn.Call(Payload) {
		try LoggerError("TapHoldDispatch", "The Win and Shift of a Copilot key press could not be released; the press runs nothing.")
		return false
	}
	return true
}

; Logs, once per run, a Copilot press that the keyboard released at once: such
; a keyboard sends no hold, so only the key's tap works on it.
; @param Result {Map} The owner's result ("elapsed_ms").
; @param WarnFn {Func} Test seam: Ms -> nothing; production logs a WARNING.
; @param ThresholdMs {Integer} Test seam; production reads the timing registry.
; @returns {Boolean} True when the press was released at once.
CopilotReportRelease(Result, WarnFn := 0, ThresholdMs := unset) {
	static Reported := false
	if !(Result is Map) || !Result.Has("elapsed_ms")
		throw ValueError("A Copilot press result names its duration.", -1)
	if !IsSet(ThresholdMs)
		ThresholdMs := TimingsGet("tap_hold", "copilot_instant_release_ms")
	if (Result["elapsed_ms"] >= ThresholdMs)
		return false
	if IsObject(WarnFn) {
		WarnFn.Call(Result["elapsed_ms"])
	} else if !Reported {
		Reported := true
		try LoggerWarn("TapHoldDispatch", "This keyboard released the Copilot key {1} ms after its press: it sends no hold, so only the key's tap works.", Result["elapsed_ms"])
	}
	return true
}

; Sends the Copilot chord again, for a press whose tap is the key itself. The
; chord is the shared catalogue's « Copilot » action (actions.toml, generated
; into GestureEmitActionsData), so the key and the action send one keystroke.
; @param PressFn {Func} Test seam: (Key, Mods) -> verdict; production presses
;        the key through the text sender (TextPressKey).
; @returns {Boolean} The sender's verdict.
CopilotReplayChord(PressFn := 0) {
	if !IsObject(PressFn)
		PressFn := TextPressKey
	Rows := GestureEmitActionsData()
	if !Rows.Has("copilot")
		throw Error("The action catalogue has no Copilot action to replay the key with.", -1)
	Row := Rows["copilot"]
	return PressFn.Call(Row.Key, Row.Mods)
}
