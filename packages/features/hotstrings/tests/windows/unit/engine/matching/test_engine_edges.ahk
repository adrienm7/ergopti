; tests/unit/hotstrings/engine/matching/test_engine_edges.ahk

; ==============================================================================
; MODULE: Edges of the Hotstring Engine
; DESCRIPTION:
; What a change of the list withdraws from the screen, which entry a letter in
; another case completes, and what a preview or an empty character must not do.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The list =======
; ===========================
; ===========================

_HEE_Announced() {
	_HTT_With(Body)
	Body() {
		global HSE_RegistryGeneration, HSE_RegistryTransitionDepth, HSE_RebuildInProgress
		Withdraws(Change) {
			Told := []
			_EXP_WithPorts(Map(HotstringPrefixWatcherInvalidateRegistryProjection, (*) => Told.Push(1), HotstringPrefixWatcherRefreshRegistryProjection, (*) => 0), Change)
			return Told.Length > 0
		}
		Add() => HSE_Register("*", "ab", 0, Map("Replacement", "x", "group", "own.words"))
		AssertTrue(Withdraws(Add), "a new hotstring")
		AssertTrue(Withdraws(() => HSE_ClearGroupForReload("own.words")), "a section that is read again")
		Off := []
		_EXP_WithPorts(Map(HotstringPrefixWatcherInvalidateRegistryProjection, (*) => Off.Push(HSE_DisabledGroups.Has("own.words")), HotstringPrefixWatcherRefreshRegistryProjection, (*) => 0),
			() => HSE_ClearGroupForReload("own.words"))
		AssertFalse(Off[Off.Length], "and the last word is said once the section is open again")
		HSE_RegistryTransitionDepth := 1
		AssertFalse(Withdraws(HSE_InvalidateRegistryProjection), "the first group being changed tells it once, at its end")
		HSE_RegistryTransitionDepth := 0, HSE_RebuildInProgress := true
		AssertFalse(Withdraws(HSE_InvalidateRegistryProjection))
		AssertTrue(Withdraws(HSE_RegistryClear), "an emptied list always tells it")
		HSE_RebuildInProgress := false
		Seen := Map()
		for Change in [() => 0, Add, () => HSE_ClearGroupForReload("own.words"), HSE_RegistryClear] {
			Change.Call()
			AssertFalse(Seen.Has(HSE_RegistryGeneration), "a list never has the number of an older one, step " . A_Index)
			Seen[HSE_RegistryGeneration] := true
		}
	}
}
Test("engine edges: a change of the list withdraws what is shown (engine-edges)", _HEE_Announced)

_HEE_CancelledSlices() {
	Periods := []
	_EXP_WithPorts(Map(TimerSetCallback, (_This, Fn, Period) => Periods.Push(Period)), HSE_DeferredRegistrationCancel)
	AssertExact("0", _HUI_Join(Periods), "the timer is stopped, not started")
}
Test("engine edges: a canceled registration stops its timer (engine-edges)", _HEE_CancelledSlices)





; =================================
; =================================
; ======= 2/ The typed text =======
; =================================
; =================================

_HEE_Typed() {
	_HTT_With(Body)
	Body() {
		global TypedWordField, HSE_Suppressed
		HSE_Register("*?", "ab", 0, Map("Replacement", "x"))
		_HTT_Set("ab")
		AssertTrue(HSE_FeedChar("") == "", "no character completes nothing")
		AssertExact("ab|1|0|", _HTT_Shown())
		Kept := TypedWordField, Asked := []
		Typed() {
			global TypedWordField
			for Field in ["unknown", "text", ""] {
				TypedWordField := Field
				HSE_FeedChar("c")
			}
		}
		try _EXP_WithPorts(Map(TypedWord_AskField, (_This) => Asked.Push(TypedWordField)), Typed)
		finally TypedWordField := Kept
		AssertExact("unknown", _HUI_Join(Asked), "the field is asked about until it is known")
		HSE_Suppressed := 1
		try Decision := HSE_PreviewNextDecision("a", "b")
		finally HSE_Suppressed := 0
		AssertTrue(IsObject(Decision) && Decision.Replacement == "x", "the bubble announces it while an output is sent")
		Errors := []
		AssertTrue(_HUI_With([[LoggerError, _HUI_Note(Errors, "error")]], () => HSE_PreviewNextDecision("a", "c")) == "")
		AssertEqual(0, Errors.Length, "a key that completes nothing is no failure")
	}
}
Test("engine edges: what the next character does and what is only asked (engine-edges)", _HEE_Typed)

