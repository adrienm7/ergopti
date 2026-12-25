; tests/unit/hotstrings/engine/prefix/test_watcher_context.ahk

; ==============================================================================
; MODULE: Where the Word Being Typed Belongs
; DESCRIPTION:
; A word belongs to one text field and one place in it. Another field, a click,
; a long pause or half a character starts from an empty word, and what a late
; answer still wanted to show for the old one is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Halves of characters =======
; =======================================
; =======================================

; The first half of an emoji, which some keyboards type in two events.
_HWC_Half() => Chr(0xD83D)

_HWC_Incomplete() {
	Calls := [], Predictions := false
	Body() {
		global HSE_Buffer, _PrefixBuffer
		for Row in [["", "", false, 0, "discard:"], ["ab", "ab", false, 0, "discard:"], ["ab" . _HWC_Half(), "ab", false, 1, "context:7|0"], [_HWC_Half(), "", false, 1, "context:7|0"],
				["ab", _HWC_Half(), false, 1, "context:7|0"], ["", "", true, 1, "discard:"]] {
			HSE_Buffer := Row[1], _PrefixBuffer := Row[2], Predictions := Row[3]
			Found := _PrefixHasIncompleteFragment()
			_PrefixRevokeIncompleteFragments()
			AssertExact(Row[4] . " " . Row[5], Found . " " . _HWX_Take(Calls), "row " . A_Index)
		}
	}
	_HWX_Scene([[LLM_Bridge_HasIncompleteInput, () => Predictions], [LLM_Bridge_DiscardIncompleteInput, _HUI_Note(Calls, "discard")],
		[_PrefixInvalidateInputContext, _HUI_Note(Calls, "context")]], Body)
}
Test("watcher context: half a character never joins the next field's text (watcher-context)", _HWC_Incomplete)

_HWC_Prepared() {
	Calls := [], Ready := true, Hook := {}
	Prepare(Args*) => _PrefixPrepareScalarContext(Args*) . " " . _HWX_Take(Calls)
	Body() {
		global _PrefixBuffer, _PrefixInputHook
		_PrefixInputHook := Hook
		AssertExact("0 ", Prepare("a")), AssertExact("0 ", Prepare(""), "a whole character needs nothing")
		AssertExact("1 idle:1 field:", Prepare(_HWC_Half()), "half of one checks the field first")
		_PrefixBuffer := "a" . _HWC_Half()
		AssertExact("1 idle:1 field:", Prepare(""))
		for Unit in [0xDC00, 0xDFFF]
			AssertExact("1 idle:1 field:", Prepare(Chr(Unit)), "the second half completes it")
		for Unit in [0x61, 0xDBFF, 0xE000]
			AssertExact("1 idle:1 field: revoke:", Prepare(Chr(Unit)), "anything else drops the half")
		AssertExact("1 idle:1 mine:", Prepare(Chr(0xDC00), _HUI_Note(Calls, "mine", 1)), "a caller may name its field")
		AssertExact("-1 idle:1 mine:", Prepare(Chr(0xDC00), _HUI_Note(Calls, "mine", 0)), "another field")
		AssertExact("1 idle:1 field:", Prepare(Chr(0xDC00), , Hook)), AssertExact("-1 idle:1 field:", Prepare(Chr(0xDC00), , {}), "a key of a replaced hook")
		Ready := false
		AssertExact("-1 idle:1 field:", Prepare(Chr(0xDC00)))
		Ready := true
		Suspend(true)
		AssertExact("-1 idle:1 field:", Prepare(Chr(0xDC00)), "paused meanwhile")
	}
	_HWX_Scene([[_PrefixApplyIdleReset, (Tick) => Calls.Push("idle:" . (Tick is Integer))], [_PrefixEnsureInputContext, () => (Calls.Push("field:"), Ready)],
		[_PrefixRevokeIncompleteFragments, _HUI_Note(Calls, "revoke")], [LLM_Bridge_HasIncompleteInput, () => false]], Body)
}
Test("watcher context: half a character is joined in its own field only (watcher-context)", _HWC_Prepared)

