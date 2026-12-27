; tests/unit/shortcuts/engine/test_selection_refused_inputs_outcomes.ahk

; ==============================================================================
; MODULE: Refused Inputs of the Selection Actions (Windows)
; DESCRIPTION:
; A plain paste whose clipboard writer fails before it owns anything, and stored
; paths that are not text at all: both are refused without a side effect.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4RaisingWriter(Self, Captured, Text, &Sequence) {
	throw Error("clipboard busy")
}

; A writer that raises has taken nothing over: restoring would overwrite what
; another program may have copied meanwhile.
_A4WriterRaises(Records) {
	World := _A4PasteWorld()
	_A4PasteStubs(World)
	_A4ByReference(CB_WritePlainSnapshot, _A4RaisingWriter)
	_A4Stub(SetTimer, (Callback, Period) => World.Timers.Push([Callback, Period]))
	GesturePastePlain()
	Trace := ""
	for Index, Step in World.Trace
		Trace .= (Index > 1 ? "; " : "") . Step
	AssertEqual("begin gesture_paste_plain; snapshot 9; end 9", Trace, "nothing is restored, the lease ends")
	AssertEqual(0, World.Timers.Length)
	AssertContains(_A4LogText(Records),
		"error gestures GesturePastePlain clipboard rollback retained: clipboard busy.")
}
Test("paste plain: a writer that fails outright restores nothing (refused-inputs)",
	_A4PasteCase.Bind(_A4WriterRaises))

_A4PathNotText() {
	for Value in [Map(), [], Buffer(4, 0), 0, 1.5]
		AssertTrue(UserActionParsePath(Value) == false, "a value that is no text is refused, not raised on")
}
Test("user action values: a path that is not text is refused (refused-inputs)", _A4PathNotText)

_A4FieldsNotText() {
	for Field in ["{}", "[]", "null", "true", "1.5", "7", '["hidden"]']
		for Template in ['{"version":1,"command":{1},"mode":"hidden","output":"none"}',
			'{"version":1,"command":"a","mode":{1},"output":"none"}',
			'{"version":1,"command":"a","mode":"hidden","output":{1}}']
			AssertTrue(UserActionParseCommand(StrReplace(Template, "{1}", Field)) == false, Field . " is no text")
	for Value in [Map(), [], Buffer(4, 0), 0, 1.5, "mutated", ""]
		AssertTrue(UserActionParseCommand(Value) == false, "a stored value that is no document is refused")
	AssertTrue(UserActionParsePath("mutated") == false)
}
Test("user action values: a field or value of another type is refused (refused-inputs)", _A4FieldsNotText)

_A4LineBounds() {
	for Bound, Kept in Map(0, "…", -5, "…", 1, "m…", 6, "mutate…", 7, "mutated")
		AssertEqual(Kept, UserActionFirstLine("mutated", Bound), "bound " . Bound)
}
Test("user action values: an error line fits any bound (refused-inputs)", _A4LineBounds)
