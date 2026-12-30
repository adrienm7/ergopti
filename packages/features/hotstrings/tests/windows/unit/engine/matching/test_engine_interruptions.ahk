; tests/unit/hotstrings/engine/matching/test_engine_interruptions.ahk

; ==============================================================================
; MODULE: Interruptions of the Hotstring Engine
; DESCRIPTION:
; What the engine holds when something else runs in the middle of its work: the
; list rebuilt while one section is read again, a key typed while the word starts
; are recomputed, a listener that fails after an output, a key sent zero times.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The list =======
; ===========================
; ===========================

; The whole list is rebuilt as soon as one section says that it changed.
_HEI_RebuiltMeanwhile() {
	_HTT_With(Body)
	Body() {
		global HSE_RegistryByGroup, HSE_DisabledGroups
		Add() => HSE_Register("*", "ab", 0, Map("Replacement", "x", "group", "own.words"))
		Rebuild(*) => (Turns.Left := 0, HSE_RegistryClear(), Add())
		Typed() => (HSE_FeedReset(true), HSE_FeedChar("a"), HSE_FeedChar("b"))
		Turns := { Left: 1 }
		Add()
		_EXP_WithPorts(Map(
			HotstringPrefixWatcherInvalidateRegistryProjection, (*) => Turns.Left ? Rebuild() : 0,
			HotstringPrefixWatcherRefreshRegistryProjection, (*) => 0), () => HSE_ClearGroupForReload("own.words"))
		AssertFalse(HSE_DisabledGroups.Has("own.words"), "the section is open again")
		AssertExact("1 1", HSE_Size() . " " . HSE_RegistryByGroup["own.words"].Length, "its hotstring is known to its section")
		AssertTrue(IsObject(Typed()), "it fires")
		HSE_DisableGroup("own.words")
		AssertExact(0, HSE_Size(), "and it goes with its section")
		AssertFalse(IsObject(Typed()))
	}
}
Test("engine interruptions: a list rebuilt while a section is read again (engine-interruptions)", _HEI_RebuiltMeanwhile)

; The characters of the magic key, during whose reading another key asks for the word starts.
_HEI_KeyTypedMeanwhile() {
	global HSE_Terminators, HSE_WORD_TERMINATORS
	Saved := HSE_Terminators, Heard := [], Asking := { Now: false, Readings: 0 }
	; Read once to know the key, once to leave it out: the key is typed then.
	Chars := { __Enum: (_This, *) => (Once := { Left: 1, Second: ++Asking.Readings == 2 }, (&Char, *) => Give(Once, &Char)) }
	Give(Once, &Char) {
		if Once.Second && !Asking.Now {
			Asking.Now := true
			Heard.Push(_HSE_WordBoundarySet())
			Asking.Now := false
		}
		Char := "★"
		return Once.Left-- > 0
	}
	_HTT_With(Body)
	Body() {
		global HSE_Terminators, HSE_WORD_TERMINATORS
		HSE_WORD_TERMINATORS := " .★"
		HSE_Terminators := { all: (*) => [Map("key", "star", "chars", Chars)] }
		try {
			Answer := _HSE_WordBoundarySet()
			AssertTrue(Heard.Length > 0 && !InStr(Answer, "★"), "the magic key starts no word")
			for Meanwhile in Heard
				AssertExact(Answer, Meanwhile, "the same for the key typed meanwhile, " . A_Index)
		} finally HSE_Terminators := Saved
	}
}
Test("engine interruptions: a key typed while the word starts are read (engine-interruptions)", _HEI_KeyTypedMeanwhile)





; =================================
; =================================
; ======= 2/ The typed text =======
; =================================
; =================================

; Other keys than text forget the line; a listener that fails brings it back.
_HEI_LineStart() {
	Desk := _HTO_Desk()
	_HTO_With(Desk, Body)
	Body() {
		_HTT_Set("ab", true, true)
		_HSE_CommitTerminalOwner(_HTO_Owner(Desk, "OnlyText", false), "")
		AssertExact("|0|0|", _HTT_Shown(), "nothing says any more where the line starts")
		_HTT_Set("ab", true, true), Desk.Mirror := _HOR_Throw
		AssertThrows(() => _HSE_CommitTerminalOwner(_HTO_Owner(Desk, "OnlyText", false), ""))
		AssertExact("ab|1|1|", _HTT_Shown(), "the start of the line too")
	}
}
Test("engine interruptions: a refused output keeps the start of the line (engine-interruptions)", _HEI_LineStart)

; The driver only types again exactly what the user typed after the trigger.
_HEI_OtherCase() {
	for Row in [["c", "out"], ["C", ""]] {
		Desk := _HTO_Desk()
		_HTO_Play(Desk, _HEI_TypedMeanwhile.Bind(Row[1]))
		AssertExact(Row[2] != "", InStr(_HUI_Join(Desk.Sent), Row[2] = "" ? "out" : Row[2]) > 0, "typed: " . Row[1])
	}
}
_HEI_TypedMeanwhile(Letter, Owner) {
	global HSE_Buffer
	HSE_Buffer .= Letter, Owner["TrailingText"] := "c"
}
Test("engine interruptions: letters in another case are not typed again (engine-interruptions)", _HEI_OtherCase)

_HEI_ZeroTimes() {
	_HTT_With(Body)
	Body() {
		_HTT_Set("ab")
		AssertExact("sent", HS_RunSyntheticInputTransaction("{BackSpace 0}", () => "sent"))
		AssertExact("ab|1|0|", _HTT_Shown(), "a key sent zero times erases nothing")
		PreviousCritical := Critical("On")
		try Token := HS_CommitSyntheticEffect("{BackSpace 0}")
		finally Critical(PreviousCritical)
		AssertExact("backspace 0", Token.Kind . " " . Token.Repetitions)
		AssertExact(0, Token.BackspaceCommit, "zero Backspaces commit no shortened buffer for the finish to show")
		; A token that was never committed finishes nothing.
		HS_FinishSyntheticEffect(0)
		HS_FinishSyntheticEffect("")
		AssertExact("ab|1|0|", _HTT_Shown(), "finishing no token changes nothing")
	}
}
Test("engine interruptions: a Backspace sent zero times (engine-interruptions)", _HEI_ZeroTimes)
