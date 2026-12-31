; tests/unit/hotstrings/engine/matching/test_typed_events.ahk

; ==============================================================================
; MODULE: What Each Event Leaves
; DESCRIPTION:
; What the driver keeps, forgets and tells its other parts after a key, a
; Backspace, a reset and an expansion, how much text it remembers, and what the
; registration made after the start says of its work.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with what leaves the typed text noted in Calls.
_HTE_With(Calls, Body) {
	Note(Name) => (Args*) => Calls.Push(Name . (Args.Length ? " " . _HUI_Join(Args) : ""))
	return _HTT_With(() => _HUI_With([[TypedWord_Leave, Note("leave")], [TypedWord_Backspace, Note("erase")], [TypographyLayer_Hold, Note("hold")]], Body))
}





; =======================
; =======================
; ======= 1/ Keys =======
; =======================
; =======================

_HTE_Limits() {
	global HSE_MAX_BUFFER_LEN, HSE_SEQ_RESERVED_BLOCK, HOTSTRINGS_QUOTE_WORD_BOUNDARIES
	AssertEqual(256, HSE_MAX_BUFFER_LEN)
	AssertEqual(1048576, HSE_SEQ_RESERVED_BLOCK, "a segment of the start never runs out of ranks")
	Codes := ""
	loop parse HOTSTRINGS_QUOTE_WORD_BOUNDARIES
		Codes .= Format("{:X} ", Ord(A_LoopField))
	AssertExact("22 201C 201D AB A0 202F 2018 2019 201A 201E 2039 300C 300E BB 203A ", Codes, "a word starts after each quote")
}
Test("typed events: how much is remembered, and after which quotes a word starts (typed-events)", _HTE_Limits)

_HTE_Keys() {
	Calls := []
	_HTE_With(Calls, Body)
	Body() {
		global HSE_LastMatch, HSE_LastEndChar, HSE_Suppressed, TypedWordTick, HSE_LongerWin, HSE_LongerRecord, HSE_LongerWaiting, HSE_FinalNoOpPending
		HSE_Register("", "adn", 0, Map("Replacement", "ADN"))
		for Char in ["a", "d", "n"]
			AssertTrue(HSE_FeedChar(Char, true) == "")
		Began := A_TickCount, TypedWordTick := 0
		Match := HSE_FeedChar(" ", true)
		AssertTrue(HSE_LastMatch == Match && Match.Trigger == "adn" && HSE_LastEndChar == " ")
		AssertTrue(TypedWordTick >= Began, "the word is as old as its last key")
		HSE_Suppressed := 1
		HSE_FeedChar("x")
		AssertTrue(HSE_LastMatch == "" && HSE_LastEndChar == "", "a key of the driver's own completes nothing")
		HSE_Suppressed := 0
		; A hotstring longer than the one that fired.
		Longer := { Trigger: "adnx" }, Pressed := []
		_HTT_Set("adnx"), HSE_LongerRecord := { Raw: "adn" }, HSE_LongerWin := "old", HSE_FinalNoOpPending := true
		Seen := _HUI_With([[_HSE_LongerPress, (Char) => (Pressed.Push(Char . "|" . HSE_LongerWin), Longer)]], () => HSE_FeedChar("y", true))
		AssertTrue(Seen == Longer && HSE_LastMatch == Longer && HSE_FinalNoOpPending == false && _HUI_Join(Pressed) == "y|", "it wins over what its text completes")
		HSE_LongerRecord := { Raw: "adn" }, _HTT_Set("ad"), HSE_LongerWin := "old"
		_HUI_With([[_HSE_LongerPress, (Char) => ""]], () => Match := HSE_FeedChar("n", true))
		AssertTrue(Match == "" && HSE_LongerWin == "", "none completed")
		HSE_LongerRecord := "", HSE_LongerWaiting := { Spec: 1 }
		_HTT_Set("adn")
		Settled := _HUI_With([[_HSE_LongerSettle, (Char, Found) => Char . "|" . Found.Trigger]], () => HSE_FeedChar(" ", true))
		AssertTrue(Settled == " |adn" && HSE_LastMatch == " |adn", "one that waited is settled by the next key")
	}
}
Test("typed events: a key says what it completes, and that alone (typed-events)", _HTE_Keys)

