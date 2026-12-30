; hotstrings/engine/expander/longer_match.ahk

; ==============================================================================
; MODULE: The Longer Hotstring Takes the Shorter One Back (Windows)
; DESCRIPTION:
; A hotstring fires at once; when a longer one that covers it completes on the
; letters as typed, it erases what the shorter one wrote (maintainer decision
; 2026-12-24). This keeps those letters while the longer one is possible, beside
; HSE_Buffer, which reads the screen.
;
; FEATURES & RATIONALE:
; 1. No clock: the same keys give the same text at any typing speed.
; 2. Only a hotstring that fires pays: the longer ones that contain it are
;    searched after its output left, then kept until the registry changes. The text
;    they are searched in is made ready between two keys (HSE_LongerIndexPrepare),
;    as the first hotstring that fired paid for it with its key held.
; 3. The record holds only while HSE_Buffer reads what the last key left, so a
;    Backspace, an undo or any other edit ends it; the resets end it too.
; 4. A result that cannot be taken back (an action, a pressed key, a template) is not
;    given at once: it waits here and fires on the key that rules the longer ones out.
; 5. The shared Lua engine has the same rule (longer_match.lua) and record
;    (_raw in matcher/init.lua), and macOS (matcher/longer_over.lua).
; ==============================================================================

; {Spec, Raw, Boundary, Covered, Stable, Shown, After}: the hotstring that fired, the
; letters typed, whether they start a word, how many units up to the caret belong to
; it, how many the screen still shows, what it shows after them, and HSE_Buffer.
global HSE_LongerRecord := ""
; {Spec, Record, Start}: the longer hotstring the key just completed over a record.
global HSE_LongerWin := ""
; {Spec, Raw, Boundary, Covered, Text, Back}: the hotstring that waits for the next key,
; its text in the typed case and what of it is typed back after that text.
global HSE_LongerWaiting := ""
; The registered triggers in one text, for the search of the longer ones.
global _HSE_LongerIndex := ""





; ==================================
; ==================================
; ======= 1/ The longer ones =======
; ==================================
; ==================================

; Every registered trigger, lower-cased, each before a line feed: no trigger holds one.
; @returns {Object} {Generation, Text, Starts, Specs, Found}
_HSE_LongerIndexCurrent() {
	global _HSE_LongerIndex, HSE_RegistryGeneration
	if IsObject(_HSE_LongerIndex) and _HSE_LongerIndex.Generation == HSE_RegistryGeneration
		return _HSE_LongerIndex
	return _HSE_LongerIndex := _HSE_LongerIndexBuild()
}

; The generation is read first: a change that interrupts the build leaves an index
; that is already out of date, never one that looks current.
; @returns {Object} A new index of the registry as it is.
_HSE_LongerIndexBuild() {
	global HSE_RegistryByLastChar, HSE_RegistryGeneration
	Generation := HSE_RegistryGeneration, Text := "", Starts := [], Specs := []
	for _, Bucket in HSE_RegistryByLastChar {
		for _, Spec in Bucket {
			Starts.Push(StrLen(Text) + 1), Specs.Push(Spec)
			Text .= StrLower(Spec.Trigger) . "`n"
		}
	}
	return { Generation: Generation, Text: Text, Starts: Starts, Specs: Specs, Found: Map() }
}

; Asks for the index between two keys, once the registry holds its hotstrings.
HSE_LongerIndexArm() {
	TimerArmOneShotMs(HSE_LongerIndexPrepare, 1)
}

; Asks for it again after a change, if it had been made: the boot registers its
; hotstrings one by one and asks once, at the end.
HSE_LongerIndexRefresh() {
	global _HSE_LongerIndex
	if IsObject(_HSE_LongerIndex) and !HSE_DeferredRegistrationPending()
		HSE_LongerIndexArm()
}

; Builds the index on a timer turn that any key interrupts.
; @returns {Boolean} Whether a new one was kept.
HSE_LongerIndexPrepare() {
	global _HSE_LongerIndex, HSE_RegistryGeneration, HSE_RebuildInProgress, HSE_RegistryTransitionDepth
	if HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0 {
		TimerArmOneShotMs(HSE_LongerIndexPrepare, TimingsGet("hotstrings", "deferred_registration_gap_ms"))
		return false
	}
	if IsObject(_HSE_LongerIndex) and _HSE_LongerIndex.Generation == HSE_RegistryGeneration
		return false
	PreviousCritical := Critical("Off")
	try Index := _HSE_LongerIndexBuild()
	finally Critical(PreviousCritical)
	if Index.Generation != HSE_RegistryGeneration
		return false
	_HSE_LongerIndex := Index
	return true
}

