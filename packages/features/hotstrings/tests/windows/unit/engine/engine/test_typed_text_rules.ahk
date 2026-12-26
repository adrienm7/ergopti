; tests/unit/hotstrings/engine/engine/test_typed_text_rules.ahk

; ==============================================================================
; MODULE: Rules of the Typed Text
; DESCRIPTION:
; What the driver knows of the text before the caret after each event, which
; settings it follows, when the magic key repeats a letter or types personal
; information, and what the next key is announced to do.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the settings of the matcher at known values, then puts them back.
_HTT_With(Body) {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, HSE_RepeatEnabled, HSE_PersonalOnly, HSE_PersonalInfoCombosEnabled, ScriptInformation
	global HSE_RebuildInProgress, HSE_RegistryTransitionDepth
	Saved := [HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, HSE_RepeatEnabled, HSE_PersonalOnly, HSE_PersonalInfoCombosEnabled, ScriptInformation["MagicKey"]]
	HSE_TestReset()
	HSE_WORD_TERMINATORS := " .:;", HSE_CONSUMED_DELIMITERS := "", HSE_RepeatEnabled := true, HSE_PersonalOnly := false
	HSE_PersonalInfoCombosEnabled := true, ScriptInformation["MagicKey"] := "★"
	try return Body.Call()
	finally {
		HSE_WORD_TERMINATORS := Saved[1], HSE_CONSUMED_DELIMITERS := Saved[2], HSE_RepeatEnabled := Saved[3], HSE_PersonalOnly := Saved[4]
		HSE_PersonalInfoCombosEnabled := Saved[5], ScriptInformation["MagicKey"] := Saved[6]
		HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 0
		HSE_TestReset()
	}
}

; The text known, its start, and what is remembered of it: « text|word|line|private ».
_HTT_Shown() {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_PrivateAncestry
	return HSE_Buffer . "|" . HSE_StartIsWordBoundary . "|" . HSE_StartIsLineStart . "|" . HSE_PrivateAncestry
}

_HTT_Set(Text, Word := true, Line := false, Private := "") {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_PrivateAncestry
	HSE_Buffer := Text, HSE_StartIsWordBoundary := Word, HSE_StartIsLineStart := Line, HSE_PrivateAncestry := Private
}





; =============================
; =============================
; ======= 1/ The buffer =======
; =============================
; =============================

_HTT_Resets() {
	_HTT_With(Body)
	Body() {
		global HSE_Suppressed, HSE_FinalNoOpPending
		for Row in [[[], "|0|0|"], [[true], "|1|0|"], [[true, false, true], "|1|1|"], [[false, false, true], "|0|0|"], [["yes"], "|1|0|"]] {
			_HTT_Set("ab", false, true, "ab"), HSE_FinalNoOpPending := true
			HSE_FeedReset(Row[1]*)
			AssertTrue(_HTT_Shown() == Row[2], "reset " . A_Index . ": " . _HTT_Shown())
			AssertTrue(HSE_FinalNoOpPending == false)
		}
		_HTT_Set("ab", true, true, "ab"), HSE_FinalNoOpPending := true
		HSE_HardReset()
		AssertTrue(_HTT_Shown() == "|0|0|" && HSE_FinalNoOpPending == false)
		HSE_Suppress(true), HSE_Suppress(true), HSE_Suppress(false)
		AssertEqual(1, HSE_Suppressed)
		_HTT_Set("ab", true)
		HSE_FeedReset(), HSE_FeedBackspace()
		AssertTrue(HSE_FeedChar("c") == "" && _HTT_Shown() == "ab|1|0|", "the driver's own keys are not the user's")
		HSE_FeedChar("c", true)
		AssertTrue(_HTT_Shown() == "abc|1|0|")
		HSE_FeedBackspace(true)
		AssertTrue(_HTT_Shown() == "ab|1|0|")
		HSE_FeedReset(false, true)
		AssertTrue(_HTT_Shown() == "|0|0|")
		HSE_Suppress(false), HSE_Suppress(false)
		AssertEqual(0, HSE_Suppressed)
		; A Backspace, one row an event: before, by the user, after.
		for Row in [["ab", 0, 0, false, "a|0|0|"], ["a", 0, 0, false, "|0|0|"], ["a", 0, 0, true, "|1|0|"], ["", 1, 1, true, "|1|1|"], ["", 1, 0, true, "|0|0|"],
				["", 0, 1, true, "|0|0|"], ["", 1, 0, false, "|0|0|"], ["a😀", 0, 0, true, "a|0|0|"]] {
			_HTT_Set(Row[1], Row[2], Row[3]), HSE_FinalNoOpPending := true
			HSE_FeedBackspace(false, Row[4])
			AssertTrue(_HTT_Shown() == Row[5], "Backspace " . A_Index . ": " . _HTT_Shown())
			AssertTrue(HSE_FinalNoOpPending == false)
		}
		_HTT_Set("", true, true)
		AssertTrue(HSE_FeedChar("`n") == "" && HSE_FeedChar("`r") == "" && _HTT_Shown() == "|1|1|", "the Enter that submitted the line is no text")
		_HTT_Set("", true, false), HSE_FeedChar("`n")
		AssertTrue(_HTT_Shown() == "`n|1|0|")
		_HTT_Set("a", true, true), HSE_FeedChar("`n"), HSE_FeedChar("")
		AssertTrue(_HTT_Shown() == "a`n|1|1|")
	}
}
Test("typed text: each event leaves what is known of it (typed-text-rules)", _HTT_Resets)

