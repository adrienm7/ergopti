; keyboard/engine/keys/lshift_lctrl.ahk
; Requires: TextSender

; ==============================================================================
; MODULE: Tap-Holds — LShift and LCtrl
; DESCRIPTION:
; LShift tap-hold (configurable action on tap / shift on hold) and LCtrl
; tap-hold (configurable action on tap / ctrl on hold). The tap action is
; freely selectable from GESTURE_ACTIONS via the tray menu picker.
;
; Preserved subtleties:
; - "~$" prefix: passthrough so the physical Shift/Ctrl still reaches the OS
;   during the KeyWait window (e.g. hotkeys that include Shift/Ctrl still fire).
; - A_PriorKey == "LShift"/"LControl" guard: allows firing the tap action for
;   very fast presses that complete under the tap threshold yet still feel
;   intentional, while blocking spurious taps triggered mid-shortcut.
; - LCtrl: KS_IsUp("SC03A") and KS_IsUp("SC038") guards prevent a spurious
;   paste when CapsLock+LCtrl or LAlt+LCtrl combinations are released.
; - A Shift or an LCtrl pressed under the other one is part of the shortcut their
;   release together is bound to, never a tap (ShortcutSequencesUnderPartner).
; - LCtrl: UpdateLastSentCharacter("LControl") keeps the hotstring engine in
;   sync with the physical key stream.
; - LCtrl: ~ IS used on SC01D so Ctrl+X combos still reach the OS during KeyWait.
; - AltGr: on a standard AltGr layout every AltGr press starts with a fake LCtrl
;   that reaches these SC01D hotkeys first, before the RAlt (the hook reads its
;   scan code 0x21D as SC01D). Held as Ctrl it passes through and the tap is
;   blocked by the prior-key guard (A_PriorKey is RAlt) and the activity
;   tracker; held as anything else, the RAlt hands that hold back and holds
;   LCtrl for AltGr (TapHoldAltGrTakesItsLCtrl).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 3/ LSHIFT AND LCTRL =======
; ===================================
; ===================================

_LShiftHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "left_shift"), "left_shift")
}

_LShiftHandleHold(PhysicalModifierPassthrough) {
	Alone := !ShortcutSequencesUnderPartner("left_shift")
	Result := TapHoldOwnImmediateModifier("left_shift", "SC02A",
		_LShiftHoldModKey(), TapHoldDuration(TapHold, "left_shift"),
		,,,,,, PhysicalModifierPassthrough)
	if (Result["tap"] and Result["elapsed_ms"] >= TapMinDurationMs() and TapHoldPriorKeyIsSelf("left_shift") and Alone)
		_LShiftDispatch()
}

; Gate: any configured tap action activates the handler.
; The hold behaviour (Shift staying Shift) is provided by the OS passthrough
; via the ~ prefix — no explicit hold logic is needed here.
_LshiftLctrlOnLSHIFTANDLCTRL(ThisHotkey) {
	Alone := !ShortcutSequencesUnderPartner("left_shift")
	; Pressed alone, the Shift still taps up to the lone tap window.
	DurationSec := TapHoldTapMaxMs("left_shift", TapHoldDuration(TapHold, "left_shift")) / 1000
	; Bounded (unlike a bare KeyWait): a lost SC02A key-up (focus stolen by a
	; UAC prompt, Suspend toggled mid-press) can never wedge this hotkey's
	; tap/hold discrimination forever (hold-keywait-whole-class).
	TimeBefore := A_TickCount
	Released := KS_WaitReleased("SC02A", DurationSec)
	TimeAfter := A_TickCount
	ElapsedMs := TickElapsed(TimeBefore, TimeAfter)
	GuardMs := DurationSec * 1000
	tap := Released and (ElapsedMs <= GuardMs)
	if LoggerIsDebugEnabled() {
		LoggerDebug("TapHoldLShift", "LShift release candidate: released={1}, elapsed_ms={2}, guard_ms={3}, prior={4}, tap={5}.",
			Released, ElapsedMs, GuardMs, A_PriorKey, tap)
	}
	if (
		tap
		and ElapsedMs >= TapMinDurationMs()
		and TapHoldPriorKeyIsSelf("left_shift")
		and Alone
	) { ; A_PriorKey allows fast shortcuts under the tap threshold without triggering the tap action mid-combo
		_LShiftDispatch()
	} else if (LoggerIsDebugEnabled()) {
		LoggerDebug("TapHoldLShift", "LShift tap dispatch blocked after release on '{1}'.", A_PriorKey)
	}
}

; Dispatch the configured tap action for LShift.
_LShiftDispatch() {
	try LoggerDebug("TapHoldDispatch", "LShift dispatch wrapper entered.")
	_TapHoldFireAction("left_shift")
}







; ==========================
; ==========================
; ======= 3.1) LCtrl =======
; ==========================
; ==========================

_LCtrlHoldModKey() {
	return ResolveHoldModifierKey(TapHoldHoldModifier(TapHold, "left_ctrl"), "left_ctrl")
}

_LCtrlHandleHold(PhysicalModifierPassthrough) {
	_TH_TakeAltGrPress("left_ctrl") ; a mark an unfinished press left
	CapsUp := KS_IsUp("SC03A")
	AltUp := KS_IsUp("SC038")
	Alone := !ShortcutSequencesUnderPartner("left_ctrl")
	Result := TapHoldOwnImmediateModifier("left_ctrl", "SC01D",
		_LCtrlHoldModKey(), TapHoldDuration(TapHold, "left_ctrl"),
		,,,,,, PhysicalModifierPassthrough)
	TapHoldRecordLCtrlPress()
	if (Result["tap"] and Result["elapsed_ms"] >= TapMinDurationMs()
		and TapHoldPriorKeyIsSelf("left_ctrl") and CapsUp and AltUp and Alone)
		_LCtrlDispatch()
}