; The longer hotstrings whose trigger contains another.
; @param Spec {Object}
; @returns {Array} {Spec, Before} records, Before being the units ahead of it.
_HSE_LongerContaining(Spec) {
	Trigger := StrLower(Spec.Trigger)
	; A word the dictionary completes replaces no trigger: no hotstring is longer than it.
	if Trigger == ""
		return []
	Index := _HSE_LongerIndexCurrent()
	if Index.Found.Has(Trigger)
		return Index.Found[Trigger]
	Found := [], At := 1
	while At := InStr(Index.Text, Trigger, true, At) {
		Low := 1, High := Index.Starts.Length
		while Low < High {
			Middle := (Low + High + 1) // 2
			if Index.Starts[Middle] <= At
				Low := Middle
			else
				High := Middle - 1
		}
		if Index.Specs[Low].Length > Spec.Length
			Found.Push({ Spec: Index.Specs[Low], Before: At - Index.Starts[Low] })
		At += 1
	}
	return Index.Found[Trigger] := Found
}

; Whether a longer hotstring that covers the record can still complete: the letters
; typed since its first one are the beginning of it.
; @param Record {Object} HSE_LongerRecord's shape.
; @returns {Boolean}
_HSE_LongerPossible(Record) {
	global HSE_StartIsWordBoundary
	for _, Candidate in _HSE_LongerContaining(Record.Spec) {
		Longer := Candidate.Spec
		Typed := Candidate.Before + Record.Covered
		; An end-character trigger typed whole still waits for its end character, also
		; past the no-break space French puts before « : » and « ; ».
		if Typed == Longer.Length and Longer.Star
			continue
		Letters := SubStr(Record.Raw, -Typed)
		if Typed == Longer.Length + 1 and !Longer.Star and (SubStr(Letters, -1) == Chr(0xA0) or SubStr(Letters, -1) == Chr(0x202F))
			Letters := SubStr(Letters, 1, -1)
		Wanted := SubStr(Longer.Trigger, 1, Typed)
		if !(Longer.CaseSensitive ? Letters == Wanted : StrLower(Letters) == StrLower(Wanted))
			continue
		Boundary := HSE_StartIsWordBoundary
		HSE_StartIsWordBoundary := Record.Boundary
		try Allowed := _HSE_WordBoundaryAllows(Record.Raw, Longer, Typed)
		finally HSE_StartIsWordBoundary := Boundary
		if Allowed
			return true
	}
	return false
}





; ================================
; ================================
; ======= 2/ The next keys =======
; ================================
; ================================

; Forgets the letters: the caret left the text, or it was edited.
HSE_LongerForget() {
	global HSE_LongerRecord, HSE_LongerWin, HSE_LongerWaiting
	HSE_LongerRecord := "", HSE_LongerWin := "", HSE_LongerWaiting := ""
}

; Matches the key just appended to HSE_Buffer against the letters as typed.
; @param Char {String}
; @returns {Object|String} The longer hotstring's Spec, HSE_LastEndChar and
;   HSE_TypoNbspStripped being its own, or "" when none completes.
_HSE_LongerPress(Char) {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MAX_BUFFER_LEN
	global HSE_LongerRecord, HSE_LongerWin, HSE_MaskFound
	Record := HSE_LongerRecord
	if !(HSE_Buffer == Record.After . Char) or StrLen(Record.Raw . Char) > HSE_MAX_BUFFER_LEN {
		HSE_LongerForget()
		return ""
	}
	Record.Raw .= Char, Record.Shown .= Char, Record.After := HSE_Buffer
	Record.Covered += StrLen(Char)
	Screen := HSE_Buffer, Boundary := HSE_StartIsWordBoundary
	HSE_Buffer := Record.Raw, HSE_StartIsWordBoundary := Record.Boundary
	try Winner := HSE_FindMatchAtEnd()
	finally HSE_Buffer := Screen, HSE_StartIsWordBoundary := Boundary
	EndChar := HSE_LastEndChar, Nbsp := HSE_TypoNbspStripped
	IsMask := !IsObject(Winner) and IsObject(HSE_MaskFound)
	if IsMask
		Winner := HSE_MaskFound.Spec, EndChar := HSE_MaskFound.EndChar, Nbsp := HSE_MaskFound.Nbsp
	Covered := IsObject(Winner) ? _HSE_ExpansionStripUnits(Winner.Length, EndChar, Nbsp) : 0
	if Covered < Record.Covered {
		HSE_LastEndChar := "", HSE_TypoNbspStripped := false
		if !_HSE_LongerPossible(Record)
			HSE_LongerForget()
		return ""
	}
	Start := StrLen(Record.Raw) - Covered
	if IsMask {
		; A word to protect: its letters come back as they were typed.
		Winner := Winner.Clone()
		Winner.Replacement := SubStr(Record.Raw, Start + 1, Winner.Length)
		Winner.CaseConform := false, Winner.TimeActivationSeconds := 0, Winner.KeepsUndo := false
	}
	HSE_LongerForget()
	HSE_LongerWin := { Spec: Winner, Record: Record, Start: Start }
	HSE_LastEndChar := EndChar, HSE_TypoNbspStripped := Nbsp
	return Winner
}





