; tests/unit/hotstrings/engine/engine/test_registry_rules.ahk

; ==============================================================================
; MODULE: Rules of the Hotstring Registry
; DESCRIPTION:
; What an entry becomes once registered, which group it belongs to, what turning
; a group off and on changes, and how the sections kept for after the start are
; registered in short slices at the rank they would have had.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on an empty registry with the watcher's redraws noted in Calls.
_HRR_With(Body, Calls := []) {
	global HSE_DeferredRegistration, HSE_RebuildInProgress, HSE_RegistryTransitionDepth
	Saved := HSE_DeferredRegistration
	HSE_TestReset()
	HSE_DeferredRegistration := 0
	Note(Name) => () => Calls.Push(Name . (A_IsCritical ? " held" : ""))
	try return _HUI_With([[HotstringPrefixWatcherInvalidateRegistryProjection, Note("hide")], [HotstringPrefixWatcherRefreshRegistryProjection, Note("draw")]], Body)
	finally {
		HSE_DeferredRegistration := Saved, HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 0
		HSE_TestReset()
	}
}

; The live entries of the index by last character, as « key:trigger trigger ».
_HRR_Live() {
	global HSE_RegistryByLastChar
	Text := ""
	for Key, Bucket in HSE_RegistryByLastChar {
		if !Bucket.Length
			continue
		Text .= (Text == "" ? "" : " | ") . Key . ":"
		for Spec in Bucket
			Text .= (A_Index > 1 ? " " : "") . Spec.Trigger
	}
	return Text
}





; ============================
; ============================
; ======= 1/ One entry =======
; ============================
; ============================

_HRR_Entry() {
	_HRR_With(Body)
	Body() {
		global HSE_SeqCounter, HSE_RegistryGeneration, HSE_PRIORITY_COMMON
		Answer := () => 0, Before := HSE_RegistryGeneration
		Star := HSE_Register("*?C", "ab★", Answer)
		for Field, Value in Map("Trigger", "ab★", "Length", 3, "Callback", Answer, "Star", true, "InWord", true, "CaseSensitive", true, "Repl", "",
				"PlainRepl", "", "IsWord", false, "Auto", true, "Seq", 1, "TLen", 3, "TriggerBytes", 3, "TailChar", "★", "HasMagic", true, "StarBase", "ab",
				"StarBaseBytes", 2, "StarBaseTail", "b", "Group", "default", "GroupOrder", 0, "Priority", HSE_PRIORITY_COMMON, "FinalResult", false, "Color", "")
			AssertTrue(Star.%Field% == Value, Field)
		Plain := HSE_Register("", "cd", Answer)
		for Field, Value in Map("Star", false, "InWord", false, "CaseSensitive", false, "IsWord", true, "Auto", false, "Seq", 2, "HasMagic", false, "StarBase", "",
				"StarBaseBytes", 0, "StarBaseTail", "")
			AssertTrue(Plain.%Field% == Value, Field)
		AssertTrue(HSE_Register("*", "x", Answer).StarBase == "", "one character leaves no base")
		AssertEqual(3, HSE_SeqCounter)
		AssertEqual(Before + 3, HSE_RegistryGeneration)
		AssertTrue(HSE_Register("", "", Answer) == "" && HSE_SeqCounter == 3, "an empty trigger is no entry")
	}
}
Test("hotstring registry: an entry holds what its flags say (registry-rules)", _HRR_Entry)

