; tests/unit/hotstrings/engine/expander/test_longer_match_keys.ahk

; ==============================================================================
; MODULE: Longer Hotstrings, Key by Key
; DESCRIPTION:
; Which longer hotstrings contain one that fired, whether they can still complete
; on the letters as typed, and what each next key does: complete a longer one,
; leave it possible, or end it.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the module holds when the driver loads it, before any test.
global _HLK_AtLoad := [HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, _HSE_LongerIndex]





; ==================================
; ==================================
; ======= 1/ The longer ones =======
; ==================================
; ==================================

; Runs Body with some functions answering for the matcher, then puts its state back.
_HLK_With(Fakes, Body) {
	global HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, _HSE_LongerIndex, HSE_RegistryByLastChar, HSE_RegistryGeneration, HSE_Buffer, HSE_StartIsWordBoundary
	global HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound
	Saved := [HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, _HSE_LongerIndex, HSE_RegistryByLastChar, HSE_RegistryGeneration, HSE_Buffer, HSE_StartIsWordBoundary, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound]
	HSE_LongerRecord := "", HSE_LongerWin := "", HSE_LongerWaiting := "", _HSE_LongerIndex := "", HSE_LastEndChar := "", HSE_TypoNbspStripped := false, HSE_MaskFound := ""
	try return _HUI_With(Fakes, Body)
	finally {
		HSE_LongerRecord := Saved[1], HSE_LongerWin := Saved[2], HSE_LongerWaiting := Saved[3], _HSE_LongerIndex := Saved[4], HSE_RegistryByLastChar := Saved[5], HSE_RegistryGeneration := Saved[6]
		HSE_Buffer := Saved[7], HSE_StartIsWordBoundary := Saved[8], HSE_LastEndChar := Saved[9], HSE_TypoNbspStripped := Saved[10], HSE_MaskFound := Saved[11]
	}
}

_HLK_Spec(Trigger, More := 0) {
	Spec := { Trigger: Trigger, Length: StrLen(Trigger), Star: true, CaseSensitive: true, Replacement: "out" }
	if IsObject(More)
		for Name, Value in More.OwnProps()
			Spec.%Name% := Value
	return Spec
}

; The registry holding these triggers, in this order.
_HLK_Register(Specs*) {
	global HSE_RegistryByLastChar, HSE_RegistryGeneration, _HSE_LongerIndex
	HSE_RegistryByLastChar := Map("a", Specs), HSE_RegistryGeneration := 90, _HSE_LongerIndex := ""
}

; The longer ones that contain a trigger, as « trigger@units before ».
_HLK_Longer(Trigger) {
	Text := ""
	for Found in _HSE_LongerContaining(_HLK_Spec(Trigger))
		Text .= Found.Spec.Trigger . "@" . Found.Before . " "
	return RTrim(Text)
}

_HLK_Contains() {
	global _HLK_AtLoad
	AssertSameText("|||", _HUI_Join(_HLK_AtLoad), "nothing fired yet")
	_HLK_With([], Body)
	Body() {
		global HSE_RegistryByLastChar, HSE_RegistryGeneration
		_HLK_Register(_HLK_Spec("Ab"), _HLK_Spec("xab"), _HLK_Spec("abc"), _HLK_Spec("aab"), _HLK_Spec("cd"), _HLK_Spec("zAba"), _HLK_Spec("aa"), _HLK_Spec("n"))
		AssertSameText("xab@1 abc@0 aab@1 zAba@1", _HLK_Longer("AB"), "in any case, where it is in them")
		AssertSameText("Ab@0 xab@1 abc@0 aab@0 aab@1 zAba@1 zAba@3 aa@0 aa@1", _HLK_Longer("a"), "each place it stands at")
		AssertSameText("", _HLK_Longer("aba?"))
		AssertSameText("", _HLK_Longer("zaba"), "itself is not longer")
		AssertSameText("", _HLK_Longer("n"), "the last one")
		AssertSameText("", _HLK_Longer("bx"), "two triggers never read as one")
		AssertSameText("", _HLK_Longer(""), "a completed word replaces no trigger")
		_HLK_Register(_HLK_Spec("xxa"), _HLK_Spec("ba"))
		AssertSameText("", _HLK_Longer("ab"), "even when the first of them is long enough")
		_HLK_Register(_HLK_Spec("Ab"), _HLK_Spec("xab"), _HLK_Spec("abc"), _HLK_Spec("aab"), _HLK_Spec("cd"), _HLK_Spec("zAba"), _HLK_Spec("aa"), _HLK_Spec("n"))
		Spec := _HLK_Spec("ab"), Found := _HSE_LongerContaining(Spec), Index := _HSE_LongerIndexCurrent()
		AssertTrue(_HSE_LongerContaining(Spec) == Found && _HSE_LongerIndexCurrent() == Index, "searched once")
		HSE_RegistryByLastChar := Map("b", [_HLK_Spec("fab")], "c", [_HLK_Spec("abc")])
		AssertTrue(_HSE_LongerIndexCurrent() == Index)
		HSE_RegistryGeneration := 91
		AssertSameText("fab@1 abc@0", _HLK_Longer("ab"), "and again after a change")
		_HLK_Register()
		AssertSameText("", _HLK_Longer("ab"))
	}
}
Test("longer hotstring: the ones that contain another (longer-hotstring)", _HLK_Contains)