_HWC_Timed() {
	Calls := [], Ticks := Map()
	Touch(Char, Tick) {
		Calls.Push(Char)
		Ticks[Tick] := true
	}
	Body() {
		global HSE_Buffer
		for Row in [["x", "a", "a"], ["x", "ab", "a b"], ["", "a", "a"], ["x", "", ""], ["x", Chr(0xDE00), ""], ["", Chr(0xDE00), ""], ["x", Chr(0xE000), Chr(0xE000)],
				["x" . Chr(0xD83D), Chr(0xDE00), Chr(0xD83D) . Chr(0xDE00)], ["x" . Chr(0xD800), Chr(0xDC00), Chr(0xD800) . Chr(0xDC00)],
				["x" . Chr(0xDBFF), Chr(0xDFFF), Chr(0xDBFF) . Chr(0xDFFF)], ["x" . Chr(0xD83D), "a", "a"]] {
			HSE_Buffer := Row[1], Ticks.Clear()
			_PrefixStampCompletedInput(Row[2])
			AssertExact(Row[3], _HWX_Take(Calls), "row " . A_Index)
			AssertTrue(Ticks.Count <= 1, "what one key types is typed at one time")
		}
	}
	_HWX_Scene([[AppState_TouchLastSentKey, Touch]], Body)
}
Test("watcher context: every whole character is timed, a pair as one (watcher-context)", _HWC_Timed)





; =============================================
; =============================================
; ======= 2/ Leaving a word for another =======
; =============================================
; =============================================

_HWC_Bubble() {
	Window := {}, Answers := []
	Owner(Overrides := {}) {
		Record := _PrefixCaptureTooltipOwner()
		for Name, Value in Overrides.OwnProps()
			Record.DefineProp(Name, { Value: Value })
		return Record
	}
	Body() {
		global _TooltipActiveSurface
		AssertExact("41|17", Owner().Generation . "|" . Owner().RequestSerial)
		AssertTrue(Owner().Surface == Window)
		for Record in [Owner(), "", Owner({ Generation: 42 }), Owner({ RequestSerial: 18 }), Owner({ Generation: "41" }), Owner({ RequestSerial: "17" }), Owner({ Surface: {} }), Owner({ Surface: 0 })]
			Answers.Push(_PrefixTooltipOwnerStillCurrent(Record))
		for Name in ["Generation", "Surface", "RequestSerial"] {
			Record := Owner()
			Record.DeleteProp(Name)
			Answers.Push(_PrefixTooltipOwnerStillCurrent(Record))
		}
		AssertExact("1|0|0|0|0|0|0|0|0|0|0", _HUI_Join(Answers), "the same bubble, and the same request")
		Before := Owner(), _TooltipActiveSurface := 0
		AssertExact("0|1", _PrefixTooltipOwnerStillCurrent(Before) . "|" . _PrefixTooltipOwnerStillCurrent(Owner()), "no bubble is a state too")
	}
	_HWX_Scene([], Body, Map("_TooltipGeneration", 41, "_TooltipActiveSurface", Window, "_TooltipRequestSerial", 17))
}
Test("watcher context: a bubble shown since is not the one of the old word (watcher-context)", _HWC_Bubble)

_HWC_Committed() {
	Calls := []
	Body() {
		global _PrefixBuffer
		Commit := _PrefixCommitInputContext()
		AssertExact("reset:1|1|0|unsure discard:", _HWX_Take(Calls), "a new word by default")
		AssertExact("ab|5|4|41", _HUI_Join([Commit.ClearedBuffer, Commit.Generation, Commit.ContentGeneration, Commit.TooltipOwner.Generation]))
		AssertExact("0||5|4", _HUI_Join([_PrefixFocusedControlToken, _PrefixBuffer, _PrefixInputContextGeneration, _PrefixContentGeneration]))
		_PrefixCommitInputContext(9, false, true, "gone")
		AssertExact("reset:0|1|1|gone discard: 9", _HWX_Take(Calls) . " " . _PrefixFocusedControlToken)
	}
	_HWX_Scene([[HSE_FeedReset, _HUI_Note(Calls, "reset")], [LLM_Bridge_DiscardIncompleteInput, _HUI_Note(Calls, "discard")]], Body,
		Map("_PrefixBuffer", "ab", "_PrefixInputContextGeneration", 4, "_PrefixContentGeneration", 3, "_TooltipGeneration", 41))
}
Test("watcher context: both texts are forgotten in one step (watcher-context)", _HWC_Committed)

