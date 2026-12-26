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





; ===============================
; ===============================
; ======= 1/ What is told =======
; ===============================
; ===============================

_HTWO_Ignored() {
	_HTR_WithRuntime(Body)
	Body() {
		Source := 'hotstrings.terminators = [5]`nhotstrings.terminator_states.comma = "off"`nhotstrings.terminator_consume.star = 1`n'
		Lines := _HTWO_Logged(() => HotstringsTerminatorRecordsInit(Source))
		AssertExact("warn HotstringsConfig: Terminator setting star ignored: invalid_consume; source retained."
			. "|warn HotstringsConfig: Terminator setting comma ignored: invalid_state; source retained."
			. "|warn HotstringsConfig: Terminator setting 1 ignored: invalid_record; source retained.", _HUI_Join(Lines),
			"each ignored setting is named by its key, or by its place in the list")
	}
}
Test("delimiter outcomes: the log names each ignored setting (terminator-write-outcomes)", _HTWO_Ignored)

_HTWO_NoOwner() {
	_HTR_WithRuntime(Body)
	Body() {
		Lines := _HTWO_Logged(() => HotstringsTerminatorBuiltinCommit(Map("comma", Map("enabled", 0)), _HSDT_AcceptWriter))
		AssertExact("error HotstringsConfig: Delimiter settings refused: the terminator owner is not initialized.", _HUI_Join(Lines))
		Lines := _HTWO_Logged(() => HotstringsTerminatorMigrateStrings("x", "x", _HSDT_AcceptWriter))
		AssertExact("error HotstringsConfig: Delimiter migration refused: the terminator owner is not initialized.", _HUI_Join(Lines))
	}
}
Test("delimiter outcomes: a switch before the settings are read is logged (terminator-write-outcomes)", _HTWO_NoOwner)

_HTWO_RefusedWrites() {
	_HTBS_Run("outcome-refused", "", Body)
	Body() {
		Lines := _HTWO_Logged(() => HotstringsTerminatorToggle("comma", _HSDT_FalseWriter, _HSDT_Notify))
		AssertEqual(1, _HTWO_Count(Lines, "Could not persist the word expander settings"), _HUI_Join(Lines))
		Lines := _HTWO_Logged(() => HotstringsTerminatorMigrateStrings("x", "x", _HSDT_FalseWriter, _HSDT_Notify))
		AssertEqual(1, _HTWO_Count(Lines, "Could not persist the word expander migration"), _HUI_Join(Lines))
	}
}
Test("delimiter outcomes: a refused write says which settings were lost (terminator-write-outcomes)", _HTWO_RefusedWrites)

_HTWO_Shown() {
	_HTBS_Run("outcome-shown", "", Body)
	Body() {
		global HSE_RuntimeDecisionGeneration
		Before := HSE_RuntimeDecisionGeneration, Redrawn := 0
		Press() => AssertTrue(HotstringsTerminatorToggle("comma", _HSDT_AcceptWriter) == 1)
		_HUI_With([[HSE_InvalidateRuntimeDecisionProjection, (*) => Redrawn += 1]], Press)
		AssertEqual(Before + 1, HSE_RuntimeDecisionGeneration, "a suggestion of before the switch is out of date")
		AssertEqual(1, Redrawn, "and the one on screen is asked again")
	}
}
Test("delimiter outcomes: a switch refreshes the suggestion on screen (terminator-write-outcomes)", _HTWO_Shown)





; ==============================
; ==============================
; ======= 2/ A file held =======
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

_HTWO_HeldAfterMove() {
	_HTBS_Run("outcome-move-held", "", Body)
	Body() {
		global _HotstringsTerminatorRecords
		Owner := _HotstringsTerminatorRecords, File := _HTWO_HeldFile(), Answer := -1
		try Lines := _HTWO_Logged(() => Answer := HotstringsTerminatorMigrateStrings(".¤", "", ObjBindMethod(File, "Write")))
		finally File.Release()
		AssertTrue(Answer == 0, "the old strings are kept for the next start")
		AssertEqual(1, _HTWO_Count(Lines, "error HotstringsConfig: The migrated delimiter source could not be re-read"), _HUI_Join(Lines))
		AssertTrue(_HotstringsTerminatorRecords == Owner)
	}
}
Test("delimiter outcomes: a file held after the move of the old strings is told (terminator-write-outcomes)", _HTWO_HeldAfterMove)





; ==================================
; ==================================
; ======= 3/ The old strings =======
; ==================================
; ==================================

; A letter of the old strings is its own delimiter in each case, beside the ones
; the user has, under a key that no state holds.
_HTWO_BesideTheUsersOwn() {
	Extra := 'hotstrings.terminators = [{ key = "mine", char = "§", label = "Mine", consume = false }]`nhotstrings.terminator_states.custom_61 = false`n'
	_HTBS_Run("outcome-beside", Extra, Body)
	Body() {
		global _HTBW_WORD, _HSDT_WrittenUpdates
		Lines := _HTWO_Logged(() => AssertTrue(HotstringsTerminatorMigrateStrings(_HTBW_WORD . "aA§t", "★A", _HSDT_AcceptWriter) == 1))
		AssertEqual(1, _HTWO_Count(Lines, "info HotstringsConfig: Delimiter strings of the override file migrated"), _HUI_Join(Lines))
		AssertEqual(1, _HSDT_WrittenUpdates[1].Length)
		Text := ""
		for Row in _HSDT_WrittenUpdates[1][1].Value
			Text .= (Text == "" ? "" : " ") . Row["key"] . "=" . Row["char"] . Row["consume"].Value
		AssertExact("mine=§0 custom_61_1=a0 custom_41=A1 custom_74=t0", Text)
	}
}
Test("delimiter outcomes: the old strings add to the user's own delimiters (terminator-write-outcomes)", _HTWO_BesideTheUsersOwn)

_HTWO_StoredConsumption() {
	_HTBS_Run("outcome-consume", "hotstrings.terminator_consume.star = false`n", Body)
	Body() {
		global _HSDT_WriteCalls
		AssertTrue(HotstringsTerminatorMigrateStrings("", "", _HSDT_AcceptWriter) == 1)
		AssertEqual(0, _HSDT_WriteCalls, "a consumption the user chose since is kept")
	}
}
Test("delimiter outcomes: a stored consumption wins over the old string (terminator-write-outcomes)", _HTWO_StoredConsumption)

_HTWO_LeftOut() {
	_HTBS_Run("outcome-half", "", Body)
	Body() {
		global _HTBW_WORD
		Lines := _HTWO_Logged(() => HotstringsTerminatorMigrateStrings(_HTBW_WORD . Chr(0xD800), "", _HSDT_AcceptWriter))
		AssertExact("warn HotstringsConfig: A delimiter of the old word_delimiters string is not a single character and is dropped.", _HUI_Join(Lines))
	}
	_HTR_WithRuntime(Unreadable)
	Unreadable() {
		_HTWO_Logged(() => HotstringsTerminatorRecordsInit("hotstrings = 5`n"))
		Lines := _HTWO_Logged(() => HotstringsTerminatorMigrateStrings(".", "", _HSDT_AcceptWriter))
		AssertExact("error HotstringsConfig: Delimiter migration refused: the record/state namespace is not addressable.", _HUI_Join(Lines))
	}
}
Test("delimiter outcomes: what the old strings lose is logged (terminator-write-outcomes)", _HTWO_LeftOut)
