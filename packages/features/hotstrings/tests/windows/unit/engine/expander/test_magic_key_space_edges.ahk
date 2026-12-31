; tests/unit/hotstrings/engine/expander/test_magic_key_space_edges.ahk

; ==============================================================================
; MODULE: Magic Key Space Edges
; DESCRIPTION:
; The edges of the space that follows a hotstring the magic key expanded
; (hotstrings/engine/expander/magic_key_space.ahk): the rule called on the data it
; is given, the Specs that get no space, a character whose press the watcher did
; not see, Backspace through the watcher's own key-down hook, the typographic edit
; of the sign that takes the space back, its debug line, and Enter in Notepad, in
; a browser and while the expansion still suppresses the engine. The screen and the
; setup are test_magic_key_space.ahk's.
; ==============================================================================

#Requires AutoHotkey v2.0

; A rule's data with one letter in each set, so that a test can tell the case of
; a letter apart: Overrides replaces some of them.
_MagicSpaceLetters(Overrides := Map()) {
	Data := Map("space", " ", "quote", "q", "blanks", " ", "word_goes_on", "x", "sticks", "s",
		"no_break", "n", "spaced_signs", "p")
	for Name, Value in Overrides
		Data[Name] := Value
	return Data
}

; The typography of two languages: French parts « p » from the word, English nothing.
_MagicSpaceProfiles() => Map("fr", Map("quote_space", " ", "quote_close", ">", "sign_spaces", Map("p", " ")),
	"en", Map("quote_space", "", "quote_close", ">", "sign_spaces", Map()))

; What MagicKeySpace_New refuses Data and IsCodeApp with, "" when it accepts them.
; Any error other than its ValueError reaches the test.
_MagicSpaceRefusal(Data, IsCodeApp := (Exe) => false, Profiles := _MagicSpaceProfiles()) {
	try MagicKeySpace_New(Data, Profiles, IsCodeApp)
	catch ValueError as Err
		return Err.Message
	return ""
}

; Types Text without the key presses the watcher observes, as a character an input
; method or a remote session sends.
_MagicSpaceUnobserved(Screen, Text) {
	for Char in StrSplit(Text) {
		Screen.Text .= Char
		_OnPrefixChar(0, Char, (*) => 0, (*) => true)
		_PrefixCancelRender()
		Screen.Apply()
	}
	return Screen.Text
}

; Presses Backspace through the watcher's key-down hook, the focused field being
; the one the watcher follows: the application deletes a character, and the hook's
; undo, when it owns the key, erases the rest.
_MagicSpaceHookBackspace(Screen) {
	Screen.Text := SubStr(Screen.Text, 1, -1)
	Owned := _HUI_With([[WIGetFocusedControlToken, () => _PrefixFocusedControlToken]], () => _PrefixTakeUndoOnKeyDown(0x08))
	if !Owned
		HSE_FeedBackspace(true, true)
	return Screen.Apply()
}

TestMagicKeySpaceEdges_DataRefused() {
	AssertExact("magic_key_space: the shared data is missing.", _MagicSpaceRefusal("space", (Exe) => false),
		"the data must be a Map")
	AssertExact("magic_key_space: the shared data is missing.", _MagicSpaceRefusal(_MagicSpaceLetters(), ""),
		"the code applications must be callable")
	AssertExact("magic_key_space: the shared data is missing.", _MagicSpaceRefusal(_MagicSpaceLetters(), , ""),
		"the typography of the languages must be a Map")
	AssertExact("", _MagicSpaceRefusal(_MagicSpaceLetters()), "the complete data is accepted")
	AssertExact("magic_key_space: quote must list characters.", _MagicSpaceRefusal(_MagicSpaceLetters(Map("quote", ""))),
		"an empty set is refused")
	AssertExact("magic_key_space: space must list characters.", _MagicSpaceRefusal(_MagicSpaceLetters(Map("space", 5))),
		"a set that is no text is refused")
	Missing := _MagicSpaceLetters()
	Missing.Delete("sticks")
	AssertExact("magic_key_space: sticks must list characters.", _MagicSpaceRefusal(Missing), "a missing set is refused")
}
Test("(magic-key-space) the rule refuses incomplete data", TestMagicKeySpaceEdges_DataRefused)