_HRR_Metadata() {
	_HRR_With(Body)
	Body() {
		Of(Fields*) {
			Shown := ""
			for Given in [Map(Fields*), _HRR_Object(Fields*)] {
				Spec := HSE_Register("", "ab", 0, Given)
				Text := Spec.Group . "|" . Spec.GroupOrder . "|" . Spec.Repl . "|" . Spec.PlainRepl
				AssertTrue(A_Index == 1 || Text == Shown, "a map and an object are read alike: " . Shown . " and " . Text)
				Shown := Text
			}
			return Shown
		}
		AssertTrue(Of("Category", "c", "Section", "s") == "c.s|0||")
		AssertTrue(Of("Category", "c", "Section", "") == "default|0||")
		AssertTrue(Of("Category", "", "Section", "s") == "default|0||")
		AssertTrue(Of("Category", "c") == "default|0||" && Of("Section", "s") == "default|0||")
		AssertTrue(Of("Category", "c", "Section", "s", "group", "g", "group_order", 4) == "g|4||", Of("Category", "c", "Section", "s", "group", "g", "group_order", 4))
		AssertTrue(Of("Replacement", "out") == "default|0|out|out", "what is typed is also what is shown")
		AssertTrue(Of("Replacement", "out", "PlainRepl", "plain") == "default|0|out|plain")
		AssertTrue(Of("Replacement", "out", "Repl", "own") == "default|0|own|own")
		AssertTrue(Of("Repl", "own", "PlainRepl", "plain") == "default|0|own|plain")
	}
}
Test("hotstring registry: a group and a text are read from what the loader gives (registry-rules)", _HRR_Metadata)

_HRR_Object(Fields*) {
	Object_ := {}
	loop Fields.Length // 2
		Object_.%Fields[2 * A_Index - 1]% := Fields[2 * A_Index]
	return Object_
}

_HRR_Sources() {
	global HSE_PRIORITY_COMMON, HSE_PRIORITY_PACKAGE, HSE_PRIORITY_PERSONAL
	for Name, Priority in Map("personal", HSE_PRIORITY_PERSONAL, "Personal", HSE_PRIORITY_PERSONAL, "ext.mine", HSE_PRIORITY_PACKAGE, "EXT:mine", HSE_PRIORITY_PACKAGE,
			"extra", HSE_PRIORITY_COMMON, "rolls", HSE_PRIORITY_COMMON, "", HSE_PRIORITY_COMMON, PersonalFileDescribe(["work.toml"])["id"], HSE_PRIORITY_PACKAGE)
		AssertEqual(Priority, _HSE_SourcePriority(Name), Name)
}
Test("hotstring registry: the user's own come first, then packs, then the shipped ones (registry-rules)", _HRR_Sources)





; =========================
; =========================
; ======= 2/ Groups =======
; =========================
; =========================