_HWC_StillCurrent() {
	Answers := [], Bubble := true
	Body() {
		global _PrefixInputContextGeneration, _PrefixContentGeneration
		Make(Overrides := {}) {
			Commit := { Generation: 5, ContentGeneration: 6, TooltipOwner: 1 }
			for Name, Value in Overrides.OwnProps()
				Commit.DefineProp(Name, { Value: Value })
			return Commit
		}
		for Commit in [Make(), "", Make({ Generation: 4 }), Make({ ContentGeneration: 4 }), Make({ Generation: "5" }), Make({ ContentGeneration: "6" }),
				{ ContentGeneration: 6, TooltipOwner: 1 }, { Generation: 5, TooltipOwner: 1 }, { Generation: 5, ContentGeneration: 6 }]
			Answers.Push(_PrefixInputCommitStillCurrent(Commit))
		Bubble := false
		Answers.Push(_PrefixInputCommitStillCurrent(Make()))
	}
	_HWX_Scene([[_PrefixTooltipOwnerStillCurrent, (Owner) => Bubble && Owner == 1]], Body, Map("_PrefixInputContextGeneration", 5, "_PrefixContentGeneration", 6))
	AssertExact("1|0|0|0|0|0|0|0|0|0", _HUI_Join(Answers), "the text, the place and the bubble must all be the same")
}
Test("watcher context: what was left behind is only cleaned while nothing changed (watcher-context)", _HWC_StillCurrent)

_HWC_Invalidated() {
	Calls := [], Current := false, Commit := { ClearedBuffer: "ab", Generation: 8 }
	Finishing() {
		AssertExact("0 ", _PrefixFinishInputContext(Commit) . " " . _HWX_Take(Calls), "another word already began")
		Current := true
		AssertExact("1 clean:0|ab", _PrefixFinishInputContext(Commit) . " " . _HWX_Take(Calls))
	}
	_HWX_Scene([[_PrefixInputCommitStillCurrent, (Given) => Given == Commit && Current], [_ResetPrefixBuffer, _HUI_Note(Calls, "clean")]], Finishing)
	Whole() {
		AssertExact("8 commit:0|1|0|unsure finish:1", _PrefixInvalidateInputContext() . " " . _HWX_Take(Calls))
		AssertExact("8 commit:9|0|1|gone finish:1", _PrefixInvalidateInputContext(9, false, true, "gone") . " " . _HWX_Take(Calls))
	}
	_HWX_Scene([[_PrefixCommitInputContext, _HUI_Note(Calls, "commit", Commit)], [_PrefixFinishInputContext, (Given) => Calls.Push("finish:" . (Given == Commit))]], Whole)
}
Test("watcher context: the old word's bubble goes with it (watcher-context)", _HWC_Invalidated)

