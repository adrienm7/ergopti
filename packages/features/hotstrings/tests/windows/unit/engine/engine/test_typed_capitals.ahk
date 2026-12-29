; tests/unit/hotstrings/engine/engine/test_typed_capitals.ahk

; ==============================================================================
; MODULE: Typed Capitals and Sent Characters
; DESCRIPTION:
; What a replacement becomes for the capitals typed in its trigger, how long a
; trigger may take, and which character the driver remembers having sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Capitals =======
; ===========================
; ===========================

_HTC_Conform() {
	Read(Output, Typed, Trigger, OneChar) {
		Fires := "unset"
		Text := _HSE_ConformReplacement(Output, Typed, Trigger, OneChar, &Fires)
		return Text . "|" . Fires
	}
	for Row in [["ppt", "ppt★", false, "powerPoint|1"], ["Ppt", "ppt★", false, "PowerPoint|1"], ["PPT", "ppt★", false, "POWERPOINT|1"],
			["pPt", "ppt★", false, "|0"], ["PPt", "ppt★", false, "|0"], ["p", "p★", true, "powerPoint|1"], ["P", "p★", true, "PowerPoint|1"],
			["1A", "1a★", false, "POWERPOINT|1"], ["é", "é★", true, "powerPoint|1"], ["É", "é★", true, "PowerPoint|1"]]
		AssertTrue(Read("powerPoint", Row[1] . "★", Row[2], Row[3]) == Row[4], Row[1] . " types " . Read("powerPoint", Row[1] . "★", Row[2], Row[3]))
	AssertTrue(Read("x", "1★", "1★", true) == "x|1", "a digit has no capital")
}
Test("typed capitals: a replacement follows the capitals of its trigger (typed-capitals)", _HTC_Conform)

_HTC_Titles() {
	AssertTrue(StrTitle("") == "" && StrTitle("a") == "A" && StrTitle("aBC d") == "Abc d" && StrTitle("élan") == "Élan")
	AssertTrue(_HSE_ReplTitle("") == "" && _HSE_ReplTitle("powerPoint") == "PowerPoint" && _HSE_ReplTitle("a") == "A")
	Deseret := Chr(0x10428) . "aB"
	AssertTrue(SubStr(_HSE_ReplTitle(Deseret), 3) == "aB", "a first character of two units is read whole")
	AssertTrue(_HSE_ReplTitle("😀x") == "😀x")
}
Test("typed capitals: a title keeps the rest of the replacement as written (typed-capitals)", _HTC_Titles)

_HTC_UpperVariants() {
	Symbols := Map(",", ["1", "2"])
	Join(List) {
		Text := ""
		for Item in List
			Text .= (A_Index > 1 ? "|" : "") . Item
		return Text
	}
	AssertTrue(Join(GenerateUppercaseVariants("A,B,", Symbols)) == "A,B,|A,B1|A,B2|A1B,|A1B1|A1B2|A2B,|A2B1|A2B2",
		"each sign as it is or shifted, all as they are first")
	AssertEqual(81, GenerateUppercaseVariants(",,,,", Symbols).Length, "four signs take every form")
	AssertTrue(Join(GenerateUppercaseVariants("A,,,,,", Symbols)) == "A,,,,,",
		"beyond four signs only the trigger as it is, or its forms would freeze the start")
	AssertTrue(Join(GenerateUppercaseVariants("AB", Symbols)) == "AB")
	AssertTrue(Join(GenerateUppercaseVariants("A,", 0)) == "A,", "no table, no other form")
	AssertTrue(Join(GenerateTitleVariants(",AB", Symbols)) == "1ab|2ab")
	AssertTrue(Join(GenerateTitleVariants("aB,", Symbols)) == "Ab,")
	AssertTrue(Join(GenerateTitleVariants("1B", Symbols)) == "1b", "a digit has no capital")
}
Test("typed capitals: each punctuation mark has its shifted forms in turn (typed-capitals)", _HTC_UpperVariants)





; =================================
; =================================
; ======= 2/ Sent and timed =======
; =================================
; =================================

_HTC_SentCharacters() {
	global _LSC_CAP
	_LSCResetFrom([])
	for Offset in [-1, 0, 1]
		AssertTrue(GetLastSentCharacterAt(Offset) == "", "nothing was sent")
	_LSCResetFrom(["a", "b", "c"])
	try {
		for Row in [[-1, "c"], [-2, "b"], [-3, "a"], [-4, ""], [0, ""]]
			AssertTrue(GetLastSentCharacterAt(Row[1]) == Row[2], Row[1] . " reads " . GetLastSentCharacterAt(Row[1]))
		; Past the size of the memory the oldest are forgotten.
		loop _LSC_CAP + 2
			UpdateLastSentCharacter(Chr(0x100 + A_Index))
		AssertTrue(GetLastSentCharacterAt(-1) == Chr(0x100 + _LSC_CAP + 2))
		AssertTrue(GetLastSentCharacterAt(-_LSC_CAP) == Chr(0x103), "the oldest still known")
		AssertTrue(GetLastSentCharacterAt(-_LSC_CAP - 1) == "")
	} finally _LSCResetFrom([])
}
Test("sent characters: the last ones are remembered, the oldest forgotten (typed-capitals)", _HTC_SentCharacters)

_HTC_TimeLimit() {
	global LastSentCharacterKeyTime
	Saved := LastSentCharacterKeyTime
	LastSentCharacterKeyTime := Map("a", 1000)
	try {
		AssertTrue(IsTimeActivationExpired("a", 0.5, 1500) == false, "at the limit")
		AssertTrue(IsTimeActivationExpired("a", 0.5, 1501) == true, "one millisecond late")
		AssertTrue(IsTimeActivationExpired("b", 0.5, 1000) == true, "a character with no time is late")
		AssertTrue(IsTimeActivationExpired("b", 0, 1000) == false, "without a limit nothing is late")
		AssertTrue(IsTimeActivationExpired("a", -1, 9000) == false)
		AssertTrue(IsTimeActivationExpired("a", 1.0e300, 1000) == true, "a limit that cannot be measured is passed")
		LastSentCharacterKeyTime["a"] := A_TickCount - 60000
		AssertTrue(IsTimeActivationExpired("a", 1) == true, "the time is now unless it is given")
	} finally LastSentCharacterKeyTime := Saved
}
Test("sent characters: a trigger typed too slowly is expired (typed-capitals)", _HTC_TimeLimit)