_HRR_Groups() {
	Calls := []
	_HRR_With(Body, Calls)
	Body() {
		global HSE_RegistryGeneration, HSE_DisabledGroups, HSE_StarSpecs, HSE_RegistryByGroup
		Add(Flags, Trigger, Group) => HSE_Register(Flags, Trigger, 0, Map("group", Group))
		Add("", "Aa", "one"), Add("*", "b★", "one"), Add("C", "xA", "one"), Add("", "ba", "two"), Add("*", "c★", "two")
		AssertTrue(_HRR_Live() == "A:xA | a:Aa ba | ★:b★ c★", _HRR_Live())
		AssertTrue(HSE_Size() == 5 && HSE_StarSpecs.Length == 2)
		Typed(Text) {
			HSE_FeedReset(true)
			Match := ""
			loop parse Text
				Match := HSE_FeedChar(A_LoopField, true)
			return IsObject(Match) ? Match.Trigger : ""
		}
		Calls.Length := 0, Before := HSE_RegistryGeneration
		HSE_DisableGroup("one")
		AssertEqual(Before + 1, HSE_RegistryGeneration)
		AssertTrue(_HUI_Join(Calls) == "hide|draw", "what was on the screen is drawn again: " . _HUI_Join(Calls))
		AssertTrue(_HRR_Live() == "a:ba | ★:c★" && HSE_StarSpecs.Length == 1, _HRR_Live())
		AssertTrue(Typed("aa ") == "" && Typed("b★") == "" && Typed("ba ") == "ba" && Typed("c★") == "c★")
		AssertTrue(Add("", "za", "one").Trigger == "za" && _HRR_Live() == "a:ba | ★:c★", "added to a group that is off, it waits")
		Before := HSE_RegistryGeneration
		HSE_EnableGroup("one"), HSE_EnableGroup("one")
		AssertEqual(Before + 1, HSE_RegistryGeneration, "the second time changes nothing")
		AssertTrue(_HRR_Live() == "A:xA | a:ba Aa za | ★:c★ b★" && HSE_StarSpecs.Length == 2, "each once: " . _HRR_Live())
		AssertTrue(Typed("aa ") == "Aa" && Typed("b★") == "b★" && Typed("za ") == "za" && Typed("xA ") == "xA" && Typed("xa ") == "")
		HSE_ClearGroupForReload("one")
		AssertTrue(_HRR_Live() == "a:ba | ★:c★" && HSE_RegistryByGroup["one"].Length == 0 && !HSE_DisabledGroups.Has("one"))
		Add("", "na", "one")
		AssertTrue(Typed("na ") == "na", "what is registered next is live")
		; A group nobody registered yet.
		Calls.Length := 0, Before := HSE_RegistryGeneration
		HSE_DisableGroup("later")
		AssertTrue(HSE_DisabledGroups.Has("later") && HSE_RegistryGeneration == Before + 1 && Calls.Length == 2)
		HSE_EnableGroup("later")
		AssertTrue(!HSE_DisabledGroups.Has("later") && HSE_RegistryGeneration == Before + 2 && Calls.Length == 4)
		HSE_EnableGroup("later")
		AssertEqual(Before + 2, HSE_RegistryGeneration, "nothing changed")
		HSE_RegistryClear()
		; The diagnostics report writes this number as it is: a clear counts one.
		AssertExact(Before + 3, HSE_RegistryGeneration, "a clear moves the generation by one")
		AssertTrue(_HRR_Live() == "" && HSE_Size() == 0 && HSE_StarSpecs.Length == 0 && HSE_RegistryByGroup.Count == 0 && Typed("na ") == "" && Typed("c★") == "")
	}
}
Test("hotstring registry: a group is turned off and on whole (registry-rules)", _HRR_Groups)

_HRR_Tails() {
	_HRR_With(Body)
	Body() {
		Add(Flags, Trigger, Priority, Order) => HSE_Register(Flags, Trigger, 0, Map("Priority", Priority, "GroupOrder", Order))
		Add("", "1a", 10, 0), Add("", "22a", 10, 0), Add("", "3a", 20, 0), Add("", "4a", 10, 1), Add("", "5a", 10, 0), Add("C", "6A", 30, 0), Add("", "7b", 90, 0)
		Shown(Tail) {
			Text := ""
			for Spec in HSE_MappingsForTail(Tail)
				Text .= Spec.Trigger . " "
			return Trim(Text)
		}
		AssertTrue(Shown("a") == "22a 3a 1a 5a 4a", "longest, then priority, then order: " . Shown("a"))
		AssertTrue(Shown("A") == "22a 6A 3a 1a 5a 4a", Shown("A"))
		AssertTrue(Shown("z") == "")
	}
}
Test("hotstring registry: the entries of one last letter come in their order (registry-rules)", _HRR_Tails)