_HTT_LongText() {
	_HTT_With(Body)
	Body() {
		global HSE_MAX_BUFFER_LEN, HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart
		Full := HSE_MAX_BUFFER_LEN, Narrow := Chr(0x202F), Wide := Chr(0xA0)
		Text(Length) => _HAL_Repeat("x", Length)
		; Before, the length kept, whether a word starts there.
		for Row in [[Text(Full), Full, 0], [" " . Text(Full), Full, 1], ["a" . Text(Full), Full, 0], [Text(Full) . " ", Full + 1, 0], ["  " . Text(Full) . " ", Full + 1, 1],
				["a" . Text(Full) . Wide, Full + 1, 0], ["a" . Text(Full) . Narrow, Full + 1, 0], ["a" . Text(Full) . Narrow . ":", Full + 2, 0],
				["a" . Text(Full) . Wide . ";", Full + 2, 0], ["ab" . Text(Full) . ":", Full + 1, 0], ["a" . Text(Full) . Chr(0xD83D), Full + 1, 0],
				["ab" . Text(Full) . ",", Full, 0], ["😀" . Text(Full), Full, 0]] {
			_HTT_Set(Row[1], !Row[3], true)
			_HSE_TrimBufferToCapacity()
			AssertEqual(Row[2], StrLen(HSE_Buffer), "text " . A_Index)
			AssertTrue(HSE_Buffer == SubStr(Row[1], -Row[2]), "its end is kept")
			if StrLen(Row[1]) > Row[2]
				AssertTrue(HSE_StartIsWordBoundary == Row[3] && HSE_StartIsLineStart == false, "text " . A_Index . " starts a word: " . HSE_StartIsWordBoundary)
			else
				AssertTrue(HSE_StartIsLineStart == true, "nothing was cut")
		}
		_HTT_Set("a😀" . Text(Full - 1))
		_HSE_TrimBufferToCapacity()
		AssertEqual(Full - 1, StrLen(HSE_Buffer), "a character is never cut in two")
	}
}
Test("typed text: a long one keeps its end and what precedes it (typed-text-rules)", _HTT_LongText)

