; tests/unit/hotstrings/engine/expander/test_longer_match_edits.ahk

; ==============================================================================
; MODULE: Edits of a Longer Hotstring
; DESCRIPTION:
; What a longer hotstring erases and types over the text a shorter one wrote, and
; what is remembered after each output so that the next keys still read the
; letters as typed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The edit =======
; ===========================
; ===========================

_HLE_Takes() {
	_HLK_With([], Body)
	Body() {
		global HSE_LongerWin, HSE_Buffer, HSE_StartIsWordBoundary
		Spec := _HLK_Spec("abc"), Win := { Spec: Spec, Record: { Raw: "the abc", Boundary: true } }
		AssertSameText("", HSE_LongerTake(Spec), "no longer one completed")
		HSE_LongerWin := Win
		AssertSameText("", HSE_LongerTake(Spec.Clone()), "another one fires")
		AssertSameText("", HSE_LongerWin)
		HSE_LongerWin := Win
		AssertTrue(HSE_LongerTake(Spec) == Win && HSE_LongerWin == "", "once")
		HSE_Buffer := "the out", HSE_StartIsWordBoundary := false
		Read() => HSE_Buffer . "|" . HSE_StartIsWordBoundary . "|" . (A_IsCritical > 0)
		AssertSameText("the out|0|0", _HUW_Ask(HSE_LongerOnLetters, "", Read), "an ordinary chain reads the screen")
		AssertSameText("the abc|1|1", _HUW_Ask(HSE_LongerOnLetters, Win, Read), "no other thread sees the letters for the screen")
		AssertSameText("the out|0", HSE_Buffer . "|" . HSE_StartIsWordBoundary)
		_HTRR_Refuses("Error", "busy", HSE_LongerOnLetters.Bind(Win, _HOR_Throw), "a chain that fails")
		AssertSameText("the out|0|0", HSE_Buffer . "|" . HSE_StartIsWordBoundary . "|" . A_IsCritical)
	}
}
Test("longer hotstring: its chain is resolved on the letters typed (longer-hotstring)", _HLE_Takes)

; The edit of « Trigger » over a record, every field.
_HLE_Edit(Record, Trigger, Start, EndChar := "", Nbsp := false, Cascade := "", Final := "") {
	Spec := _HLK_Spec(Trigger)
	if (Final != "")
		Spec.FinalResult := Final
	Plan := HSE_LongerPlan({ Spec: Spec, Record: Record, Start: Start }, "new", EndChar, Nbsp, Cascade)
	Letters := Plan.Letters
	return _HUI_Join([Plan.Replacement, Plan.ExtraUnits, Plan.ExtraCodepoints, Plan.FinalResult, Plan.Kept]) . " / " . _HUI_Join([Letters.Raw, Letters.Boundary, Letters.Delete, Letters.TriggerUnits])
}

_HLE_Plans() {
	New(Raw, Stable, Shown) => { Raw: Raw, Boundary: true, Stable: Stable, Shown: Shown }
	; « ab » wrote « out » after « x »; « abc » completes.
	AssertSameText("new|1|1|0| / x abc|1|3|3", _HLE_Edit(New("x abc", 2, "outc"), "abc", 2), "what the screen shows is erased, not what was typed")
	; « bc » begins after what the shorter one replaced: the letter before it comes back.
	AssertSameText("anew|2|2|0|a / x abc|1|3|3", _HLE_Edit(New("x abc", 2, "outc"), "bc", 3))
	; « x abc » begins before it: what still stood there goes too.
	AssertSameText("new|1|1|0| / x abc|1|5|5", _HLE_Edit(New("x abc", 2, "outc"), "x abc", 0))
	AssertSameText("new|1|1|0| / 😀abc|1|5|5", _HLE_Edit(New("😀abc", 2, "outc"), "😀abc", 0), "an emoji that comes back is one character")
	AssertSameText("new|-1|-1|0| / x a.|1|2|1", _HLE_Edit(New("x a.", 2, "."), "a", 2, "."), "with its end character")
	AssertSameText("new|-1|-1|0| / x a :|1|3|1", _HLE_Edit(New("x a :", 2, "o:"), "a", 2, ":", true), "and the space before it")
	AssertSameText("new|3|2|0| / x a😀|1|3|3", _HLE_Edit(New("x a😀", 2, "o😀😀t"), "a😀", 2), "in characters where the keys count them")
	AssertSameText("new|1|1|1| / x abc|1|3|3", _HLE_Edit(New("x abc", 2, "outc"), "abc", 2, , , , true))
	AssertSameText("new|1|1|0| / x abc|1|3|3", _HLE_Edit(New("x abc", 2, "outc"), "abc", 2, , , , false))
	Cascade := { Replacement: "chain", ExtraUnits: 1, FinalResult: "last" }
	AssertSameText("chain|2|2|last| / x abc|1|4|4", _HLE_Edit(New("x abc", 2, "outc"), "abc", 2, , , Cascade, true), "its own chain went one letter further")
	AssertSameText("achain|3|3|last|a / x abc|1|3|3", _HLE_Edit(New("x abc", 2, "outc"), "c", 4, , , Cascade, true))
}
Test("longer hotstring: it replaces what the shorter one wrote (longer-hotstring)", _HLE_Plans)





