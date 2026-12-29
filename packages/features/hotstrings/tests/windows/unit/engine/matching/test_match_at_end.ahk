; tests/unit/hotstrings/engine/matching/test_match_at_end.ahk

; ==============================================================================
; MODULE: Which Hotstring The Last Key Completes
; DESCRIPTION:
; Hotstrings registered for real, a text, and the one that fires: at once or by
; its end character, exact or in any case, with or without the no-break space
; French keyboards put before a colon, held back by a final one, or blocked.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================
; ======================
; ======= 1/ Bed =======
; ======================
; ======================

; Runs Body on an empty engine with these hotstrings, each [flags, trigger,
; text, options].
_MAE_With(Rows, Body) {
	Run() {
		for Row in Rows
			_HCA_Register(Row*)
		Body.Call()
	}
	_HCA_Run(1, Run)
}

; What the text gives: trigger, end character, no-break space taken, or "" with
; what the winner that changes nothing says.
_MAE_At(Text, Claimed := unset) {
	global HSE_Buffer, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound, HSE_FinalNoOpFound
	HSE_Buffer := Text, HSE_LastEndChar := "old", HSE_TypoNbspStripped := true, HSE_MaskFound := "old", HSE_FinalNoOpFound := true
	Match := IsSet(Claimed) ? HSE_FindMatchAtEnd(Claimed) : HSE_FindMatchAtEnd()
	Mask := IsObject(HSE_MaskFound) ? "/mask " . HSE_MaskFound.Spec.Trigger . "/" . HSE_MaskFound.EndChar . "/" . HSE_MaskFound.Nbsp : HSE_MaskFound
	return (IsObject(Match) ? Match.Trigger : Match) . "|" . HSE_LastEndChar . "|" . HSE_TypoNbspStripped . Mask . (HSE_FinalNoOpFound ? "/final" : "")
}





; ========================================
; ========================================
; ======= 2/ At once and by an end =======
; ========================================
; ========================================

_MAE_Ends() {
	Nbsp := Chr(0xA0), Narrow := Chr(0x202F), Semicolon := Chr(0x3B)
	Body() {
		for Row in [["cd", "cd|"], ["xcd", "cd|"], ["CD", "|"], ["Ef", "eF|"], ["c", "|"], ["zcd", "zcd|"],
			["ab ", "ab| "], ["AB.", "ab|."], ["xab ", "| none"], ["Gh ", "Gh| "], ["gh ", "| none"], ["ab", "| none"], ["abx ", "| none"]]
			AssertExact(StrReplace(Row[2], " none") . "|0", _MAE_At(Row[1]), "« " . Row[1] . " »")
		for Mark in [":", Semicolon]
			for Space, Taken in Map("", 0, Nbsp, 1, Narrow, 1)
				AssertExact("ab|" . Mark . "|" . Taken, _MAE_At("ab" . Space . Mark), "a mark of French typography " . A_Index)
		AssertExact("||0", _MAE_At("ab" . Narrow . "."), "another mark has no space of its own")
		AssertExact("||0", _MAE_At("abc:"), "a letter is no space")
	}
	_MAE_With([["*?C", "cd", "1"], ["*?C", "zcd", "2"], ["*?", "eF", "3"], ["", "ab", "4"], ["C", "Gh", "5"]], Body)
	_MAE_With([], () => AssertExact("|old|0", _MAE_At(""), "no text"))
	_MAE_With([["*?", "ab:", "1"]], () => AssertExact("ab:||0", _MAE_At("x" . Narrow . "ab:"), "an immediate one that ends with the mark"))
}

