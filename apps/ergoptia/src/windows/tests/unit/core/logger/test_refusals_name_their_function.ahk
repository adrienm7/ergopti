; tests/unit/core/logger/test_refusals_name_their_function.ahk

; ==============================================================================
; MODULE: Refusals That Name Their Function
; DESCRIPTION:
; An error report shows the function an error names. The refusals below tell their
; caller's mistake, so they name the function that was called wrongly.
; ==============================================================================

#Requires AutoHotkey v2.0

_RefusalNames(Expected, Work) {
	try Work.Call()
	catch as Err
		return AssertEqual(Expected, Err.What . ": " . Err.Message)
	throw Error("Nothing was refused: " . Expected)
}
_RefusalsNameTheirFunction() {
	Check := ValueCheckEntryFor
	_RefusalNames("LoggerReadAfterFlush: A log read needs its read and refusal callbacks.", () => LoggerReadAfterFlush(0, 0))
	_RefusalNames("ValueCheckEntryFor: value_check: a setting key must be a string", () => Check(5))
	_RefusalNames("ValueCheckEntryFor: value_check: the value schema declares no setting nowhere", () => Check("nowhere"))
	_RefusalNames("ValueCheckValue: value_check: a check needs a declared type", () => ValueCheckValue(Map(), 1))
	_RefusalNames("ValueCheckValue: value_check: unknown declared type none", () => ValueCheckValue(Map("type", "none"), 1))
	_RefusalNames("ValueCheckRenderMessage: value_check: no text for a.b", () => ValueCheckRenderMessage([Map("args", [], "key", "a.b")], (Key) => ""))
	_RefusalNames("LLM_TooltipCycleActiveIdx: A prediction cycle moves by exactly one slot.", () => LLM_TooltipCycleActiveIdx(2))
	_RefusalNames("_LLM_SegmentColorHex: Unknown prediction line role: none", () => _LLM_SegmentColorHex("none", 1))
	_RefusalNames("_ChoiceQuestion_Show: A choice question needs at least two button labels.", () => ChoiceQuestion_AskAmong("", "", ["one"], 0))
	_RefusalNames("CaretGeomMemory.Prototype.__New: CaretGeomMemory needs a positive TTL", () => CaretGeomMemory(0, () => 0))
	_RefusalNames("CaretGeomMemory.Prototype.__New: CaretGeomMemory needs a clock", () => CaretGeomMemory(1, 0))
}
Test("refusals: an error names the function that was called wrongly (refusals-name-function)", _RefusalsNameTheirFunction)
