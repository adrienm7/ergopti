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