_HWC_Focus() {
	Calls := [], Found := 0
	Body() {
		global _PrefixFocusedControlToken, _PrefixBuffer, HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart
		for Row in [[0, "", "", "0 "], [7, "", "", "0 context:0|0"], [0, "a", "", "0 context:0|0"], [0, "", "a", "0 context:0|0"]] {
			_PrefixFocusedControlToken := Row[1], _PrefixBuffer := Row[2], HSE_Buffer := Row[3]
			AssertExact(Row[4], _PrefixEnsureInputContext() . " " . _HWX_Take(Calls), "no field found, row " . A_Index)
		}
		Found := 7, _PrefixFocusedControlToken := 7, HSE_StartIsLineStart := true
		AssertExact("1 ", _PrefixEnsureInputContext() . " " . _HWX_Take(Calls), "the same field")
		AssertExact("1 forget: context:8|1|0|elsewhere", _PrefixEnsureInputContext(8) . " " . _HWX_Take(Calls), "another field starts a word")
		_PrefixFocusedControlToken := 0, HSE_StartIsWordBoundary := false
		AssertExact("1 context:7|0|1|unsure", _PrefixEnsureInputContext() . " " . _HWX_Take(Calls), "a field found again keeps what was known")
		HSE_StartIsWordBoundary := true, HSE_StartIsLineStart := false
		AssertExact("1 context:7|1|0|unsure", _PrefixEnsureInputContext() . " " . _HWX_Take(Calls))
	}
	_HWX_Scene([[WIGetFocusedControlToken, () => Found], [_PrefixInvalidateInputContext, _HUI_Note(Calls, "context")], [TypographyLayer_Forget, _HUI_Note(Calls, "forget")]], Body)
}
Test("watcher context: a word never continues in another field (watcher-context)", _HWC_Focus)

_HWC_Paused() {
	Calls := [], Long := false, Debug := false, Half := false
	Leave(Args*) {
		global _PrefixInputContextGeneration, _PrefixContentGeneration
		Calls.Push("context:" . _HUI_Join(Args))
		_PrefixInputContextGeneration := 21, _PrefixContentGeneration := 22
	}
	Say(Tick) => _PrefixApplyIdleReset(Tick) . " " . _HWX_Take(Calls)
	Body() {
		global _PrefixLastKeyTick, _PrefixIdleForgotten, HSE_Buffer, _PrefixBuffer, HSE_StartIsWordBoundary, HSE_PrivateAncestry, HSE_StartIsLineStart
		HSE_Buffer := "un ab", _PrefixBuffer := "ab", _PrefixLastKeyTick := 100
		AssertExact("0 asked:100|300|9 300", Say(300) . " " . _PrefixLastKeyTick, "a short pause only notes the time")
		Long := true, HSE_StartIsLineStart := true
		AssertExact("1 asked:300|900|9 hold:un ab context:7|1|unset|here", Say(900), "a long one starts a word where the caret is")
		Kept := _PrefixIdleForgotten
		AssertExact("un ab|ab|1|1|0|21|22", _HUI_Join([Kept.Buffer, Kept.Preview, Kept.Boundary, Kept.LineStart, Kept.Fragment, Kept.Generation, Kept.ContentGeneration]), "the word can still be edited")
		HSE_PrivateAncestry := "secret", Debug := true
		AssertExact("1 asked:900|1000|9 context:7|1|unset|here debug:PrefixWatcher|100|9", Say(1000), "a private text is not handed on")
		HSE_Buffer := "", _PrefixBuffer := "", _PrefixIdleForgotten := 0
		AssertExact("0 asked:1000|1000|9 0", Say(1000) . " " . _PrefixIdleForgotten, "nothing to forget")
		for Row in [["a", "", true, false], ["", "a", true, false], ["", "", false, false], ["", "", true, true]] {
			HSE_Buffer := Row[1], _PrefixBuffer := Row[2], HSE_StartIsWordBoundary := Row[3], Half := Row[4]
			AssertTrue(InStr(Say(1000), "context:") > 0, "something to forget, row " . A_Index)
			AssertExact(Row[3] . "|" . Row[4], _PrefixIdleForgotten.Boundary . "|" . _PrefixIdleForgotten.Fragment)
		}
	}
	_HWX_Scene([[HSE_IdleResetSecondsCurrent, () => 9], [HSE_IdleResetsWord, (Args*) => (Calls.Push("asked:" . _HUI_Join(Args)), Long)], [TypographyLayer_Hold, _HUI_Note(Calls, "hold")],
		[_PrefixInvalidateInputContext, Leave], [LoggerIsDebugEnabled, () => Debug], [LoggerDebug, _HWX_Log(Calls, "debug")], [LLM_Bridge_HasIncompleteInput, () => Half]], Body)
}
Test("watcher context: a long pause starts a word and remembers the last one (watcher-context)", _HWC_Paused)