_HTT_Expansions() {
	_HTT_With(Body)
	Body() {
		global HSE_CONSUMED_DELIMITERS, HSE_TypoNbspStripped
		Entry(Fields*) => _HRR_Object("Length", 2, Fields*)
		; The entry, the end character, the arguments after it, what is known then, and the effect.
		for Row in [[Entry(), "", [], "x out|1|0|", "0|0|2|out|0||0"], [Entry(), " ", [], "xout |1|0|", "0|0|3|out |1| |1"], [Entry("OpensWord", true), "", [], "x out|1|0|", "0|0|2|out|0||1"],
				[Entry(), " ", [true], "xout|1|0|", "0|0|3|out|0||0"], [Entry(), "", [false, 1], "xout|1|0|", "0|0|3|out|0||0"],
				[Entry("IsPrivate", true), "", [], "x out|1|0|x out", "1|0|2|out|0||0"], [Entry("OnlyText", false), " ", [], "|0|0|", "0|1|3||1||0"],
				[Entry("OnlyText", true), "", [], "x out|1|0|", "0|0|2|out|0||0"], [Entry("FinalResult", true), "", [], "|0|0|", "0|0|2|out|0||0"],
				[Entry("FinalResult", true), " ", [], "|1|0|", "0|0|3|out |1| |1"], [Entry("FinalResult", false), "", [], "x out|1|0|", "0|0|2|out|0||0"],
				[Entry(), "", [false, 0, true], "|0|0|", "0|0|2|out|0||0"], [Entry("Length", 9), "", [], "out|1|0|", "0|0|9|out|0||0"]] {
			_HTT_Set("x ab", true, false, "old")
			Effect := HSE_ApplyExpansion(Row[1], "out", Row[2], Row[3]*)
			AssertTrue(_HTT_Shown() == Row[4], "expansion " . A_Index . ": " . _HTT_Shown())
			Seen := _HUI_Join([Effect.IsPrivate, Effect.ClearAll, Effect.DeleteFromEnd, Effect.InsertedText, Effect.EndCharEmitted, Effect.EndCharText, Effect.KnownBoundaryAfter])
			AssertTrue(Seen == Row[5], "effect " . A_Index . ": " . Seen)
		}
		_HTT_Set("x ab", true)
		AssertTrue(HSE_ApplyExpansion(Entry("OpensWord", true), "").KnownBoundaryAfter == false, "a text that is empty opens nothing")
	}
}
Test("typed text: an expansion replaces its trigger in what is known (typed-text-rules)", _HTT_Expansions)





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_HTT_Settings() {
	global HSE_IdleResetSeconds, HSE_ClickResetsWord, HSE_ReminderMode, HSE_BackspaceRestoreEnabled, HSE_BackspaceRestoreWindowMs
	global HSE_ArrowResetsWord, HSE_ShortcutResetsWord, HSE_TapHoldResetsWord
	Saved := [HSE_IdleResetSeconds, HSE_ClickResetsWord, HSE_ReminderMode, HSE_BackspaceRestoreEnabled, HSE_BackspaceRestoreWindowMs,
		HSE_ArrowResetsWord, HSE_ShortcutResetsWord, HSE_TapHoldResetsWord]
	Given(Value) => (HSE_IdleResetSeconds := HSE_ClickResetsWord := HSE_ReminderMode := HSE_BackspaceRestoreEnabled := HSE_BackspaceRestoreWindowMs
		:= HSE_ArrowResetsWord := HSE_ShortcutResetsWord := HSE_TapHoldResetsWord := Value)
	Flags := [HSE_ClickResetsWordCurrent, HSE_BackspaceRestoreEnabledCurrent, HSE_WordResetFlagCurrent.Bind(ConfigLeaf.ARROW_RESETS_WORD),
		HSE_WordResetFlagCurrent.Bind(ConfigLeaf.SHORTCUT_RESETS_WORD), HSE_WordResetFlagCurrent.Bind(ConfigLeaf.TAP_HOLD_RESETS_WORD)]
	Names := [ConfigKey.HOTSTRINGS_CLICK_RESETS_WORD, ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_ENABLED, "hotstrings." . ConfigLeaf.ARROW_RESETS_WORD,
		"hotstrings." . ConfigLeaf.SHORTCUT_RESETS_WORD, "hotstrings." . ConfigLeaf.TAP_HOLD_RESETS_WORD]
	try {
		Given("")
		AssertTrue(HSE_IdleResetSecondsCurrent() == ManifestDefaultFor(ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS))
		AssertTrue(HSE_ReminderModeCurrent() == ManifestDefaultFor(ConfigKey.HOTSTRINGS_REMINDER_MODE))
		AssertTrue(HSE_BackspaceRestoreWindowMsCurrent() == ManifestDefaultFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS))
		for Index, Read in Flags
			AssertTrue(Read.Call() == !!ManifestDefaultFor(Names[Index]), Names[Index])
		for Value in [0, 1] {
			Given(Value)
			AssertTrue(HSE_IdleResetSecondsCurrent() == Value && HSE_ReminderModeCurrent() == Value && HSE_BackspaceRestoreWindowMsCurrent() == Value)
			for Index, Read in Flags
				AssertTrue(Read.Call() == Value, Names[Index])
		}
		HSE_ShortcutResetsWord := 0
		AssertTrue(Flags[3].Call() == 1 && Flags[4].Call() == 0 && Flags[5].Call() == 1, "each its own")
		HSE_ArrowResetsWord := 0
		AssertTrue(Flags[3].Call() == 0 && Flags[5].Call() == 1)
		_HTRR_Refuses("ValueError", "Unknown word-reset setting: click", HSE_WordResetFlagCurrent.Bind("click"), "no such setting")
	} finally {
		HSE_IdleResetSeconds := Saved[1], HSE_ClickResetsWord := Saved[2], HSE_ReminderMode := Saved[3], HSE_BackspaceRestoreEnabled := Saved[4]
		HSE_BackspaceRestoreWindowMs := Saved[5], HSE_ArrowResetsWord := Saved[6], HSE_ShortcutResetsWord := Saved[7], HSE_TapHoldResetsWord := Saved[8]
	}
}
Test("typed text: a setting not read yet is the default of the settings (typed-text-rules)", _HTT_Settings)

