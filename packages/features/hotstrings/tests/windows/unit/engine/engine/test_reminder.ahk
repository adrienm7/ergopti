; tests/unit/hotstrings/engine/engine/test_reminder.ahk

; ==============================================================================
; MODULE: Hotstring Reminder in the Watcher (hotstring-reminder)
; DESCRIPTION:
; hotstrings.reminder_mode through the watcher's real character callback, the
; real registry and undo, with the recorded sends as the screen. Pinned: a text
; typed by hand is reminded once per pause and left alone; strict mode sends one
; burst of Backspaces for the text, its mark and the space; the Backspace after
; it types the text back with the character it deleted, and Ctrl+Z keeps it; an
; expansion, a terminal, a secure field, a private output, another caret and the
; switch off are no missed opportunity.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(World) with the reminder in Mode over three hotstrings, and restores
; every global it touches. World.Notices collects the banner's lines.
_HRT_With(Body, Mode, Secure := false) {
	global CategoryEnabled, Features, HSE_ReminderMode, HSE_Undoable, HSE_BackspaceRestoreEnabled
	global _DictionaryLayer, _HotstringReminder, _LC_Settings, _PrefixBuffer, _PrefixFocusedControlToken
	Saved := { Categories: CategoryEnabled, Features: Features, Mode: HSE_ReminderMode, Reminder: _HotstringReminder,
		Restore: HSE_BackspaceRestoreEnabled, Layer: _DictionaryLayer, Languages: _LC_Settings,
		Prefix: _PrefixBuffer, Focus: _PrefixFocusedControlToken }
	World := { Notices: [], Steps: [] }
	ResetHotstringRecorders()
	SimulateRegularApp()
	HSE_TestReset()
	try {
		HotstringReminder_Reset()
		_HotstringReminder.SecureFn := () => Secure
		_HotstringReminder.NoticeFn := (Text) => World.Notices.Push(Text)
		_HotstringReminder.ScheduleFn := (Step) => World.Steps.Push(Step)
		_DictionaryLayer := 0
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map()
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		HSE_Undoable := ""
		HSE_BackspaceRestoreEnabled := true
		HSE_ReminderMode := Mode
		CreateCaseSensitiveHotstrings("*", "ct" . Chr(0x2605), "c" . Chr(0x2019) . "était")
		CreateCaseSensitiveHotstrings("", "rdv", "rendez-vous")
		CreateHotstring("", "iban", "FR7612345678", Map("IsPrivate", true))
		; The first word end asks for the index; its steps then run.
		_HRT_Type(World, " ")
		ResetHotstringRecorders()
		Body.Call(World)
	} finally {
		_PrefixInvalidateDeferredEffects()
		CategoryEnabled := Saved.Categories
		Features := Saved.Features
		HSE_ReminderMode := Saved.Mode
		_HotstringReminder := Saved.Reminder
		HSE_BackspaceRestoreEnabled := Saved.Restore
		_DictionaryLayer := Saved.Layer
		_LC_Settings := Saved.Languages
		_PrefixBuffer := Saved.Prefix
		_PrefixFocusedControlToken := Saved.Focus
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

; Types Text one character at a time, then runs the turns it scheduled.
_HRT_Type(World, Text) {
	for Char in StrSplit(Text) {
		_OnPrefixChar(0, Char, (*) => 0, (*) => true)
		_PrefixCancelRender()
	}
	while World.Steps.Length
		World.Steps.RemoveAt(1).Call()
}

_HRT_Bursts() {
	global _Stub_RecordedSends
	return _Stub_RecordedSends.Length
}

_HRT_LastBurst() {
	global _Stub_RecordedSends
	return _Stub_RecordedSends.Length ? _Stub_RecordedSends[_Stub_RecordedSends.Length].args[1] : ""
}

TestReminder_RemindsOncePerPause() {
	Check(World) {
		_HRT_Type(World, "hier c'était ")
		AssertEqual(1, World.Notices.Length, "the text typed by hand is reminded")
		_HRT_Type(World, "c'était ")
		AssertEqual(1, World.Notices.Length, "the trigger is silent for its pause")
		_HRT_Type(World, "rendez-vous ")
		AssertEqual(2, World.Notices.Length, "another trigger has its own pause")
		AssertEqual(0, _HRT_Bursts(), "nothing is typed or erased")
	}
	_HRT_With(Check, "reminder")
}
Test("hotstring reminder: a text typed by hand is reminded once per pause and left alone (hotstring-reminder)",
	TestReminder_RemindsOncePerPause)

TestReminder_StrictErases() {
	Check(World) {
		global HSE_Buffer
		_HRT_Type(World, "hier c'était. ")
		AssertEqual("{BackSpace 9}", _HRT_LastBurst(), "the text, its period and the space go in one burst")
		AssertEqual(" hier ", HSE_Buffer, "the buffer reads what the line reads")
		AssertEqual(1, World.Notices.Length)
		_HRT_Type(World, "ct" . Chr(0x2605))
		AssertEqual("{BackSpace 3}{Text}c" . Chr(0x2019) . "était", _HRT_LastBurst(), "the trigger types it")
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: strict mode erases the text, its mark and the space (hotstring-reminder)",
	TestReminder_StrictErases)

TestReminder_BackspaceGivesTheTextBack() {
	Check(World) {
		global HSE_Buffer, HSE_Undoable
		_HRT_Type(World, "hier c'était ")
		Undo := HSE_Undoable
		Assert(IsObject(Undo), "the erase keeps an undo record")
		HSE_Undoable := ""
		AssertTrue(HSE_UndoExpansion(Undo, 1), "the Backspace right after it is the undo")
		AssertEqual("{Text} c'était ", _HRT_LastBurst(), "with the space that Backspace had deleted")
		AssertEqual(" hier c'était ", HSE_Buffer)
		Bursts := _HRT_Bursts()
		_HRT_Type(World, "c'était ")
		AssertEqual(Bursts, _HRT_Bursts(), "typed again, it is the user's choice")
		AssertEqual(1, World.Notices.Length)
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: the Backspace after an erase types the text back, for good (hotstring-reminder)",
	TestReminder_BackspaceGivesTheTextBack)

TestReminder_LateBackspaceDeletes() {
	Check(World) {
		global HSE_Undoable
		_HRT_Type(World, "hier c'était ")
		Undo := HSE_Undoable
		AssertFalse(HSE_UndoExpansion(Undo, 1, , , Undo.CommittedTick + Undo.WindowMs + 1),
			"a Backspace after the banner left is an ordinary one")
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: a Backspace after the banner left deletes a character (hotstring-reminder)",
	TestReminder_LateBackspaceDeletes)

TestReminder_NativeUndoKeepsTheText() {
	Check(World) {
		global HSE_Undoable, _PrefixModifierIsDown
		_HRT_Type(World, "hier c'était ")
		SavedModifier := _PrefixModifierIsDown
		_PrefixModifierIsDown := (Name) => Name == "LControl"
		try AssertFalse(_PrefixTakeUndoOnKeyDown(0x5A), "Ctrl+Z stays the application's")
		finally _PrefixModifierIsDown := SavedModifier
		AssertEqual("", HSE_Undoable)
		_HRT_Type(World, "c'était ")
		AssertEqual(1, _HRT_Bursts(), "the text it brought back is not erased again")
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: Ctrl+Z right after an erase keeps the text (hotstring-reminder)",
	TestReminder_NativeUndoKeepsTheText)

TestReminder_StaysSilent() {
	Silent(Text, Why, Mode := "strict", Secure := false, Prepare := 0) {
		Check(World) {
			if Prepare
				Prepare.Call()
			_HRT_Type(World, Text)
			AssertEqual(0, World.Notices.Length, Why)
		}
		_HRT_With(Check, Mode, Secure)
	}
	Silent("c'était ", "the switch off", "off")
	Silent("c'était ", "a secure field", "strict", true)
	Silent("FR7612345678 ", "a private output")
	Silent("ct" . Chr(0x2605) . " rdv ", "the hotstrings themselves")
	Silent("c'était ", "a word whose start was not seen", "strict", false, () => HSE_FeedReset(false))
}
Test("hotstring reminder: the switch off, secure fields, private outputs and expansions are silent (hotstring-reminder)",
	TestReminder_StaysSilent)

TestReminder_CaretMoveSplitsTheText() {
	Check(World) {
		_HRT_Type(World, "rendez-")
		HotstringReminder_CaretMoved()
		_HRT_Type(World, "vous ")
		AssertEqual(0, World.Notices.Length, "a text around a caret move was not typed in one go")
	}
	_HRT_With(Check, "reminder")
}
Test("hotstring reminder: a text around a caret move is not typed in one go (hotstring-reminder)",
	TestReminder_CaretMoveSplitsTheText)

TestReminder_BackspaceStaysTyping() {
	Check(World) {
		_HRT_Type(World, "c'étaot")
		_PrefixCommitBackspace()
		_PrefixCommitBackspace()
		_HRT_Type(World, "it ")
		AssertEqual(1, World.Notices.Length, "the corrected word is still typed by hand")
	}
	_HRT_With(Check, "reminder")
}
Test("hotstring reminder: a word corrected with Backspace is still typed by hand (hotstring-reminder)",
	TestReminder_BackspaceStaysTyping)

TestReminder_EnterRemindsBeforeTheReset() {
	Check(World) {
		_HRT_Type(World, "c'était")
		HotstringReminder_OnKeyDown(0x0D)
		_HRT_Type(World, "")
		AssertEqual(1, World.Notices.Length, "Enter ends the word before the watcher forgets it")
		AssertEqual(0, _HRT_Bursts(), "and nothing is erased after a submitted line")
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: Enter is reminded and never erased (hotstring-reminder)",
	TestReminder_EnterRemindsBeforeTheReset)

TestReminder_TerminalIsNeverErased() {
	Check(World) {
		OutputHostResolverPrimeForTest("WindowsTerminal.exe")
		_HRT_Type(World, "echo c'était ")
		AssertEqual(0, _HRT_Bursts(), "a terminal's undo key suspends the program: the text stays")
		AssertEqual(1, World.Notices.Length, "it is still reminded")
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: a terminal is reminded and never erased (hotstring-reminder)",
	TestReminder_TerminalIsNeverErased)

TestReminder_RefusedSendIsReminded() {
	Check(World) {
		global _SendHook, HSE_Undoable
		SavedHook := _SendHook
		_SendHook := (*) => false
		try _HRT_Type(World, "hier c'était ")
		finally _SendHook := SavedHook
		AssertFalse(IsObject(HSE_Undoable), "an erase that never went out has no undo")
		AssertEqual(1, World.Notices.Length)
	}
	_HRT_With(Check, "strict")
}
Test("hotstring reminder: an erase the sender refused is only a reminder (hotstring-reminder)",
	TestReminder_RefusedSendIsReminded)

TestReminder_PersonalOnlyNamesNoPack() {
	Check(World) {
		HotstringScopePublish(true)
		try {
			_HRT_Type(World, "c'était ")
			AssertEqual(0, World.Notices.Length, "a pack trigger types nothing there")
		} finally HotstringScopePublish(false)
		_HRT_Type(World, "c'était ")
		AssertEqual(1, World.Notices.Length, "elsewhere it is reminded")
	}
	_HRT_With(Check, "reminder")
}
TestReminder_QuietTypingNamesNothing() {
	Check(World) {
		global HSE_QuietTyping
		HSE_QuietTyping := true
		try {
			_HRT_Type(World, "c'était ")
			AssertEqual(0, World.Notices.Length, "the text is left alone")
			AssertEqual(0, _HRT_Bursts(), "and nothing is erased")
		} finally HSE_QuietTyping := false
		_HRT_Type(World, "c'était ")
		AssertEqual(1, World.Notices.Length, "then it is reminded")
	}
	_HRT_With(Check, "reminder")
}
Test("hotstring reminder: nothing is named while the text is left alone (leave-text-alone)",
	TestReminder_QuietTypingNamesNothing)
Test("hotstring reminder: only the user's own triggers are named where only those run (hotstrings-personal-only-apps)",
	TestReminder_PersonalOnlyNamesNoPack)

TestReminder_ModeIsValidated() {
	global HSE_ReminderMode
	for Mode in ["off", "reminder", "strict"]
		AssertTrue(HSE_ValidReminderMode(Mode), Mode)
	for Value in ["Strict", "", true, 1]
		AssertFalse(HSE_ValidReminderMode(Value))
	; The loader is proven by test_feature_state_boot.ahk. Until it has run,
	; the engine reads the manifest default.
	Saved := HSE_ReminderMode
	try {
		HSE_ReminderMode := ""
		AssertEqual("off", HSE_ReminderModeCurrent(), "nothing is shown before the user turned it on")
	} finally HSE_ReminderMode := Saved
}
Test("hotstring reminder: only its three modes are accepted (hotstring-reminder)", TestReminder_ModeIsValidated)