TestMagicKeySpaceEdges_RuleCase() {
	Rules := MagicKeySpace_New(_MagicSpaceLetters(), _MagicSpaceProfiles(), (Exe) => Exe == "code.exe")
	AssertFalse(MagicKeySpace_Follows(Rules, "", "winword.exe"), "an empty expansion gets no space")
	AssertFalse(MagicKeySpace_Follows(Rules, "box", "winword.exe"), "the word goes on after its own character")
	AssertTrue(MagicKeySpace_Follows(Rules, "boX", "winword.exe"), "the sets are read with their case")
	AssertFalse(MagicKeySpace_Follows(Rules, "boX", "code.exe"), "a code editor gets none")
	AssertFalse(MagicKeySpace_TakesBack(Rules, "", "", "fr"), "no character takes nothing back")
	for Row in [["s", "sticks"], ["n", "no_break"], ["p", "spaced_signs"]] {
		AssertTrue(MagicKeySpace_TakesBack(Rules, Row[1], "", "en"), Row[2] . " takes it back")
		AssertFalse(MagicKeySpace_TakesBack(Rules, StrUpper(Row[1]), "", "en"), Row[2] . " is read with its case")
	}
	AssertFalse(MagicKeySpace_TakesBack(Rules, "p", "", "fr"), "the language that parts the sign keeps the space")
	AssertTrue(MagicKeySpace_TakesBack(Rules, "q", "a q", "en"), "the quote closes the one opened")
	AssertFalse(MagicKeySpace_TakesBack(Rules, "q", "a Q", "en"), "the quotes are counted with their case")
}
Test("(magic-key-space) the rule reads its characters with their case", TestMagicKeySpaceEdges_RuleCase)

TestMagicKeySpaceEdges_ShippedSigns() {
	Rules := _MagicKeySpace_Rules()
	AssertTrue(MagicKeySpace_TakesBack(Rules, '"', 'il dit "Facebook', "en"), "a straight quote closes the one opened")
	AssertFalse(MagicKeySpace_TakesBack(Rules, '"', 'il dit "oui" et Facebook', "en"), "or opens a new one")
	AssertTrue(MagicKeySpace_TakesBack(Rules, '"', 'il dit "oui" et "Facebook', "en"), "every odd one is open")
	AssertTrue(MagicKeySpace_TakesBack(Rules, Chr(0xA0) . ":", "Facebook", "fr"),
		"a sign that brings its no-break space takes ours")
	AssertTrue(MagicKeySpace_TakesBack(Rules, Chr(0x202F) . "!", "Facebook", "fr"),
		"so does one with a narrow no-break space")
	AssertFalse(MagicKeySpace_TakesBack(Rules, "!", "Facebook", "fr"), "French keeps the space before « ! »")
	AssertTrue(MagicKeySpace_TakesBack(Rules, "!", "Facebook", "en"), "English does not")
}
Test("(magic-key-space) the shipped signs take the space back", TestMagicKeySpaceEdges_ShippedSigns)

TestMagicKeySpaceEdges_ReadOnce() {
	global _MagicKeySpaceRules
	Saved := _MagicKeySpaceRules
	Underscore := MagicKeySpace_New(_MagicSpaceLetters(Map("space", "_")), _MagicSpaceProfiles(), (Exe) => false)
	_MagicKeySpaceRules := Underscore
	try
		AssertExact("Facebook_", _MagicSpaceTyped("fb★"), "the rule already read is the one typed")
	finally
		_MagicKeySpaceRules := Saved
}
Test("(magic-key-space) the characters are read once", TestMagicKeySpaceEdges_ReadOnce)

