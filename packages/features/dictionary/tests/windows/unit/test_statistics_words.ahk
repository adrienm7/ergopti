; tests/unit/dictionary/test_statistics_words.ahk

; ==============================================================================
; MODULE: Words Of The Statistics Tests
; DESCRIPTION:
; The words of the statistics are handed to the word engine one day a turn, never
; under a key, and leave with the statistics: the scenes of
; common/tests/lua/dictionary/statistics_words_contract.lua. What a day teaches
; is checked on the host itself (test-word-engine-host.cjs).
; ==============================================================================

#Requires AutoHotkey v2.0

global _SWT_REFRESH_MS := 600000

; A driver whose clock, timers and word engine the scene moves. The engine wants the days a scene lists in Unread.
_SWT_Driver(Ledger) {
	D := { Ledger: Ledger, On: true, Quiet: 99999, Timers: [], Read: [], Erased: 0, Silent: false, Broken: false,
		Ready: true, Asked: [], Heard: [], Lost: false }
	D.Reading := StatisticsWords({
		IsOnFn: () => D.On,
		DaysFn: (Count) => D.Silent ? "" : _SWT_Days(D, Count),
		WordsFn: (Day) => _SWT_Words(D, Day),
		ErasuresFn: () => D.Erased,
		QuietFn: () => D.Quiet,
		AfterFn: (Fn, Ms) => D.Timers.Push({ Fn: Fn, At: Ms }),
		IsReadyFn: () => D.Ready,
		AskFn: (Fields, OnAnswer) => (D.Asked.Push(_SWT_Join(Fields)), D.Heard.Push({ Fields: Fields, OnAnswer: OnAnswer }))
	}, Map("days", 30, "quiet_ms", 1000, "turn_s", 0.05, "refresh_s", 600))
	D.Reading.Follow(true)
	return D
}

_SWT_Join(Fields) {
	Out := ""
	for Index, Field in Fields
		Out .= (Index > 1 ? "|" : "") . Field
	return Out
}

_SWT_Days(D, Count) {
	AssertEqual(30, Count, "the window")
	Days := []
	for Day in D.Ledger
		Days.InsertAt(1, Day)
	return Days
}

_SWT_Words(D, Day) {
	if D.Broken
		throw Error("no such table")
	D.Read.Push(Day)
	Words := []
	for Word, Count in D.Ledger[Day]
		Words.Push({ Token: Word, Count: Count })
	return Words
}

; The engine answers what it was asked: every day is to read, and a day is kept unless the scene says it lost words.
_SWT_Answer(D) {
	for Asked in D.Heard {
		Days := Asked.Fields.Clone(), Days.RemoveAt(1)
		if Asked.Fields[1] == "counted-days"
			Asked.OnAnswer.Call({ Kind: "ok", Fields: Days })
		else
			Asked.OnAnswer.Call({ Kind: D.Lost ? "none" : "ok", Fields: [] })
		if Asked.Fields[1] == "counted-day"
			D.Lost := false
	}
	D.Heard := []
}

; Runs the next turn, has the engine answer, and gives how long the turn after it waits, in milliseconds.
_SWT_Turn(D) {
	D.Timers.RemoveAt(1).Fn.Call()
	_SWT_Answer(D)
	return D.Timers.Length ? D.Timers[1].At : 0
}

; Runs turns until the reading rests.
_SWT_Settle(D) {
	loop 100
		if _SWT_Turn(D) == _SWT_REFRESH_MS
			return
	throw Error("The reading never rests.")
}

TestStatisticsWords_OneDayATurn() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 2), "2026-01-03", Map("Alpha", 3, "beta", 1)))
	AssertEqual(50, _SWT_Turn(D), "the engine says which days first")
	AssertEqual(0, D.Read.Length)
	_SWT_Turn(D)
	AssertEqual("2026-01-03", _SWT_Join(D.Read), "one day a turn, the newest first")
	_SWT_Settle(D)
	AssertEqual("counted-days|2026-01-03|2026-01-01 counted-day|2026-01-03|Alpha|3|beta|1 counted-day|2026-01-01|alpha|2",
		StrReplace(StrReplace(_SWT_Join(D.Asked), "|counted-day", " counted-day"), "  ", " "))
	_SWT_Turn(D)
	AssertEqual("counted-days|2026-01-03|2026-01-01", D.Asked[4], "the new days are looked for again")
}
Test("dictionary: the words of the statistics are read one day a turn (statistics-words)", TestStatisticsWords_OneDayATurn)

TestStatisticsWords_NeverUnderTheFingers() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Quiet := 400
	AssertEqual(600, _SWT_Turn(D), "the rest of the pause")
	AssertEqual(0, D.Asked.Length, "read while typing")
	D.Quiet := 1000
	_SWT_Settle(D)
	AssertEqual(1, D.Read.Length, "read after the pause")
}
Test("dictionary: the words of the statistics are not read under the fingers (statistics-words)",
	TestStatisticsWords_NeverUnderTheFingers)

