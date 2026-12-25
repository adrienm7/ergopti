; tests/unit/hotstrings/engine/expander/test_typed_word_rules.ahk

; ==============================================================================
; MODULE: Rules of the Last Word Typed
; DESCRIPTION:
; How long the last word typed is kept, what each edit after it does to it, and
; which part of the matcher's buffer may be read at all: nothing from a password
; field, from an unread field, or from personal information.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the module holds when the driver loads it, before any test.
global _HWT_AtLoad := [TypedWordTick, TypedWordField, TypedWordConfirmed, TypedWordWithheld, _TypedWordMemory]





; ================================
; ================================
; ======= 1/ The word kept =======
; ================================
; ================================

_HWT_Shown(Memory) => Memory.Kept . "|" . Memory.Caret . "|" . Memory.TypedMs

; A memory that keeps « fox » as if the caret were at Caret, 100 ms after it was typed.
_HWT_Fox(Caret, Text := "the fox") {
	Clock := _TWT_Clock(), Memory := Clock.Memory()
	Memory.Leave(Text, false, Caret, 900)
	return Memory
}

_HWT_Time() {
	Clock := _TWT_Clock(), Clock.Ms := 0
	Memory := Clock.Memory(), Keep := TimingsGet("hotstrings", "editor_typed_word_keep_ms")
	AssertTrue(_HWT_Shown(Memory) == "||0" && Memory.ForgottenMs == -1 && Memory.Armed == false)
	AssertTrue(Memory.KeepMs == Keep && Memory.MaxChars == TimingsGet("hotstrings", "editor_caret_context_chars"))
	AssertSameText("fox", Memory.Find("fox", false, 0), "typed in the first millisecond")
	Clock.Ms := Keep - 1
	AssertSameText("fox", Memory.Find("fox", false, 0))
	Memory.Leave("fox", false, "elsewhere", 0)
	AssertTrue(Clock.Timers.Length == 1 && Clock.Timers[1].At == Keep && Memory.Armed == true, "erased in the millisecond it is too old")
	Clock.Ms := Keep
	AssertSameText("", Memory.Find("fox", false, 0), "too old")
	AssertSameText("", Memory.Find("", false, 0), "even before its timer")
	Memory.Leave("dog", false, "elsewhere", Keep - 100)
	AssertEqual(1, Clock.Timers.Length, "one timer at most")
	Clock.Wait(0)
	AssertTrue(Clock.Timers.Length == 1 && Clock.Timers[1].At == 2 * Keep - 100 && Memory.Kept == "dog", "the newer word has its own delay")
	Clock.Wait(Keep - 100)
	AssertTrue(_HWT_Shown(Memory) == "||0" && Memory.Armed == false && Clock.Timers.Length == 0)
	Clock.Ms := 1000
	Memory.Leave("fox", false, "elsewhere", 1000)
	AssertEqual(1, Clock.Timers.Length)
	Memory.Drop(), Memory.TypedMs := 1000, Clock.Timers := []
	Memory.Expire()
	AssertTrue(Clock.Timers.Length == 0 && Memory.Armed == false, "nothing to wait for")
}
Test("typed word: kept for its delay to the millisecond (typed-word)", _HWT_Time)

_HWT_Forgets() {
	Clock := _TWT_Clock(), Memory := Clock.Memory()
	Memory.Leave("fox", false, "here", 1000)
	Memory.Forget()
	AssertTrue(_HWT_Shown(Memory) == "||0" && Memory.ForgottenMs == 1000)
	AssertSameText("", Memory.Find("dog", false, 1000), "typed before, or as it was forgotten")
	AssertSameText("dog", Memory.Find("dog", false, 1001))
	Long := _HUW_Long(Memory.MaxChars)
	AssertSameText(Long, Memory.Find(Long, false, 1001))
	AssertSameText("", Memory.Find(Long . "1", false, 1001), "too long to be proposed")
}
Test("typed word: nothing typed before a lock is proposed (typed-word)", _HWT_Forgets)