; The first hotstring that fires finds the text to search in already made, and a
; change of the registry has it made again; no key waits for either.
_HLK_Prepared() {
	global HSE_RebuildInProgress, HSE_RegistryTransitionDepth
	Saved := [HSE_RebuildInProgress, HSE_RegistryTransitionDepth], Calls := []
	Arm(Fn, Ms) => Calls.Push(Fn.Name . " " . Ms)
	try _HLK_With([[TimerArmOneShotMs, Arm]], Body)
	finally HSE_RebuildInProgress := Saved[1], HSE_RegistryTransitionDepth := Saved[2]
	Body() {
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_RegistryGeneration, _HSE_LongerIndex
		HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 0
		_HLK_Register(_HLK_Spec("ab"), _HLK_Spec("abc"))
		HSE_LongerIndexRefresh()
		AssertSameText("", _HUI_Join(Calls), "the boot's own registrations ask for nothing")
		HSE_LongerIndexArm()
		AssertSameText("HSE_LongerIndexPrepare 1", _HUI_Join(Calls))
		PreviousCritical := Critical("On")
		try {
			AssertTrue(HSE_LongerIndexPrepare() == true)
			AssertTrue(A_IsCritical, "the hold of the caller is given back")
		} finally Critical(PreviousCritical)
		Index := _HSE_LongerIndex
		AssertTrue(_HSE_LongerIndexCurrent() == Index, "the key that fires builds nothing")
		AssertTrue(HSE_LongerIndexPrepare() == false && _HSE_LongerIndex == Index, "once is enough")
		Calls.Length := 0, HSE_RegistryGeneration := 91
		HSE_InvalidateRegistryProjection()
		AssertSameText("HSE_LongerIndexPrepare 1", _HUI_Join(Calls), "a change asks for it again")
		HSE_BeginRegistryTransition()
		Calls.Length := 0
		AssertTrue(HSE_LongerIndexPrepare() == false && _HSE_LongerIndex == Index, "not on half a registry")
		AssertSameText("HSE_LongerIndexPrepare " . TimingsGet("hotstrings", "deferred_registration_gap_ms"), _HUI_Join(Calls))
		Calls.Length := 0
		HSE_EndRegistryTransition()
		AssertSameText("HSE_LongerIndexPrepare 1", _HUI_Join(Calls))
		AssertTrue(HSE_LongerIndexPrepare() == true && _HSE_LongerIndex.Generation == HSE_RegistryGeneration)
		; A change during the build.
		HSE_RegistryGeneration += 1
		Kept := _HSE_LongerIndex, Old := { Generation: HSE_RegistryGeneration - 1 }
		_HUI_With([[_HSE_LongerIndexBuild, () => Old]], () => AssertTrue(HSE_LongerIndexPrepare() == false && _HSE_LongerIndex == Kept, "never one that is out of date"))
		AssertTrue(_HSE_LongerIndexBuild().Generation == HSE_RegistryGeneration)
	}
}
Test("longer hotstring: the text they are searched in is ready before a key needs it (longer-hotstring)", _HLK_Prepared)

