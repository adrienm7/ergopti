; tests/unit/shortcuts/engine/a4_selection_support.ahk

; ==============================================================================
; MODULE: Selection Action Test Support
; DESCRIPTION:
; Replaces one named function by a recorder for the length of a test, so the
; selection, OCR, speech and command actions can be driven without touching the
; real clipboard, keyboard, windows or shell, and captures what they log.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every replacement still in place, newest last.
class _A4S {
	static Stubs := []
}

; Replaces what calling Target does. Replacement receives the arguments only.
_A4Stub(Target, Replacement) {
	Had := Target.HasOwnProp("Call")
	Saved := Had ? Target.GetOwnPropDesc("Call") : 0
	Target.DefineProp("Call", {Call: (Self, Args*) => Replacement.Call(Args*)})
	_A4S.Stubs.Push({Target: Target, Had: Had, Saved: Saved})
}

; For a function that writes in its caller's variable, which only a replacement
; declaring that parameter can: it takes the place of the call and receives Self.
_A4ByReference(Target, Replacement) {
	_A4Stub(Target, (*) => 0)
	Target.DefineProp("Call", {Call: Replacement})
}

_A4Unstub() {
	while _A4S.Stubs.Length {
		Stub := _A4S.Stubs.Pop()
		if Stub.Had
			Stub.Target.DefineProp("Call", Stub.Saved)
		else
			Stub.Target.DeleteProp("Call")
	}
}

; Runs Body and always restores every function it replaced.
_A4With(Body) {
	try Body.Call()
	finally _A4Unstub()
}

_A4LogRecord(Records, Level, Tag, Message, Args*) {
	Text := Message
	for Index, Value in Args
		Text := StrReplace(Text, "{" . Index . "}", String(Value))
	Records.Push({Level: Level, Tag: Tag, Text: Text})
}

; Records every line the actions hand to the logger.
; @returns {Array} of {Level, Tag, Text}
_A4Logs() {
	Records := []
	for Level, Writer in Map("error", LoggerError, "warn", LoggerWarn, "info", LoggerInfo,
		"debug", LoggerDebug, "start", LoggerStart, "success", LoggerSuccess)
		_A4Stub(Writer, _A4LogRecord.Bind(Records, Level))
	return Records
}

; "level tag text" of every record, one per line, for one assertion on the whole.
_A4LogText(Records) {
	Text := ""
	for Record in Records
		Text .= Record.Level . " " . Record.Tag . " " . Record.Text . "`n"
	return Text
}