_HWT_Leaves() {
	for Wrong in ["xhere", "heres", "", "Here"]
		_HTRR_Refuses("ValueError", "unknown caret", _HWT_Fox.Bind(Wrong), "caret " . Wrong)
	; What was kept and where; the text left, whether it is cut, where, when; what is kept then.
	for Row in [["here", "", false, "here", 1000, "fox|here|900"], ["here", "", false, "unsure", 1000, "fox|unsure|900"], ["here", "", true, "here", 1000, "fox|unsure|900"],
			["here", "", false, "elsewhere", 1000, "fox|elsewhere|900"], ["here", "es ", false, "here", 1000, "foxes |here|1000"], ["here", "es", false, "unsure", 1000, "foxes|unsure|1000"],
			["here", "dog", true, "here", 1000, "fox|unsure|900"], ["here", "a dog, ", true, "here", 1000, "dog, |here|1000"], ["here", "es", false, "here", -1, "fox|unsure|900"],
			["elsewhere", "", true, "unsure", 1000, "fox|elsewhere|900"], ["elsewhere", "es", false, "here", 1000, "es|here|1000"], ["unsure", "", false, "here", 1000, "fox|unsure|900"],
			["unsure", "", false, "elsewhere", 1000, "fox|elsewhere|900"], ["unsure", "es", false, "here", 1000, "es|here|1000"]] {
		Memory := _HWT_Fox(Row[1])
		Memory.Leave(Row[2], Row[3], Row[4], Row[5])
		AssertSameText(Row[6], _HWT_Shown(Memory), "row " . A_Index)
	}
	Empty := _TWT_Clock().Memory()
	Empty.Leave("", false, "elsewhere", 1000)
	AssertSameText("||0", _HWT_Shown(Empty), "there is no word to place")
}
Test("typed word: what empties the buffer says where the caret is (typed-word)", _HWT_Leaves)

_HWT_Edits() {
	for Row in [["here", "fox", "fo|here|900"], ["here", "fox. ", "fox.|here|900"], ["here", "a😀", "a|here|900"], ["here", "x", "||0"], ["elsewhere", "fox", "fox|elsewhere|900"], ["unsure", "fox", "||0"]] {
		Memory := _HWT_Fox(Row[1], Row[2])
		Memory.Backspace()
		AssertSameText(Row[3], _HWT_Shown(Memory), "Backspace " . A_Index)
	}
	for Row in [["here", "||0"], ["elsewhere", "fox|elsewhere|900"], ["unsure", "fox|unsure|900"]] {
		Memory := _HWT_Fox(Row[1])
		Memory.Restored()
		AssertSameText(Row[2], _HWT_Shown(Memory), "undo " . Row[1])
	}
	; Ctrl+Backspace: where the kept word is, the buffer, whether it is cut; what is kept then.
	for Row in [["here", "", false, "||0"], ["elsewhere", "", false, "fox|elsewhere|900"], ["unsure", "", false, "||0"], ["here", " one two", false, "one |here|1000"], ["elsewhere", "one two", false, "one |here|1000"],
			["elsewhere", "two", false, "fox|elsewhere|900"], ["here", " two", false, "fox |here|1000"], ["here", "", true, "||0"], ["here", "a two", true, "||0"], ["unsure", "one two", true, "fox|unsure|900"],
			["unsure", ". ", false, "fox|unsure|900"]] {
		Memory := _HWT_Fox(Row[1])
		Memory.DeleteWord(Row[2], Row[3], 1000)
		AssertSameText(Row[4], _HWT_Shown(Memory), "Ctrl+Backspace " . A_Index)
	}
}
Test("typed word: each deletion reads as it does on screen (typed-word)", _HWT_Edits)

_HWT_Finds() {
	for Row in [["here", "es", false, 1000, "foxes"], ["here", "es", true, 1000, "fox"], ["here", "", false, 1000, "fox"], ["elsewhere", "es", false, 1000, "es"], ["elsewhere", ". ", false, 1000, "fox"], ["unsure", "es", false, -1, "fox"]]
		AssertSameText(Row[5], _HWT_Fox(Row[1]).Find(Row[2], Row[3], Row[4]), "row " . A_Index)
	Memory := _HWT_Fox("elsewhere")
	Memory.KeepMs := 100
	AssertSameText("", Memory.Find("", false, 1000), "it is too old, whatever its timer does")
	Memory := _HWT_Fox("here"), Memory.KeepMs := 100
	AssertSameText("", Memory.Find("", false, 1000), "a later key does not make it younger")
	AssertSameText("", _TWT_Clock().Memory().Find("", false, 1000))
}
Test("typed word: the newest one, else the one kept (typed-word)", _HWT_Finds)





; =======================================
; =======================================
; ======= 2/ The matcher's buffer =======
; =======================================
; =======================================