TestStatisticsWords_LeaveWithTheStatistics() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	AssertTrue(D.Reading.Check(), "on")
	AssertEqual(0, D.Asked.Length, "nothing was read, so nothing is let go")
	_SWT_Settle(D)
	D.Erased += 1, D.Asked := []
	AssertTrue(D.Reading.Check(), "erased, and still on")
	D.Reading.Check()
	AssertEqual("counted-forget", _SWT_Join(D.Asked), "let go once, at once")
	_SWT_Answer(D), _SWT_Settle(D)
	D.On := false, D.Asked := [], D.Read := []
	AssertFalse(D.Reading.Check())
	AssertEqual(_SWT_REFRESH_MS, _SWT_Turn(D), "waits")
	AssertEqual("counted-forget 0", _SWT_Join(D.Asked) . " " . D.Read.Length, "nothing is read with the statistics off")
	D.On := true
	_SWT_Settle(D)
	AssertEqual(1, D.Read.Length, "on again")
}
Test("dictionary: the words of the statistics leave with them (statistics-words)", TestStatisticsWords_LeaveWithTheStatistics)

TestStatisticsWords_NoAnswer() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Silent := true
	AssertEqual(_SWT_REFRESH_MS, _SWT_Turn(D), "statistics that do not answer are asked later")
	D.Silent := false, D.Broken := true
	_SWT_Turn(D)
	AssertEqual(_SWT_REFRESH_MS, _SWT_Turn(D), "waits after an error")
	D.Broken := false, D.Lost := true
	_SWT_Settle(D)
	AssertEqual("2026-01-01|2026-01-01", _SWT_Join(D.Read), "a day that lost words is read again with the others")
}
Test("dictionary: statistics that do not answer are asked later (statistics-words)", TestStatisticsWords_NoAnswer)

TestStatisticsWords_DayThatDoesNotAnswer() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	_SWT_Turn(D)
	Read := D.Reading.Ports.WordsFn
	D.Reading.Ports.WordsFn := (Day) => 0
	AssertEqual(_SWT_REFRESH_MS, _SWT_Turn(D), "a day that does not answer is asked later")
	AssertEqual(1, D.Asked.Length, "the engine is not told an empty day")
	D.Reading.Ports.WordsFn := Read
	_SWT_Settle(D)
	AssertEqual("2026-01-01", _SWT_Join(D.Read), "it is read the next time")
}
Test("dictionary: a day of the statistics that does not answer is asked later (statistics-words)",
	TestStatisticsWords_DayThatDoesNotAnswer)

TestStatisticsWords_HostThatStops() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Ready := false
	AssertEqual(1000, _SWT_Turn(D), "an engine that loads is asked later")
	D.Ready := true
	D.Timers.RemoveAt(1).Fn.Call()
	AssertEqual(1, D.Heard.Length)
	Stopped := D.Heard, D.Heard := []
	AssertEqual(50, _SWT_Turn(D), "one question at a time")
	AssertEqual(1, D.Asked.Length)
	D.Ready := false
	_SWT_Turn(D)
	D.Ready := true
	_SWT_Settle(D)
	AssertEqual(1, D.Read.Length, "a host that started again is told every day")
	Stopped[1].OnAnswer.Call({ Kind: "ok", Fields: ["2025-01-01"] })
	_SWT_Settle(D)
	AssertEqual(2, D.Read.Length, "an answer of the one before is not listened to")
}
Test("dictionary: a word engine that stops is told the statistics again (statistics-words)", TestStatisticsWords_HostThatStops)

TestStatisticsWords_ErasedWhileLoading() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	_SWT_Settle(D)
	D.Asked := [], D.Ready := false, D.Erased += 1
	D.Reading.Check()
	AssertEqual(0, D.Asked.Length, "an engine that loads is asked nothing")
	D.Ready := true
	D.Reading.Check()
	AssertEqual("counted-forget", _SWT_Join(D.Asked), "it is told before its next answer")
}
Test("dictionary: statistics erased while a language loads leave too (statistics-words)", TestStatisticsWords_ErasedWhileLoading)

TestStatisticsWords_Unwanted() {
	D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
	D.Reading.Follow(true)
	AssertEqual(1, D.Timers.Length, "wanted twice, read once")
	_SWT_Settle(D)
	D.Asked := []
	D.Reading.Follow(false), D.Reading.Follow(false)
	AssertEqual("counted-forget", _SWT_Join(D.Asked), "let go once nothing is offered")
	_SWT_Turn(D)
	AssertEqual(0, D.Timers.Length, "and no turn follows")
}
Test("dictionary: the statistics are read only while endings are offered (statistics-words)", TestStatisticsWords_Unwanted)

TestStatisticsWords_Layer() {
	Check(Trial) {
		D := _SWT_Driver(Map("2026-01-01", Map("alpha", 3)))
		_SWT_Settle(D)
		_DictionaryLayer.Statistics := D.Reading
		D.On := false, D.Asked := []
		_DLT_Type("bonj")
		DictionaryLayer_CompletionItems(_PrefixBuffer, _PrefixContentGeneration, _PrefixInputContextGeneration)
		AssertEqual("counted-forget", _SWT_Join(D.Asked), "let go before the engine is asked for an ending")
	}
	_DLT_With(Check)
}
Test("dictionary layer: no ending comes from statistics turned off (statistics-words)", TestStatisticsWords_Layer)
