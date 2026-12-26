; tests/support/core/lifecycle_child/terminal_fixture.ahk

; ==============================================================================
; MODULE: Terminal Hand-off Fixture
; DESCRIPTION:
; A bundle, a fake successor port and the captured log, for the tests of the reload
; hand-off that read what it logs. The port is the one of test_terminal_pending.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Bundle, Port, Lines) with a bundle of its own and the log captured.
_RTE_With(Slug, Body) {
	global _RTP_Events, _LOGGER_DEDUP_KEY
	_RTP_Events := []
	Bundle := _RTP_Acquire("edge-" . Slug)
	Port := _RTP_NewPort()
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Bundle, Port, Lines)
	finally {
		LoggerClearTestSink()
		_RTP_Cleanup(Bundle)
	}
}

; What Body threw, as « Type: message », "" when it returned.
_RTE_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_RTE_Raise(Text, *) {
	throw Error(Text)
}

_RTE_Answer(Value, *) => Value

; How many captured lines hold Text.
_RTE_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}