_HWT_Start() {
	global _HWT_AtLoad
	AssertSameText("0|off||0|0", _HUI_Join(_HWT_AtLoad), "nothing is kept until the driver has started")
	_TWT_WithBuffer(Body)
	Body(Clock) {
		global _TypedWordMemory, TypedWordField
		Timers := [], Listener := 0, Watched := 0
		_TypedWordMemory := 0, TypedWordField := "off"
		Begin := () => TypedWord_Start((Forget) => Watched := Forget)
		_HUI_With([[SetTimer, (Fn, Ms) => Timers.Push(Ms)], [SFD_SetVerdictListener, (Fn) => Listener := Fn]], Starts)
		Starts() {
			Begin()
			AssertTrue(Listener == TypedWord_FieldVerdict && Watched == TypedWord_Forget && TypedWordField == "unknown")
			Typed := A_TickCount
			_TypedWordMemory.Leave("fox", false, "elsewhere", Typed)
			AssertTrue(Timers.Length == 1 && Timers[1] < 0 && Timers[1] >= -_TypedWordMemory.KeepMs && _TypedWordMemory.Kept == "fox", "its own clock and one timer")
			_HTRR_Refuses("Error", "already kept", Begin, "one start")
			Watched.Call()
			AssertTrue(_TypedWordMemory.Kept == "" && _TypedWordMemory.ForgottenMs >= Typed, "a lock forgets it")
		}
	}
}
Test("typed word: kept from the start to a lock (typed-word)", _HWT_Start)

; Runs Body over a memory that only notes what it is told.
_HWT_Noted(Body) {
	_TWT_WithBuffer(Run)
	Run(Clock) {
		global _TypedWordMemory
		Calls := [], Noting := {}
		for Name in ["Leave", "DeleteWord", "Backspace", "Restored", "Forget", "Find"]
			Noting.DefineProp(Name, { Call: ((Word, This, Args*) => (Calls.Push(Word . " " . _HUI_Join(Args)), "fox")).Bind(Name) })
		_TypedWordMemory := Noting
		Body.Call(Calls)
	}
}

_HWT_Tells() {
	_HWT_Noted(Body)
	Body(Calls) {
		global TypedWordField, TypedWordTick, TypedWordConfirmed, TypedWordWithheld, HSE_Buffer
		TypedWordTick := 70
		for Row in [["gone", "Leave |1|unsure|0"], ["word_deleted", "DeleteWord a b|0|70"], ["new_line", "Leave a b`n|0|here|70"], ["elsewhere", "Leave a b|0|elsewhere|70"]] {
			TypedWordField := "public", HSE_Buffer := "a b", TypedWordConfirmed := "a", Calls.Length := 0
			TypedWord_Leave(Row[1])
			AssertSameText(Row[2], _HUI_Join(Calls, " / "))
			AssertTrue(TypedWordConfirmed == "" && TypedWordField == "public" && HSE_Buffer == "a b", "the buffer is emptied by its owner")
		}
		TypedWordWithheld := true, TypedWordField := "asked", Calls.Length := 0
		TypedWord_Leave("here")
		AssertSameText("Leave |1|here|70", _HUI_Join(Calls))
		AssertTrue(TypedWordWithheld == false && TypedWordField == "unknown", "the next run asks again")
		TypedWordField := "public", Calls.Length := 0
		TypedWord_Backspace(), TypedWord_Restored(), TypedWord_Forget()
		AssertSameText("fox", TypedWord_Find())
		AssertSameText("Backspace  / Restored  / Forget  / Find a b|0|70", _HUI_Join(Calls, " / "))
		TypedWordField := "off", TypedWordConfirmed := "a", TypedWordWithheld := true, Calls.Length := 0
		TypedWord_Leave("here"), TypedWord_Backspace(), TypedWord_Restored()
		AssertSameText("", TypedWord_Find())
		AssertTrue(Calls.Length == 0 && TypedWordConfirmed == "a" && TypedWordWithheld == true, "nothing is kept")
	}
}
Test("typed word: each event of the buffer is told as it is (typed-word)", _HWT_Tells)

