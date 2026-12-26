; tests/unit/hotstrings/engine/catalogue/test_typed_word.ahk

; ==============================================================================
; MODULE: Last Word Typed Tests (Windows)
; DESCRIPTION:
; Replays the corpus the macOS and Linux suites replay
; (_shared/tests/corpus/hotstrings/typed_word_vectors.json) against the memory and
; against the matcher's own buffer, and holds what Windows adds: that buffer also
; contains what is typed in a password field, so a word counts only once its field
; was read as no password.
; ==============================================================================

#Requires AutoHotkey v2.0

; A clock whose timers run as it advances.
class _TWT_Clock {
	Ms := 1000
	Timers := []
	Now() => this.Ms
	After(Ms, Fn) => this.Timers.Push({ At: this.Ms + Ms, Fn: Fn })
	Wait(Ms) {
		this.Ms += Ms
		Due := this.Timers, this.Timers := []
		for Timer in Due {
			if (Timer.At <= this.Ms)
				Timer.Fn.Call()
			else
				this.Timers.Push(Timer)
		}
	}
	Memory() => TypedWordMemory(ObjBindMethod(this, "Now"), ObjBindMethod(this, "After"))
}

; Runs Body over the real buffer with a memory of its own, then puts all back.
; @param {Func} Body (Clock) => anything.
_TWT_WithBuffer(Body) {
	global HSE_Buffer, HSE_PrivateAncestry, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_Suppressed
	global TypedWordTick, TypedWordField, TypedWordConfirmed, TypedWordWithheld, _TypedWordMemory
	global _PrefixFocusedControlToken
	Saved := [HSE_Buffer, HSE_PrivateAncestry, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_Suppressed,
		TypedWordTick, TypedWordField, TypedWordConfirmed, TypedWordWithheld, _TypedWordMemory, _PrefixFocusedControlToken]
	Clock := _TWT_Clock()
	try {
		HSE_Buffer := "", HSE_PrivateAncestry := "", HSE_StartIsLineStart := false, HSE_Suppressed := 0
		TypedWordField := "public", TypedWordConfirmed := "", TypedWordWithheld := false
		_PrefixFocusedControlToken := 0
		_TypedWordMemory := Clock.Memory()
		Body(Clock)
	} finally {
		HSE_Buffer := Saved[1], HSE_PrivateAncestry := Saved[2], HSE_StartIsWordBoundary := Saved[3]
		HSE_StartIsLineStart := Saved[4], HSE_Suppressed := Saved[5], TypedWordTick := Saved[6]
		TypedWordField := Saved[7], TypedWordConfirmed := Saved[8], TypedWordWithheld := Saved[9]
		_TypedWordMemory := Saved[10], _PrefixFocusedControlToken := Saved[11]
	}
}

_TWT_Type(Clock, Text) {
	global TypedWordTick
	loop parse Text
		HSE_FeedChar(A_LoopField, true)
	TypedWordTick := Clock.Ms
}

; Applies one step of a vector to the real buffer.
_TWT_Step(Clock, Kind, Value) {
	global HSE_Buffer, HSE_PrivateAncestry, _TypedWordMemory
	switch Kind {
		case "type": _TWT_Type(Clock, Value)
		case "backspace":
			loop Value
				HSE_FeedBackspace(true, true)
		case "expand":
			loop Value["erase"]
				HSE_Buffer := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - _TextTailCodeUnits(HSE_Buffer, 1))
			_TWT_Type(Clock, Value["text"])
			if Value.Get("private", false)
				HSE_PrivateAncestry := HSE_Buffer
		case "restore":
			TypedWord_Restored()
			HSE_Buffer := ""
			_TWT_Type(Clock, Value)
		case "leave": HSE_FeedReset(true, true, , Value)
		case "gone": HSE_FeedReset(false, true, , "gone")
		case "delete_word": HSE_FeedReset(true, true, , "word_deleted")
		case "forget": _TypedWordMemory.Forget()
		case "wait_ms": Clock.Wait(Value)
		default: throw ValueError("unknown step " . Kind)
	}
}

_TWT_Replay(Vector, Clock) {
	for Step in Vector["steps"]
		for Kind, Value in Step
			_TWT_Step(Clock, Kind, Value)
	AssertEqual(Vector["word"] is String ? Vector["word"] : "", TypedWord_Find(), Vector["id"])
}

_TWT_Vectors() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\typed_word_vectors.json", "UTF-8"))["vectors"]
	AssertTrue(Vectors.Length > 50, "the corpus is read")
	Replayed := 0
	for Vector in Vectors {
		; A buffer that lost its start holds more than any word: see the memory below.
		if Vector.Get("cut", false) {
			Found := CaretWord_Last(Vector["steps"][1]["type"], true)
			AssertEqual(Vector["word"] is String ? Vector["word"] : "", Found ? Found.Word : "", Vector["id"])
			continue
		}
		Replayed += 1
		_TWT_WithBuffer(_TWT_Replay.Bind(Vector))
	}
	AssertTrue(Replayed > 50, "the vectors are replayed")
}
Test("last word typed: the shared vectors over the matcher's buffer (typed-word)", _TWT_Vectors)

