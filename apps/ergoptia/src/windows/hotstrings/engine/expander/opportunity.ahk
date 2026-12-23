; hotstrings/engine/expander/opportunity.ahk

; ==============================================================================
; MODULE: Missed Hotstring Opportunity (Windows)
; DESCRIPTION:
; Recognises a text the user just typed by hand while an active hotstring
; produces it: « c'était » typed whole although « ct★ » exists. The AutoHotkey
; port of _shared/hotstrings/engine/matcher/opportunity.lua, pinned to it by
; _shared/tests/corpus/hotstrings/opportunity_vectors.json. The reminder
; (reminder.ahk) owns when it is asked and what follows.
;
; FEATURES & RATIONALE:
; 1. Pure: a reverse index from the produced text to its triggers, and one
;    question about a buffer. Nothing typed is stored or logged.
; 2. The index is built in slices (HotstringOpportunity_BuildStep): the whole
;    registry in one go would hold the keyboard for tens of milliseconds.
; 3. The longest produced text wins, and the trigger is offered in the casing
;    that types exactly what the user typed. Accents count; the apostrophe's
;    and the space's spelling do not, since the layout chooses them.
; 4. Never offered: private outputs, templates, actions, outputs that press a
;    key, several lines, a trigger another rule wins, and a trigger that saves
;    less than the minimum (one character is what a typo correction saves).
; ==============================================================================

#Requires AutoHotkey v2.0




; ===========================
; ===========================
; ======= 1/ Index ==========
; ===========================
; ===========================

; Starts the reverse index of the active catalogue.
; @param Entries {Array} Objects { Trigger, Output, Mode ("exact", "fold" or
;   "conform"), OneChar, Priority, Seq, IsPrivate, Opaque, Spec }. Opaque is a
;   template, an action or an output that is not plain text.
; @param MinSaved {Integer} Characters a trigger must save.
; @param MaxClosing {Integer} Closing marks, with the space French puts before
;   « ! », allowed between a word and the white space that ends it.
; @returns {Object} The job for HotstringOpportunity_BuildStep; its Index once done.
HotstringOpportunity_NewBuild(Entries, MinSaved, MaxClosing) {
	return { Entries: Entries, MinSaved: MinSaved, Phase: 1, Next: 1, Holders: Map(),
		Index: { ByOutput: Map(), Longest: 0, Size: 0, MaxClosing: MaxClosing } }
}

; Advances a build by at most Rows entries.
; @param Job {Object} HotstringOpportunity_NewBuild's result.
; @param Rows {Integer} The entries this turn may read.
; @returns {Boolean} True once Job.Index is complete.
HotstringOpportunity_BuildStep(Job, Rows) {
	loop Rows {
		if (Job.Next > Job.Entries.Length) {
			if (Job.Phase == 2)
				return true
			Job.Phase := 2, Job.Next := 1
			if (Job.Entries.Length == 0)
				return true
		}
		Entry := Job.Entries[Job.Next++]
		if (Job.Phase == 1)
			_HotstringOpportunity_Hold(Job.Holders, Entry)
		else if _HotstringOpportunity_IsOfferable(Entry, Job.MinSaved) && _HotstringOpportunity_Owns(Job.Holders, Entry)
			_HotstringOpportunity_Index(Job.Index, Entry)
	}
	return Job.Phase == 2 && Job.Next > Job.Entries.Length
}

; An exact entry owns its own spelling only; the others own every casing.
_HotstringOpportunity_HolderKeys(Trigger) {
	return ["=" . Trigger, "~" . StrLower(Trigger)]
}

; Every entry takes part, the ones never offered included: a private rule or a
; mask that owns a trigger makes a lower rule of that trigger a wrong advice.
_HotstringOpportunity_Hold(Holders, Entry) {
	Key := _HotstringOpportunity_HolderKeys(Entry.Trigger)[Entry.Mode == "exact" ? 1 : 2]
	if !Holders.Has(Key) || _HotstringOpportunity_Outranks(Entry, Holders[Key])
		Holders[Key] := Entry
}

