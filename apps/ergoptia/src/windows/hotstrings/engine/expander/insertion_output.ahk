; hotstrings/engine/expander/insertion_output.ahk

; ==============================================================================
; MODULE: Insertion Output
; DESCRIPTION:
; Plays the steps of an insertion plan (insertion_policy.ahk) inside the deferred
; output owner of dispatch.ahk: the erase, then each text typed, typed one key at
; a time or pasted, each line break by its chord, and the end character last.
;
; FEATURES & RATIONALE:
; 1. The owner's native capture holds what the user types meanwhile and types it
;    after the output, so this may wait: between two keys an application would
;    lose, between the erase and the paste, and after a paste, whose text the
;    application inserts later than the Ctrl+V.
; 2. A paste borrows the clipboard through SendInstant, with its restore. When
;    the clipboard is busy, holds an image or cannot be put back, the text is
;    typed instead, its line breaks by the chord that never sends.
; 3. The target is proven again before every injection: a window that changed
;    during a wait receives nothing more.
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether an expansion leaves the ordinary burst, and with which steps.
; @param Rule {Map} The host's insertion rule.
; @param Replacement {String} The resolved output.
; @param OnlyText {Boolean} True for literal text, false for a Send string.
; @returns {Array|Integer} The steps, or 0 to keep the burst.
HSE_InsertionSteps(Rule, Replacement, OnlyText) {
	; The one test every expansion pays in an ordinary application.
	if (OnlyText && !Rule["paced"] && !InStr(Replacement, "`n") && !InStr(Replacement, "`r")
			&& (Rule["paste_above"] < 0 || StrLen(Replacement) <= Rule["paste_above"]))
		return 0
	Parts := OnlyText ? [Map("text", Replacement)] : InsertionPolicyPartsOfSend(Replacement)
	if !(Parts is Array)
		return 0
	Steps := InsertionPolicyPlan(Rule, Parts)
	return InsertionPolicyKeepsBurst(Rule, Steps) ? 0 : Steps
}

; Sends one piece of the output, one key at a time in an application that loses
; fast keys.
; @param Owner {Map} The deferred output owner.
; @param Keys {String} A Send string.
; @returns {Boolean} The sender's verdict, false once the target is gone.
_HSE_InsertionSend(Owner, Keys) {
	global _SendHook, _AHK_SendBatch, _AHK_SendEvent
	if (Keys == "")
		return true
	if !_HSE_TerminalOwnerIsCurrent(Owner)
		return false
	if _SendHook {
		Hook := _SendHook
		return _SendVerdictSucceeded(Hook("SendInsertionResult", Keys, false))
	}
	Delay := Owner["InsertionRule"]["key_delay_ms"]
	if !Delay {
		_TextSenderAtSendLevel(_AHK_SendBatch.Bind(Keys))
		return true
	}
	PreviousDelay := A_KeyDelay
	PreviousDuration := A_KeyDuration
	SetKeyDelay(Delay, 0)
	try _TextSenderAtSendLevel(_AHK_SendEvent.Bind(Keys))
	finally SetKeyDelay(PreviousDelay, PreviousDuration)
	return true
}

; The Send string of typed steps and what follows them. Text alone goes out as
; {Text}, like every literal expansion; {Text} covers the rest of a Send, so text
; beside a key is escaped instead.
_HSE_InsertionKeys(Steps, Tail := "") {
	Plain := ""
	for Step in Steps {
		if (Step.Get("route", "paste") == "paste") {
			Keys := InsertionPolicyTypedKeys(Steps)
			return Keys . (Tail != "" ? "{Text}" . Tail : "")
		}
		Plain .= Step["text"]
	}
	return (Plain . Tail != "") ? "{Text}" . Plain . Tail : ""
}

; Plays one paste step, or its typed steps when the clipboard cannot be borrowed.
; @param Owner {Map}
; @param Prefix {String} The erase still to send, "" once it went out.
; @param Step {Map}
; @returns {Boolean}
_HSE_InsertionPaste(Owner, Prefix, Step) {
	Rule := Owner["InsertionRule"]
	if (Rule["pre_paste_ms"] > 0 && Prefix != "") {
		; The field pastes before it has finished deleting.
		if !_HSE_InsertionSend(Owner, Prefix)
			return false
		Prefix := ""
		_HSE_InsertionWait(Rule["pre_paste_ms"])
	}
	if !_HSE_TerminalOwnerIsCurrent(Owner)
		return false
	; Windows text holds a line break as two characters; a classic field shows no
	; break for a line feed alone.
	if SendInstant(StrReplace(Step["text"], "`n", "`r`n"), Prefix, , false) {
		_HSE_InsertionWait(TimingsGet("debounce", "clipboard_paste_settle_ms"))
		return true
	}
	try LoggerDebug("HSE", "The clipboard cannot be borrowed; typing the expansion instead.")
	return _HSE_InsertionSend(Owner, Prefix . _HSE_InsertionKeys(Step["typed"]))
}

; Waits off the keyboard thread; a test's recorder has nothing to wait for.
_HSE_InsertionWait(Ms) {
	global _SendHook
	if !_SendHook
		Sleep(Ms)
}

; The whole output of an insertion owner: called by the deferred transaction with
; a Kana-style AltGr up.
; @param Owner {Map} The deferred output owner, with "InsertionSteps".
; @param Backspaces {Integer} What to erase, late characters included.
; @param TrailingText {String} Characters typed before the capture, typed again.
; @returns {Boolean} Whether everything was sent.
HSE_InsertionPlay(Owner, Backspaces, TrailingText) {
	; One token per Backspace: a key delay does not apply inside {BackSpace N}.
	Prefix := _HSE_BuildTerminalBurst(Backspaces, "")
	Pending := []
	for Step in Owner["InsertionSteps"] {
		if (Step.Get("route", "") != "paste") {
			Pending.Push(Step)
			continue
		}
		if (Pending.Length > 0) {
			if !_HSE_InsertionSend(Owner, Prefix . _HSE_InsertionKeys(Pending))
				return false
			Prefix := ""
			Pending := []
		}
		if !_HSE_InsertionPaste(Owner, Prefix, Step)
			return false
		Prefix := ""
	}
	; The end character the user typed is their key: an Enter there still sends.
	Tail := Owner["InsertionTail"] . TrailingText
	return _HSE_InsertionSend(Owner, Prefix . _HSE_InsertionKeys(Pending, Tail))
}