_HLK_Possible() {
	Asked := [], Allows := true
	Allow(Raw, Spec, Typed) {
		global HSE_StartIsWordBoundary
		Asked.Push(Raw . "|" . Spec.Trigger . "|" . Typed . "|" . HSE_StartIsWordBoundary)
		return IsObject(Allows) ? Allows.Call() : Allows
	}
	_HLK_With([[_HSE_WordBoundaryAllows, Allow]], Body)
	Body() {
		global HSE_StartIsWordBoundary
		HSE_StartIsWordBoundary := false
		; The longer one, the letters, how many the short one « ab » and what follows it cover; whether it can complete.
		for Row in [["abc", 0, "x ab", 2, true], ["xab", 0, "x ab", 2, false], ["xabc", 0, "xab", 2, true], ["xabc", 0, "yab", 2, false], ["xabc", 0, "ab", 2, false], ["abc", 0, "abc", 3, false], ["abc", { Star: false }, "abc", 3, true],
				["abc", { Star: false }, "abcd", 4, false], ["abcde", 0, "abc", 3, true], ["abcde", 0, "abx", 3, false], ["ABc", 0, "ab", 2, false], ["ABc", { CaseSensitive: false }, "aB", 2, true], ["ABc", { CaseSensitive: false }, "ax", 2, false]] {
			_HLK_Register(_HLK_Spec(Row[1], Row[2]))
			Asked.Length := 0
			AssertTrue(_HSE_LongerPossible({ Spec: _HLK_Spec("ab"), Raw: Row[3], Covered: Row[4], Boundary: true }) == Row[5], "row " . A_Index)
			AssertEqual(Row[5] ? 1 : 0, Asked.Length)
		}
		_HLK_Register(_HLK_Spec("zab"), _HLK_Spec("xabc"), _HLK_Spec("abcd"))
		Record := { Spec: _HLK_Spec("ab"), Raw: "xab", Covered: 2, Boundary: true }
		Asked.Length := 0, Allows := false
		AssertTrue(_HSE_LongerPossible(Record) == false)
		AssertSameText("xab|xabc|3|1/xab|abcd|2|1", _HUI_Join(Asked, "/"), "from the start the letters had")
		AssertTrue(HSE_StartIsWordBoundary == false, "the text on screen keeps its own")
		Allows := _HOR_Throw
		_HTRR_Refuses("Error", "busy", _HSE_LongerPossible.Bind(Record), "a rule that fails")
		AssertTrue(HSE_StartIsWordBoundary == false)
	}
}
Test("longer hotstring: possible while the letters begin it (longer-hotstring)", _HLK_Possible)





; ===============================
; ===============================
; ======= 2/ The next key =======
; ===============================
; ===============================

; What fired on « ab », the screen then showing « x out ».
_HLK_Record() => { Spec: _HLK_Spec("ab"), Raw: "x ab", Boundary: true, Covered: 2, Stable: 2, Shown: "out", After: "x out" }

; Presses Char over that record, the matcher answering Found on the letters.
_HLK_Press(Char, Found, Possible := true, Buffer := "", Change := 0) {
	Told := { Seen: "", Asked: 0 }
	Find() {
		global HSE_Buffer, HSE_StartIsWordBoundary
		Told.Seen := HSE_Buffer . "|" . HSE_StartIsWordBoundary
		return Found.Call()
	}
	_HLK_With([[HSE_FindMatchAtEnd, Find], [_HSE_LongerPossible, (Record) => (Told.Asked += 1, Possible)]], Body)
	Body() {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting, HSE_LastEndChar, HSE_TypoNbspStripped
		HSE_LongerRecord := Told.Record := _HLK_Record(), HSE_LongerWin := "old", HSE_LongerWaiting := "old", HSE_StartIsWordBoundary := false
		if IsObject(Change)
			Change.Call(Told.Record)
		HSE_Buffer := Buffer == "" ? Told.Record.After . Char : Buffer
		Told.Buffer := HSE_Buffer
		try Told.Winner := _HSE_LongerPress(Char)
		catch as Err
			Told.Winner := "threw " . Err.Message
		AssertTrue(HSE_Buffer == Told.Buffer && HSE_StartIsWordBoundary == false, "the screen's text is given back")
		Told.Kept := IsObject(HSE_LongerRecord), Told.Win := HSE_LongerWin, Told.Waiting := HSE_LongerWaiting, Told.End := HSE_LastEndChar . "|" . HSE_TypoNbspStripped
	}
	return Told
}

