; tests/unit/hotstrings/engine/template/test_operation_run.ahk

; ==============================================================================
; MODULE: Hotstring Template Operation Executor (Windows)
; DESCRIPTION:
; The executor (executor.ahk) against a recording sink: the trigger's erasure,
; the text, the chords and the caret steps of one segment are ONE Send string;
; a paste, an effect or a wait ends the segment; a wait resumes only in the
; same destination; a failure stops the sequence with its index; the end
; character follows a template of text only and is consumed otherwise.
; ==============================================================================

#Requires AutoHotkey v2.0

; A sink that records every call as a line of Log.
_TOR_Sink(Log, Overrides := 0) {
	Sink := Map(
		"burst", (Keys) => (Log.Push("burst:" . Keys), true),
		"paste", (Text, Done) => (Log.Push("paste:" . Text), Log.Pending := Done),
		"notify", (Text) => (Log.Push("notify:" . Text), true),
		"beep", () => (Log.Push("beep"), true),
		"open", (Url) => (Log.Push("open:" . Url), true),
		"workflow", (Id) => (Log.Push("workflow:" . Id), true),
		"after", (Ms, Fn) => (Log.Push("wait:" . Ms), Log.Pending := Fn),
		"current", () => Log.Current)
	if (Overrides is Map) {
		for Name, Port in Overrides
			Sink[Name] := Port
	}
	return Sink
}

_TOR_Log() {
	Log := []
	Log.Pending := 0
	Log.Current := true
	Log.Outcome := ""
	return Log
}

_TOR_Finished(Log, Ok, Reason, Index) {
	Log.Outcome := (Ok ? "ok" : "failed:" . Reason) . "@" . Index
}

_TOR_Run(Ops, Log, Options := 0) {
	Given := Map("erase", 3, "tail", " ", "sink", _TOR_Sink(Log), "finished", _TOR_Finished.Bind(Log))
	if (Options is Map) {
		for Name, Value in Options
			Given[Name] := Value
	}
	return HsTplRun(Ops, Given).Start()
}

_TOR_Join(Log) {
	Out := ""
	for Line in Log
		Out .= (A_Index > 1 ? "|" : "") . Line
	return Out
}

_TOR_OneTransaction() {
	Log := _TOR_Log()
	_TOR_Run([Map("text", "Hi+"), Map("key", "ctrl+a"), Map("text", "é"), Map("cursor", true, "after", "é")], Log)
	AssertEqual("burst:{Backspace 3}Hi{+}^{a}é{Left 1}", _TOR_Join(Log),
		"the erasure, the text, the chord and the caret steps are one Send string")
	AssertEqual("ok@4", Log.Outcome, "and the run ends there")
}
Test("hotstring template executor: one segment is one SendInput transaction (template-executor)",
	_TOR_OneTransaction)

_TOR_EndCharacterRule() {
	Log := _TOR_Log()
	_TOR_Run([Map("text", "ab")], Log)
	AssertEqual("burst:{Backspace 3}ab ", _TOR_Join(Log), "the end character follows a template of text only")
	Log := _TOR_Log()
	_TOR_Run([Map("text", "ab"), Map("key", "enter")], Log)
	AssertEqual("burst:{Backspace 3}ab{Enter}", _TOR_Join(Log), "a key consumes it")
	Log := _TOR_Log()
	_TOR_Run([], Log)
	AssertEqual("burst:{Backspace 3} ", _TOR_Join(Log), "an empty output still erases the trigger")
}
Test("hotstring template executor: the end character follows text only (template-executor)", _TOR_EndCharacterRule)