_HRR_Transitions() {
	Calls := []
	_HRR_With(Body, Calls)
	Body() {
		global HSE_RegistryTransitionDepth, HSE_RegistryGeneration, HSE_RebuildInProgress, HSE_RuntimeDecisionGeneration
		Before := HSE_RegistryGeneration, Calls.Length := 0
		HSE_BeginRegistryTransition(), HSE_BeginRegistryTransition()
		AssertTrue(HSE_RegistryTransitionDepth == 2 && HSE_RegistryGeneration == Before + 2 && _HUI_Join(Calls) == "hide|hide")
		AssertTrue(HSE_InvalidateRegistryProjection() == false && Calls.Length == 2, "nothing is drawn entry by entry")
		HSE_EndRegistryTransition()
		AssertTrue(HSE_RegistryTransitionDepth == 1 && Calls.Length == 2)
		HSE_EndRegistryTransition()
		AssertTrue(HSE_RegistryTransitionDepth == 0 && HSE_RegistryGeneration == Before + 4 && _HUI_Join(Calls) == "hide|hide|draw", "once at the end")
		_HTRR_Refuses("Error", "without an owner", HSE_EndRegistryTransition, "an end without a start")
		AssertEqual(0, HSE_RegistryTransitionDepth)
		HSE_RebuildInProgress := true, Calls.Length := 0
		AssertTrue(HSE_InvalidateRegistryProjection() == false && Calls.Length == 0)
		AssertTrue(HSE_InvalidateRegistryProjection(true) == true && _HUI_Join(Calls) == "hide|draw")
		HSE_RebuildInProgress := false, Calls.Length := 0
		AssertTrue(HSE_InvalidateRegistryProjection() == true && Calls.Length == 2)
		Epoch := HSE_RuntimeDecisionGeneration, Calls.Length := 0
		AssertTrue(HSE_AdvanceRuntimeDecisionGeneration() == Epoch + 1 && HSE_RuntimeDecisionGeneration == Epoch + 1 && Calls.Length == 0)
		AssertTrue(HSE_InvalidateRuntimeDecisionProjection() == true && _HUI_Join(Calls) == "hide|draw")
	}
}
Test("hotstring registry: a batch of changes is drawn once (registry-rules)", _HRR_Transitions)





; ==================================
; ==================================
; ======= 3/ After the start =======
; ==================================
; ==================================

_HRR_Ranks() {
	_HRR_With(Body)
	Body() {
		global HSE_SeqCounter, HSE_SEQ_RESERVED_BLOCK, HSE_SeqReservations, HSE_SeqReservationOpened
		HSE_Register("", "a", 0)
		Kept := HSE_SeqReserve(), Other := HSE_SeqReserve()
		AssertTrue(Kept.Next == 2 && Kept.Last == 1 + HSE_SEQ_RESERVED_BLOCK && Other.Next == 2 + HSE_SEQ_RESERVED_BLOCK)
		AssertEqual(2 + 2 * HSE_SEQ_RESERVED_BLOCK, HSE_Register("", "b", 0).Seq, "what comes next ranks after them")
		_HTRR_Refuses("Error", "only under Critical", HSE_SeqReservationOpen.Bind(Kept), "another thread could register")
		PreviousCritical := Critical("On")
		try {
			HSE_SeqReservationOpen(Kept), HSE_SeqReservationOpen(Kept)
			_HTRR_Refuses("Error", "already open", HSE_SeqReservationOpen.Bind(Other), "one at a time")
			AssertTrue(HSE_Register("", "c", 0).Seq == 2 && HSE_Register("", "d", 0).Seq == 3, "at the rank that was kept")
			HSE_SeqReservationClose(Other)
			AssertTrue(HSE_SeqReservationOpened == Kept, "another one does not close it")
			Kept.Next := Kept.Last
			AssertEqual(Kept.Last, HSE_Register("", "e", 0).Seq)
			_HTRR_Refuses("Error", "exhausted", () => HSE_Register("", "f", 0), "no rank left")
			HSE_SeqRelease(Kept)
			AssertTrue(HSE_SeqReservationOpened == 0 && HSE_SeqReservations.Length == 1 && HSE_SeqReservations[1] == Other)
			_HTRR_Refuses("Error", "no longer reserved", HSE_SeqReservationOpen.Bind(Kept), "given back")
			HSE_SeqRelease(Kept)
			AssertEqual(1, HSE_SeqReservations.Length)
		} finally Critical(PreviousCritical)
		AssertTrue(HSE_SeqReservationCurrent(Other) == true && HSE_SeqReservationCurrent(Kept) == false && HSE_SeqReservationCurrent(0) == false)
		PreviousCritical := Critical("On")
		HSE_SeqReservationOpen(Other)
		HSE_RegistryClear()
		Critical(PreviousCritical)
		AssertTrue(HSE_SeqReservationCurrent(Other) == false && HSE_SeqReservationOpened == 0 && HSE_SeqCounter == 0)
	}
}
Test("hotstring registry: a rank is kept for the entries registered later (registry-rules)", _HRR_Ranks)