; The matcher's answer: a Spec, a mask or neither, with its end character.
_HLK_Finds(Spec, EndChar := "", Nbsp := false, Mask := "") {
	Answer() {
		global HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound
		HSE_LastEndChar := EndChar, HSE_TypoNbspStripped := Nbsp, HSE_MaskFound := Mask
		return Spec
	}
	return Answer
}

_HLK_Presses() {
	global HSE_MAX_BUFFER_LEN
	None := _HLK_Finds("", "e", true)
	Told := _HLK_Press("c", None)
	AssertTrue(Told.Winner == "" && Told.Kept && Told.Asked == 1 && Told.Win == "old", "a longer one is still possible")
	AssertSameText("x abc|1", Told.Seen, "the letters as typed are matched")
	Record := Told.Record
	AssertSameText("x abc|3|outc|x outc|2|1", _HUI_Join([Record.Raw, Record.Covered, Record.Shown, Record.After, Record.Stable, Record.Boundary]))
	AssertSameText("|0", Told.End, "nothing fired")
	Told := _HLK_Press("c", None, false)
	AssertTrue(Told.Winner == "" && !Told.Kept && Told.Win == "" && Told.Waiting == "", "none is any more")
	for Buffer in ["x outd", "X outc", "y"] {
		Told := _HLK_Press("c", None, true, Buffer)
		AssertTrue(Told.Winner == "" && !Told.Kept && Told.Win == "" && Told.Seen == "" && Told.Asked == 0, "the text was edited")
	}
	Long := (Count) => (Record) => Record.Raw := _HUW_Long(Count)
	AssertTrue(_HLK_Press("c", None, true, , Long(HSE_MAX_BUFFER_LEN - 1)).Kept)
	Told := _HLK_Press("c", None, true, , Long(HSE_MAX_BUFFER_LEN))
	AssertTrue(!Told.Kept && Told.Seen == "" && Told.Winner == "", "more letters than the engine keeps")
	Told := _HLK_Press("c", _HOR_Throw)
	AssertTrue(InStr(Told.Winner, "threw"), "a matcher that fails")
}
Test("longer hotstring: a key goes on with the letters typed (longer-hotstring)", _HLK_Presses)

_HLK_Wins() {
	Longer := _HLK_Spec("abc"), Shorter := _HLK_Spec("bc"), Whole := _HLK_Spec("x abc")
	for Row in [[Longer, "", false, "c", 2, "|0"], [Whole, "", false, "c", 0, "|0"], [_HLK_Spec("ab"), ".", false, ".", 2, ".|0"], [_HLK_Spec("b"), ".", true, ".", 2, ".|1"]] {
		Told := _HLK_Press(Row[4], _HLK_Finds(Row[1], Row[2], Row[3]))
		AssertTrue(Told.Winner == Row[1] && Told.Win.Spec == Row[1] && Told.Win.Record == Told.Record && Told.Win.Start == Row[5] && !Told.Kept && Told.Waiting == "", "row " . A_Index)
		AssertSameText(Row[6], Told.End, "its own end character")
		AssertEqual(0, Told.Asked)
	}
	Told := _HLK_Press("c", _HLK_Finds(Shorter, "", true))
	AssertTrue(Told.Winner == "" && Told.Kept && Told.Win == "old", "it does not cover the one that fired")
	AssertSameText("|0", Told.End)
	; A word to protect that covers it gives its letters back.
	Mask := _HLK_Spec("ab", { CaseConform: true, TimeActivationSeconds: 3, KeepsUndo: true, Replacement: "never" })
	Told := _HLK_Press(".", _HLK_Finds("", "", false, { Spec: Mask, EndChar: ".", Nbsp: false }))
	Spec := Told.Winner
	AssertTrue(IsObject(Spec) && Spec != Mask && Told.Win.Spec == Spec && Told.Win.Start == 2)
	AssertSameText("ab|0|0|0|ab", _HUI_Join([Spec.Replacement, Spec.CaseConform, Spec.TimeActivationSeconds, Spec.KeepsUndo, Spec.Trigger]))
	AssertSameText("never|1|3|1", _HUI_Join([Mask.Replacement, Mask.CaseConform, Mask.TimeActivationSeconds, Mask.KeepsUndo]), "the registered one stays as it is")
	AssertSameText(".|0", Told.End)
	Told := _HLK_Press("c", _HLK_Finds(Longer, "", false, { Spec: Mask, EndChar: ".", Nbsp: true }))
	AssertTrue(Told.Winner == Longer && Longer.Replacement == "out", "a hotstring goes before a protected word")
	AssertSameText("|0", Told.End)
	Told := _HLK_Press("c", _HLK_Finds("", "", false, { Spec: _HLK_Spec("c"), EndChar: "", Nbsp: false }))
	AssertTrue(Told.Winner == "" && Told.Kept)
}
Test("longer hotstring: the one that covers what fired wins (longer-hotstring)", _HLK_Wins)





