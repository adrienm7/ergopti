; tests/unit/hotstrings/engine/catalogue/terminators/test_terminator_write_outcomes.ahk

; ==============================================================================
; MODULE: Outcomes of the Delimiter Writes
; DESCRIPTION:
; What the log says of a delimiter that is ignored, refused or moved, what a
; file held by another program changes, and what the old strings add beside the
; delimiters the user already has.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with every line of the log written in the returned list instead.
_HTWO_Logged(Body) {
	Lines := []
	Fakes := []
	for Kind, Logger in Map("error", LoggerError, "info", LoggerInfo, "warn", LoggerWarn)
		Fakes.Push([Logger, _HTWO_Line.Bind(Lines, Kind)])
	_HUI_With(Fakes, Body)
	return Lines
}

_HTWO_Line(Lines, Kind, Module, Words, Values*) {
	Lines.Push(Kind . " " . Module . ": " . Format(Words, Values*))
}

; The lines that hold Words.
_HTWO_Count(Lines, Words) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Words, true) > 0
	return Count
}

; A writer that succeeds, after which another program holds the file until Release.
class _HTWO_HeldFile {
	Lock := 0

	Write(Path, Updates) {
		this.Lock := FileOpen(Path, "r-rwd")
		return _HSDT_AcceptWriter(Path, Updates)
	}

	Release() {
		if this.Lock
			this.Lock.Close()
	}
}





; ==============================
; ==============================
; ======= 1/ A file held =======
; ==============================
; ==============================

; The menu draws the user's own delimiters from what the owner read: a file held
; right after a switch must not take that away.
_HTWO_HeldAfterSwitch() {
	_HTBS_Run("outcome-held", 'hotstrings.terminators = [{ key = "one", char = "¤", label = "One", consume = false }]`n', Body)
	Body() {
		global _HotstringsTerminatorRecords, HSE_WORD_TERMINATORS
		Source := _HotstringsTerminatorRecords.Source, File := _HTWO_HeldFile(), Answer := 0
		try Lines := _HTWO_Logged(() => Answer := HotstringsTerminatorToggle("comma", ObjBindMethod(File, "Write")))
		finally File.Release()
		AssertTrue(Answer == 1 && !InStr(HSE_WORD_TERMINATORS, ","), "the switch is saved and followed")
		AssertEqual(1, _HTWO_Count(Lines, "error HotstringsConfig: The delimiter source could not be re-read"), _HUI_Join(Lines))
		AssertExact(Source, _HotstringsTerminatorRecords.Source, "what was read before is kept")
		Row := HotstringsTerminatorRecordCapture(_HotstringsTerminatorRecords.Records[1])
		AssertTrue(HotstringsTerminatorRecordCurrent(Row), "the row of the user's own delimiter can still be drawn and clicked")
	}
}
Test("delimiter outcomes: a file held after a switch keeps the user's own rows (terminator-write-outcomes)", _HTWO_HeldAfterSwitch)
