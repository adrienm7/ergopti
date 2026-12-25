; tests/unit/hotstrings/engine/expander/test_reminder_rules.ahk

; ==============================================================================
; MODULE: Rules of the Hotstring Reminder
; DESCRIPTION:
; What the reminder knows of the active hotstrings, read a slice at a time and
; again after a change; what it holds typed by hand; and when a word that ends is
; worth a question, a banner or an erase.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The catalogue =======
; ================================
; ================================

; Runs Body over a reminder of its own that notes what it asks to run later, then
; puts every value back.
_HRM_With(Fakes, Body) {
	global _HotstringReminder, HSE_Buffer, HSE_ReminderMode, HSE_RegistryGeneration, HSE_StartIsWordBoundary, HSE_Undoable, HSE_RegistryByLastChar
	global _PrefixFocusedControlToken, _PrefixInputContextGeneration
	Saved := [_HotstringReminder, HSE_Buffer, HSE_ReminderMode, HSE_RegistryGeneration, HSE_StartIsWordBoundary, HSE_Undoable, HSE_RegistryByLastChar, _PrefixFocusedControlToken, _PrefixInputContextGeneration]
	World := { Later: [], Told: [], Calls: [], Secure: false }
	Log(Name) => (Args*) => World.Calls.Push(Name)
	try {
		_HotstringReminder := _HotstringReminder_NewState()
		_HotstringReminder.SecureFn := () => World.Secure, _HotstringReminder.NoticeFn := (Text) => World.Told.Push(Text), _HotstringReminder.ScheduleFn := (Step) => World.Later.Push(Step)
		HSE_ReminderMode := "reminder", HSE_Buffer := "", HSE_Undoable := "", HSE_StartIsWordBoundary := true, HSE_RegistryGeneration := 40, _HotstringReminder.Generation := 40
		_PrefixFocusedControlToken := 12, _PrefixInputContextGeneration := 6
		All := [[LoggerError, Log("error")], [LoggerInfo, Log("info")], [LoggerDebug, Log("debug")]]
		All.Push(Fakes*)
		return _HUI_With(All, Body.Bind(World, _HotstringReminder))
	} finally {
		_HotstringReminder := Saved[1], HSE_Buffer := Saved[2], HSE_ReminderMode := Saved[3], HSE_RegistryGeneration := Saved[4], HSE_StartIsWordBoundary := Saved[5]
		HSE_Undoable := Saved[6], HSE_RegistryByLastChar := Saved[7], _PrefixFocusedControlToken := Saved[8], _PrefixInputContextGeneration := Saved[9]
	}
}

_HRM_State() {
	_HRM_With([[SFD_IsSecureField, () => "a password"], [TimerArmOneShotMs, (Step, Ms) => Step . " in " . Ms]], Body)
	Body(World, Old) {
		global _HotstringReminder
		HotstringReminder_Reset()
		State := _HotstringReminder
		AssertTrue(State != Old && State.Index == 0 && State.Generation == -1 && State.Job == 0 && State.Silent.Count == 0 && State.SeenBuffer == "" && State.HandUnits == 0, "nothing is known")
		AssertSameText("a password", State.SecureFn.Call())
		AssertSameText("a step in 1", State.ScheduleFn.Call("a step"), "on the next turn")
		AssertTrue(State.NoticeFn == _HotstringReminder_ShowNotice)
	}
}
Test("reminder rules: a new mode starts from nothing (reminder-rules)", _HRM_State)

_HRM_Spec(More := 0) {
	Spec := { Trigger: "ab", Replacement: "abricot", CaseSensitive: true, Priority: 5, Seq: 9 }
	if IsObject(More)
		for Name, Value in More.OwnProps()
			Spec.%Name% := Value
	return Spec
}

