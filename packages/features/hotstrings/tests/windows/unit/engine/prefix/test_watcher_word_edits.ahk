; tests/unit/hotstrings/engine/prefix/test_watcher_word_edits.ahk

; ==============================================================================
; MODULE: The Word on Screen and Its Bubble
; DESCRIPTION:
; The watcher keeps the word being typed as it is on screen: one character added,
; one erased, or a word left. Each change retires the bubble that described the
; text before it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Erasing =======
; ==========================
; ==========================

_HWE_Tail() {
	Emoji := Chr(0xD83D) . Chr(0xDE00)
	for Row in [["", ""], ["a", "a"], ["un ct", "ct"], ["ct ", ""], ["un " . Emoji . "a", Emoji . "a"], ["un c" . Chr(0xD83D), "c" . Chr(0xD83D)], ["a.b", "b"]]
		AssertExact(Row[2], _PrefixWordTail(Row[1]), "the word at the end of « " . Row[1] . " »")
	Long := ""
	loop 300
		Long .= Chr(97 + Mod(A_Index, 26))
	AssertExact(SubStr(Long, -256), _PrefixWordTail(Long), "no longer than the longest trigger")
	_HWX_Scene([], () => AssertExact("ct", _PrefixWordTailFromEngine()), Map("HSE_Buffer", "un ct"))
	AssertTrue(_PrefixWordBoundaries() == _HSE_WordBoundarySet(), "the bubble and the engine end a word alike")
}
Test("watcher word: the word is what follows the last boundary (watcher-word)", _HWE_Tail)

_HWE_Backspace() {
	Calls := [], Emoji := Chr(0xD83D) . Chr(0xDE00)
	Erase(Args*) {
		global HSE_Buffer
		Calls.Push("erase:" . _HUI_Join(Args))
		HSE_Buffer := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - 1)
	}
	Body() {
		global HSE_Buffer, _PrefixBuffer, _PrefixContentGeneration
		for Row in [["un ct", "ct", "c"], ["un ct ", "", "ct"], ["un ", "", "un"], ["a" . Emoji, "a" . Emoji, "a"], ["x", "x", ""]] {
			HSE_Buffer := Row[1], _PrefixBuffer := Row[2], Before := _PrefixContentGeneration
			Commit := _PrefixCommitBackspace()
			AssertExact("idle: erase:1|1 typed:" . Row[1], _HWX_Take(Calls))
			AssertExact(Row[3] . "|" . Row[3] . "|" . (Before + 1) . "|41", _HUI_Join([Commit.Buffer, _PrefixBuffer, Commit.ContentGeneration, Commit.TooltipOwner.Generation]), "row " . A_Index)
		}
	}
	_HWX_Scene([[_PrefixRestoreIdleForgottenWord, _HUI_Note(Calls, "idle")], [HSE_FeedBackspace, Erase], [HotstringReminder_Backspaced, _HUI_Note(Calls, "typed")]], Body, Map("_TooltipGeneration", 41))
	Whole() {
		_PrefixFeedBackspace()
		AssertExact("commit: finish:kept", _HWX_Take(Calls))
	}
	_HWX_Scene([[_PrefixCommitBackspace, _HUI_Note(Calls, "commit", "kept")], [_PrefixFinishBackspace, _HUI_Note(Calls, "finish")]], Whole)
}
Test("watcher word: Backspace erases one character, or steps back into a word (watcher-word)", _HWE_Backspace)

_HWE_BackspaceAfterPause() {
	Calls := []
	Forgotten(Overrides := {}) {
		Word := { Buffer: "un ct", Preview: "ct", Boundary: false, LineStart: true, Fragment: false, Held: 0, Generation: 5, ContentGeneration: 6 }
		for Name, Value in Overrides.OwnProps()
			Word.DefineProp(Name, { Value: Value })
		return Word
	}
	Body() {
		global _PrefixIdleForgotten, _PrefixContentGeneration, HSE_Buffer
		for Word in [0, Forgotten({ Fragment: true, Held: 0 }), Forgotten({ Generation: 4 }), Forgotten({ ContentGeneration: 4 })] {
			_PrefixIdleForgotten := Word
			AssertExact("0||0", _HUI_Join([_PrefixRestoreIdleForgottenWord(), HSE_Buffer, _PrefixIdleForgotten]) . _HWX_Take(Calls), "row " . A_Index)
		}
		HSE_Buffer := "x", _PrefixIdleForgotten := Forgotten()
		AssertExact("0|x", _PrefixRestoreIdleForgottenWord() . "|" . HSE_Buffer, "something was typed since")
		HSE_Buffer := "", _PrefixIdleForgotten := Forgotten()
		AssertExact("1 word:", _PrefixRestoreIdleForgottenWord() . " " . _HWX_Take(Calls), "the word comes back")
		AssertExact("un ct|ct|0|1|7|0", _HUI_Join([HSE_Buffer, _PrefixBuffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, _PrefixContentGeneration, _PrefixIdleForgotten]))
	}
	_HWX_Scene([[TypedWord_Restored, _HUI_Note(Calls, "word")]], Body, Map("_PrefixInputContextGeneration", 5, "_PrefixContentGeneration", 6))
}
Test("watcher word: Backspace after a pause still edits the last word (watcher-word)", _HWE_BackspaceAfterPause)