_MAE_Closed() {
	global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_WORD_TERMINATORS
	Saved := [HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_WORD_TERMINATORS]
	Body() {
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_WORD_TERMINATORS
		HSE_RebuildInProgress := true
		AssertExact("|old|1", _MAE_At("cd"), "nothing fires while the list is rebuilt")
		HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 1
		AssertExact("|old|1", _MAE_At("cd"), "nor while a group changes")
		HSE_RegistryTransitionDepth := 0
		AssertExact("cd||0", _MAE_At("cd"))
		AssertExact("||0", _MAE_At("ab ", true), "a text already claimed is not given to another")
		AssertExact("cd||0", _MAE_At("cd", true))
		HSE_WORD_TERMINATORS := " Q"
		AssertExact("ab|Q|0", _MAE_At("abQ"), "the user's own end character")
		AssertExact("||0", _MAE_At("abq"), "in its own case")
	}
	try _MAE_With([["*?", "cd", "1"], ["", "ab", "2"]], Body)
	finally HSE_RebuildInProgress := Saved[1], HSE_RegistryTransitionDepth := Saved[2], HSE_WORD_TERMINATORS := Saved[3]
}
Test("match: at once, or by an end character and its no-break space (match-at-end)", _MAE_Ends)
Test("match: nothing fires while the list changes, nor twice on one text (match-at-end)", _MAE_Closed)

; The same trigger given twice: either may be the one allowed here.
_MAE_Twice() {
	for Flags in ["*", "*C", "", "C"]
		_MAE_With([[Flags . "?", "ab", "in"], [Flags, "ab", "alone"]], () => AssertExact("ab", StrSplit(_MAE_At("xab "), "|")[1] . StrSplit(_MAE_At("xab"), "|")[1]))
	Tie() {
		AssertExact("d ||0", _MAE_At("cd "), "at a full tie the immediate one fires, whoever came first")
	}
	_MAE_With([["", "cd", "1"], ["*?", "d ", "2"]], Tie)
}
Test("match: two hotstrings of one trigger both count (match-at-end)", _MAE_Twice)

_MAE_GroupsOff() {
	global HSE_EndByTriggerCI, HSE_EndByTriggerCS, HSE_StarByTriggerCI, HSE_StarByTriggerCS
	Body() {
		Group := _MAE_GroupAt("ab ")
		HSE_DisableGroup(Group)
		for Text in ["ab ", "Gh ", "cd", "Ef"]
			AssertExact("|" . "|0", _MAE_At(Text), "off: " . Text)
		AssertEqual("0 0 0 0", HSE_EndByTriggerCI.Count . " " . HSE_EndByTriggerCS.Count . " " . HSE_StarByTriggerCI.Count . " " . HSE_StarByTriggerCS.Count)
		HSE_EnableGroup(Group)
		AssertEqual("1 1 1 1", HSE_EndByTriggerCI.Count . " " . HSE_EndByTriggerCS.Count . " " . HSE_StarByTriggerCI.Count . " " . HSE_StarByTriggerCS.Count, "each in its own index")
		for Text in ["ab ", "Gh ", "cd", "Ef"]
			AssertTrue(_MAE_At(Text) != "||0", "on again: " . Text)
	}
	_MAE_With([["", "ab", "1"], ["C", "Gh", "2"], ["*?", "cd", "3"], ["*?C", "Ef", "4"]], Body)
}
_MAE_GroupAt(Text) {
	_MAE_At(Text)
	return HSE_FindMatchAtEnd().Group
}
Test("match: a group switched off fires nothing, by either way (match-at-end)", _MAE_GroupsOff)





; ============================
; ============================
; ======= 3/ Held back =======
; ============================
; ============================

; An immediate « b » against a final « ab » that waits for its end character.
_MAE_HeldBack() {
	Final(Priority, Extra := 0) {
		Options := Map("FinalResult", true, "Priority", Priority)
		if Extra
			for Name, Value in Extra
				Options[Name] := Value
		return Options
	}
	Fires(Expected, Text, Message, Waiting*) => _MAE_With([["*?", "b", "now", Map("Priority", 20)], Waiting*], () => AssertExact(Expected, StrSplit(_MAE_At(Text), "|")[1], Message))
	Fires("", "ab", "a higher final one holds it", ["", "ab", "later", Final(30)])
	Fires("", "AB", "in any case", ["", "ab", "later", Final(30)])
	Fires("", "aB", "or exact", ["C", "aB", "later", Final(30)])
	Fires("b", "ab", "but not another case", ["C", "aB", "later", Final(30)])
	Fires("b", "ab", "not at the same priority", ["", "ab", "later", Final(20)])
	Fires("b", "ab", "nor a lower one", ["", "ab", "later", Final(10)])
	Fires("b", "ab", "nor when not final", ["", "ab", "later", Map("Priority", 30)])
	Fires("b", "xab", "nor inside a word", ["", "ab", "later", Final(30)])
	Fires("", "xab", "unless it may", ["?", "ab", "later", Final(30)])
	Fires("", "b", "as long as it", ["", "b", "later", Final(30)])
	Fires("b", "abb", "only a text that ends there", ["", "ab", "later", Final(30)])
	Fires("", "wxyab", "a longer one", ["", "wxyab", "later", Final(30)])
	_MAE_With([["*?", "ab", "now", Map("Priority", 20)], ["?", "b", "later", Final(30)]], () => AssertExact("ab||0", _MAE_At("ab"), "a shorter one never does"))
}
Test("match: a final hotstring of higher priority holds back an immediate one (match-at-end)", _MAE_HeldBack)