TestMagicKeySpaceEdges_SpecsWithout() {
	Check(Screen) {
		Magic := ScriptInformation["MagicKey"]
		After(Spec, EndChar := "", Text := "Facebook", OnlyText := true) => MagicKeySpace_After(Spec, EndChar, "", Text, OnlyText)
		AssertExact(" ", After({ Trigger: "fb" . Magic }), "the magic key completed it")
		AssertExact("", After({ Trigger: "fb" . Magic, EntryAction: Map("erase_trigger", true) }),
			"what an action leaves is unknown")
		AssertExact(" ", After({ Trigger: "fb" . Magic, EntryAction: "" }), "an entry without an action is text")
		AssertExact("", After({ Trigger: "fb" . Magic, UserCodeGeneration: 1 }), "so is what a programmable hotstring leaves")
		AssertExact(" ", After({ Trigger: "@n" . Magic, PreviewValues: ["Moi"] }, "", "{Text}(", false),
			"a personal field is judged on its text, not on its keys")
		AssertExact("", After({ Trigger: "@n" . Magic, PreviewValues: ["Moi ("] }, "", "Moi", false),
			"which may want none")
		AssertExact(" ", After({ Trigger: "@nm" . Magic, TransientKind: "personal_combo" }),
			"a combination of personal fields gets it")
		AssertExact("", After({ Trigger: "fb" . Magic, TransientKind: "typography" }), "a typographic edit does not")
		AssertExact(" ", After({ Trigger: "fb" }, Magic), "the magic key as the end character")
		AssertExact("", After({ Trigger: "fb" }, "."), "another end character")
	}
	_MagicSpaceWith(Check)
}
Test("(magic-key-space) the Specs that get no space", TestMagicKeySpaceEdges_SpecsWithout)

TestMagicKeySpaceEdges_SpaceOnly() {
	global HSE_Undoable
	Check(Screen) {
		HSE_Undoable := ""
		MagicKeySpace_Note()
		AssertTrue(IsObject(HSE_Undoable) && HSE_Undoable.HasOwnProp("SpaceOnly") && HSE_Undoable.HasOwnProp("MagicKeySpace"),
			"with no undo kept, the space has a record of its own")
	}
	_MagicSpaceWith(Check)
	Private(Screen) {
		AssertExact("Moi ", Screen.Type("@n★"))
		AssertExact("Moi", _MagicSpaceHookBackspace(Screen), "Backspace deletes the space")
		AssertExact("", HSE_Undoable, "and leaves no undo behind it")
		AssertExact("Mo", _MagicSpaceHookBackspace(Screen), "the next one deletes a character")
	}
	_MagicSpaceWith(Private)
	Moved(Screen) {
		global _PrefixFocusedControlToken
		Screen.Type("@n★")
		_PrefixFocusedControlToken += 1
		AssertExact("Moi", _MagicSpaceHookBackspace(Screen), "after a focus change, Backspace is the application's")
	}
	_MagicSpaceWith(Moved)
}
Test("(magic-key-space) a space with no undo of its own expansion", TestMagicKeySpaceEdges_SpaceOnly)

TestMagicKeySpaceEdges_HookBackspace() {
	global HSE_Undoable
	Check(Screen) {
		Screen.Type("fb★")
		AssertExact("Facebook", _MagicSpaceHookBackspace(Screen), "the first Backspace deletes the space alone")
		AssertExact("fb", _MagicSpaceHookBackspace(Screen), "the second undoes the expansion")
	}
	_MagicSpaceWith(Check)
	Slow(Screen) {
		Screen.Type("fb★")
		HSE_Undoable.CommittedTick -= 600000
		AssertExact("Facebook", _MagicSpaceHookBackspace(Screen))
		AssertExact("fb", _MagicSpaceHookBackspace(Screen), "the undo window starts again when the space goes")
	}
	_MagicSpaceWith(Slow)
}
Test("(magic-key-space) Backspace through the key-down hook", TestMagicKeySpaceEdges_HookBackspace)