_HTT_Delays() {
	Infinite := 1.0e308 * 10
	for Row in [[0, 1], [1, 1], [0.5, 1], [-1, 0], [-0.5, 0], ["1", 0], [Infinite, 0], [Infinite - Infinite, 0], [Map(), 0]]
		AssertTrue(HSE_ValidIdleResetSeconds(Row[1]) == Row[2], "delay " . A_Index)
	for Row in [[0, 1000, 1, 1], [0, 999, 1, 0], [0, 1000, 0, 0], ["", 9000, 1, 0], [0, 500, 0.5, 1], [0, 499, 0.5, 0], [5, 1005, 1, 1], [5, 1004, 1, 0],
			[0, 9000, 0x7FFFFFFFFFFFFFFF, 0], [0, 0x7FFFFFFFFFFFFFFF, 0x7FFFFFFFFFFFFFFF // 1000, 1]]
		AssertTrue(HSE_IdleResetsWord(Row[1], Row[2], Row[3]) == Row[4], "pause " . A_Index)
	_HTRR_Refuses("ValueError", "non-negative number of seconds", HSE_IdleResetsWord.Bind(0, 1, -1), "no such delay")
	for Row in [["off", 1], ["reminder", 1], ["strict", 1], ["Off", 0], ["", 0], [1, 0]]
		AssertTrue(HSE_ValidReminderMode(Row[1]) == Row[2], "mode " . A_Index)
	for Row in [[1, 1], [5000, 1], [0, 0], [-1, 0], [1.0, 0], ["1", 0]]
		AssertTrue(HSE_ValidBackspaceRestoreWindowMs(Row[1]) == Row[2], "window " . A_Index)
	for Row in [[10, 10, 5, 1], [10, 15, 5, 1], [10, 16, 5, 0], [10, 9, 5, 0]]
		AssertTrue(HSE_BackspaceRestoreWithinWindow(Row[1], Row[2], Row[3]) == Row[4], "undo " . A_Index)
	_HTRR_Refuses("ValueError", "whole positive number", HSE_BackspaceRestoreWithinWindow.Bind(0, 1, 0), "no such window")
	for Row in [["adn", "★", " ", "adn "], ["ct★", "★", "", "ct"], ["★", "★", "", ""], ["ct★", "", "", "ct★"], ["ct**", "**", ".", "ct."], ["*", "**", "", "*"], ["ctX", "x", "", "ctX"], ["★ct", "★", "", "★ct"]]
		AssertTrue(HSE_BackspaceRestoredText(Row[1], Row[2], Row[3]) == Row[4], "restored " . A_Index)
	for Row in [["", 0], ["a", 1], ["Z", 1], ["0", 1], ["9", 1], ["_", 1], ["@", 1], ["é", 1], ["😀", 1], [Chr(128), 1], [Chr(127), 0], [" ", 0], ["-", 0], ["'", 0], [Chr(96), 0], ["[", 0], ["{", 0], ["/", 0]]
		AssertTrue(HSE_IsWordChar(Row[1]) == Row[2], "character " . A_Index)
}
Test("typed text: each delay and each character at its limits (typed-text-rules)", _HTT_Delays)





; ================================
; ================================
; ======= 3/ The magic key =======
; ================================
; ================================

_HTT_Repeats() {
	_HTT_With(() => _HUI_With([[HotstringsResolve, (Args*) => (AssertTrue(_HUI_Join(Args) == "magickey|repeat_corrections"), { Delay: 0.75 })]], Body))
	Body() {
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_RepeatEnabled, HSE_Suppressed, HSE_PersonalOnly, HSE_WORD_TERMINATORS
		Read(Text, Word := true, Private := "", Key := "★") {
			_HTT_Set(Text, Word, false, Private)
			Spec := HSE_TryRepeatKey(Key)
			return IsObject(Spec) ? Spec.Replacement . (Spec.IsPrivate ? " private" : "") : ""
		}
		_HTT_Set("ab★")
		Spec := HSE_TryRepeatKey("★")
		for Field, Value in Map("TimeActivationSeconds", 0.75, "PrevCharKey", "b", "Trigger", "b★", "Length", 2, "Star", true, "InWord", true, "IsRepeat", true,
				"TransientKind", "repeat", "Replacement", "bb", "OnlyText", true, "FinalResult", false, "IsPrivate", false, "Category", "magickey", "Section", "repeat_corrections")
			AssertTrue(Spec.%Field% == Value, Field)
		AssertEqual(14, ObjOwnPropCount(Spec))
		for Row in [["ab★", "bb"], ["xab★", "bb"], ["a😀★", "😀😀"], ["b★", ""], ["★", ""], ["", ""], ["ab", ""], [" b★", ""], ["-b★", ""], ["a ★", ""], ["a★★", ""], ["a.★", ""], ["aB★", "BB"]]
			AssertTrue(Read(Row[1]) == Row[2], Row[1] . " types " . Read(Row[1]))
		AssertTrue(Read("ab★", false) == "" && Read("xab★", false) == "bb", "the start of the text may be the middle of a word")
		AssertTrue(Read("ab**", true, "", "**") == "bb" && Read("ab*", true, "", "**") == "")
		AssertTrue(Read("abX", true, "", "x") == "", "the magic key as it is written")
		AssertTrue(Read("ab★", true, "abc") == "bb private" && Read("ab★", true, "ab") == "bb private" && Read("ab★", true, "a") == "bb" && Read("ab★", true, "xab") == "bb", "a letter of a private text is private")
		HSE_WORD_TERMINATORS := "z"
		AssertTrue(Read("az★") == "" && Read("zb★") == "", "a letter chosen as delimiter ends the word")
		HSE_WORD_TERMINATORS := " "
		for Row in [["HSE_RebuildInProgress", true], ["HSE_RegistryTransitionDepth", 1], ["HSE_Suppressed", 1], ["HSE_PersonalOnly", true], ["HSE_RepeatEnabled", false]] {
			Kept := %Row[1]%
			%Row[1]% := Row[2]
			AssertTrue(Read("ab★") == "", Row[1])
			%Row[1]% := Kept
		}
		AssertTrue(Read("ab★") == "bb")
	}
	for Row in [[{ Delay: "" }, 0], [{}, 0], [{ Delay: 0 }, 0], [{ Delay: 2 }, 2]]
		AssertTrue(_HUI_With([[HotstringsResolve, ((Answer, *) => Answer).Bind(Row[1])]], HSE_RepeatWindowSeconds) == Row[2])
	Logged := []
	_HTT_With(() => _HUI_With([[HotstringsResolve, _HOR_Throw], [LoggerError, (*) => Logged.Push(1)]], Refused))
	Refused() {
		AssertTrue(HSE_RepeatWindowSeconds() == "")
		_HTT_Set("ab★")
		AssertTrue(HSE_TryRepeatKey("★") == "" && Logged.Length == 2, "a delay nobody can read repeats nothing")
	}
}
Test("magic key: it repeats the last letter of a word (typed-text-rules)", _HTT_Repeats)

_HTT_Combos() {
	global PersonalInformation
	Had := IsSet(PersonalInformation), Saved := Had ? PersonalInformation : 0
	PersonalInformation := Map("first", "Ada", "last", "Lovelace {x}", "empty", "")
	Known := Map("f", ["first"], "fl", ["first", "last"], "fe", ["first", "empty"], "fz", ["first", "gone"], "FL", ["first", "last"], "z", [])
	try _HTT_With(() => _HUI_With([[_PIPreviewTrailingTag, (Text) => InStr(Text, "@") ? SubStr(Text, InStr(Text, "@") + 1) : ""], [_PIPreviewFieldsForTag, (Tag) => Known[Tag]],
		[PersonalInfoTagCasedValue, (Letter, Value) => Letter . ":" . Value], [_DynamicHotstringDelay, () => 0.4], [SendEscapeLiteral, (Text) => "<" . Text . ">"]], Body))
	finally PersonalInformation := Had ? Saved : unset
	Body() {
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_Suppressed, HSE_PersonalInfoCombosEnabled
		Read(Text, Key := "★") {
			_HTT_Set(Text)
			Spec := HSE_TryPersonalInfoCombo(Key)
			return IsObject(Spec) ? Spec.Replacement : ""
		}
		_HTT_Set("x @fl★")
		Spec := HSE_TryPersonalInfoCombo("★")
		for Field, Value in Map("TimeActivationSeconds", 0.4, "PrevCharKey", "l", "Trigger", "@fl★", "Length", 4, "Star", true, "InWord", true,
				"Replacement", "<f:Ada>{Tab}<l:Lovelace {x}>", "OnlyText", false, "FinalResult", true, "IsPrivate", true, "TransientKind", "personal_combo", "Category", PI_PREVIEW_CATEGORY)
			AssertTrue(Spec.%Field% == Value, Field)
		AssertTrue(_HUI_Join(Spec.PreviewFields) == "first|last" && _HUI_Join(Spec.PreviewValues) == "f:Ada|l:Lovelace {x}")
		AssertFalse(Spec.PreviewFields == Known["fl"], "the entry has its own list")
		AssertEqual(14, ObjOwnPropCount(Spec))
		for Row in [["@f★", "<f:Ada>"], ["@FL★", "<F:Ada>{Tab}<L:Lovelace {x}>"], ["@fe★", ""], ["@fz★", ""], ["@z★", ""], ["f★", ""], ["★", ""], ["", ""], ["@f", ""]]
			AssertTrue(Read(Row[1]) == Row[2], Row[1] . " types " . Read(Row[1]))
		AssertTrue(Read("@f", "") == "" && Read("@fX", "x") == "" && Read("@f**", "**") == "<f:Ada>")
		for Row in [["HSE_RebuildInProgress", true], ["HSE_RegistryTransitionDepth", 1], ["HSE_Suppressed", 1], ["HSE_PersonalInfoCombosEnabled", false]] {
			Kept := %Row[1]%
			%Row[1]% := Row[2]
			AssertTrue(Read("@f★") == "", Row[1])
			%Row[1]% := Kept
		}
	}
}
Test("magic key: letters after @ type the user's information (typed-text-rules)", _HTT_Combos)

_HTT_Announced() {
	_HTT_With(() => _HUI_With([[HotstringsResolve, (*) => { Delay: 0 }]], Body))
	Body() {
		global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_LastMatch, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_FinalNoOpPending
		Star := HSE_Register("*", "ct★", 0, Map("Replacement", "c'est", "Category", "c", "Section", "s"))
		HSE_Register("", "adn", 0, Map("Replacement", "ADN"))
		HSE_Register("*", "raw★", 0, Map("RawCallback", true))
		_HTT_Set("kept", true, true, "ke"), HSE_LastMatch := "m", HSE_LastEndChar := "e", HSE_TypoNbspStripped := "t", HSE_FinalNoOpPending := "p"
		Decision := HSE_PreviewNextDecision("ct", "★")
		for Field, Value in Map("Replacement", "c'est", "RegistryGeneration", HSE_RegistryGeneration, "RuntimeDecisionGeneration", HSE_RuntimeDecisionGeneration, "BufferBefore", "ct",
				"BufferAfterCompletion", "ct★", "Completion", "★", "EndChar", "", "TypoNbspStripped", false, "SpecIdentity", ObjPtr(Star), "TransientKind", "")
			AssertTrue(Decision.%Field% == Value, Field . " is " . Decision.%Field%)
		AssertTrue(_HTT_Shown() == "kept|1|1|ke" && HSE_LastMatch == "m" && HSE_LastEndChar == "e" && HSE_TypoNbspStripped == "t" && HSE_FinalNoOpPending == "p", "asking changes nothing")
		HSE_TypoNbspStripped := false, HSE_FinalNoOpPending := false
		Ended := HSE_PreviewNextDecision("adn", " ")
		AssertTrue(Ended.EndChar == " " && Ended.BufferAfterCompletion == "adn " && Ended.Replacement == "ADN")
		Repeated := HSE_PreviewNextDecision("ab", "★")
		AssertTrue(Repeated.TransientKind == "repeat" && Repeated.SpecIdentity == 0 && Repeated.Replacement == "bb")
		AssertTrue(HSE_PreviewNextDecision("ab", " ") == "" && HSE_PreviewNextDecision("raw", "★") == "", "nothing to announce")
		for Row in [["", "ct", ""], ["", 5, "★"], ["", "ct", 5]]
			AssertTrue(HSE_PreviewNextDecision(Row[2], Row[3]) == "")
		HSE_RebuildInProgress := true
		AssertTrue(HSE_PreviewNextDecision("ct", "★") == "" && !A_IsCritical)
		HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 1
		AssertTrue(HSE_PreviewNextDecision("ct", "★") == "")
		HSE_RegistryTransitionDepth := 0
		; What the answer rests on changed while it was prepared.
		for Name in ["HSE_RegistryGeneration", "HSE_RuntimeDecisionGeneration"]
			AssertTrue(_HUI_With([[_HSE_PrepareDispatchDecision, ((Which, *) => (%Which% += 1, {})).Bind(Name)]], () => HSE_PreviewNextDecision("ct", "★")) == "", Name)
		Logged := []
		AssertTrue(_HUI_With([[_HSE_PrepareDispatchDecision, _HOR_Throw], [LoggerError, (*) => Logged.Push(1)]], () => HSE_PreviewNextDecision("ct", "★")) == "" && Logged.Length == 1)
		AssertTrue(_HUI_With([[_HSE_PrepareDispatchDecision, (*) => ""]], () => HSE_PreviewNextDecision("ct", "★")) == "")
	}
}
Test("next key: what it will type is known without typing it (typed-text-rules)", _HTT_Announced)