; A hotstring that gives back what was typed wins without an edit.
_MAE_Masks() {
	global HSE_CONSUMED_DELIMITERS
	Saved := HSE_CONSUMED_DELIMITERS
	Body() {
		global HSE_CONSUMED_DELIMITERS
		HSE_CONSUMED_DELIMITERS := "Q"
		AssertExact("||0/mask same//0", _MAE_At("same"))
		AssertExact("||0/mask last//0/final", _MAE_At("last"))
		AssertExact("||0/mask ab/ /0", _MAE_At("ab "))
		AssertExact("ab|:|1", _MAE_At("ab" . Chr(0x202F) . ":"), "a no-break space taken away is an edit")
		HSE_CONSUMED_DELIMITERS := " "
		AssertExact("ab| |0", _MAE_At("ab "), "and so is a space swallowed")
	}
	try _MAE_With([["*?C", "same", "same"], ["*?C", "last", "last", Map("FinalResult", true)], ["C", "ab", "ab", Map("FinalResult", true)]], Body)
	finally HSE_CONSUMED_DELIMITERS := Saved
	Plain(Fields) => _HSE_IsLiteralNoOp(Fields, "x ab", "", false)
	Usual(Fields) {
		Spec := { Replacement: "ab", Trigger: "ab", Length: 2 }
		for Name, Value in Fields.OwnProps()
			Spec.%Name% := Value
		return Spec
	}
	AssertTrue(Plain(Usual({})) == true)
	for Fields in [{ Replacement: "aB" }, { Replacement: "" }, { Replacement: () => "ab" }, { RawCallback: true }, { OnlyText: false }]
		AssertTrue(Plain(Usual(Fields)) == false, "row " . A_Index)
	AssertTrue(Plain(Usual({ RawCallback: false, OnlyText: true })) == true)
	AssertTrue(Plain("") == false)
	AssertTrue(Plain({ Trigger: "ab", Length: 2 }) == false, "without a text")
	Typed(Text, Fields) => _HSE_IsLiteralNoOp(Usual(Fields), Text, "", false)
	AssertTrue(Typed("AB", { CaseConform: true }), "a text that follows the typed case")
	AssertTrue(Typed("Ab", { CaseConform: true }) && !Typed("aB", { CaseConform: true }) && !Typed("AB", { CaseConform: false }))
	AssertTrue(!Typed("AB", { CaseConform: true, ConformOneChar: true }), "a one-letter one only takes a capital")
	AssertTrue(Typed("AB", { CaseConform: true, ConformOneChar: false }))
}
Test("match: one that changes nothing wins and hides the others (match-at-end)", _MAE_Masks)

_MAE_Blocked() {
	Asked := []
	Spec := { Length: 2, InWord: true, ConflictMask: 6 }
	State := { resolve: (Hwnd) => (Asked.Push("window"), 1), hwnd: -1, mask: 0 }
	Allowed(Text, Released) => _HUI_With([[LanguageConflicts_MatchState, () => State], [SentenceLanguage_Releases, (Before, Mask) => (Asked.Push(Before . "/" . Mask), Released)]],
		() => _HSE_WordBoundaryAllows(Text, Spec))
	AssertTrue(Allowed("x ab", false), "no language in common")
	Spec.ConflictMask := 1
	AssertTrue(Allowed("x ab", false) == false)
	AssertTrue(Allowed("x ab", true) == true, "the sentence is in another language")
	AssertExact("window,x /1,x /1", _HUI_Join(Asked, ","), "the window is asked once")
	State.resolve := 0
	AssertTrue(Allowed("x ab", false) == true, "before the languages are known")
}
Test("match: a hotstring blocked by a language, unless the sentence is in another (match-at-end)", _MAE_Blocked)