TestMagicKeySpaceEdges_Unobserved() {
	global HSE_Undoable, _MagicKeySpacePending
	Sign(Screen) {
		Screen.Type("fb★")
		AssertExact("Facebook,", _MagicSpaceUnobserved(Screen, ","), "a sign the watcher saw no press of takes it back")
	}
	_MagicSpaceWith(Sign)
	Letter(Screen) {
		Screen.Type("fb★")
		AssertExact("Facebook a", _MagicSpaceUnobserved(Screen, "a"))
		AssertExact("", HSE_Undoable, "the letter ends the wait")
		AssertExact("Facebook a,", _MagicSpaceUnobserved(Screen, ","), "the next sign leaves the space")
	}
	_MagicSpaceWith(Letter)
	Observed(Screen) {
		Screen.Type("fb★a")
		AssertExact("", _MagicKeySpacePending, "the character read ends the wait")
		AssertExact("Facebook a,", _MagicSpaceUnobserved(Screen, ","), "a later sign leaves the space")
	}
	_MagicSpaceWith(Observed)
	TwoPresses(Screen) {
		Screen.Type("fb★")
		_PrefixTakeUndoOnKeyDown(0x41)
		_PrefixTakeUndoOnKeyDown(0x42)
		AssertExact("", _MagicKeySpacePending, "a second press before the first character ends the wait")
		AssertExact("Facebook ,", _MagicSpaceUnobserved(Screen, ","), "and the space stays")
	}
	_MagicSpaceWith(TwoPresses)
}
Test("(magic-key-space) a character whose press the watcher did not see", TestMagicKeySpaceEdges_Unobserved)

TestMagicKeySpaceEdges_Typography() {
	Typography := Map("typography", true)
	AssertExact("wait" . Chr(0x2026), _MagicSpaceTyped("wt★.", Map("typography", true, "hotstring", ["wt★", "wait.."])),
		"the third dot makes an ellipsis of the two before the space")
	AssertExact("Wow! ", _MagicSpaceTyped("ww★ ", Map("typography", true, "hotstring", ["ww★", "Wow!"])),
		"Space typed next stands for the one there, with no typography of its own")
	Paused(Screen) {
		Screen.Type("fb★")
		Screen.Pause()
		AssertExact("Facebook'", Screen.Type("'"), "after a pause the apostrophe follows an unknown text")
	}
	_MagicSpaceWith(Paused, Typography)
}
Test("(magic-key-space) the typography of the sign after the space", TestMagicKeySpaceEdges_Typography)

TestMagicKeySpaceEdges_DebugLine() {
	global _LOGGER_DEDUP_KEY
	Lines := []
	Count(Wanted) {
		Found := 0
		for Line in Lines
			Found += SubStr(Line, -StrLen(Wanted)) == Wanted
		return Found
	}
	Check(Screen) {
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try {
			Screen.Type("fb★,")
			Screen.Type(" fb★ ")
		} finally LoggerClearTestSink()
	}
	_MagicSpaceWith(Check)
	AssertExact(1, Count("[DEBUG] [HSE] The space after the magic key is taken back."), "the sign's edit is logged")
	AssertExact(1, Count("[DEBUG] [HSE] The space after the magic key stands for the one typed."), "so is Space's")
}
Test("(magic-key-space) its edits write a debug line", TestMagicKeySpaceEdges_DebugLine)