_HWT_Public() {
	_TWT_WithBuffer(Body)
	Body(Clock) {
		global HSE_Buffer, HSE_PrivateAncestry, HSE_MAX_BUFFER_LEN, TypedWordField, TypedWordConfirmed, TypedWordWithheld, _PrefixFocusedControlToken
		Read() => (Text := _TypedWord_PublicText(&Cut), Text . "|" . Cut)
		; The buffer, the field, its confirmed part, the personal part; what may be read, and whether it is cut.
		for Row in [["a b", "public", "", "", "a b|0"], ["", "public", "", "", "|0"], ["a b", "asked", "a", "", "a|0"], ["a b", "unknown", "", "", "|1"], ["a b", "secure", "A", "", "|1"], ["", "unknown", "", "", "|0"],
				["", "unknown", "a", "", "|0"], ["me@x", "public", "", "me@x", "|1"], ["me@x", "public", "", "me@x.org", "|1"], ["me@x, hi", "public", "", "me@x", ", hi|1"], ["hello", "public", "", "me@x", "|1"], ["", "public", "", "me@x", "|0"]] {
			HSE_Buffer := Row[1], TypedWordField := Row[2], TypedWordConfirmed := Row[3], HSE_PrivateAncestry := Row[4]
			AssertSameText(Row[5], Read(), "row " . A_Index)
		}
		HSE_PrivateAncestry := "", TypedWordField := "public", HSE_Buffer := _HUW_Long(HSE_MAX_BUFFER_LEN - 1)
		AssertSameText(HSE_Buffer . "|0", Read())
		HSE_Buffer .= "1"
		AssertSameText(HSE_Buffer . "|1", Read(), "a full buffer has lost its start")
		HSE_Buffer := "a b", TypedWordWithheld := true
		AssertSameText("|1", Read(), "a text that must not be proposed")
		TypedWordWithheld := false
		Asked := []
		Withholds(Answer) => (Token) => (Asked.Push(Token), Answer)
		_HUI_With([[SFD_WithholdsExpansion, Withholds(true)]], () => AssertSameText("a b|0", Read()))
		AssertEqual(0, Asked.Length, "no field is known")
		_PrefixFocusedControlToken := 12
		_HUI_With([[SFD_WithholdsExpansion, Withholds(true)]], () => AssertSameText("|1", Read(), "it became a password field"))
		_HUI_With([[SFD_WithholdsExpansion, Withholds(false)]], () => AssertSameText("a b|0", Read()))
		AssertSameText("12|12", _HUI_Join(Asked))
		HSE_Buffer := ""
		_HUI_With([[SFD_WithholdsExpansion, Withholds(true)]], () => AssertSameText("|0", Read()))
		AssertEqual(2, Asked.Length, "nothing to withhold")
	}
}
Test("typed word: read only where it may be (typed-word)", _HWT_Public)

_HWT_Fields() {
	_TWT_WithBuffer(Body)
	Body(Clock) {
		global HSE_Buffer, TypedWordField, TypedWordConfirmed, TypedWordWithheld
		; The field, the news, the confirmed text; then the field, the confirmed text, whether the buffer is withheld.
		for Row in [["asked", "public", "a", "public|a|0"], ["public", "changed", "a", "unknown|a b|0"], ["public", "secure", "a", "secure|a|1"], ["public", "secure", "a b", "secure|a b|0"],
				["unknown", "changed", "a", "unknown|a|1"], ["unknown", "changed", "a b", "unknown|a b|0"], ["asked", "secure", "A B", "secure|A B|1"]] {
			HSE_Buffer := "a b", TypedWordField := Row[1], TypedWordConfirmed := Row[3], TypedWordWithheld := false
			TypedWord_FieldVerdict(Row[2])
			AssertSameText(Row[4], TypedWordField . "|" . TypedWordConfirmed . "|" . TypedWordWithheld, "row " . A_Index)
		}
		Timers := [], Read := 0
		TypedWordField := "unknown"
		_HUI_With([[SetTimer, (Args*) => Timers.Push(Args)]], TypedWord_AskField)
		AssertTrue(TypedWordField == "asked" && Timers.Length == 1 && Timers[1][2] == -1, "asked off the key")
		_HUI_With([[SFD_IsSecureField, () => Read += 1]], Reads)
		Reads() {
			Timers[1][1].Call()
			AssertEqual(1, Read)
			Suspend(true)
			try Timers[1][1].Call()
			finally Suspend(false)
			AssertEqual(1, Read, "paused, no field is read")
		}
	}
}
Test("typed word: another field does not vouch for this one's text (typed-word)", _HWT_Fields)