; ===============================
; ===============================
; ======= 2/ What is kept =======
; ===============================
; ===============================

; Notes an output over the state before it; the record then, "" for none.
_HLE_Note(Before, Effect, BufferBefore := "x out", Letters := "", Possible := true, Covered := 2) {
	Spec := _HLK_Spec("ab"), Asked := 0, Shown := ""
	_HLK_With([[_HSE_LongerPossible, (Record) => (Asked := Record, Possible)]], Body)
	Body() {
		global HSE_LongerRecord, HSE_LongerWaiting, HSE_LongerWin, HSE_Buffer
		HSE_LongerRecord := Before, HSE_LongerWaiting := {}, HSE_LongerWin := {}, HSE_Buffer := "after"
		if IsObject(Letters)
			HSE_LongerNote(Spec, Covered, BufferBefore, true, Effect, Letters)
		else
			HSE_LongerNote(Spec, Covered, BufferBefore, true, Effect)
		AssertTrue(HSE_LongerWaiting == "" && HSE_LongerWin == "", "nothing waits any more")
		Record := HSE_LongerRecord
		if !IsObject(Record) {
			AssertSameText("", Record)
			return
		}
		AssertTrue(Record.Spec == (Record == Before ? Before.Spec : Spec) && (Record == Before || Record == Asked))
		Shown := (Record == Before ? "same " : "new ") . _HUI_Join([Record.Raw, Record.Boundary, Record.Covered, Record.Stable, Record.Shown, Record.After])
	}
	return Shown
}

_HLE_Notes() {
	Effect(Delete, Inserted, ClearAll := false) => { DeleteFromEnd: Delete, InsertedText: Inserted, ClearAll: ClearAll }
	AssertSameText("new x ab|1|2|2|out|after", _HLE_Note("", Effect(2, "out"), "x ab"))
	AssertSameText("new ab|1|2|0|out|after", _HLE_Note("", Effect(2, "out"), "ab"), "from the very start of the text")
	AssertSameText("", _HLE_Note("", Effect(3, "out"), "ab"), "it erased more than is known")
	AssertSameText("", _HLE_Note("", Effect(2, "out"), "x ab", , false), "no longer one contains it")
	AssertSameText("", _HLE_Note(_HLK_Record(), Effect(2, "out", true)), "the whole text went")
	AssertSameText("new x ab|1|2|2|out|after", _HLE_Note(_HLK_Record(), Effect(2, "out"), "x ab"), "the older one was over")
	; Something fired on what the shorter one wrote: the letters stay, the screen changes.
	AssertSameText("same x ab|1|2|2|oNEW|after", _HLE_Note(_HLK_Record(), Effect(2, "NEW")))
	AssertSameText("same x ab|1|2|2|NEW|after", _HLE_Note(_HLK_Record(), Effect(3, "NEW")))
	AssertSameText("same x ab|1|2|1|NEW|after", _HLE_Note(_HLK_Record(), Effect(4, "NEW")), "one letter before it went too")
	AssertSameText("same x ab|1|2|2|outNEW|after", _HLE_Note(_HLK_Record(), Effect(0, "NEW"), , , false))
	; A longer one went over it: the letters are those it was matched on.
	Letters := { Raw: "y abc", Boundary: false, Delete: 3 }
	AssertSameText("new y abc|0|3|2|long|after", _HLE_Note(_HLK_Record(), Effect(9, "long"), , Letters, , 3))
	AssertSameText("", _HLE_Note(_HLK_Record(), Effect(9, "long"), , Letters, false, 3))
}
Test("longer hotstring: the letters are kept behind the text they became (longer-hotstring)", _HLE_Notes)
