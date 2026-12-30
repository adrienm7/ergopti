; tests/unit/hotstrings/engine/matching/test_engine_uninterruptible.ahk

; ==============================================================================
; MODULE: What No Key Can Cut in the Hotstring Engine
; DESCRIPTION:
; The changes a key handled in the middle would see by half: a section withdrawn
; from the list, a letter erased from what is known, a text handed to a terminal.
; And what the user types while the preview waits, or the driver types, counts.
; ==============================================================================

#Requires AutoHotkey v2.0



; A key handled in the middle of one of these would see half of the change.
_HEI_NotCut() {
	Seen := []
	Look(Name, *) => Seen.Push(Name . (A_IsCritical ? "" : " can be cut"))
	Rows := [
		["the list without a section", [[_HSE_RebuildStarTriggerIndex, Look.Bind("without")]], () => HSE_DisableGroup("own.words"), "without"],
		["an erased letter, then its display", [[_PrefixCommitBackspace, Look.Bind("erased")], [_PrefixFinishBackspace, Look.Bind("display")]],
			_PrefixFeedBackspace, "erased|display can be cut"],
		["a forgotten word, then its display", [[_PrefixCommitInputContext, (*) => (Look("forgotten"), { Generation: 0 })], [_PrefixFinishInputContext, Look.Bind("display")]],
			_PrefixInvalidateInputContext.Bind(0), "forgotten|display can be cut"],
	]
	_HTT_With(Body)
	Body() {
		for Row in Rows {
			HSE_Register("*", "ab", 0, Map("Replacement", "x", "group", "own.words"))
			Seen := []
			_HUI_With(Row[2], Row[3])
			AssertExact(Row[4], _HUI_Join(Seen), Row[1])
			AssertExact(0, A_IsCritical, Row[1] . ": the next keys are handled again")
		}
	}
	Desk := _HTO_Desk(), Desk.Exe := "WindowsTerminal.exe", Seen := []
	_HDR_With(Desk, () => _HUI_With([[_HSE_BeginOwnedTerminalTransaction, (*) => (Look("handed over"), true)]], () => _HDO_Fire(Desk, _HNO_Spec())))
	AssertExact("handed over", _HUI_Join(Seen), "the text a terminal will receive")
}
Test("engine interruptions: no key cuts a change of the list or of the text (engine-interruptions)", _HEI_NotCut)

; The preview stops drawing while the driver types; what the user types still counts.
_HEI_TypedWhileThePreviewWaits() {
	_HTT_With(Body)
	Body() {
		HSE_Register("*", "ab", 0, Map("Replacement", "x"))
		HSE_FeedReset(true)
		PrefixWatcherSuppress(true)
		try AssertTrue(!IsObject(HSE_FeedChar("a")) && IsObject(HSE_FeedChar("b")), "the hotstring typed meanwhile fires")
		finally PrefixWatcherSuppress(false)
	}
}
Test("engine interruptions: a hotstring typed while the preview waits (engine-interruptions)", _HEI_TypedWhileThePreviewWaits)

; While the driver types, what comes back to it is ignored, but not what the user
; types then: « event, by the user, text known after ».
_HEI_UserKeysCountWhileTheDriverTypes() {
	_HTT_With(Body)
	Body() {
		for Row in [["char", true, "abc|1|0|"], ["char", false, "ab|1|0|"], ["backspace", true, "a|1|0|"], ["backspace", false, "ab|1|0|"],
				["reset", true, "|1|0|"], ["reset", false, "ab|1|0|"]] {
			_HTT_Set("ab")
			HSE_Suppress(true)
			try {
				switch Row[1] {
					case "char": HSE_FeedChar("c", Row[2])
					case "backspace": HSE_FeedBackspace(Row[2])
					case "reset": HSE_FeedReset(true, Row[2])
				}
			} finally HSE_Suppress(false)
			AssertExact(Row[3], _HTT_Shown(), Row[1] . (Row[2] ? " of the user" : " of the driver"))
		}
	}
}
Test("engine interruptions: the user's keys count while the driver types (engine-interruptions)", _HEI_UserKeysCountWhileTheDriverTypes)