_TOR_PasteAndEffects() {
	Log := _TOR_Log()
	_TOR_Run([Map("paste", "P"), Map("text", "x"), Map("notify", "N"), Map("beep", true),
		Map("open", "https://example.com"), Map("workflow", "wf_1"), Map("text", "y")], Log)
	AssertEqual("burst:{Backspace 3}|paste:P", _TOR_Join(Log), "the trigger is erased before the paste, which waits")
	AssertEqual("", Log.Outcome, "the run waits for the paste path's verdict")
	Log.Pending.Call(true, "")
	AssertEqual("burst:{Backspace 3}|paste:P|burst:x|notify:N|beep|open:https://example.com|workflow:wf_1|burst:y",
		_TOR_Join(Log), "then each effect after the text before it")
	AssertEqual("ok@7", Log.Outcome, "to the end")
	Log := _TOR_Log()
	_TOR_Run([Map("text", "a"), Map("text", "b")], Log, Map("paste_text", true))
	AssertEqual("burst:{Backspace 3}|paste:a", _TOR_Join(Log), "where text must be pasted it is")
	Log.Pending.Call(true, "")
	Log.Pending.Call(true, "")
	AssertEqual("burst:{Backspace 3}|paste:a|paste:b|burst: ", _TOR_Join(Log), "each text, then the end character")
}
Test("hotstring template executor: a paste and the effects end the segment, in order (template-executor)",
	_TOR_PasteAndEffects)

_TOR_WaitResumesInTheSameDestination() {
	Log := _TOR_Log()
	_TOR_Run([Map("text", "a"), Map("wait", 500), Map("text", "b")], Log)
	AssertEqual("burst:{Backspace 3}a|wait:500", _TOR_Join(Log), "the text before a wait lands first")
	AssertEqual("", Log.Outcome, "nothing blocks: the rest waits on a timer")
	Log.Pending.Call()
	AssertEqual("burst:{Backspace 3}a|wait:500|burst:b", _TOR_Join(Log), "then the rest")
	AssertEqual("ok@3", Log.Outcome, "and the run succeeds")
	Log := _TOR_Log()
	_TOR_Run([Map("wait", 10), Map("text", "b")], Log)
	Log.Current := false
	Log.Pending.Call()
	AssertEqual("burst:{Backspace 3}|wait:10", _TOR_Join(Log), "another window: nothing more is typed")
	AssertEqual("failed:cancelled@1", Log.Outcome, "the run is cancelled")
}
Test("hotstring template executor: a wait resumes only in the same destination (template-executor)",
	_TOR_WaitResumesInTheSameDestination)

_TOR_FailureStops() {
	Log := _TOR_Log()
	_TOR_Run([Map("text", "a"), Map("open", "file:///etc"), Map("text", "b")], Log)
	AssertEqual("burst:{Backspace 3}a", _TOR_Join(Log), "an address that is not http or https is never opened")
	AssertEqual("failed:the address could not be opened@2", Log.Outcome, "and stops the run at its index")
	Log := _TOR_Log()
	Given := Map("erase", 1, "tail", "", "sink", _TOR_Sink(Log, Map("workflow", (Id) => false)),
		"finished", _TOR_Finished.Bind(Log))
	HsTplRun([Map("workflow", "wf"), Map("text", "b")], Given).Start()
	AssertEqual("failed:the workflow did not run@1", Log.Outcome, "a workflow that did not run stops it")
	AssertEqual("burst:{Backspace 1}", _TOR_Join(Log), "nothing after it is typed")
	Log := _TOR_Log()
	Given := Map("erase", 1, "tail", "", "sink", _TOR_Sink(Log, Map("burst", (Keys) => false)),
		"finished", _TOR_Finished.Bind(Log))
	HsTplRun([Map("text", "a")], Given).Start()
	AssertEqual("failed:the output was refused@1", Log.Outcome, "a refused burst fails")
	Log := _TOR_Log()
	Given := Map("erase", 0, "tail", "", "sink", _TOR_Sink(Log, Map("notify", (Text) => false)),
		"finished", _TOR_Finished.Bind(Log))
	HsTplRun([Map("notify", "n"), Map("text", "a")], Given).Start()
	AssertEqual("ok@2", Log.Outcome, "a notice the desktop refused does not stop the text")
}
Test("hotstring template executor: a failure stops the sequence at its index (template-executor)", _TOR_FailureStops)