_HWE_BackspaceBubble() {
	Calls := [], Current := false, Bubble := true, Answers := []
	Finishing() {
		AssertExact("0 ", _PrefixFinishBackspace({ Buffer: "c" }) . " " . _HWX_Take(Calls), "another key already came")
		Current := true
		AssertExact("1 hide:Backspace|1 dismissed: render:", _PrefixFinishBackspace({ Buffer: "c" }) . " " . _HWX_Take(Calls), "the shorter word is offered again")
		AssertExact("1 hide:Backspace|1 dismissed:", _PrefixFinishBackspace({ Buffer: "" }) . " " . _HWX_Take(Calls), "no word, no bubble")
	}
	_HWX_Scene([[_PrefixBackspaceCommitStillCurrent, (Commit) => Current], [TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")],
		[_PrefixScheduleRender, _HUI_Note(Calls, "render")]], Finishing)
	Owning() {
		for Commit in [{ Buffer: "c", ContentGeneration: 6, TooltipOwner: 1 }, "", { ContentGeneration: 6, TooltipOwner: 1 }, { Buffer: "c", TooltipOwner: 1 },
				{ Buffer: "c", ContentGeneration: "6", TooltipOwner: 1 }, { Buffer: "c", ContentGeneration: 5, TooltipOwner: 1 }, { Buffer: "c", ContentGeneration: 6 }]
			Answers.Push(_PrefixBackspaceCommitStillCurrent(Commit))
		Bubble := false
		Answers.Push(_PrefixBackspaceCommitStillCurrent({ Buffer: "c", ContentGeneration: 6, TooltipOwner: 1 }))
	}
	_HWX_Scene([[_PrefixTooltipOwnerStillCurrent, (Owner) => Bubble && Owner == 1]], Owning, Map("_PrefixContentGeneration", 6))
	AssertExact("1|0|0|0|0|0|0|0", _HUI_Join(Answers), "the same text and the same bubble")
}
Test("watcher word: the bubble of the longer word goes with its character (watcher-word)", _HWE_BackspaceBubble)





; =====================================
; =====================================
; ======= 2/ Typing and leaving =======
; =====================================
; =====================================

_HWE_Typed() {
	Calls := [], Debug := false, Half := Chr(0xD83D), Emoji := Half . Chr(0xDE00), Long := ""
	loop 256
		Long .= "a"
	Type(Before, Char) {
		global _PrefixBuffer
		_PrefixBuffer := Before
		_PrefixAppendTypedChar(Char)
		return _HWX_Take(Calls) . " " . _PrefixBuffer
	}
	Body() {
		AssertExact("void: render: ct", Type("c", "t"), "one more letter")
		AssertExact("void: render: " . SubStr(Long, 2) . "b", Type(Long, "b"), "the oldest one leaves a full text")
		AssertExact("leave:0 render: c", Type("c", " "), "a space ends the word, and may start a hotstring")
		AssertExact("cancel: stale:IncompleteScalar c" . Half, Type("c", Half), "half a character shows nothing")
		AssertExact("void: render: c" . Emoji, Type("c" . Half, Chr(0xDE00)), "its second half completes it")
		AssertExact("void: render: ab", Type("x y", " ab"), "several characters at once keep the last word")
		AssertExact("void: render: a", Type("c", " a")), AssertExact("leave:0 render: c", Type("c", "a "), "or none")
		AssertExact("void: render: ", Type("", "")), Debug := true
		AssertExact("void: debug:PrefixWatcher|2 render: ct", Type("c", "t"), "the details name a length only")
		AssertExact("void: render: c" . Emoji, Type("c" . Half, Chr(0xDE00)), "a pair is a group of characters")
	}
	_HWX_Scene([[_ResetPrefixBuffer, _HUI_Note(Calls, "leave")], [_PrefixCancelRender, _HUI_Note(Calls, "cancel")], [_PrefixDismissStaleSuggestion, _HUI_Note(Calls, "stale")],
		[_PrefixInvalidateVisibleSuggestion, _HUI_Note(Calls, "void")], [_PrefixScheduleRender, _HUI_Note(Calls, "render")], [LoggerIsDebugEnabled, () => Debug],
		[LoggerDebug, _HWX_Log(Calls, "debug")]], Body)
}
Test("watcher word: each character is added to the word, or ends it (watcher-word)", _HWE_Typed)

_HWE_Left() {
	Calls := [], Later := []
	Body() {
		global _PrefixBuffer
		_PrefixBuffer := "ct"
		_ResetPrefixBuffer()
		AssertExact("hide:ResetBuf|1 dismissed: after:-1 ", _HWX_Take(Calls) . " " . _PrefixBuffer, "the word is left with its bubble")
		Later.RemoveAt(1).Call()
		AssertExact("near:ct|9", _HWX_Take(Calls), "and compared with the triggers a moment later")
		_PrefixBuffer := "c"
		_ResetPrefixBuffer()
		AssertExact("hide:ResetBuf|1 dismissed: ", _HWX_Take(Calls) . " " . _PrefixBuffer, "one letter is near nothing")
		_PrefixBuffer := "new"
		_ResetPrefixBuffer(, "old")
		AssertExact("hide:ResetBuf|1 dismissed: after:-1 new", _HWX_Take(Calls) . " " . _PrefixBuffer, "a text already forgotten")
		Later.RemoveAt(1).Call()
		AssertExact("near:old|9", _HWX_Take(Calls))
		_ResetPrefixBuffer(true)
		AssertExact("retire:ResetBuf ", _HWX_Take(Calls) . " " . _PrefixBuffer, "an expansion leaves nothing to compare")
		Keystats.initialized := false
		_ResetPrefixBuffer(, "old")
		AssertExact("hide:ResetBuf|1 dismissed:", _HWX_Take(Calls), "nothing without the statistics")
	}
	Measured() {
		Keystats.initialized := true
		Body()
	}
	_HWX_Scene([[TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")], [_PrefixRetireConsumedSuggestion, _HUI_Note(Calls, "retire")],
		[SetTimer, (Task, Period) => (Later.Push(Task), Calls.Push("after:" . Period))], [_CheckNearMiss, _HUI_Note(Calls, "near")]], Measured, Map("_PrefixDeferredGeneration", 9))
}
Test("watcher word: a word left is compared with the triggers after the key (watcher-word)", _HWE_Left)

_HWE_Stale() {
	Calls := [], Offer := false
	Dismiss(Args*) => _PrefixDismissStaleSuggestion(Args*) . " " . _HWX_Take(Calls)
	Body() {
		global _KLLastShownSuggestion, _PrefixVisibleFireDecisions
		AssertExact("0 offer:", Dismiss(), "nothing is shown")
		_PrefixVisibleFireDecisions := 0
		AssertExact("0 offer:", Dismiss())
		_KLLastShownSuggestion := {}
		AssertExact("1 offer: hide:PrefixChanged|1 dismissed:", Dismiss(), "a suggestion")
		_KLLastShownSuggestion := "", _PrefixVisibleFireDecisions := [1]
		AssertExact("1 offer: hide:PrefixChanged|1 dismissed:", Dismiss(), "an answer of the engine")
		_PrefixVisibleFireDecisions := [], Offer := true
		AssertExact("1 offer: hide:Mine|1 dismissed:", Dismiss("Mine"), "a completion")
		AssertExact("1 offer: own:Mine|1 dismissed:", Dismiss("Mine", _HUI_Note(Calls, "own")))
		_PrefixVisibleFireDecisions := [1]
		_PrefixInvalidateVisibleSuggestion()
		AssertExact("offer: request: 0", _HWX_Take(Calls) . " " . _PrefixVisibleFireDecisions.Length, "its answers are void, its window waits for the next one")
	}
	_HWX_Scene([[TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")], [DictionaryLayer_TakeOffer, () => (Calls.Push("offer:"), Offer)],
		[TooltipCancelPendingRequest, _HUI_Note(Calls, "request")]], Body)
}
Test("watcher word: a bubble is hidden only when there is one (watcher-word)", _HWE_Stale)

_HWE_Generations() {
	Answers := []
	Body() {
		global _PrefixContentGeneration, _PrefixPrivateResidue, _PrefixBuffer, HSE_Buffer
		AssertExact("7|ct", _PrefixSetBuffer("ct") . "|" . _PrefixBuffer, "each text has its number")
		for Row in [["ct", 7], ["Ct", 7], ["ct", 6]]
			Answers.Push(_PrefixRenderStillCurrent(Row*))
		AssertExact("1|0|0", _HUI_Join(Answers))
		for Row in [["ct", "", 1], ["", "ct", 1], ["", "", 0]] {
			_PrefixBuffer := Row[1], HSE_Buffer := Row[2], _PrefixPrivateResidue := true
			AssertExact("4|" . Row[3], _PrefixLogSafe("IBAN") . "|" . _PrefixPrivateResidue, "a log names a length; the private mark goes with the text")
		}
	}
	_HWX_Scene([], Body, Map("_PrefixContentGeneration", 6))
}
Test("watcher word: a bubble answers for one exact text (watcher-word)", _HWE_Generations)