; ======================================
; ======================================
; ======= 3/ Waiting for a key ========
; ======================================
; ======================================

; Makes a hotstring that cannot be taken back wait while a longer one is possible.
; @param Spec {Object} The hotstring being dispatched.
; @param Text {String} Its resolved replacement.
; @param EndChar {String}
; @param Nbsp {Boolean} Whether a no-break space preceded the end character.
; @param Back {String} The end character when it is typed back.
; @returns {Boolean} false when it fires now.
HSE_LongerWait(Spec, Text, EndChar, Nbsp, Back) {
	global HSE_LongerRecord, HSE_LongerWaiting, HSE_Buffer, HSE_StartIsWordBoundary
	if Spec.HasOwnProp("Waited") or IsObject(HSE_LongerRecord)
		return false
	Waiting := { Spec: Spec, Raw: HSE_Buffer, Boundary: HSE_StartIsWordBoundary, Text: Text, Back: Back,
		Covered: _HSE_ExpansionStripUnits(Spec.Length, EndChar, Nbsp) }
	if !_HSE_LongerPossible(Waiting)
		return false
	HSE_LongerWaiting := Waiting
	return true
}

; Whether a hotstring waits for the next key.
; @returns {Boolean}
HSE_LongerIsWaiting() {
	global HSE_LongerWaiting
	return IsObject(HSE_LongerWaiting)
}

; Decides on the hotstring that waits, the key being at the end of HSE_Buffer.
; @param Char {String}
; @param Match {Object|String} What the key completes itself.
; @returns {Object|String} Match when it covers the one that waits, the latter when no
;   longer one is possible any more, else "".
_HSE_LongerSettle(Char, Match) {
	global HSE_LongerWaiting, HSE_Buffer, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_MaskFound
	Waiting := HSE_LongerWaiting
	HSE_LongerWaiting := ""
	if !(HSE_Buffer == Waiting.Raw . Char)
		return Match
	Waiting := Waiting.Clone()
	Waiting.Raw .= Char, Waiting.Covered += StrLen(Char), Waiting.Back .= Char
	Covered := IsObject(Match) ? _HSE_ExpansionStripUnits(Match.Length, HSE_LastEndChar, HSE_TypoNbspStripped)
		: IsObject(HSE_MaskFound) ? _HSE_ExpansionStripUnits(HSE_MaskFound.Spec.Length, HSE_MaskFound.EndChar,
			HSE_MaskFound.Nbsp) : 0
	if Covered >= Waiting.Covered
		return Match
	HSE_LastEndChar := "", HSE_TypoNbspStripped := false
	if _HSE_LongerPossible(Waiting) {
		HSE_LongerWaiting := Waiting
		return ""
	}
	; Enter and Tab act before the driver sees them: they stay the end character, which
	; the driver holds back and types again.
	Last := Char == "`n" or Char == "`t" ? Char : ""
	HSE_LastEndChar := Last
	return _HSE_LongerWaitedSpec(Waiting, Last)
}

; The hotstring that waited, as one whose trigger is all that was typed since its
; first letter and whose text ends with what is typed back.
; @param Waiting {Object} HSE_LongerWaiting's shape.
; @param EndChar {String} The key that stays its end character, or "".
; @returns {Object} A Spec.
_HSE_LongerWaitedSpec(Waiting, EndChar) {
	Spec := Waiting.Spec.Clone()
	After := SubStr(Waiting.Back, 1, StrLen(Waiting.Back) - StrLen(EndChar))
	Spec.Waited := Waiting.Spec
	Spec.Trigger := SubStr(Waiting.Raw, -Waiting.Covered, Waiting.Covered - StrLen(EndChar))
	Spec.Length := StrLen(Spec.Trigger)
	Spec.Star := EndChar == ""
	Spec.CaseConform := false, Spec.TimeActivationSeconds := 0, Spec.KeepsUndo := false
	Spec.TypedBack := After
	; A trigger kept as typed is followed by its keys already.
	Kept := Spec.HasOwnProp("EntryAction") and IsObject(Spec.EntryAction) and !Spec.EntryAction["erase_trigger"]
	OnlyText := !Spec.HasOwnProp("OnlyText") or Spec.OnlyText
	Spec.Replacement := Waiting.Text . (Kept ? "" : OnlyText ? After : SendEscapeLiteral(After))
	return Spec
}





; ===============================
; ===============================
; ======= 4/ The dispatch =======
; ===============================
; ===============================