_HTE_Claims() {
	_HTT_With(Body)
	Body() {
		global HSE_FinalNoOpPending, HSE_FinalNoOpFound
		Asked := []
		Find(Found) => (Claimed := false) => (Asked.Push(Claimed), HSE_FinalNoOpFound := Found, "")
		_HUI_With([[HSE_FindMatchAtEnd, Find(true)]], () => HSE_FeedChar("a", true))
		AssertTrue(HSE_FinalNoOpPending == true)
		_HUI_With([[HSE_FindMatchAtEnd, Find(false)]], () => HSE_FeedChar("b", true))
		AssertTrue(HSE_FinalNoOpPending == false && _HUI_Join(Asked) == "0|1", "a text is claimed for one key")
	}
}
Test("typed events: a final entry that changed nothing holds its text for one key (typed-events)", _HTE_Claims)

_HTE_LongTail() {
	_HTT_With(Body)
	Body() {
		global HSE_MAX_BUFFER_LEN, HSE_Buffer, HSE_WORD_TERMINATORS
		Full := HSE_MAX_BUFFER_LEN, Text := _HAL_Repeat("y", Full)
		for Row in [["ab" . Text . Chr(0xA0) . "a", Full], ["ab" . Text . Chr(0x202F) . "a", Full], ["ab" . Text . "x", Full + 1], ["ab" . Text . "X", Full], ["ab" . Text . "😀", Full + 2]] {
			HSE_WORD_TERMINATORS := " x😀"
			_HTT_Set(Row[1])
			_HSE_TrimBufferToCapacity()
			AssertEqual(Row[2], StrLen(HSE_Buffer), "text " . A_Index)
		}
		_HTT_Set(Text)
		HSE_FeedChar("z", true)
		AssertExact(SubStr(Text, 2) . "z", HSE_Buffer, "each key drops the oldest one")
	}
}
Test("typed events: only a delimiter adds to the text remembered (typed-events)", _HTE_LongTail)





; ========================================
; ========================================
; ======= 2/ Resets and expansions =======
; ========================================
; ========================================

_HTE_Resets() {
	Calls := []
	_HTE_With(Calls, Body)
	Body() {
		global HSE_LongerRecord, HSE_LongerWaiting, HSE_FinalNoOpPending, HSE_Suppressed
		Held() => (HSE_LongerRecord := { Raw: "a" }, HSE_LongerWaiting := { Spec: 1 })
		Forgotten() => HSE_LongerRecord == "" && HSE_LongerWaiting == ""
		_HTT_Set("ab"), Held(), HSE_FeedBackspace()
		AssertTrue(Forgotten() && Calls.Length == 0, "a Backspace ends what a longer hotstring rests on")
		_HTT_Set(""), HSE_FeedBackspace()
		AssertTrue(Calls.Length == 0)
		HSE_FeedBackspace(false, true)
		AssertExact("erase", _HUI_Join(Calls), "one by the user, past the text, erases the word before")
		HSE_Suppressed := 1, _HTT_Set("ab"), HSE_FeedBackspace()
		AssertExact("ab|1|0|", _HTT_Shown())
		HSE_Suppressed := 0, Calls.Length := 0
		_HTT_Set("ab", true, true, "a"), Held(), HSE_FeedReset(true, false, false, "here")
		AssertTrue(Forgotten() && _HUI_Join(Calls) == "leave here" && _HTT_Shown() == "|1|0|", _HTT_Shown())
		_HTT_Set("ab", true, true, "a"), Held(), HSE_FinalNoOpPending := true, Calls.Length := 0, HSE_Suppressed := 1
		HSE_HardReset()
		AssertTrue(Forgotten() && _HUI_Join(Calls) == "leave unsure" && _HTT_Shown() == "|0|0|" && HSE_FinalNoOpPending == false, "whoever holds it")
		HSE_Suppressed := 0
	}
}
Test("typed events: a reset forgets all that rests on the text (typed-events)", _HTE_Resets)