_HEE_NamedTag() {
	global PersonalInformation, PERSONAL_INFO_TAGS
	Had := IsSet(PersonalInformation), Saved := Had ? PersonalInformation : 0
	PersonalInformation := Map("first", "ada")
	Tag := ""
	for Name in PERSONAL_INFO_TAGS
		Tag := StrUpper(Name)
	try _HTT_With(() => _HUI_With([[_PIPreviewTrailingTag, (*) => Tag], [_PIPreviewFieldsForTag, (*) => ["first"]], [_DynamicHotstringDelay, () => 0.4]], Body))
	finally PersonalInformation := Had ? Saved : unset
	Body() {
		_HTT_Set("@" . Tag . "★")
		AssertExact("ada", HSE_TryPersonalInfoCombo("★").PreviewValues[1], "a named tag types the value as it is stored")
	}
}
Test("engine edges: a named tag keeps the value's own case (engine-edges)", _HEE_NamedTag)

_HEE_Wrap() {
	Wrap(State) => InStr(_HCK_Type({ Selected: "mot", Wrapped: true }, State, "(").Calls, "wrap:mot") > 0
	for Features in [Map("shortcuts", Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, false)), Map("shortcuts", Map()), Map()]
		AssertFalse(Wrap(Map("Features", Features)), "the wrap is off, row " . A_Index)
	AssertTrue(Wrap(Map()), "and on by the setting")
}
Test("engine edges: a symbol leaves the selection alone when the setting is off (engine-edges)", _HEE_Wrap)

_HEE_Restored() {
	Calls := []
	Body() {
		global HSE_Buffer, _PrefixIdleForgotten
		HSE_Buffer := ""
		_PrefixIdleForgotten := { Fragment: false, Generation: 5, ContentGeneration: 6, Buffer: "un ct", Boundary: false, LineStart: true, Preview: "ct", Held: 3 }
		AssertTrue(_PrefixRestoreIdleForgottenWord() == true)
		AssertExact("erased:3", _HWX_Take(Calls), "the typography gives back what it held")
	}
	_HWX_Scene([[TypedWord_Restored, (*) => 0], [TypographyLayer_Erased, _HUI_Note(Calls, "erased")]], Body,
		Map("_PrefixInputContextGeneration", 5, "_PrefixContentGeneration", 6))
}
Test("engine edges: a word that comes back after a pause leaves the typography (engine-edges)", _HEE_Restored)





; ============================
; ============================
; ======= 3/ The match =======
; ============================
; ============================

_HEE_Cases() {
	global HSE_WORD_TERMINATORS
	Saved := HSE_WORD_TERMINATORS
	Body() {
		global HSE_WORD_TERMINATORS
		HSE_WORD_TERMINATORS := " Q"
		AssertExact("za|Q|0", _MAE_At("zaQ"))
		AssertExact("||0", _MAE_At("zaq"), "the small letter ends no word, even when a longer hotstring ends so")
	}
	try _MAE_With([["*?", "yzaq", "1"], ["", "za", "2"]], Body)
	finally HSE_WORD_TERMINATORS := Saved
}
Test("engine edges: a letter that ends a word does so in its own case (engine-edges)", _HEE_Cases)

_HEE_Held() {
	global HSE_MAX_BUFFER_LEN
	Rows := [["*?", "ab", "1"], ["?", "xab", "2", Map("Priority", 60, "FinalResult", true)]]
	Body() {
		global HSE_Buffer
		HSE_Buffer := "xab"
		AssertExact("", HSE_FindMatchAtEnd(), "the shorter one waits for the end character")
	}
	Saved := HSE_MAX_BUFFER_LEN
	try {
		_MAE_With(Rows, Body)
		HSE_MAX_BUFFER_LEN := 3
		_MAE_With(Rows, Body)
	} finally HSE_MAX_BUFFER_LEN := Saved
}
Test("engine edges: a final one as long as the remembered text still holds the shorter back (engine-edges)", _HEE_Held)

_HEE_Rebuilt() {
	Body() {
		_HSE_RebuildEndTriggerIndex()
		AssertExact("||0", _MAE_At("ab "), "an immediate one is not completed by an end character")
		AssertExact("cd| |0", _MAE_At("cd "))
	}
	_MAE_With([["*?", "ab", "1"], ["", "cd", "2"]], Body)
	State := { resolve: (Hwnd) => 1, hwnd: -1, mask: 0 }
	AssertTrue(_HUI_With([[LanguageConflicts_MatchState, () => State]], () => _HSE_LanguageBlocks({ Trigger: "ab" })) == false, "one of no language is never blocked")
}
Test("engine edges: the index built again files each hotstring where it was (engine-edges)", _HEE_Rebuilt)





; ======================================================
; ======================================================
; ======= 4/ Delays, an undo and an adopted file =======
; ======================================================
; ======================================================