_HRM_Entries() {
	Read(Spec) {
		Entry := _HotstringReminder_Entry(Spec)
		AssertTrue(Entry.Spec == Spec && Entry.Trigger == "ab" && Entry.Priority == 5 && Entry.Seq == 9)
		return _HUI_Join([Entry.Output, Entry.Mode, Entry.OneChar, Entry.IsPrivate, Entry.Opaque])
	}
	for Row in [[0, "abricot|exact|0|0|0"], [{ CaseSensitive: false }, "abricot|fold|0|0|0"], [{ CaseConform: true }, "abricot|conform|0|0|0"], [{ CaseConform: false }, "abricot|exact|0|0|0"], [{ ConformOneChar: true }, "abricot|exact|1|0|0"],
			[{ IsPrivate: true }, "abricot|exact|0|1|0"], [{ RawCallback: true }, "abricot|exact|0|0|1"], [{ EntryTemplate: {} }, "abricot|exact|0|0|1"], [{ EntryAction: {} }, "abricot|exact|0|0|1"], [{ OnlyText: true }, "abricot|exact|0|0|0"],
			[{ OnlyText: false }, "abricot|exact|0|0|1"], [{ Replacement: () => "x" }, "|exact|0|0|1"], [{ ConformOneChar: false, IsPrivate: false, RawCallback: false, EntryTemplate: 0, EntryAction: 0 }, "abricot|exact|0|0|0"]]
		AssertSameText(Row[2], Read(_HRM_Spec(Row[1])), "row " . A_Index)
	Bare := _HRM_Spec()
	Bare.DeleteProp("Replacement")
	AssertSameText("|exact|0|0|1", Read(Bare), "nothing to type")
	_HRM_With([], All)
	All(World, State) {
		global HSE_RegistryByLastChar
		HSE_RegistryByLastChar := Map("b", [_HRM_Spec({ Output: 1 }), _HRM_Spec()], "c", [_HRM_Spec()])
		Entries := _HotstringReminder_Entries()
		AssertTrue(Entries.Length == 3 && Entries[1].Spec == HSE_RegistryByLastChar["b"][1] && Entries[3].Spec == HSE_RegistryByLastChar["c"][1], "each hotstring once")
	}
}
Test("reminder rules: a hotstring is read as what it types (reminder-rules)", _HRM_Entries)

_HRM_Builds() {
	Asked := [], Slices := []
	New(Args*) {
		Asked.Push(_HUI_Join(Args))
		return { Index: { Size: 3 } }
	}
	_HRM_With([[_HotstringReminder_Entries, () => "entries"], [HotstringOpportunity_NewBuild, New], [HotstringOpportunity_BuildStep, (Build, Rows) => (Slices.Push(Rows), Slices.Length == 3)]], Body)
	Body(World, State) {
		State.Index := {}, State.Generation := -1, Started := A_TickCount
		_HotstringReminder_Schedule()
		AssertTrue(State.Index == 0 && State.Generation == 40 && State.Job.Build == 0 && State.Job.Started >= Started && World.Later.Length == 1, "silent until it is read again")
		loop 3
			World.Later.RemoveAt(1).Call()
		AssertTrue(World.Later.Length == 0 && State.Job == 0 && State.Index.Size == 3 && State.Generation == 40)
		AssertSameText("entries|" . TimingsGet("hotstrings", "reminder_min_saved_chars") . "|" . TimingsGet("hotstrings", "reminder_max_closing_marks"), _HUI_Join(Asked), "listed once")
		AssertSameText("200|200|200", _HUI_Join(Slices), "in slices the keyboard does not feel")
		AssertSameText("info", _HUI_Join(World.Calls))
	}
}
Test("reminder rules: the catalogue is read in slices (reminder-rules)", _HRM_Builds)

_HRM_Drops() {
	_HRM_With([[_HotstringReminder_Entries, _HOR_Throw]], Body)
	Body(World, State) {
		global HSE_RegistryGeneration
		Job := { Build: 0, Started: 5 }
		for Current in [0, { Build: 0, Started: 5 }] {
			State.Job := Current
			_HotstringReminder_BuildStep(State, Job)
			AssertTrue(State.Job == Current && World.Calls.Length == 0, "another reading took its place")
		}
		State.Job := Job, HSE_RegistryGeneration := 41
		_HotstringReminder_BuildStep(State, Job)
		AssertTrue(State.Job == 0 && State.Generation == -1 && World.Calls.Length == 0, "the hotstrings changed meanwhile")
		State.Job := Job, State.Generation := 41
		_HotstringReminder_BuildStep(State, Job)
		AssertTrue(State.Job == 0 && State.Index == 0 && State.Generation == 41, "it is not tried on every word")
		AssertSameText("error", _HUI_Join(World.Calls))
	}
}
Test("reminder rules: a reading that is late or fails leaves it silent (reminder-rules)", _HRM_Drops)