; What the typography rules lose with each place the caret went to.
_HTE_CaretPlaces() {
	Lost := 0
	Body() {
		for Caret, Expected in Map("here", 0, "new_line", 0, "rebound", 0, "undone", 0, "elsewhere", 1, "unsure", 1, "word_deleted", 1, "gone", 1) {
			Lost := 0, _HTT_Set("ab"), HSE_FeedReset(true, false, false, Caret)
			AssertEqual(Expected, Lost, Caret)
		}
	}
	_HTE_With([], () => _HUI_With([[TypographyLayer_Forget, () => Lost += 1]], Body))
}
Test("typed events: the text before the caret is kept only while the caret is in it (typed-events)", _HTE_CaretPlaces)

_HTE_Outputs() {
	Calls := []
	_HTE_With(Calls, Body)
	Body() {
		global HSE_FinalNoOpPending
		for Row in [[false, true, "hold kept|leave here", "|1|0|"], [true, false, "leave here", "|0|0|"]] {
			_HTT_Set("kept", false, true, "kept"), HSE_FinalNoOpPending := true, Calls.Length := 0
			_HSE_ForgetFinalOutput({ IsPrivate: Row[1], KnownBoundaryAfter: Row[2] })
			AssertTrue(_HUI_Join(Calls) == Row[3] && _HTT_Shown() == Row[4] && HSE_FinalNoOpPending == false, "final " . A_Index . ": " . _HUI_Join(Calls) . _HTT_Shown())
		}
		_HTT_Set("x ab", true, true, "x"), Calls.Length := 0
		HSE_ApplyExpansion({ Length: 2, OnlyText: false }, "{Left}")
		AssertTrue(_HUI_Join(Calls) == "leave gone" && _HTT_Shown() == "|0|0|", "keys leave no text known: " . _HTT_Shown())
		_HTT_Set("x ab"), Calls.Length := 0
		HSE_ApplyExpansion({ Length: 2 }, "out")
		AssertTrue(Calls.Length == 0)
	}
}
Test("typed events: an expansion says where it left the caret (typed-events)", _HTE_Outputs)





; =============================
; =============================
; ======= 3/ Previewing =======
; =============================
; =============================

_HTE_Previews() {
	_HTT_With(Body)
	Body() {
		global HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_MAX_BUFFER_LEN, HSE_RebuildInProgress, HSE_RegistryTransitionDepth
		Own := { Trigger: "own", Length: 3, Replacement: "mine", OnlyText: true, UserCodeGeneration: 7, TransientKind: "code" }
		_HUI_With([[UserHotstringsPreviewSpec, (*) => Own]], Asked)
		Asked() {
			Decision := HSE_PreviewNextDecision("own", "★")
			AssertTrue(Decision.Replacement == "mine" && Decision.UserCodeGeneration == 7 && Decision.TransientKind == "code" && Decision.SpecIdentity == 0)
			HSE_RebuildInProgress := true
			AssertTrue(HSE_PreviewNextDecision("own", "★") == "", "no answer while the registry is written")
			HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 1
			AssertTrue(HSE_PreviewNextDecision("own", "★") == "")
			HSE_RegistryTransitionDepth := 0
		}
		; The text asked about is longer than what is remembered: the start of the real one stays.
		_HTT_Set("kept", true, true)
		HSE_PreviewNextDecision("a" . _HAL_Repeat("y", HSE_MAX_BUFFER_LEN), "z")
		AssertExact("kept|1|1|", _HTT_Shown())
		HSE_Register("", "ab", 0, Map("Replacement", "out"))
		Decision := HSE_PreviewNextDecision("ab" . Chr(0xA0), ":")
		AssertTrue(Decision.TypoNbspStripped == true && Decision.EndChar == ":", "a French punctuation and its space")
	}
}
Test("typed events: what the next key would do is asked without a trace (typed-events)", _HTE_Previews)





; ==================================
; ==================================
; ======= 4/ After the start =======
; ==================================
; ==================================

; Runs Body with a clock of 1000 ticks a second that advances by the Steps read.
_HTE_Clocked(Said, Counted, Steps, Body) {
	Now := 0
	Read() => (Now += Steps.Length ? Steps.RemoveAt(1) : 0)
	Say(Module, Words, Args*) => Said.Push(Format(Words, Args*) . (A_IsCritical ? " held" : ""))
	_HRR_With(() => _HUI_With([[PerfClockFrequency, () => 1000], [PerfClockTicks, Read], [TickElapsed, (From) => 7], [TimerArmOneShotMs, (*) => 0], [LoggerInfo, (*) => 0], [LoggerStart, (*) => 0],
		[LoggerDone, Say], [LoggerSuccess, Say], [LoggerWarn, Say], [LoggerError, Say], [PerfCount, (Name, Count := 1) => Counted.Push(Name . " " . Count)]], Body))
}