TestMagicKeySpaceEdges_Enter() {
	global HSE_Buffer, _PrefixBuffer, HSE_Suppressed
	Check(Screen) {
		Screen.Type("fb★")
		_PrefixBuffer := "kept"
		AssertExact("Facebook`n", Screen.Enter())
		AssertExact("Facebook`n", HSE_Buffer, "the matcher reads the line it ended")
		AssertExact("", _PrefixBuffer, "the line's end resets the preview")
	}
	_MagicSpaceWith(Check)
	Suppressed(Screen) {
		Screen.Type("fb★")
		HSE_Suppressed := 1
		AssertExact("Facebook`n", Screen.Enter())
		AssertExact("Facebook`n", HSE_Buffer, "a physical Enter is read while the expansion still suppresses the engine")
	}
	_MagicSpaceWith(Suppressed)
	Consumed(Screen) {
		global HSE_CONSUMED_DELIMITERS
		Screen.Type("fb★")
		Saved := HSE_CONSUMED_DELIMITERS
		HSE_CONSUMED_DELIMITERS := "`n"
		try {
			AssertExact("Facebook", Screen.Enter(), "an Enter the settings consume takes the space back alone")
			AssertExact("Facebook", _PrefixBuffer, "and the preview reads the word again")
		} finally
			HSE_CONSUMED_DELIMITERS := Saved
	}
	_MagicSpaceWith(Consumed)
	Notepad(Screen) {
		Screen.Type("fb★")
		SimulateNotepadActive()
		try
			AssertFalse(MagicKeySpace_HoldsEnter("`n"), "Notepad's worker types Enter itself")
		finally
			SimulateRegularApp()
	}
	_MagicSpaceWith(Notepad)
}
Test("(magic-key-space) Enter ends the line it typed", TestMagicKeySpaceEdges_Enter)

TestMagicKeySpaceEdges_EnterOwned() {
	global _PrefixBuffer, _HSE_TerminalOwner, _HSE_TerminalReplayPending
	Check(Screen) {
		Screen.Type("fb★")
		Asked := 0
		_Stub_SetOutputHost("chrome.exe", "Address bar")
		HSE_InlineCompletionConfigure(Map("ready", () => true, "ask", (Host, OnAnswer) => (Asked += 1, true),
			"control_class", () => "Chrome_WidgetWin_1", "run", (Fn) => 0))
		try {
			AssertTrue(MagicKeySpace_HoldsEnter("`n"), "a browser field holds Enter")
			_PrefixBuffer := "kept"
			Sent := _Stub_RecordedSends.Length
			AssertTrue(MagicKeySpace_CompleteEnter() == true, "an owner that types the edit later owns the key")
			AssertExact(1, Asked, "the owner reads the field's selection first")
			AssertExact(Sent, _Stub_RecordedSends.Length, "and types nothing yet")
			AssertExact("kept", _PrefixBuffer, "the preview waits for the owner's commit")
		} finally {
			_PrefixInvalidateDeferredEffects()
			HSE_InlineCompletionConfigure(0)
			_HSE_TerminalOwner := 0
			_HSE_TerminalReplayPending := 0
			SimulateRegularApp()
		}
	}
	_MagicSpaceWith(Check)
}
Test("(magic-key-space) Enter in a field whose edit an owner types", TestMagicKeySpaceEdges_EnterOwned)

TestMagicKeySpaceEdges_NotepadAfterPause() {
	Sign := Chr(0xA0) . ":"
	Check(Screen) {
		_HNP_Run(Edit)
	}
	Edit() {
		global HSE_Buffer
		State := Map("Requests", [])
		; A pause emptied the buffer: it holds the sign alone, the space before it.
		HSE_Buffer := Sign
		Spec := MagicKeySpace_Spec(Sign)
		OutputHostResolverPrimeForTest("notepad.exe")
		Effect := 0
		Owner := HSE_DispatchMatch(Spec, "", &Effect, false, _HNP_Record.Bind(State))
		AssertTrue((Owner is Map) && Owner["Pending"], "Notepad's worker types the edit")
		AssertExact(" " . Sign, State["Requests"][1].Opts["deleted_text"], "the worker is told the space is erased too")
		_HNP_Settle(State)
		AssertExact(Sign, HSE_Buffer, "the buffer holds the sign once the edit is committed")
	}
	_MagicSpaceWith(Check)
}
Test("(magic-key-space) Notepad takes the space back after a pause", TestMagicKeySpaceEdges_NotepadAfterPause)