; Runs Body with the timers and logs of the deferred registration noted.
_HRR_Deferred(Calls, Body) {
	_HRR_With(() => _HUI_With([[TimerArmOneShotMs, (Fn, Ms) => Calls.Push("arm " . Fn.Name . " " . Ms)], [TimerSetCallback, (Fn, Ms) => Calls.Push("disarm " . Fn.Name)],
		[LoggerInfo, (Args*) => Calls.Push("info " . Args[3])], [LoggerStart, (Args*) => Calls.Push("start " . Args[3])], [LoggerDone, (Args*) => Calls.Push("done " . Args[3] . " " . Args[4])],
		[LoggerWarn, (Args*) => Calls.Push("warn " . Args[3] . " " . Args[4] . "/" . Args[5])], [LoggerError, (Args*) => Calls.Push("error " . Args[3] . " " . Args[4] . "/" . Args[5] . " " . Args[6])],
		[LoggerSuccess, (Args*) => Calls.Push("success " . _HUI_Join([Args[3], Args[4], Args[5]]) . " " . Args[9])], [PerfCount, (Name, Count := 1) => (Name == "hotstrings.deferred_slices" ? Calls.Push("slice " . Count) : 0)]], Body))
}

; A section whose rows are triggers.
_HRR_Step(Triggers*) => { Rows: Triggers, Register: (Rows) => HSE_Register("", Rows[1], 0) }

_HRR_Slices() {
	Calls := []
	_HRR_Deferred(Calls, Body)
	Body() {
		global HSE_DeferredRegistration, HSE_RegistryTransitionDepth, HSE_SeqReservations
		Gap := "arm HSE_DeferredRegistrationSlice " . TimingsGet("hotstrings", "deferred_registration_gap_ms")
		AssertTrue(HSE_DeferredRegistrationPending() == false && HSE_DeferredRegistrationStart() == false && HSE_DeferredRegistrationSlice() == false)
		HSE_DeferRegistration("one", [_HRR_Step("a", "b"), _HRR_Step(), _HRR_Step("c")])
		HSE_DeferRegistration("two", [_HRR_Step("d")])
		AssertTrue(_HUI_Join(Calls) == "info one|info two" && HSE_DeferredRegistrationPending() == true && _HRR_Live() == "")
		Later := HSE_Register("", "z", 0)
		Calls.Length := 0
		AssertTrue(HSE_DeferredRegistrationStart() == true && _HUI_Join(Calls) == "start one + two|arm HSE_DeferredRegistrationSlice 1", _HUI_Join(Calls))
		_HTRR_Refuses("Error", "already started", HSE_DeferredRegistrationStart, "one start")
		_HTRR_Refuses("Error", "already started", () => HSE_DeferRegistration("three", []), "too late to add")
		; Without time, one row a slice; an empty section takes one too.
		for Row in [["a:a | z:z", 1, ""], ["a:a | b:b | z:z", 2, ""], ["a:a | b:b | z:z", 2, ""], ["a:a | b:b | c:c | z:z", 3, "|done one 3"]] {
			Calls.Length := 0
			AssertTrue(HSE_DeferredRegistrationSlice(0) == true)
			AssertTrue(_HRR_Live() == Row[1], _HRR_Live())
			AssertTrue(_HUI_Join(Calls) == "slice 1" . Row[3] . "|" . Gap, _HUI_Join(Calls))
			AssertEqual(Row[2], _HSE_DeferredRowsDone(HSE_DeferredRegistration))
			AssertEqual(0, HSE_RegistryTransitionDepth)
		}
		AssertTrue(_HSE_DeferredRowCount(HSE_DeferredRegistration) == 4 && HSE_SeqReservations.Length == 1)
		Calls.Length := 0
		AssertTrue(HSE_DeferredRegistrationSlice(0) == true)
		AssertTrue(InStr(_HUI_Join(Calls), "slice 1|done two 1|success one + two|4|5 slice ") == 1 && InStr(_HUI_Join(Calls), "|arm HSE_LogCollisions 1") > 0, _HUI_Join(Calls))
		AssertTrue(HSE_DeferredRegistration == 0 && HSE_SeqReservations.Length == 0)
		AssertTrue(HSE_Size() == 5 && HSE_MappingsForTail("d")[1].Seq < Later.Seq, "at the rank they would have had")
		AssertTrue(HSE_DeferredRegistrationSlice(0) == false)
	}
}
Test("hotstrings after the start: they are registered a little at a time (registry-rules)", _HRR_Slices)