_HEE_LongestDelay() {
	global LastSentCharacterKeyTime
	Saved := LastSentCharacterKeyTime
	LastSentCharacterKeyTime := Map("a", 1000)
	Spec := _HRR_Object("Length", 2, "Trigger", "ab", "TimeActivationSeconds", 1, "PrevCharKey", "a")
	Duration := 0
	try _HUI_With([[HSE_ComplexDelayMultiplier, (*) => 10000000000]], () => _HSE_EvaluateTimeGate(Spec, "x ab", "", false, &Origin, &Duration, &Left, 1000))
	finally LastSentCharacterKeyTime := Saved
	AssertExact(4294967295, Duration, "a wider delay stays one that the clock can count")
}
Test("engine edges: a delay is never longer than the clock counts (engine-edges)", _HEE_LongestDelay)

_HEE_UndoWindow() {
	global HSE_BackspaceRestoreWindowMs
	Desk := _HTO_Desk(), Asked := []
	Body() {
		global HSE_BackspaceRestoreWindowMs
		Saved := HSE_BackspaceRestoreWindowMs
		HSE_BackspaceRestoreWindowMs := 9000
		try {
			HSE_UndoExpansion(_HUB_Undo("WindowMs", 500), , , , 1200)
			Other := _HUB_Undo()
			Other.DeleteProp("WindowMs")
			HSE_UndoExpansion(Other, , , , 1200)
		} finally HSE_BackspaceRestoreWindowMs := Saved
	}
	Within := (Committed, Now, Window) => (Asked.Push(Window), false)
	_HUB_With(Desk, () => _HUI_With([[HSE_BackspaceRestoreWithinWindow, Within]], Body))
	AssertExact("500|9000", _HUI_Join(Asked), "a text erased by hand has its own time, an expansion the setting's")
}
Test("engine edges: each undo has its own time (engine-edges)", _HEE_UndoWindow)

_HEE_UndoneLine() {
	Seen := ""
	Body() {
		global HSE_StartIsLineStart
		HSE_StartIsLineStart := true
		_HSE_ApplyRestoredBuffer({ BufferBeforeTrigger: "x ", Restored: "ab", BoundaryBefore: true })
		Seen := HSE_Buffer . "|" . HSE_StartIsLineStart
	}
	_HTT_With(() => _HUI_With([[TypographyLayer_Undone, (*) => 0], [_PrefixSetBuffer, (*) => 0]], Body))
	AssertExact("x ab|0", Seen, "the line has text again")
}
Test("engine edges: after an undo the caret is no longer at the start of a line (engine-edges)", _HEE_UndoneLine)

_HEE_AdoptedFile() {
	Path := A_Temp . "\" . A_TickCount . "_adopted.toml", Source := PersonalFileDescribe(["work", "pack.toml"])
	FileAppend("[[one]]`n", Path, "UTF-8-RAW")
	Owner := { Base: PersonalFileAdoptedOwner.Prototype, parsedContent: "[[one]]`n" . _HIR_Row("ab", "x") . "[[two]]`n" . _HIR_Row("cd", "y"), allowed: true, id: "own" }
	Owner.DefineProp("Authorize", { Call: (This, Given, Descriptor) => This.allowed && Given == Path && Descriptor == Source })
	Owner.DefineProp("Enabled", { Call: (This, Section) => Section == "two" })
	Owner.DefineProp("Resolve", { Call: (*) => { Priority: 7 } })
	Seen := Map()
	try {
		AssertEqual(1, _RegisterExtPackTriggers(Path, "p", Map(), Seen, , Source, Owner), "only the section that is on")
		AssertExact("two", Seen["cd"].Section)
		Owner.allowed := false
		_HTRR_Refuses("Error", "owner is unavailable", () => _RegisterExtPackTriggers(Path, "p", Map(), Map(), , Source, Owner), "a file that is no longer the user's choice")
	} finally FileDelete(Path)
}
Test("engine edges: an adopted file offers the sections that are on (engine-edges)", _HEE_AdoptedFile)

_HEE_CancelledReading() {
	Desk := _HSC_Desk(), Asked := []
	Body() => AssertTrue(_HSC_Start(Desk, Map("physical_generation", () => (GetSelectionCancel(), 5), "foreground", () => (Asked.Push(1), 70))) == false)
	_HSC_With(Desk, Body)
	AssertEqual(0, Asked.Length, "a reading canceled at its first question asks no other")
}
Test("engine edges: a selection reading given up at once touches nothing (engine-edges)", _HEE_CancelledReading)

_HEE_TypedSpace() {
	Told := []
	Fire() {
		HSE_FeedReset(true)
		loop parse "mot"
			HSE_FeedChar(A_LoopField, true)
		_HUI_With([[SendNewResult, (*) => true], [_HSE_MirrorLiteralEditToLlm, (Erased, Typed := "") => Told.Push(Erased . "/" . Typed)]], ActivateHotstrings)
	}
	_HCP_With(Fire)
	AssertExact("0/ ", Told[1], "the predictions see the space put on the screen")
}
Test("engine edges: the space typed before a punctuation is told to the predictions (engine-edges)", _HEE_TypedSpace)