_TWT_Memory() {
	Clock := _TWT_Clock()
	Memory := Clock.Memory()
	Memory.Leave("a long private sentence, then quick ", false, "elsewhere", Clock.Ms)
	AssertEqual("quick ", Memory.Kept, "the last word only")
	Clock.Wait(200000)
	Memory.Leave("fox", false, "elsewhere", Clock.Ms)
	Clock.Wait(100000)
	AssertEqual("fox", Memory.Kept, "the newer word has its own delay")
	Clock.Wait(200000)
	AssertEqual("", Memory.Kept, "erased unasked once its time is over")
	AssertThrows(() => Memory.Leave("x", false, "somewhere", 1))
}
Test("last word typed: only it is kept, for a bounded time (typed-word)", _TWT_Memory)

_TWT_Password() {
	_TWT_WithBuffer(Body)
	Body(Clock) {
		global HSE_Buffer, TypedWordField
		_TWT_Type(Clock, "quick")
		; A page moves the focus to its password field without a key or a click.
		TypedWord_FieldVerdict("changed")
		_TWT_Type(Clock, "hunter2")
		AssertEqual("quick", TypedWord_Find(), "an unread field gives no word")
		TypedWord_FieldVerdict("secure")
		AssertFalse(InStr(TypedWord_Find(), "hunter"), "a password field gives none")
		TypedWord_FieldVerdict("changed")
		TypedWord_FieldVerdict("public")
		_TWT_Type(Clock, "x")
		AssertEqual("quickhunter2x", HSE_Buffer, "the matcher still holds it")
		AssertEqual("", TypedWord_Find(), "a later public field does not vouch for it")
		HSE_FeedReset(true, true, , "elsewhere")
		AssertEqual("", TypedWord_Find(), "nor is it set aside")
		_TWT_Type(Clock, "fox")
		AssertEqual("fox", TypedWord_Find())
	}
}
Test("last word typed: never from a password field, nor an unread one (typed-word)", _TWT_Password)

_TWT_Asks() {
	_TWT_WithBuffer(Body)
	Body(Clock) {
		global TypedWordField, HSE_Buffer
		TypedWordField := "unknown"
		HSE_FeedChar("a", true)
		AssertEqual("asked", TypedWordField, "the first key asks for the field, off its path")
		SetTimer(_TypedWord_ReadField, 0)
		HSE_FeedChar("b", true)
		AssertEqual("asked", TypedWordField, "the next ones do not")
		AssertEqual("", TypedWord_Find())
		TypedWord_FieldVerdict("public")
		AssertEqual("ab", TypedWord_Find(), "the run began in the same field")
		TypedWordField := "asked"
		HSE_FeedReset(true, true)
		AssertEqual("unknown", TypedWordField, "an unanswered question is asked again")
		TypedWordField := "off"
		HSE_Buffer := "quick"
		HSE_FeedReset(true, true)
		AssertEqual("", TypedWord_Find(), "nothing is kept before the start")
	}
}
Test("last word typed: a key asks for its field once (typed-word)", _TWT_Asks)

_TWT_Listener() {
	global SFD_VERDICT_LISTENER, SFD_FIELD_CACHE
	SavedListener := SFD_VERDICT_LISTENER, SavedCache := SFD_FIELD_CACHE.Clone()
	News := []
	try {
		SFD_VERDICT_LISTENER := 0
		SFD_SetVerdictListener((State) => News.Push(State))
		AssertThrows(() => SFD_SetVerdictListener((*) => 0))
		Generation := SFD_InvalidateFocus()
		SFD_CommitFieldVerdict(1, true, Generation, "")
		SFD_CommitFieldVerdict(1, false, Generation - 1, "hwnd:1")
		SFD_CommitFieldVerdict(1, false, Generation, "hwnd:1")
		SFD_CommitFieldVerdict(1, true, Generation, "hwnd:1")
		Told := ""
		for State in News
			Told .= State . " "
		AssertEqual("changed public secure ", Told, "an unread field and a stale verdict are no news")
	} finally {
		SFD_VERDICT_LISTENER := SavedListener
		for Key, Value in SavedCache
			SFD_FIELD_CACHE[Key] := Value
	}
}
Test("last word typed: the detector tells what it read (typed-word)", _TWT_Listener)

_TWT_SessionEnd() {
	Calls := 0
	Callback() => Calls += 1
	_SessionEnd_OnPower(Callback, 0x4)
	AssertEqual(1, Calls, "a sleep")
	_SessionEnd_OnPower(Callback, 0x12)
	AssertEqual(1, Calls, "a wake is not one")
}
Test("last word typed: a sleep is told (typed-word)", _TWT_SessionEnd)