; =================================
; =================================
; ======= 3/ One that waits =======
; =================================
; =================================

_HLK_Waits() {
	Possible := true, Seen := 0
	_HLK_With([[_HSE_LongerPossible, (Record) => (Seen := Record, Possible)]], Body)
	Body() {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_LongerRecord, HSE_LongerWaiting
		HSE_Buffer := "x ab.", HSE_StartIsWordBoundary := false
		Spec := _HLK_Spec("ab")
		AssertTrue(HSE_LongerIsWaiting() == false && HSE_LongerWait(Spec, "Out", ".", true, ".") == true && HSE_LongerIsWaiting() == true)
		Waiting := HSE_LongerWaiting
		AssertTrue(Waiting == Seen && Waiting.Spec == Spec)
		AssertSameText("x ab.|0|Out|.|4", _HUI_Join([Waiting.Raw, Waiting.Boundary, Waiting.Text, Waiting.Back, Waiting.Covered]))
		HSE_LongerWaiting := "", Possible := false
		AssertTrue(HSE_LongerWait(Spec, "Out", "", false, "") == false && HSE_LongerWaiting == "", "no longer one is possible: it fires")
		Possible := true, HSE_LongerRecord := {}
		AssertTrue(HSE_LongerWait(Spec, "Out", "", false, "") == false && HSE_LongerWaiting == "", "it already went over a shorter one")
		HSE_LongerRecord := ""
		AssertTrue(HSE_LongerWait(_HLK_Spec("ab", { Waited: Spec }), "Out", "", false, "") == false && HSE_LongerWaiting == "", "it waited once")
		HSE_LongerWaiting := {}, HSE_LongerRecord := {}
		HSE_LongerForget()
		AssertTrue(HSE_LongerWaiting == "" && HSE_LongerRecord == "")
	}
}
Test("longer hotstring: what cannot be taken back waits (longer-hotstring)", _HLK_Waits)

; Settles « ab. » that waits, on Char, the key completing Match itself.
_HLK_Settle(Char, Match := "", Possible := false, Buffer := "", EndChar := "e", Nbsp := false, Mask := "") {
	Told := { Asked: 0 }
	_HLK_With([[_HSE_LongerPossible, (Record) => (Told.Asked := Record, Possible)]], Body)
	Body() {
		global HSE_Buffer, HSE_LongerWaiting, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound
		HSE_LongerWaiting := Told.Was := { Spec: _HLK_Spec("ab"), Raw: "x ab.", Boundary: true, Covered: 3, Text: "Out", Back: "." }
		HSE_Buffer := Buffer == "" ? "x ab." . Char : Buffer, HSE_LastEndChar := EndChar, HSE_TypoNbspStripped := Nbsp, HSE_MaskFound := Mask
		Told.Answer := _HSE_LongerSettle(Char, Match), Told.Waiting := HSE_LongerWaiting, Told.End := HSE_LastEndChar . "|" . HSE_TypoNbspStripped
		AssertSameText("x ab.|3|.", _HUI_Join([Told.Was.Raw, Told.Was.Covered, Told.Was.Back]), "what waited stays as it was")
	}
	return Told
}