; ================================
; ================================
; ======= 2/ Typed by hand =======
; ================================
; ================================

_HRM_Hand() {
	_HRM_With([], Body)
	Body(World, State) {
		global HSE_Buffer, HSE_ReminderMode
		Shown() => State.SeenBuffer . "|" . State.HandUnits
		HSE_Buffer := "xa"
		HotstringReminder_Typed("x", "a")
		AssertSameText("xa|1", Shown(), "the x was there before")
		HSE_Buffer := "xa😀"
		HotstringReminder_Typed("xa", "😀")
		AssertSameText("xa😀|3", Shown())
		HSE_Buffer := "xa"
		HotstringReminder_Backspaced("xa😀")
		AssertSameText("xa|1", Shown())
		HSE_Buffer := ""
		HotstringReminder_Backspaced("XA"), HotstringReminder_Backspaced("other")
		AssertSameText("xa|1", Shown(), "a text it never saw")
		HotstringReminder_Backspaced("xa")
		AssertSameText("|0", Shown(), "what was not typed by hand is gone too")
		State.HandUnits := 4, State.SeenBuffer := "Xy", HSE_Buffer := "xyz"
		HotstringReminder_Typed("xy", "z")
		AssertSameText("xyz|1", Shown(), "something else wrote there")
		HotstringReminder_CaretMoved()
		AssertSameText("xyz|0", Shown())
		HSE_ReminderMode := "off", State.HandUnits := 4, HSE_Buffer := "xy"
		HotstringReminder_Typed("xyz", "a"), HotstringReminder_Backspaced("xyz")
		AssertSameText("xyz|4", Shown(), "switched off")
	}
}
Test("reminder rules: what was typed by hand is counted from the last edit (reminder-rules)", _HRM_Hand)

_HRM_Ready() {
	_HRM_With([], Body)
	Body(World, State) {
		global HSE_ReminderMode, HSE_RegistryGeneration
		AssertTrue(_HotstringReminder_Ready(" ") == false && World.Later.Length == 0, "being read")
		State.Index := {}
		AssertTrue(_HotstringReminder_Ready(" ") == true && _HotstringReminder_Ready("`n") == true && _HotstringReminder_Ready("a") == false)
		HSE_ReminderMode := "off", HSE_RegistryGeneration := 41
		AssertTrue(_HotstringReminder_Ready(" ") == false)
		HSE_ReminderMode := "strict"
		Suspend(true)
		try AssertTrue(_HotstringReminder_Ready(" ") == false)
		finally Suspend(false)
		AssertTrue(_HotstringReminder_Ready("a") == false && World.Later.Length == 0, "nothing is read for nothing")
		AssertTrue(_HotstringReminder_Ready(" ") == false && World.Later.Length == 1 && State.Index == 0, "read again after a change")
	}
}
Test("reminder rules: a word that ends is a question once the catalogue is read (reminder-rules)", _HRM_Ready)