_HotstringOpportunity_Outranks(Candidate, Holder) {
	if (Candidate.Priority != Holder.Priority)
		return Candidate.Priority > Holder.Priority
	return Candidate.Seq < Holder.Seq
}

_HotstringOpportunity_Owns(Holders, Entry) {
	Best := 0
	for Key in _HotstringOpportunity_HolderKeys(Entry.Trigger)
		if Holders.Has(Key) && (!IsObject(Best) || _HotstringOpportunity_Outranks(Holders[Key], Best))
			Best := Holders[Key]
	return IsObject(Best) && Best.Output == Entry.Output
}

_HotstringOpportunity_IsOfferable(Entry, MinSaved) {
	if (Entry.IsPrivate || Entry.Opaque || Entry.Output == "" || RegExMatch(Entry.Output, "[\r\n\t]|^\s"))
		return false
	return _TextCodepointLength(Entry.Output) - _TextCodepointLength(Entry.Trigger) >= MinSaved
}

; Files an entry under its output, best trigger first: shortest, then highest
; priority, then registration order.
_HotstringOpportunity_Index(Index, Entry) {
	Text := RTrim(_HotstringOpportunity_Normalised(Entry.Output))
	Key := StrLower(Text)
	if !Index.ByOutput.Has(Key)
		Index.ByOutput[Key] := []
	Bucket := Index.ByOutput[Key]
	Length := _TextCodepointLength(Entry.Trigger)
	Position := 1
	while (Position <= Bucket.Length) {
		Other := Bucket[Position]
		if (Length < Other.Length || (Length == Other.Length && _HotstringOpportunity_Outranks(Entry, Other.Entry)))
			break
		Position += 1
	}
	Bucket.InsertAt(Position, { Entry: Entry, Length: Length })
	Index.Longest := Max(Index.Longest, _TextCodepointLength(Text))
	Index.Size += 1
}

; The text with its apostrophes and spaces in one spelling.
_HotstringOpportunity_Normalised(Text) {
	Text := StrReplace(Text, Chr(0x2019), Chr(0x27))
	Text := StrReplace(Text, Chr(0xA0), " ")
	return StrReplace(Text, Chr(0x202F), " ")
}





; ===========================
; ===========================
; ======= 2/ Question =======
; ===========================
; ===========================

; Whether a character can finish a word: the only one worth a question.
; @param Char {String}
; @returns {Boolean}
HotstringOpportunity_IsWordEnd(Char) {
	return Char == " " || Char == Chr(0xA0) || Char == Chr(0x202F) || HotstringOpportunity_IsLineEnd(Char)
}

; Enter has submitted the line or opened another, Tab has moved the focus: what
; stands before them can be reminded, never erased.
; @param Char {String}
; @returns {Boolean}
HotstringOpportunity_IsLineEnd(Char) {
	return Char == "`n" || Char == "`r" || Char == "`t"
}

; The marks a sentence puts after a word.
_HotstringOpportunity_IsClosingMark(Char) {
	static Marks := ".,;:!?)]}" . Chr(0x22) . Chr(0x27) . Chr(0x2026) . Chr(0xBB) . Chr(0x201D) . Chr(0x2019)
	return Char != "" && InStr(Marks, Char, true) > 0
}

; The last Count characters of a text, oldest first.
_HotstringOpportunity_Tail(Text, Count) {
	Reversed := []
	Stop := StrLen(Text)
	while (Stop > 0 && Reversed.Length < Count) {
		Start := _TextCodepointStart(Text, Stop)
		Reversed.Push(SubStr(Text, Start, Stop - Start + 1))
		Stop := Start - 1
	}
	Out := []
	loop Reversed.Length
		Out.Push(Reversed[Reversed.Length - A_Index + 1])
	return Out
}

