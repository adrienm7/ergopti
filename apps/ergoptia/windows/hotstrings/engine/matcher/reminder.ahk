; hotstrings/engine/matcher/reminder.ahk

; ==============================================================================
; MODULE: Hotstring Reminder (Windows)
; DESCRIPTION:
; The Windows owner of hotstrings.reminder_mode: when the user types by hand a
; text an active hotstring produces, a banner names the trigger, and in strict
; mode the text is erased so that the trigger has to be typed. The rule is
; opportunity.ahk's; the policy (one reminder per trigger and pause, an undone
; erase keeps the text) is the one of
; _shared/hotstrings/engine/matcher/reminder.lua.
;
; FEATURES & RATIONALE:
; 1. What is typed by hand is what extends the buffer this module last saw: an
;    expansion, an accepted prediction, an undo or any reset rewrites HSE_Buffer
;    elsewhere, so the comparison fails and the count starts over without any of
;    those owners telling this module.
; 2. Off, a key costs one comparison and no index is built. On, the index is
;    built in slices on later timer turns, again after each registry change; the
;    module stays silent until then.
; 3. An erase sends as many Backspaces as the focused control needs for that
;    text (HSE_BackspaceSegments). It is refused, and the user only reminded,
;    where the edit does not go out as one atomic burst: a terminal (its Ctrl+Z
;    suspends the program), Notepad's verified editor, a browser address bar
;    that is completing.
; 4. A Backspace while the banner is up types the text back through the
;    expansion undo (HSE_UndoExpansion). That Backspace has already deleted the
;    character before the text, so the record gives this character back too.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\opportunity.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\adapters\notice_banner.ahk
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

; Registry entries read per timer turn of the index build: a few milliseconds.
global HOTSTRING_REMINDER_SLICE_ROWS := 200
; A long text is cut in the banner: its beginning is enough to recognise it.
global HOTSTRING_REMINDER_NOTICE_MAX_UNITS := 40

; The one state of this module (HotstringReminder_Reset).
global _HotstringReminder := _HotstringReminder_NewState()





; ================================
; ================================
; ======= 1/ State & index =======
; ================================
; ================================

; Index: the complete index, 0 while none. Generation: the registry generation
; it or the running job belongs to. Silent: trigger → tick it was last reminded.
; SeenBuffer, HandUnits: the buffer the last typed key left and how many of its
; last UTF-16 units were typed by hand. The three functions are the desktop's.
_HotstringReminder_NewState() {
	return { Index: 0, Generation: -1, Job: 0, Silent: Map(), SeenBuffer: "", HandUnits: 0,
		SecureFn: () => SFD_IsSecureField(), NoticeFn: _HotstringReminder_ShowNotice,
		ScheduleFn: (Step) => TimerArmOneShotMs(Step, 1) }
}

/**
 * Forgets the index, the pauses and the typed run (tests, a new mode).
 */
HotstringReminder_Reset() {
	global _HotstringReminder
	_HotstringReminder := _HotstringReminder_NewState()
}

; The registry as the shared index takes it.
; @returns {Array} Entries for HotstringOpportunity_NewBuild.
_HotstringReminder_Entries() {
	global HSE_RegistryByLastChar
	Entries := []
	for _, Specs in HSE_RegistryByLastChar
		for Spec in Specs
			Entries.Push(_HotstringReminder_Entry(Spec))
	return Entries
}

_HotstringReminder_Entry(Spec) {
	IsText := Spec.HasOwnProp("Replacement") && Spec.Replacement is String
	Has := (Name) => Spec.HasOwnProp(Name) && Spec.%Name%
	return {
		Trigger: Spec.Trigger,
		Output: IsText ? Spec.Replacement : "",
		Mode: Has("CaseConform") ? "conform" : (Spec.CaseSensitive ? "exact" : "fold"),
		OneChar: Has("ConformOneChar") ? true : false,
		Priority: Spec.Priority, Seq: Spec.Seq,
		IsPrivate: Has("IsPrivate") ? true : false,
		Opaque: !IsText || Has("RawCallback") || Has("EntryTemplate") || Has("EntryAction")
			|| (Spec.HasOwnProp("OnlyText") && !Spec.OnlyText) ? true : false,
		Spec: Spec
	}
}

; Starts a build for the registry as it is now.
_HotstringReminder_Schedule() {
	global _HotstringReminder, HSE_RegistryGeneration
	State := _HotstringReminder
	State.Index := 0
	State.Generation := HSE_RegistryGeneration
	State.Job := { Build: 0, Started: A_TickCount }
	State.ScheduleFn.Call(_HotstringReminder_BuildStep.Bind(State, State.Job))
}