; Takes the record of the longer hotstring being dispatched.
; @param Spec {Object}
; @returns {Object|String} HSE_LongerWin's shape, or "" for any other Spec.
HSE_LongerTake(Spec) {
	global HSE_LongerWin
	Win := HSE_LongerWin
	HSE_LongerWin := ""
	return IsObject(Win) and Win.Spec == Spec ? Win : ""
}

; Resolves a chain on the letters typed.
; @param Win {Object|String} What HSE_LongerTake returned.
; @param Plan {Func} () => the chain's net edit.
HSE_LongerOnLetters(Win, Plan) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	if !IsObject(Win)
		return Plan()
	PreviousCritical := Critical("On")
	Screen := HSE_Buffer, Boundary := HSE_StartIsWordBoundary
	HSE_Buffer := Win.Record.Raw, HSE_StartIsWordBoundary := Win.Record.Boundary
	try return Plan()
	finally {
		HSE_Buffer := Screen, HSE_StartIsWordBoundary := Boundary
		Critical(PreviousCritical)
	}
}

; The edit of a longer hotstring over a shorter one, as a chain's net edit: what the
; screen shows is erased, and the letters replaced before its own come back.
; @param Win {Object} What HSE_LongerTake returned.
; @param Replacement {String} Its resolved replacement.
; @param EndChar {String}
; @param Nbsp {Boolean} Whether a no-break space preceded the end character.
; @param CascadePlan {Object|String} Its own chain, or "".
; @returns {Object} A cascade plan, with Letters: what a Backspace undo gives back.
HSE_LongerPlan(Win, Replacement, EndChar, Nbsp, CascadePlan) {
	Record := Win.Record, Spec := Win.Spec
	Start := Win.Start - (IsObject(CascadePlan) ? CascadePlan.ExtraUnits : 0)
	First := Min(Record.Stable, Start)
	Kept := SubStr(Record.Raw, First + 1, Start - First)
	Again := SubStr(Record.Raw, First + 1, Record.Stable - First)
	Ends := (EndChar != "" ? 1 : 0) + (Nbsp ? 1 : 0)
	return {
		Replacement: Kept . (IsObject(CascadePlan) ? CascadePlan.Replacement : Replacement),
		ExtraUnits: StrLen(Record.Shown) + StrLen(Again) - _HSE_ExpansionStripUnits(Spec.Length, EndChar, Nbsp),
		ExtraCodepoints: _TextCodepointLength(Record.Shown) + _TextCodepointLength(Again)
			- _TextCodepointLength(Spec.Trigger) - Ends,
		FinalResult: IsObject(CascadePlan) ? CascadePlan.FinalResult
			: (Spec.HasOwnProp("FinalResult") and Spec.FinalResult),
		Kept: Kept,
		Letters: { Raw: Record.Raw, Boundary: Record.Boundary, Delete: StrLen(Record.Raw) - First,
			TriggerUnits: StrLen(Record.Raw) - First - StrLen(EndChar) - (Nbsp ? 1 : 0) }
	}
}

; Keeps the letters a committed expansion replaced, if a longer hotstring covers it.
; @param Spec {Object}
; @param Covered {Integer} Units of its trigger, its end character and a no-break space.
; @param BufferBefore {String} HSE_Buffer before the expansion was applied.
; @param BoundaryBefore {Boolean} HSE_StartIsWordBoundary before it.
; @param Effect {Object} The committed effect.
; @param Letters {Object|String} HSE_LongerPlan's, when it went over a shorter one.
HSE_LongerNote(Spec, Covered, BufferBefore, BoundaryBefore, Effect, Letters := "") {
	global HSE_LongerRecord, HSE_Buffer
	Record := HSE_LongerRecord
	HSE_LongerForget()
	if Effect.ClearAll
		return
	if !IsObject(Letters) and IsObject(Record) and Record.After == BufferBefore {
		; Something fired on the shorter one's text: only the screen changed.
		Left := StrLen(Record.Shown) - Effect.DeleteFromEnd
		Record.Shown := SubStr(Record.Shown, 1, Max(0, Left)) . Effect.InsertedText
		Record.Stable += Min(Left, 0), Record.After := HSE_Buffer
		HSE_LongerRecord := Record
		return
	}
	Raw := IsObject(Letters) ? Letters.Raw : BufferBefore
	Record := { Spec: Spec, Raw: Raw, Boundary: IsObject(Letters) ? Letters.Boundary : BoundaryBefore,
		Covered: Covered, Stable: StrLen(Raw) - (IsObject(Letters) ? Letters.Delete : Effect.DeleteFromEnd),
		Shown: Effect.InsertedText, After: HSE_Buffer }
	if Record.Stable >= 0 and _HSE_LongerPossible(Record)
		HSE_LongerRecord := Record
}
