; tests/meta/platform/input/test_paste_chord_awaits_readers.ahk

; ==============================================================================
; MODULE: Paste Chords Wait Out Woken Clipboard Readers
; DESCRIPTION:
; Windows wakes clipboard readers (explorer.exe, cbdhsvc, msrdc.exe) after the
; payload write, and the target pastes with one single OpenClipboard: a Ctrl+V
; sent while one of them holds the lock loses the paste. Each driver paste chord
; must pass CB_AwaitPasteReaders (exercised against a real woken reader in
; test_clipboard_reader_wait.ahk) before its keystroke, and its final target or
; ownership checks must follow that yielding wait.
;
; SCOPE: source introspection through the driver-source helpers.
; ==============================================================================

#Requires AutoHotkey v2.0

; Asserts the gate in Name precedes Check and Chord, and Check precedes Chord.
_PCAR_RequireGate(Name, Check, Chord) {
	Body := _StripFullLineComments(_DriverFuncBody(Name))
	Assert(Body != "", Name . " must exist in the driver source")
	GatePos := InStr(Body, "if !CB_AwaitPasteReaders()")
	CheckPos := InStr(Body, Check, true, GatePos + 1)
	ChordPos := InStr(Body, Chord, true, CheckPos + 1)
	Assert(GatePos > 0, Name . " must wait out woken clipboard readers before its paste chord")
	Assert(CheckPos > GatePos, Name . ": the wait yields, so " . Check . " must follow it")
	Assert(ChordPos > CheckPos, Name . ": the paste chord must follow both the wait and " . Check)
}

_PCAR_TextSendGated() {
	_PCAR_RequireGate("_TextSendClipboard", "CB_GetSequenceNumber() != OwnedSequence",
		'_AHK_SendBatch.Bind(_TextSenderErasePrefix(Opts) . "^v")')
	Body := _StripFullLineComments(_DriverFuncBody("_TextSendClipboard"))
	Assert(InStr(Body, '_TextSenderSendBatch("^v", "clipboard paste")') > InStr(Body, "if !CB_AwaitPasteReaders()"),
		"the ordinary TextSend paste must also follow the wait")
}
Test("paste chord: TextSend waits out woken clipboard readers (paste-chord-readers)", _PCAR_TextSendGated)

_PCAR_SendInstantGated() {
	_PCAR_RequireGate("SendInstant", "_SendInstantTargetCurrent(Target)", 'TextSender_SendBatch(Prefix . "^v")')
}
Test("paste chord: SendInstant waits out woken clipboard readers (paste-chord-readers)", _PCAR_SendInstantGated)

_PCAR_GesturePasteGated() {
	_PCAR_RequireGate("_GesturePastePlainSend", "_SendInstantTargetCurrent(Target)", "SendFinalResult(Keys)")
}
Test("paste chord: the plain paste gesture waits out woken clipboard readers (paste-chord-readers)",
	_PCAR_GesturePasteGated)
