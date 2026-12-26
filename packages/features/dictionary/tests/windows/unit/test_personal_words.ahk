; tests/unit/dictionary/test_personal_words.ahk

; ==============================================================================
; MODULE: Personal Words Tests
; DESCRIPTION:
; The user's own words are gathered from the statistics in short turns, never
; under a key, and leave with them: the scenes of
; _shared/tests/lua/dictionary/personal_words_contract.lua. Then the layer offers
; one of them.
; ==============================================================================

#Requires AutoHotkey v2.0

; A driver whose clock and timers the scene moves.
_PWT_Driver(Ledger) {
	D := { Ledger: Ledger, On: true, Quiet: 99999, Timers: [], Asked: [], Erased: 0, Silent: false, Broken: false }
	D.Words := DictionaryWords_New({
		IsOnFn: () => D.On,
		DaysFn: (Count) => D.Silent ? "" : _PWT_Days(D.Ledger),
		WordsFn: (Day) => _PWT_Rows(D, Day),
		ErasuresFn: () => D.Erased,
		QuietFn: () => D.Quiet,
		AfterFn: (Fn, Ms) => D.Timers.Push({ Fn: Fn, At: Ms })
	})
	Engine := DictionaryTestEngine().Clone()
	Engine.Constants := Engine.Constants.Clone()
	Engine.Constants["personal"] := Map("days", 30, "quiet_ms", 1000, "rows_a_turn", 2, "turn_s", 0.05, "refresh_s", 600,
		"min_times", 3, "prior_words", 2000, "candidates", 5, "most_words", 100, "longest", 40)
	DictionaryWords_Start(D.Words, Engine)
	return D
}

_PWT_Days(Ledger) {
	Days := []
	for Day in Ledger
		Days.InsertAt(1, Day)
	return Days
}

_PWT_Rows(D, Day) {
	if D.Broken
		throw Error("no such table")
	D.Asked.Push(Day)
	Rows := []
	for Word, Count in D.Ledger[Day]
		Rows.Push({ Token: Word, Count: Count })
	return Rows
}

; Runs the next turn and gives how long the one after it waits, in milliseconds.
_PWT_Turn(D) {
	D.Timers.RemoveAt(1).Fn.Call()
	return D.Timers.Length ? D.Timers[1].At : 0
}

; Runs turns until the reading rests.
_PWT_Settle(D) {
	loop 100
		if _PWT_Turn(D) == 600000
			return
	throw Error("The reading never rests.")
}

_PWT_Times(D, Word) {
	Memory := DictionaryWords_Memory(D.Words)
	return IsObject(Memory) && Memory.Words.Has(Word) ? Memory.Words[Word].Times : 0
}

TestPersonalWords_AddUp() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 2), "2026-01-03", Map("alpha", 3, "beta", 1)))
	_PWT_Settle(D)
	AssertEqual(5, _PWT_Times(D, "alpha"), "alpha")
	AssertEqual(1, _PWT_Times(D, "beta"), "beta")
	AssertEqual("2026-01-03", D.Asked[1], "the newest day first")
}
Test("dictionary: the user's own words add up over the days", TestPersonalWords_AddUp)

TestPersonalWords_ShortTurns() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 3, "beta", 3, "gamma", 3, "delta", 3)))
	loop 3
		_PWT_Turn(D)
	AssertEqual(2, DictionaryWords_Memory(D.Words).WordCount, "words after one turn")
}
Test("dictionary: a turn reads a few of the user's own words only", TestPersonalWords_ShortTurns)

TestPersonalWords_NeverUnderTheFingers() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Quiet := 400
	AssertEqual(600, _PWT_Turn(D), "the rest of the pause")
	AssertEqual(0, D.Asked.Length, "read while typing")
	D.Quiet := 1000
	_PWT_Settle(D)
	AssertEqual(3, _PWT_Times(D, "alpha"), "read after the pause")
}
Test("dictionary: the user's own words are not read under the fingers", TestPersonalWords_NeverUnderTheFingers)

TestPersonalWords_CountedOnce() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	_PWT_Settle(D)
	D.Ledger["2026-01-01"]["alpha"] := 4
	_PWT_Settle(D)
	AssertEqual(4, _PWT_Times(D, "alpha"), "the same day later")
	D.Ledger["2026-01-01"]["alpha"] := 5, D.Ledger["2026-01-02"] := Map("alpha", 1)
	_PWT_Settle(D), _PWT_Settle(D)
	AssertEqual(6, _PWT_Times(D, "alpha"), "its end, the next day, then nothing new")
	D.Ledger["2026-01-02"] := Map("beta", 2)
	_PWT_Settle(D)
	AssertEqual(6, _PWT_Times(D, "alpha"), "a word gone from the newest day is not told by its rows")
	D.Ledger["2026-01-02"]["beta"] := 1
	_PWT_Settle(D)
	AssertEqual(5, _PWT_Times(D, "alpha"), "a day that lost words is gathered again")
}
Test("dictionary: a day that goes on is counted once", TestPersonalWords_CountedOnce)

TestPersonalWords_LeaveWithTheStatistics() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	_PWT_Settle(D)
	D.Erased += 1
	AssertEqual("", DictionaryWords_Memory(D.Words), "kept after the statistics were erased")
	_PWT_Settle(D)
	D.On := false
	AssertEqual("", DictionaryWords_Memory(D.Words), "offered with the statistics off")
	D.Asked := []
	AssertEqual(600000, _PWT_Turn(D), "waits")
	AssertEqual(0, D.Asked.Length, "read with the statistics off")
	D.On := true
	_PWT_Settle(D)
	AssertEqual(3, _PWT_Times(D, "alpha"), "on again")
	DictionaryWords_Stop(D.Words)
	AssertEqual("", DictionaryWords_Memory(D.Words), "kept once stopped")
	_PWT_Turn(D)
	AssertEqual(0, D.Timers.Length, "a stopped reading arms nothing")
}
Test("dictionary: the user's own words leave with the statistics", TestPersonalWords_LeaveWithTheStatistics)

TestPersonalWords_NoAnswer() {
	D := _PWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Silent := true
	AssertEqual(600000, _PWT_Turn(D), "waits")
	D.Silent := false, D.Broken := true
	_PWT_Turn(D)
	AssertEqual(600000, _PWT_Turn(D), "waits after an error")
	D.Broken := false
	_PWT_Settle(D)
	AssertEqual(3, _PWT_Times(D, "alpha"), "read in the end")
}
Test("dictionary: statistics that do not answer are asked later", TestPersonalWords_NoAnswer)

TestPersonalWords_Offered() {
	global _DictionaryLayer, _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	_DLT_With(_PWT_OfferedScene)
}
_PWT_OfferedScene() {
	global _DictionaryLayer, _PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	Layer := _DictionaryLayer
	D := _PWT_Driver(Map("2026-01-01", Map("zorblaxien", 9)))
	_PWT_Settle(D)
	Layer.Words := D.Words
	_DLT_Type("zorb")
	Items := DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
	AssertTrue(IsObject(Items), "the user's own word is offered")
	AssertEqual("zorblaxien", Layer.Offer ? Layer.Offer.Output : "zorblaxien", "the word")
	D.On := false
	AssertEqual("", DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration),
		"not without the statistics")
}
Test("dictionary: the layer offers the user's own words", TestPersonalWords_Offered)