_HRR_OneSlice() {
	Calls := []
	_HRR_Deferred(Calls, Body)
	Body() {
		global HSE_DeferredRegistration
		HSE_DeferRegistration("one", [_HRR_Step("a", "b"), _HRR_Step("c")]), HSE_DeferRegistration("two", [_HRR_Step("d")])
		HSE_DeferredRegistrationStart()
		Calls.Length := 0
		PreviousCritical := Critical("On")
		try {
			AssertTrue(HSE_DeferredRegistrationSlice(60000) == true)
			AssertTrue(A_IsCritical, "the hold of the caller is given back")
		} finally Critical(PreviousCritical)
		Seen := _HUI_Join(Calls)
		AssertTrue(InStr(Seen, "slice 1|done one 3|done two 1|success one + two|4|1 slice 1, 4 row(s) of one from row 1|arm HSE_LogCollisions 1") == 1, "with time, all at once: " . Seen)
		AssertTrue(_HRR_Live() == "a:a | b:b | c:c | d:d")
	}
}
Test("hotstrings after the start: one slice does all it has the time for (registry-rules)", _HRR_OneSlice)

_HRR_Stopped() {
	Calls := []
	_HRR_Deferred(Calls, Body)
	Body() {
		global HSE_DeferredRegistration, HSE_SeqReservations, HSE_RegistryTransitionDepth
		Queue(Steps*) {
			HSE_DeferRegistration("one", Steps), HSE_DeferRegistration("two", [_HRR_Step("z")])
			Calls.Length := 0
		}
		AssertTrue(HSE_DeferredRegistrationCancel() == false && _HUI_Join(Calls) == "disarm HSE_DeferredRegistrationSlice")
		Queue(_HRR_Step("a", "b"))
		AssertTrue(HSE_DeferredRegistrationCancel() == true)
		AssertTrue(_HUI_Join(Calls) == "disarm HSE_DeferredRegistrationSlice|info one + two" && HSE_DeferredRegistration == 0 && HSE_SeqReservations.Length == 0)
		Queue(_HRR_Step("a", "b"))
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice(0), Calls.Length := 0
		HSE_DeferredRegistrationCancel()
		AssertTrue(_HUI_Join(Calls) == "disarm HSE_DeferredRegistrationSlice|warn one + two 1/3", _HUI_Join(Calls))
		Queue(_HRR_Step("a", "b"))
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice(0), HSE_RegistryClear(), Calls.Length := 0
		AssertTrue(HSE_DeferredRegistrationSlice(0) == false)
		AssertTrue(_HUI_Join(Calls) == "warn one + two 1/3" && HSE_DeferredRegistration == 0 && _HRR_Live() == "", "a cleared registry has no rank for them: " . _HUI_Join(Calls))
		Queue(_HRR_Step("a"), { Rows: ["b"], Register: _HOR_Throw })
		HSE_DeferredRegistrationStart(), HSE_DeferredRegistrationSlice(0), Calls.Length := 0
		AssertTrue(HSE_DeferredRegistrationSlice(0) == false)
		AssertTrue(_HUI_Join(Calls) == "error one + two 1/3 busy", _HUI_Join(Calls))
		AssertTrue(HSE_DeferredRegistration == 0 && HSE_SeqReservations.Length == 0 && HSE_RegistryTransitionDepth == 0 && !A_IsCritical)
	}
}
Test("hotstrings after the start: a stopped registration keeps nothing back (registry-rules)", _HRR_Stopped)