; One build turn. A registry that changed meanwhile drops the job: the next word
; end starts another.
_HotstringReminder_BuildStep(State, Job) {
	global HSE_RegistryGeneration, HOTSTRING_REMINDER_SLICE_ROWS
	if !IsObject(State.Job) || State.Job !== Job
		return
	if (State.Generation != HSE_RegistryGeneration) {
		State.Job := 0
		State.Generation := -1
		return
	}
	try {
		if !IsObject(Job.Build)
			Job.Build := HotstringOpportunity_NewBuild(_HotstringReminder_Entries(),
				TimingsGet("hotstrings", "reminder_min_saved_chars"))
		if !HotstringOpportunity_BuildStep(Job.Build, HOTSTRING_REMINDER_SLICE_ROWS) {
			State.ScheduleFn.Call(_HotstringReminder_BuildStep.Bind(State, Job))
			return
		}
		State.Index := Job.Build.Index
		State.Job := 0
		LoggerInfo("HotstringReminder", "Reminder index ready: {1} hotstring(s) in {2} ms.",
			State.Index.Size, TickElapsed64(Job.Started))
	} catch as Err {
		State.Job := 0
		LoggerError("HotstringReminder", "The reminder index was not built; the reminder stays silent: {1}.", Err.Message)
	}
}





; =============================
; =============================
; ======= 2/ Typed run ========
; =============================
; =============================

; Notes a character the user typed, once it is in the engine's buffer.
; @param Before {String} HSE_Buffer before it.
; @param Char {String} The character.
HotstringReminder_Typed(Before, Char) {
	global _HotstringReminder, HSE_Buffer
	if (HSE_ReminderModeCurrent() == "off")
		return
	State := _HotstringReminder
	State.HandUnits := (Before == State.SeenBuffer ? State.HandUnits : 0) + StrLen(Char)
	State.SeenBuffer := HSE_Buffer
}

; Notes a Backspace that shortened the engine's buffer.
; @param Before {String} HSE_Buffer before it.
HotstringReminder_Backspaced(Before) {
	global _HotstringReminder, HSE_Buffer
	State := _HotstringReminder
	if (HSE_ReminderModeCurrent() == "off" || Before !== State.SeenBuffer)
		return
	State.HandUnits := Max(0, State.HandUnits - (StrLen(Before) - StrLen(HSE_Buffer)))
	State.SeenBuffer := HSE_Buffer
}

; Ends the typed run: the caret moved while the word stays in the buffer.
HotstringReminder_CaretMoved() {
	global _HotstringReminder
	_HotstringReminder.HandUnits := 0
}





; ============================
; ============================
; ======= 3/ Judgement =======
; ============================
; ============================

; Judges a character no hotstring took, already in the engine's buffer.
; @param Char {String}
; @returns {Boolean} True when strict mode erased the text: the character is gone
;   with it.
HotstringReminder_OnChar(Char) {
	global _HotstringReminder, HSE_Buffer
	State := _HotstringReminder
	if !_HotstringReminder_Ready(Char) || HSE_Buffer !== State.SeenBuffer
		return false
	return _HotstringReminder_Judge(HSE_Buffer, State.HandUnits)
}

; Judges the word Enter or Tab ends. The watcher resets the buffer on their key
; down, before their character could be judged, and they are never erased over.
; @param VK {Integer} The key going down.
HotstringReminder_OnKeyDown(VK) {
	global _HotstringReminder, HSE_Buffer
	State := _HotstringReminder
	if (VK != 0x0D && VK != 0x09) || HSE_Buffer == "" || HSE_Buffer !== State.SeenBuffer
		return
	Char := VK == 0x0D ? "`n" : "`t"
	if !_HotstringReminder_Ready(Char)
		return
	if RecordingFieldHeld() || !IsCategoryGated("Hotstrings") || !GameChatMode_HotstringsOn()
		return
	_HotstringReminder_Judge(HSE_Buffer . Char, State.HandUnits + 1)
}

; Whether this character is worth a question and the index can answer it.
_HotstringReminder_Ready(Char) {
	global _HotstringReminder, HSE_RegistryGeneration
	if (HSE_ReminderModeCurrent() == "off" || A_IsSuspended || !HotstringOpportunity_IsWordEnd(Char))
		return false
	if (_HotstringReminder.Generation != HSE_RegistryGeneration)
		_HotstringReminder_Schedule()
	return IsObject(_HotstringReminder.Index)
}