_HRM_Asks() {
	Asked := [], Gates := Map("held", false, "on", true, "chat", true)
	_HRM_With([[_HotstringReminder_Judge, (Args*) => (Asked.Push(_HUI_Join(Args)), "judged")], [RecordingFieldHeld, () => Gates["held"]], [IsCategoryGated, (Name) => Name == "Hotstrings" && Gates["on"]], [GameChatMode_HotstringsOn, () => Gates["chat"]]], Body)
	Body(World, State) {
		global HSE_Buffer
		State.Index := {}, State.HandUnits := 3, State.SeenBuffer := HSE_Buffer := "the fox "
		AssertSameText("judged", HotstringReminder_OnChar(" "))
		AssertSameText("the fox |3", _HUI_Join(Asked))
		AssertTrue(HotstringReminder_OnChar("x") == false, "the word goes on")
		State.SeenBuffer := "The fox "
		AssertTrue(HotstringReminder_OnChar(" ") == false, "something else wrote there")
		HotstringReminder_OnKeyDown(0x0D)
		AssertEqual(1, Asked.Length)
		State.SeenBuffer := HSE_Buffer
		HotstringReminder_OnKeyDown(0x0D), HotstringReminder_OnKeyDown(0x09)
		AssertSameText("the fox |3/the fox `n|4/the fox `t|4", _HUI_Join(Asked, "/"), "the key is one more character")
		HotstringReminder_OnKeyDown(0x20), HotstringReminder_OnKeyDown(0x0E), HotstringReminder_OnKeyDown(0x0A)
		for Row in [["held", true], ["on", false], ["chat", false]] {
			Gates[Row[1]] := Row[2]
			HotstringReminder_OnKeyDown(0x0D)
			Gates[Row[1]] := !Row[2]
		}
		State.Index := 0
		HotstringReminder_OnKeyDown(0x0D)
		State.Index := {}, HSE_Buffer := "", State.SeenBuffer := ""
		HotstringReminder_OnKeyDown(0x0D)
		AssertEqual(3, Asked.Length, "no word, or none that hotstrings may touch")
	}
}
Test("reminder rules: a space, Enter or Tab ends a word (reminder-rules)", _HRM_Asks)





; ==============================
; ==============================
; ======= 3/ The verdict =======
; ==============================
; ==============================

; A missed hotstring « ab » for the text Typed.
_HRM_Found(Typed := "abricot", Erasable := true) => { Trigger: "Ab", Typed: Typed, Tail: " ", Erase: 8, Erasable: Erasable, Entry: { Trigger: "ab", Spec: "spec" } }

_HRM_Judges() {
	Found := _HRM_Found(), Asked := [], Elapsed := 0, Erased := true, Host := Map()
	Find(Index, Buffer, Count, Boundary, Blocked) {
		Asked.Push(Buffer . "|" . Count . "|" . Boundary . "|" . Blocked.Call({ Spec: "spec" }))
		return Found
	}
	Fakes := [[HotstringOpportunity_Find, Find], [_HSE_BlockedHere, (Spec) => "blocked " . Spec], [HotPath_Now, () => 41], [HotPath_LogIfSlow, (Args*) => Asked.Push("slow " . _HUI_Join(Args))], [TickElapsed64, (Since) => Elapsed],
		[_HotstringReminder_EraseHost, (What) => (Asked.Push("host"), Host)], [_HotstringReminder_Erase, (What, Where) => (AssertTrue(What == Found && Where == Host), Asked.Push("erase"), Erased)]]
	_HRM_With(Fakes, Body)
	Body(World, State) {
		global HSE_ReminderMode, HSE_StartIsWordBoundary
		Notice(Key, Typed := "abricot") => Format(t(Key), Typed, "Ab")
		Answer(Units := 9) {
			Asked.Length := 0, World.Told.Length := 0, World.Calls.Length := 0
			Verdict := _HotstringReminder_Judge("😀 abricot ", Units)
			for Later in World.Later
				Later.Call()
			World.Later.Length := 0
			return Verdict . "|" . _HUI_Join(World.Told) . "|" . _HUI_Join(World.Calls)
		}
		Question := "😀 abricot |9|1|blocked spec / slow Reminder.Find|41"
		AssertSameText("0||", Answer(1), "one character is no word")
		AssertEqual(0, Asked.Length)
		Answer(2)
		AssertSameText("😀 abricot |2|1|blocked spec", Asked[1])
		State.Silent.Clear(), HSE_StartIsWordBoundary := false
		AssertSameText("0|" . Notice("hotstring_reminder.notice") . "|debug", Answer(11))
		AssertSameText("😀 abricot |10|0|blocked spec / slow Reminder.Find|41", _HUI_Join(Asked, " / "), "in characters, not in units")
		HSE_StartIsWordBoundary := true
		Pause := TimingsGet("hotstrings", "reminder_trigger_pause_ms")
		AssertTrue(State.Silent.Count == 1 && A_TickCount - State.Silent["ab"] < Pause, "it stays silent for a while")
		Elapsed := Pause - 1
		AssertSameText("0||", Answer())
		AssertSameText(Question, _HUI_Join(Asked, " / "))
		Elapsed := Pause
		AssertSameText("0|" . Notice("hotstring_reminder.notice") . "|debug", Answer())
		State.Silent.Clear(), World.Secure := true
		AssertSameText("0||", Answer(), "a password field")
		AssertEqual(0, State.Silent.Count)
		World.Secure := false, HSE_ReminderMode := "strict"
		AssertSameText("1|" . Notice("hotstring_reminder.notice_erased") . "|debug", Answer())
		AssertSameText(Question . " / host / erase", _HUI_Join(Asked, " / "))
		AssertEqual(0, State.Silent.Count, "it has to be typed: said again next time")
		Erased := false
		AssertSameText("0|" . Notice("hotstring_reminder.notice") . "|debug", Answer())
		AssertEqual(1, State.Silent.Count)
		State.Silent.Clear(), Host := 0
		AssertSameText("0|" . Notice("hotstring_reminder.notice") . "|debug", Answer())
		AssertSameText(Question . " / host", _HUI_Join(Asked, " / "))
		State.Silent.Clear(), Found := _HRM_Found(, false)
		AssertSameText("0|" . Notice("hotstring_reminder.notice") . "|debug", Answer())
		AssertSameText(Question, _HUI_Join(Asked, " / "), "a line already sent is never erased")
		Most := TimingsGet("hotstrings", "reminder_notice_max_chars"), State.Silent.Clear(), Found := _HRM_Found(_HUW_Long(Most))
		AssertSameText("0|" . Notice("hotstring_reminder.notice", _HUW_Long(Most)) . "|debug", Answer())
		State.Silent.Clear(), Found := _HRM_Found(_HUW_Long(Most + 1))
		AssertSameText("0|" . Notice("hotstring_reminder.notice", _HUW_Long(Most) . "…") . "|debug", Answer(), "a long text is cut")
		State.Silent.Clear(), Found := 0
		AssertSameText("0||", Answer())
	}
}
Test("reminder rules: named once per pause, erased only in strict mode (reminder-rules)", _HRM_Judges)

