; tests/fixtures/ai/ollama_case_child.ahk

; ==============================================================================
; MODULE: Ollama Case Child
; DESCRIPTION:
; The small case runner of a private test child that holds one production
; module beside recording stand-ins for the services it calls. Each case
; reports one line, so its parent test names the case that failed.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the stand-ins recorded since the last reading, in order.
global _LOCH_Events := []
global _LOCH_Cases := []

_LOCH_Case(Name, Body) {
	global _LOCH_Cases
	_LOCH_Cases.Push([Name, Body])
}

_LOCH_Note(Text) {
	global _LOCH_Events
	_LOCH_Events.Push(Text)
}

/** Everything recorded since the last call, one entry per separator. */
_LOCH_Take(Separator := " | ") {
	global _LOCH_Events
	Text := ""
	for Event in _LOCH_Events
		Text .= (A_Index == 1 ? "" : Separator) . Event
	_LOCH_Events := []
	return Text
}

_LOCH_Equal(Expected, Actual, Message := "value") {
	if (Expected !== Actual)
		throw Error(Message . ": expected <" . _LOCH_Show(Expected) . ">, actual <" . _LOCH_Show(Actual) . ">")
}

_LOCH_Show(Value) {
	return IsObject(Value) ? Type(Value) : String(Value)
}

/** Runs Body, which must throw Kind with exactly this message. */
_LOCH_Throws(Body, Kind, Message, Label) {
	Caught := 0
	try Body.Call()
	catch Any as Err
		Caught := Err
	if !(Caught is Kind)
		throw Error(Label . ": expected " . Kind.Prototype.__Class . ", actual " . _LOCH_Show(Caught))
	_LOCH_Equal(Message, Caught.Message, Label)
	return Caught
}

/** Runs every case, prints one line each, then ends the child. */
_LOCH_RunAll() {
	global _LOCH_Cases, _LOCH_Events
	for Row in _LOCH_Cases {
		_LOCH_Events := []
		try {
			Row[2].Call()
			Line := "PASS " . Row[1]
		} catch Any as Err {
			Line := "FAIL " . Row[1] . " :: " . (Err is Error ? Err.Message . " (line " . Err.Line . ")" : _LOCH_Show(Err))
		}
		FileAppend(StrReplace(Line, "`n", "\n") . "`n", "*", "UTF-8")
	}
	ExitApp(0)
}