; @param Buffer {String} The text before the caret, its white space included.
; @param HandUnits {Integer} Its trailing UTF-16 units typed by hand.
; @returns {Boolean} True when the text was erased.
_HotstringReminder_Judge(Buffer, HandUnits) {
	global _HotstringReminder, HSE_StartIsWordBoundary, HOTSTRING_REMINDER_NOTICE_MAX_UNITS
	State := _HotstringReminder
	if (HandUnits < 2)
		return false
	Started := HotPath_Now()
	Found := HotstringOpportunity_Find(State.Index, Buffer, _TextCodepointLength(SubStr(Buffer, -HandUnits)),
		HSE_StartIsWordBoundary, (Entry) => _HSE_LanguageBlocks(Entry.Spec))
	HotPath_LogIfSlow("Reminder.Find", Started)
	if !IsObject(Found)
		return false
	Trigger := Found.Entry.Trigger
	if State.Silent.Has(Trigger)
			&& TickElapsed64(State.Silent[Trigger]) < TimingsGet("hotstrings", "reminder_trigger_pause_ms")
		return false
	; The banner shows the typed text: never one of a password field.
	if State.SecureFn.Call()
		return false
	Host := HSE_ReminderModeCurrent() == "strict" && Found.Erasable ? _HotstringReminder_EraseHost(Found) : 0
	Erased := IsObject(Host) && _HotstringReminder_Erase(Found, Host)
	if !Erased
		State.Silent[Trigger] := A_TickCount
	LoggerDebug("HotstringReminder", "Missed hotstring: {1}, {2} character(s) typed.",
		Erased ? "erased" : "reminded", Found.Erase)
	Typed := StrLen(Found.Typed) > HOTSTRING_REMINDER_NOTICE_MAX_UNITS
		? TextHeadWithinUnits(Found.Typed, HOTSTRING_REMINDER_NOTICE_MAX_UNITS) . Chr(0x2026) : Found.Typed
	Text := Format(t(Erased ? "hotstring_reminder.notice_erased" : "hotstring_reminder.notice"), Typed, Found.Trigger)
	; Off the key callback: the banner builds a window.
	State.ScheduleFn.Call(() => State.NoticeFn.Call(Text))
	return Erased
}

; Shows the banner, or replaces the previous one, for the shared display time.
_HotstringReminder_ShowNotice(Text) {
	static Banner := NoticeBanner(), Close := () => Banner.Close()
	try {
		Banner.Show(Text, WinExist("A"))
		SetTimer(Close, -TimingsGet("hotstrings", "reminder_display_ms"))
	} catch as Err
		LoggerError("HotstringReminder", "The reminder could not be drawn: {1}.", Err.Message)
}





; ============================
; ============================
; ======= 4/ Erase ===========
; ============================
; ============================

; The window the text can be erased in, or 0 where erasing is unsafe.
; @param Found {Object} HotstringOpportunity_Find's answer.
; @returns {Map|Integer}
_HotstringReminder_EraseHost(Found) {
	Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
	if !Host["Valid"] || _HSE_UndoRoute(Host) != "atomic" || HSE_InlineCompletionWanted(Host, Found.Erase)
		return 0
	return Host
}

; Erases the typed text and what follows it, and keeps its undo.
; @param Found {Object} HotstringOpportunity_Find's answer, at the end of HSE_Buffer.
; @param Host {Map} The output host receipt.
; @returns {Boolean} False when nothing was sent.
_HotstringReminder_Erase(Found, Host) {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_Undoable, _PrefixFocusedControlToken, _PrefixInputContextGeneration
	Gone := Found.Typed . Found.Tail
	Before := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - StrLen(Gone))
	Boundary := HSE_StartIsWordBoundary
	Family := HSE_BackspaceFamilyOfFocus(_PrefixFocusedControlToken, Host["Class"])
	if !_HSE_SendOwnedBurst("{BackSpace " . HSE_BackspaceSteps(Gone, Family) . "}", false, "Erase") {
		_HSE_ResetUndoContext(false)
		return false
	}
	_HSE_ResetUndoContext(true)
	_HSE_ApplyRestoredBuffer({ BufferBeforeTrigger: Before, Restored: "", BoundaryBefore: Boundary })
	if !HSE_BackspaceRestoreEnabledCurrent()
		return true
	Segments := HSE_BackspaceSegments(Before, Family)
	Lost := Segments.Length ? Segments[Segments.Length] : ""
	Trigger := Found.Entry.Trigger
	HSE_Undoable := {
		Trigger: Gone, Restored: Lost . Gone, Typed: Lost, IsPrivate: false,
		CommittedTick: A_TickCount, WindowMs: TimingsGet("hotstrings", "reminder_display_ms"),
		BufferBeforeTrigger: SubStr(Before, 1, StrLen(Before) - StrLen(Lost)), BoundaryBefore: Boundary,
		BufferAfter: HSE_Buffer, InputGeneration: _PrefixInputContextGeneration,
		FocusToken: _PrefixFocusedControlToken, Hwnd: Host["Hwnd"], Route: "atomic",
		OnUndone: () => _HotstringReminder_Declined(Trigger)
	}
	return true
}

; The user undid an erase, with Backspace or the application's own undo: the
; trigger stays silent for the pause, strict mode included.
_HotstringReminder_Declined(Trigger) {
	global _HotstringReminder
	_HotstringReminder.Silent[Trigger] := A_TickCount
	LoggerInfo("HotstringReminder", "Erase undone: the text is kept and its reminder paused.")
}