_HRM_Shows() {
	Calls := [], Timers := [], Works := true
	Show(Text, Hwnd) {
		Calls.Push("show " . Text . " " . Hwnd)
		if !Works
			throw Error("no window")
	}
	_HRM_With([[NoticeBanner.Prototype, "Show", Show], [NoticeBanner.Prototype, "Close", () => Calls.Push("close")], [WinExist, (Title) => Title == "A" ? 77 : 0], [SetTimer, (Fn, Ms) => (Timers.Push(Fn), Calls.Push("timer " . Ms))]], Body)
	Body(World, State) {
		_HotstringReminder_ShowNotice("one")
		_HotstringReminder_ShowNotice("two")
		Wait := " / timer -" . TimingsGet("hotstrings", "reminder_display_ms")
		AssertSameText("show one 77" . Wait . " / show two 77" . Wait, _HUI_Join(Calls, " / "), "over the window in front")
		AssertTrue(Timers[1] == Timers[2], "the second one has its whole time")
		Calls.Length := 0
		Timers[1].Call()
		AssertSameText("close", _HUI_Join(Calls))
		Works := false
		_HotstringReminder_ShowNotice("three")
		AssertSameText("error", _HUI_Join(World.Calls))
		AssertEqual(2, Timers.Length)
	}
}
Test("reminder rules: a banner that replaces the last one, then goes (reminder-rules)", _HRM_Shows)





; ============================
; ============================
; ======= 4/ The erase =======
; ============================
; ============================

_HRM_Hosts() {
	Found := _HRM_Found(), Valid := true, Route := "atomic", Wanted := false, Asked := [], Host := Map("Valid", true)
	_HRM_With([[OutputHostResolve, (Needs) => (AssertTrue(Needs == _HSE_OutputHostNeedsTitle), Host["Valid"] := Valid, Host)], [_HSE_UndoRoute, (Where) => (Asked.Push("route"), Route)], [HSE_InlineCompletionWanted, (Where, Count) => (Asked.Push("bar " . Count), Wanted)]], Body)
	Body(World, State) {
		AssertTrue(_HotstringReminder_EraseHost(Found) == Host)
		AssertSameText("route|bar 8", _HUI_Join(Asked))
		Wanted := true
		AssertSameText("0", _HotstringReminder_EraseHost(Found), "an address bar that completes")
		Wanted := false, Route := "terminal"
		AssertSameText("0", _HotstringReminder_EraseHost(Found))
		Valid := false, Route := "atomic"
		AssertSameText("0", _HotstringReminder_EraseHost(Found))
	}
}
Test("reminder rules: erased only where it is safe (reminder-rules)", _HRM_Hosts)