; ==============================
; ==============================
; ======= 4/ Word starts =======
; ==============================
; ==============================

_MAE_Boundaries() {
	global HSE_Terminators, HSE_WORD_TERMINATORS, HOTSTRINGS_QUOTE_WORD_BOUNDARIES
	Saved := [HSE_Terminators, HSE_WORD_TERMINATORS, HOTSTRINGS_QUOTE_WORD_BOUNDARIES]
	Of(Chars*) {
		HSE_Terminators := { all: (*) => [Map("key", "space", "chars", [" "]), Map("key", "star", "chars", Chars), Map("key", "tab", "chars", ["`t"])] }
		return _HSE_WordBoundarySet()
	}
	try {
		HSE_WORD_TERMINATORS := " *" . Chr(127) . Chr(128) . "é", HOTSTRINGS_QUOTE_WORD_BOUNDARIES := "«★"
		AssertExact(" *" . Chr(127) . Chr(128) . "é«", Of("★"), "the magic key opens no word")
		AssertExact(" *" . Chr(127) . Chr(128) . "é«★", Of("*", Chr(127)), "a plain sign does")
		AssertExact(" *" . Chr(127) . "«★", Of(Chr(128), "é"))
		HSE_Terminators := { all: (*) => [Map("key", "space", "chars", [" "])] }
		AssertExact(" *" . Chr(127) . Chr(128) . "é«★", _HSE_WordBoundarySet(), "without a magic key")
	} finally HSE_Terminators := Saved[1], HSE_WORD_TERMINATORS := Saved[2], HOTSTRINGS_QUOTE_WORD_BOUNDARIES := Saved[3], _HSE_WordBoundarySet()
	Repeat := { Length: 2, InWord: true, IsRepeat: true }
	for Row in [["a★", false], ["ba★", true], [" a★", false], ["«a★", false], [Chr(0xDE00) . "a★", false], ["é" . "a★", true]]
		AssertTrue(_HSE_WordBoundaryAllows(Row[1], Repeat) == Row[2], "a letter is doubled from the second one on: " . A_Index)
}
Test("match: where a word starts (match-at-end)", _MAE_Boundaries)

; The catalogue keeps its star entry and only replaces its chars, so the set
; must follow every non-ASCII magic character, the first one past ASCII too, and
; drop only that character, never its other case.
_MAE_BoundariesFollowTheMagicKey() {
	global HSE_Terminators, HSE_WORD_TERMINATORS, HOTSTRINGS_QUOTE_WORD_BOUNDARIES
	Saved := [HSE_Terminators, HSE_WORD_TERMINATORS, HOTSTRINGS_QUOTE_WORD_BOUNDARIES]
	Star := Map("key", "star", "chars", ["*"])
	try {
		HSE_Terminators := { all: (*) => [Map("key", "space", "chars", [" "]), Star] }
		HSE_WORD_TERMINATORS := " *" . Chr(128) . "Éé", HOTSTRINGS_QUOTE_WORD_BOUNDARIES := "«"
		AssertExact(" *" . Chr(128) . "Éé«", _HSE_WordBoundarySet(), "an ASCII magic key removes nothing")
		Star["chars"] := [Chr(128)]
		AssertExact(" *Éé«", _HSE_WordBoundarySet(), "the first character past ASCII is a magic key")
		Star["chars"] := ["*"]
		AssertExact(" *" . Chr(128) . "Éé«", _HSE_WordBoundarySet(), "and is a boundary again once replaced")
		Star["chars"] := ["é"]
		AssertExact(" *" . Chr(128) . "É«", _HSE_WordBoundarySet(), "its other case stays a boundary")
	} finally HSE_Terminators := Saved[1], HSE_WORD_TERMINATORS := Saved[2], HOTSTRINGS_QUOTE_WORD_BOUNDARIES := Saved[3], _HSE_WordBoundarySet()
}
Test("match: the word starts follow the magic key in place (match-at-end)", _MAE_BoundariesFollowTheMagicKey)