_HLK_Settles() {
	Long := _HLK_Spec("ab.c"), Short := _HLK_Spec("b.c")
	for Row in [[Long, "", false, true], [Short, ".", false, true], [_HLK_Spec("cc"), ".", true, true], [Short, "", false, false], [_HLK_Spec("cc"), ".", false, false]] {
		Told := _HLK_Settle("c", Row[1], true, , Row[2], Row[3])
		AssertTrue((Told.Answer == Row[1]) == Row[4] && IsObject(Told.Waiting) == !Row[4] && IsObject(Told.Asked) == !Row[4], "row " . A_Index)
		AssertSameText(Row[4] ? Row[2] . "|" . Row[3] : "|0", Told.End)
	}
	Told := _HLK_Settle("c", "", true, , , , { Spec: Long, EndChar: "", Nbsp: false })
	AssertTrue(Told.Answer == "" && Told.Waiting == "", "a protected word covers it: nothing fires")
	Told := _HLK_Settle("c", "", true, , , , { Spec: Short, EndChar: "", Nbsp: false })
	AssertTrue(Told.Answer == "" && Told.Waiting == Told.Asked && Told.Waiting != Told.Was, "it goes on waiting")
	AssertSameText("x ab.c|4|.c|Out|1", _HUI_Join([Told.Waiting.Raw, Told.Waiting.Covered, Told.Waiting.Back, Told.Waiting.Text, Told.Waiting.Boundary]))
	for Buffer in ["x Ab.c", "x ab."] {
		Told := _HLK_Settle("c", Short, true, Buffer)
		AssertTrue(Told.Answer == Short && Told.Waiting == "" && Told.Asked == 0, "the text was edited: it is forgotten")
		AssertSameText("e|0", Told.End)
		Told := _HLK_Settle("c", _HLK_Spec("cc"), true, Buffer, "")
		AssertTrue(Told.Answer is Object && Told.Asked == 0, "even one that covers less fires on the text as it is now")
	}
}
Test("longer hotstring: the next key decides for the one that waits (longer-hotstring)", _HLK_Settles)

_HLK_Fires() {
	for Row in [["c", "ab.c|1|Out.c|.c|", "|0"], ["`n", "ab.|0|Out.|.|", "`n|0"], ["`t", "ab.|0|Out.|.|", "`t|0"], [" ", "ab. |1|Out. |. |", "|0"]] {
		Told := _HLK_Settle(Row[1], , , , , true)
		Spec := Told.Answer
		AssertTrue(Told.Waiting == "" && Spec.Waited == Told.Was.Spec && Spec.Length == StrLen(Spec.Trigger))
		AssertSameText(Row[2], _HUI_Join([Spec.Trigger, Spec.Star, Spec.Replacement, Spec.TypedBack, ""]), "key " . A_Index)
		AssertSameText(Row[3], Told.End, "Enter and Tab stay the end character")
	}
	Was := _HLK_Spec("ab", { Length: 2, CaseConform: true, TimeActivationSeconds: 3, KeepsUndo: true })
	for Row in [[0, "Out.!"], [{ OnlyText: true }, "Out.!"], [{ OnlyText: false }, "Out" . SendEscapeLiteral(".!")], [{ EntryAction: Map("erase_trigger", false) }, "Out"], [{ EntryAction: Map("erase_trigger", true) }, "Out.!"], [{ EntryAction: "" }, "Out.!"], [{ EntryAction: Map("erase_trigger", false), OnlyText: false }, "Out"]] {
		Waited := Was.Clone()
		if IsObject(Row[1])
			for Name, Value in Row[1].OwnProps()
				Waited.%Name% := Value
		Spec := _HSE_LongerWaitedSpec({ Spec: Waited, Raw: "x ab.!", Covered: 4, Text: "Out", Back: ".!" }, "")
		AssertSameText(Row[2] . "|ab.!|4|1|0|0|0|.!", _HUI_Join([Spec.Replacement, Spec.Trigger, Spec.Length, Spec.Star, Spec.CaseConform, Spec.TimeActivationSeconds, Spec.KeepsUndo, Spec.TypedBack]), "row " . A_Index)
		AssertSameText("ab|2|1|3|1", _HUI_Join([Waited.Trigger, Waited.Length, Waited.CaseConform, Waited.TimeActivationSeconds, Waited.KeepsUndo]), "the registered one stays as it is")
	}
	AssertTrue(SendEscapeLiteral(".!") != ".!")
}
Test("longer hotstring: the one that waited fires over all that was typed (longer-hotstring)", _HLK_Fires)