_LCtrlHandleTapOnly() {
	_TH_TakeAltGrPress("left_ctrl") ; a mark an unfinished press left
	; Pressed alone, the Ctrl still taps up to the lone tap window.
	DurationSec := TapHoldTapMaxMs("left_ctrl", TapHoldDuration(TapHold, "left_ctrl")) / 1000
	CapsUp := KS_IsUp("SC03A") ; CapsLock must not be physically held
	AltUp := KS_IsUp("SC038") ; LAlt must not be physically held
	Alone := !ShortcutSequencesUnderPartner("left_ctrl") ; released with it, a shortcut
	; Bounded (unlike a bare KeyWait): a lost SC01D key-up can never wedge
	; this hotkey's tap/hold discrimination forever (hold-keywait-whole-class).
	TimeBefore := A_TickCount
	Released := KS_WaitReleased("SC01D", DurationSec)
	TimeAfter := A_TickCount
	ElapsedMs := TickElapsed(TimeBefore, TimeAfter)
	TapHoldRecordLCtrlPress()
	GuardMs := DurationSec * 1000
	tap := Released and (ElapsedMs <= GuardMs)
	if LoggerIsDebugEnabled() {
		LoggerDebug("TapHoldLCtrl", "LCtrl release candidate: released={1}, elapsed_ms={2}, guard_ms={3}, prior={4}, caps_up={5}, alt_up={6}, tap={7}.",
			Released, ElapsedMs, GuardMs, A_PriorKey, CapsUp, AltUp, tap)
	}
	if (
		tap
		and ElapsedMs >= TapMinDurationMs()
		and TapHoldPriorKeyIsSelf("left_ctrl")
		and CapsUp ; CapsLock must not be physically held
		and AltUp ; LAlt must not be physically held
		and Alone
	) {
		_LCtrlDispatch()
	} else if (LoggerIsDebugEnabled()) {
		LoggerDebug("TapHoldLCtrl", "LCtrl tap dispatch blocked after release on '{1}'.", A_PriorKey)
	}
}

; Dispatch the configured tap action for LCtrl.
_LCtrlDispatch() {
	try LoggerDebug("TapHoldDispatch", "LCtrl dispatch wrapper entered.")
	_TapHoldFireAction("left_ctrl")
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
LshiftLctrlHotkeys() {
	; When Shift is configured to remain Shift, let the physical edge reach the OS
	; before this thread runs. That edge makes even a 4 ms Shift+key chord eligible
	; for other AHK hotkeys without waiting for a synthetic modifier injection.
	Keys := CreatedHotkeys((ThisHotkey) => _LShiftHoldModKey() == "LShift" and not LayerEnabled)
	Keys.Create("~*$SC02A", (ThisHotkey) => _LShiftHandleHold(true))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "left_shift") != "" and _LShiftHoldModKey() != "LShift" and not LayerEnabled)
	Keys.Create("*$SC02A", (ThisHotkey) => _LShiftHandleHold(false))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_shift") != "" and TapHoldHoldModifier(TapHold, "left_shift") == "" and TapHoldHoldLayer(TapHold, "left_shift") == "" and not LayerEnabled)
	Keys.Create("~*$SC02A", _LshiftLctrlOnLSHIFTANDLCTRL)
	; Keep native Ctrl on the physical edge that Windows and applications already
	; own. Replacing it with a synthetic modifier can release Ctrl before a later
	; injected key arrives, as Windows clipboard history does after Enter/click.
	Keys := CreatedHotkeys((ThisHotkey) => _LCtrlHoldModKey() == "LCtrl" and not LayerEnabled)
	Keys.Create("~*$SC01D", (ThisHotkey) => _LCtrlHandleHold(true))
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldHoldModifier(TapHold, "left_ctrl") != "" and _LCtrlHoldModKey() != "LCtrl" and not LayerEnabled)
	Keys.Create("*$SC01D", (ThisHotkey) => _LCtrlHandleHold(false))
	; ~*$SC01D: ~ passes LCtrl through to the OS during KeyWait so Ctrl+X combos
	; still work. * keeps the tap under a modifier held before LCtrl. $ prevents
	; keyboard-hook re-entry. AltGr's fake LCtrl reaches this block first on a
	; standard AltGr layout (see the header); the prior-key guard and the activity
	; tracker keep its tap from firing.
	; A_PriorKey == "LControl" guard: blocks the tap when another key was pressed
	; during the hold window (combo use), while still allowing intentional taps.
	; KS_IsUp guards: prevent spurious tap on CapsLock+LCtrl or LAlt+LCtrl release.
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldTapAction(TapHold, "left_ctrl") != "" and TapHoldHoldModifier(TapHold, "left_ctrl") == "" and TapHoldHoldLayer(TapHold, "left_ctrl") == "" and not LayerEnabled)
	Keys.Create("~*$SC01D", (ThisHotkey) => _LCtrlHandleTapOnly())
	; The key's own auto-repeat while an owner holds its suppressed press. Under
	; a layer hold no variant above is eligible any more, and the navigation layer
	; would map the repeat (CapsLock repeated its layer Backspace) or let it reach
	; the system. Declared before ../layers/nav_layer.ahk, so this variant wins there
	; (see TapHoldPressIsOwned).
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("left_shift"))
	Keys.Create("*SC02A", (ThisHotkey) => 0)
	Keys := CreatedHotkeys((ThisHotkey) => TapHoldPressIsOwned("left_ctrl"))
	Keys.Create("*SC01D", (ThisHotkey) => 0)
}