_HRM_Erases() {
	Found := _HRM_Found(), Host := Map("Hwnd", 70, "Class", "Edit"), Calls := [], Sent := true, Restores := true, Segments := ["the", " "]
	Note(Name, Answer) => (Args*) => (Calls.Push(Name . " " . _HUI_Join(Args)), Answer)
	Apply(Plan) {
		global HSE_Buffer
		Calls.Push("buffer " . Plan.BufferBeforeTrigger . "|" . Plan.Restored . "|" . Plan.BoundaryBefore), HSE_Buffer := "after"
	}
	_HRM_With([[HSE_BackspaceFamilyOfFocus, Note("family", "rich")], [HSE_BackspaceSteps, Note("steps", 6)], [_HSE_SendOwnedBurst, (Args*) => (Calls.Push("send " . _HUI_Join(Args)), Sent)], [_HSE_ResetUndoContext, Note("undo", 0)],
		[_HSE_ApplyRestoredBuffer, Apply], [HSE_BackspaceRestoreEnabledCurrent, () => Restores], [HSE_BackspaceSegments, (Args*) => (Calls.Push("segments " . _HUI_Join(Args)), Segments)]], Body)
	Body(World, State) {
		global HSE_Buffer, HSE_Undoable, HSE_StartIsWordBoundary
		Erase() {
			global HSE_Buffer, HSE_Undoable
			HSE_Buffer := "the abricot ", HSE_Undoable := "", Calls.Length := 0
			return _HotstringReminder_Erase(Found, Host)
		}
		Sending := "family 12|Edit / steps abricot |rich / send {BackSpace 6}|0|Erase"
		Started := A_TickCount
		AssertTrue(Erase() == true)
		AssertSameText(Sending . " / undo 1 / buffer the ||1 / segments the |rich", _HUI_Join(Calls, " / "))
		Undo := HSE_Undoable
		AssertSameText("abricot | abricot | |0|the|1|after|6|12|70|atomic|" . TimingsGet("hotstrings", "reminder_display_ms"),
			_HUI_Join([Undo.Trigger, Undo.Restored, Undo.Typed, Undo.IsPrivate, Undo.BufferBeforeTrigger, Undo.BoundaryBefore, Undo.BufferAfter, Undo.InputGeneration, Undo.FocusToken, Undo.Hwnd, Undo.Route, Undo.WindowMs]))
		AssertTrue(Undo.CommittedTick >= Started && Undo.CommittedTick <= A_TickCount)
		Undo.OnUndone.Call()
		AssertTrue(State.Silent.Count == 1 && State.Silent["ab"] >= Started, "undone, it stays silent for a while")
		AssertSameText("info", _HUI_Join(World.Calls))
		Segments := [], HSE_StartIsWordBoundary := false
		AssertTrue(Erase() == true)
		AssertSameText("abricot |abricot ||the |0", _HUI_Join([HSE_Undoable.Trigger, HSE_Undoable.Restored, HSE_Undoable.Typed, HSE_Undoable.BufferBeforeTrigger, HSE_Undoable.BoundaryBefore]), "nothing stood before it")
		Restores := false
		AssertTrue(Erase() == true)
		AssertSameText("", HSE_Undoable, "the user wants no undo")
		AssertSameText(Sending . " / undo 1 / buffer the ||0", _HUI_Join(Calls, " / "))
		Restores := true, Sent := false
		AssertTrue(Erase() == false)
		AssertSameText(Sending . " / undo 0", _HUI_Join(Calls, " / "), "nothing went out")
		AssertSameText("the abricot |", HSE_Buffer . "|" . HSE_Undoable)
	}
}
Test("reminder rules: the erase keeps what gives the text back (reminder-rules)", _HRM_Erases)