; The trigger, in the casing that makes this entry type Text, or "".
_HotstringOpportunity_TriggerGiving(Entry, Text) {
	Gives := (Output) => RTrim(_HotstringOpportunity_Normalised(Output)) == Text
	if (Entry.Mode != "conform")
		return Gives(Entry.Output) ? Entry.Trigger : ""
	for Spelling in [Entry.Trigger, StrTitle(Entry.Trigger), StrUpper(Entry.Trigger)] {
		Output := _HSE_ConformReplacement(Entry.Output, Spelling, Entry.Trigger, Entry.OneChar, &DoFire)
		if DoFire && Gives(Output)
			return Spelling
	}
	return ""
}

; The best entry producing Text, as { Entry, Trigger }, or 0.
_HotstringOpportunity_Producer(Index, Text, IsBlocked) {
	Key := StrLower(Text)
	if !Index.ByOutput.Has(Key)
		return 0
	for Candidate in Index.ByOutput[Key] {
		if IsObject(IsBlocked) && IsBlocked.Call(Candidate.Entry)
			continue
		Trigger := _HotstringOpportunity_TriggerGiving(Candidate.Entry, Text)
		if (Trigger != "")
			return { Entry: Candidate.Entry, Trigger: Trigger }
	}
	return 0
}

; The hotstring the user could have typed for the text a white space just ended.
; @param Index {Object} A complete build's Index.
; @param Buffer {String} The engine's buffer, the white space included.
; @param HandTyped {Integer} Its trailing characters typed by hand, without an
;   expansion, a paste, a prediction or a caret move in between.
; @param StartIsBoundary {Boolean} Whether the buffer's start opens a word.
; @param IsBlocked {Func} (Entry) → Boolean, a rule not in force here; 0 for none.
; @returns {Object|Integer} { Trigger, Typed, Tail (the closing marks and the
;   white space), Erase (characters of both), Erasable, Entry }, or 0.
HotstringOpportunity_Find(Index, Buffer, HandTyped, StartIsBoundary, IsBlocked := 0) {
	if (Index.Size == 0 || HandTyped < 2)
		return 0
	Wanted := Min(HandTyped, Index.Longest + Index.MaxClosing + 1) + 1
	Chars := _HotstringOpportunity_Tail(Buffer, Wanted)
	Last := Chars.Length
	if (Last == 0 || !HotstringOpportunity_IsWordEnd(Chars[Last]))
		return 0
	; The first character is the buffer's own start, or only context.
	First := Last < Wanted ? 1 : 2
	Stop := Last - 1
	Closing := 0
	Tail := Chars[Last]
	; Where the matcher itself lets a word start, or the advice would not hold.
	Boundaries := _HSE_WordBoundarySet()
	while (Stop >= First) {
		Found := 0
		Typed := ""
		Start := Stop
		while (Start >= Max(First, Stop - Index.Longest + 1)) {
			Typed := Chars[Start] . Typed
			if (Start > 1 ? _HSE_CharOpensWord(Chars[Start - 1], Boundaries) : StartIsBoundary) {
				Producer := _HotstringOpportunity_Producer(Index, _HotstringOpportunity_Normalised(Typed), IsBlocked)
				if IsObject(Producer)
					Found := { Trigger: Producer.Trigger, Typed: Typed, Tail: Tail, Erase: Last - Start + 1,
						Erasable: !HotstringOpportunity_IsLineEnd(Chars[Last]), Entry: Producer.Entry }
			}
			Start -= 1
		}
		if IsObject(Found)
			return Found
		Mark := Chars[Stop]
		if (Closing == Index.MaxClosing || !(_HotstringOpportunity_IsClosingMark(Mark)
				|| (Closing > 0 && HotstringOpportunity_IsWordEnd(Mark))))
			return 0
		Tail := Mark . Tail
		Stop -= 1
		Closing += 1
	}
	return 0
}