_HTE_SliceReport() {
	Said := [], Counted := []
	; Each slice reads the clock at its start, after its row, and at its end.
	_HTE_Clocked(Said, Counted, [10, 5, 0, 10, 5, 15, 10, 5, 0, 10, 5, 0], Body)
	Body() {
		HSE_DeferRegistration("one", [_HRR_Step("a", "b", "c", "d")])
		HSE_DeferredRegistrationStart()
		loop 4
			HSE_DeferredRegistrationSlice(5)
	}
	AssertExact("one: 4 row(s) registered, 7 ms after the slices began.|one: 4 row(s) registered in 4 slice(s), 35 ms of work over 7 ms, longest slice 20.0 ms (slice 2, 1 row(s) of one from row 2).", _HUI_Join(Said))
	AssertExact("hotstrings.deferred_slices 1|hotstrings.deferred_slice_us 5000|hotstrings.deferred_slices 1|hotstrings.deferred_slice_us 20000", _HUI_Join([Counted[1], Counted[2], Counted[3], Counted[4]]))
	; Two rows as slow as each other: the first is named. No clock at all: it is still told.
	for Steps in [[1, 9, 0, 1, 9, 0], []] {
		Said.Length := 0
		_HTE_Clocked(Said, [], Steps, Both)
		AssertExact(A_Index == 1 ? "9.0 ms (slice 1, 1 row(s) of one from row 1)." : "0.0 ms (slice 1, 1 row(s) of one from row 1).", SubStr(Said[2], InStr(Said[2], "longest slice ") + 14))
	}
	Both() {
		HSE_DeferRegistration("one", [_HRR_Step("a", "b")]), HSE_DeferredRegistrationStart()
		HSE_DeferredRegistrationSlice(0), HSE_DeferredRegistrationSlice(0)
	}
}
Test("typed events: the entries added after the start tell how long they took (typed-events)", _HTE_SliceReport)

_HTE_SliceTime() {
	; The time of a slice comes from the settings; it ends when that time is reached, not before.
	Budget := TimingsGet("hotstrings", "deferred_registration_slice_ms")
	for Row in [[[0, Budget - 1, 1, 0], 2], [[0, Budget - 1, 0, 1], 3], [[0, Budget], 1]] {
		Rows := 0
		_HTE_Clocked([], [], Row[1], Body)
		AssertEqual(Row[2], Rows, "slice " . A_Index)
	}
	Body() {
		HSE_DeferRegistration("one", [_HRR_Step("a", "b", "c", "d")]), HSE_DeferRegistration("two", [_HRR_Step("e")])
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice()
		Rows := HSE_Size()
	}
	; A segment that ends exactly on time leaves the next one for later.
	_HTE_Clocked([], [], [0, 0, 5], Segments)
	Segments() {
		HSE_DeferRegistration("one", [_HRR_Step("a")]), HSE_DeferRegistration("two", [_HRR_Step("b")])
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice(5)
		AssertEqual(1, HSE_Size())
	}
}
Test("typed events: the entries added after the start keep to their time (typed-events)", _HTE_SliceTime)

_HTE_SliceStopped() {
	global HSE_SeqReservations, HSE_SeqReservationOpened
	Said := []
	_HTE_Clocked(Said, [], [], Body)
	Body() {
		HSE_DeferRegistration("one", [_HRR_Step("a", "b")]), HSE_DeferRegistration("two", [_HRR_Step("c")])
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice(0)
		AssertTrue(HSE_SeqReservationOpened == 0, "between two slices any entry has its own rank")
		HSE_SeqRelease(HSE_SeqReservations[1])
		AssertTrue(HSE_DeferredRegistrationSlice(0) == false && HSE_SeqReservations.Length == 0, "a segment without its rank gives back the others")
	}
	AssertExact("one + two: stopped, the registry was cleared after 1 of 3 row(s). held", _HUI_Join(Said))
}
Test("typed events: a registration that lost its rank stops whole (typed-events)", _HTE_SliceStopped)
