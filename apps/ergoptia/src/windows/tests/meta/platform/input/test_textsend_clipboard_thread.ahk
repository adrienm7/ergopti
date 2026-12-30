; tests/meta/platform/input/test_textsend_clipboard_thread.ahk

; ==============================================================================
; MODULE: TextSend Clipboard Work Stays Off The Keyboard Thread
; DESCRIPTION:
; A paste waits for the clipboard. Run on the thread that receives the keys, that
; wait makes Windows drop what is typed meanwhile, so TextSend hands it to a
; timer and the wait has a small finite bound.
;
; The rest of the paste (its order, its owner, what is restored and when) is run
; by the tests of the text sender.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Source scan helpers =======
; ======================================
; ======================================

; Reads a windows/-relative source file. A_ScriptDir is the runner dir (tests/);
; its parent is the windows/ driver root.
_TSCT_ReadSource(FileName) {
	return _DriverFileSource(FileName)
}

; Returns the function body from its declaration to the first flush-left closing
; brace, with comment lines stripped so comment prose never matches a code pattern.
; Returns "" when the declaration is absent.
_TSCT_FuncBodyStripped(Src, FuncDef) {
	Idx := InStr(Src, FuncDef)
	if !Idx
		return ""
	Rest := SubStr(Src, Idx)
	if RegExMatch(Rest, "m)^\}", &Match)
		Rest := SubStr(Rest, 1, Match.Pos)
	Out := ""
	loop parse, Rest, "`n", "`r" {
		Line := A_LoopField
		if !RegExMatch(Line, "^\s*;")
			Out .= Line . "`n"
	}
	return Out
}





; =================================================
; =================================================
; ======= 2/ Off-thread deferral assertions =======
; =================================================
; =================================================

; The keyboard-thread TextSend body must NOT call ClipWait / ^v inline; it must
; hand the round-trip to a one-shot timer so the hook thread returns immediately.
_TSCT_TextSendDefersClipboardWork() {
	Src := _TSCT_ReadSource("text_sender.ahk")
	Body := _TSCT_FuncBodyStripped(Src, "TextSend(Text, Opts, Callback) {")
	Assert(Body != "", "TextSend must exist in platform/input/text_sender.ahk")
	Assert(!InStr(Body, "ClipWait"),
		"TextSend must NOT call ClipWait inline - blocking the keyboard thread starves the low-level hook and drops keystrokes; defer the clipboard round-trip onto a timer")
	Assert(InStr(Body, "SetTimer") > 0,
		"TextSend clipboard branch must schedule the round-trip via SetTimer so the input-gating thread returns at once")
	Assert(InStr(Body, "_TextSenderStartClipboard") > 0,
		"TextSend must delegate clipboard work to the deferred FIFO worker so the keyboard thread returns at once")
}
Test("text_sender: TextSend defers clipboard work off the keyboard thread (textsend-clipboard-blocks-and-races)", _TSCT_TextSendDefersClipboardWork)





; ==================================================
; ==================================================
; ======= 3/ Finite small timeout assertions =======
; ==================================================
; ==================================================

; The blocking ClipWait must use a small finite timeout constant, never the old 1 s.
_TSCT_ClipWaitTimeoutIsSmall() {
	Src := _TSCT_ReadSource("text_sender.ahk")
	Assert(InStr(Src, "TEXT_CLIPBOARD_WAIT_TIMEOUT_SEC := 0.2") > 0,
		"A small finite ClipWait timeout constant (0.2 s) must be defined so the wait never stalls perceptibly")
	Body := _TSCT_FuncBodyStripped(Src, "_TextSendClipboard(Text, Saved, Callback := 0, Opts := 0) {")
	Assert(Body != "", "_TextSendClipboard helper must exist")
	Assert(!InStr(Body, "ClipWait(1)"),
		"_TextSendClipboard must NOT call ClipWait(1) - a full second blocks far too long; use the small finite TEXT_CLIPBOARD_WAIT_TIMEOUT_SEC")
	Assert(InStr(Body, "ClipWait(TEXT_CLIPBOARD_WAIT_TIMEOUT_SEC)") > 0,
		"_TextSendClipboard must pass the small finite TEXT_CLIPBOARD_WAIT_TIMEOUT_SEC to ClipWait")
}
Test("text_sender: clipboard ClipWait uses a small finite timeout (textsend-clipwait-blocks-input-thread)", _TSCT_ClipWaitTimeoutIsSmall)
