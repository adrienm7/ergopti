; hotstrings/engine/matcher/match.ahk

; ==============================================================================
; MODULE: Hotstring Engine — Match Logic & Suffix Matching
; DESCRIPTION:
; Trigger-matching logic for the custom hotstring engine: collision precedence,
; the star (immediate) and end-char match paths, and the suffix-equality helper.
;
; FEATURES & RATIONALE:
; 1. A key that completes nothing costs one lookup of the last two characters,
;    whatever the size of the catalogue; an end character looks up the three
;    characters before it.
; 2. Otherwise both paths look up only the suffix lengths that a trigger with
;    these last three characters has, in by-trigger maps, never a whole bucket.
; 3. HSE_SuffixMatches: case-folded suffix equality used by the end-char path.
;
; Included by hotstrings/engine/matcher/engine_main.ahk.
; ==============================================================================




; ====================================================
; ====================================================
; ======= 1/ Match logic =============================
; ====================================================
; ====================================================

; Collision precedence between two candidate Specs of the SAME kind (both star,
; or both end-char). The higher Priority wins, even against a longer trigger;
; at equal priority the longest trigger wins; ties are broken by GroupOrder,
; then by lower Seq (first-registered) for a stable, deterministic result
; (maintainer decision 2026-12-04, the order of the shared Lua engine and the
; macOS registry). Returns true when Cand should replace Best.
_HSE_Beats(Cand, Best) {
		if (!IsObject(Best)) {
				return true
		}
		CandPrio := _HSE_SpecPriority(Cand)
		BestPrio := _HSE_SpecPriority(Best)
		if (CandPrio != BestPrio) {
				return CandPrio > BestPrio
		}
		if (Cand.Length != Best.Length) {
				return Cand.Length > Best.Length
		}
		; Guarded like Priority above. The preview's prefix-index entries are built
		; from the same TOML but carry only the fields the tooltip needs, so they
		; have no GroupOrder or Seq. Defaulting both makes this rule usable as the
		; SINGLE owner of collision precedence for the engine and the preview alike
		; — previously the preview carried its own copy, which had drifted to a
		; different Priority default and no GroupOrder/Seq tiebreak at all, so the
		; two could rank the same pair of triggers differently.
		CandGroup := Cand.HasOwnProp("GroupOrder") ? Cand.GroupOrder : 0
		BestGroup := Best.HasOwnProp("GroupOrder") ? Best.GroupOrder : 0
		if (CandGroup != BestGroup) {
				return CandGroup < BestGroup
		}
		CandSeq := Cand.HasOwnProp("Seq") ? Cand.Seq : 0
		BestSeq := Best.HasOwnProp("Seq") ? Best.Seq : 0
		return CandSeq < BestSeq
}

; The collision priority of a Spec. An entry with no Priority property gets the
; SOURCE DEFAULT, which is common. This used to read 50 — the personal tier — so
; a preview entry carrying no priority silently outranked a real common
; hotstring, and disagreed with the macOS comparator, which has always fallen
; back to PRIORITY_COMMON.
_HSE_SpecPriority(Spec) {
		global HSE_PRIORITY_COMMON
		return Spec.HasOwnProp("Priority") ? Spec.Priority : HSE_PRIORITY_COMMON
}

; Precedence for an end-char candidate against the current best, which may be a
; star match carried over from the star path. A star match yields to a STRICTLY
; higher priority, or at equal priority to a STRICTLY longer end-char trigger: a
; star trigger keeps a full tie. The shared Lua engine (end_beats_auto) and macOS
; apply the same rule. Among end-char candidates the full _HSE_Beats order
; (priority, length, GroupOrder, Seq) applies.
_HSE_EndCharBeats(Cand, Best, BestIsEndChar) {
		if (Best == "") {
				return true
		}
		if !BestIsEndChar {
				CandPrio := _HSE_SpecPriority(Cand)
				BestPrio := _HSE_SpecPriority(Best)
				if (CandPrio != BestPrio)
						return CandPrio > BestPrio
				return Cand.Length > Best.Length
		}
		return _HSE_Beats(Cand, Best)
}

; Case-folded lookup finds candidates, not a promise that their case policy
; accepts the typed suffix. A declined conform form must yield to an executable
; exact entry before priority/sequence arbitration, as the shared Lua engine does.
; The pure dispatch policy supplies eligibility without resolving replacements or
; calling user callbacks. Buf ends at the trigger body for both match paths.
_HSE_CaseConformAllows(Buf, Spec, ObservedLength := 0) {
		if !Spec.HasOwnProp("CaseConform") or !Spec.CaseConform
				return true
		MatchedLength := ObservedLength ? ObservedLength : Spec.Length
		if StrLen(Buf) < MatchedLength
				return false
		Typed := SubStr(Buf, -MatchedLength)
		Canonical := SubStr(Spec.Trigger, 1, MatchedLength)
		DoFire := true
		_HSE_ConformReplacement("", Typed, Canonical,
				Spec.HasOwnProp("ConformOneChar") and Spec.ConformOneChar, &DoFire)
		return DoFire
}

; Look for a trigger that fires given the just-typed char.
;
; Two paths, both scanned because they can both succeed; priority, then length,
; wins across them (_HSE_EndCharBeats):
;
;   STAR path — ``Spec.Star`` triggers (immediate). The trigger's last
;   char IS the just-typed char; the entire trigger must be a suffix of
;   HSE_Buffer. No end character is involved (HSE_LastEndChar stays "").
;
;   END-CHAR path — non-``Spec.Star`` triggers. Only attempted when the
;   just-typed char is a word terminator. The trigger's last char is the
;   char SITTING IN THE BUFFER one position before the just-typed char;
;   the trigger body must be a suffix of ``HSE_Buffer`` excluding its
;   final character. The end character (HSE_LastEndChar) is the just-typed
;   terminator — it will be backspaced and re-emitted by the dispatcher.
;
; Returns the matching Spec (_HSE_Beats order) or "" when nothing
; matches. Side-effect: HSE_LastEndChar is set to "" (star match) or to
; ``JustTypedChar`` (end-char match).
;
; TextIsClaimed: the previous key completed a final entry that changes nothing,
; so this end character must not hand that text to a lower entry.
; HSE_FinalNoOpFound reports that outcome for this call.
HSE_FindMatchAtEnd(JustTypedChar, TextIsClaimed := false) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_RegistryByLastChar
		global HSE_WORD_TERMINATORS, HSE_LastEndChar, HSE_TypoNbspStripped
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth
		global HSE_StarByTriggerCI, HSE_StarByTriggerCS
		global HSE_EndByTriggerCI, HSE_EndByTriggerCS
		global HSE_MAX_BUFFER_LEN, HSE_FinalNoOpFound

		HSE_FinalNoOpFound := false
		if (HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0) {
				return ""
		}

		HSE_TypoNbspStripped := false
		if (JustTypedChar == "") {
				return ""
		}

		; Most keys complete nothing. One lookup of the last two characters in the
		; immediate index says so, whatever the size of the catalogue, and the key
		; is answered before anything is copied. A unit of a surrogate pair that
		; belongs to a terminator is found in the set too, and takes the full path.
		Tail := SubStr(HSE_Buffer, -2)
		LengthsCI := "", LengthsCS := ""
		if HSE_StarByTriggerCI.Count and (HSE_StarByTriggerCI.LastTwoUnits.Has(StrLower(Tail)) or HSE_StarByTriggerCI.HasOneUnitTrigger)
				LengthsCI := _HSE_TriggerLengthsAt(HSE_StarByTriggerCI, StrLower(SubStr(HSE_Buffer, -3)))
		if HSE_StarByTriggerCS.Count and (HSE_StarByTriggerCS.LastTwoUnits.Has(Tail) or HSE_StarByTriggerCS.HasOneUnitTrigger)
				LengthsCS := _HSE_TriggerLengthsAt(HSE_StarByTriggerCS, SubStr(HSE_Buffer, -3))
		if !LengthsCI and !LengthsCS and !InStr(HSE_WORD_TERMINATORS, SubStr(Tail, -1), true) {
				HSE_LastEndChar := ""
				return ""
		}

		; Native Unicode packets may deliver high and low units separately. The
		; buffer owns both observations; only its complete final scalar can frame
		; END matching. A dead-key chunk still contributes its entire STAR suffix.
		JustTypedChar := _TextCompleteTailScalar(HSE_Buffer)
		if JustTypedChar == ""
				return ""
		BufLen := StrLen(HSE_Buffer)
		IsTerminator := InStr(HSE_WORD_TERMINATORS, JustTypedChar, true) > 0

		BestMatch := ""
		BestEndChar := ""

		; ── STAR path ──────────────────────────────────────────────────
		; A star trigger fires iff it equals some suffix of HSE_Buffer (the suffix
		; already ends in JustTypedChar, since that char was just appended). Only the
		; lengths some trigger with these last characters has are looked up, in
		; the by-trigger index. Every matching suffix is ranked by _HSE_Beats
		; (priority, then length, then GroupOrder and Seq), so the probe order decides
		; nothing. The CS map is probed before CI, as the exact-character bucket was.
		MaxSuffix := Min(BufLen, HSE_MAX_BUFFER_LEN)
		if LengthsCS
				_HSE_ConsiderStarTriggers(HSE_StarByTriggerCS, LengthsCS, HSE_Buffer, MaxSuffix, &BestMatch)
		if LengthsCI
				_HSE_ConsiderStarTriggers(HSE_StarByTriggerCI, LengthsCI, StrLower(HSE_Buffer), MaxSuffix, &BestMatch)

		; An immediate entry would fire on this letter, before the end character a
		; final entry of strictly higher priority is waiting for.
		if IsObject(BestMatch) and _HSE_FinalEndOutranks(BestMatch) {
				BestMatch := ""
				BestEndChar := ""
		}

		; ── END-CHAR path ──────────────────────────────────────────────
		; The trigger body is the buffer without the terminator just typed. It is
		; copied for a terminator only, never for the other keys.
		BodyBuf := ""
		if IsTerminator {
				BodyBuf := SubStr(HSE_Buffer, 1, BufLen - StrLen(JustTypedChar))
		}
		if (BodyBuf != "") and !TextIsClaimed {
				; ``:`` and ``;`` on the Ergopti Shift layer always arrive as
				; ``NNBSP + :``. The NNBSP lands in the buffer BEFORE the ``:``
				; end-char, so ``BodyBuf`` ends in ``…triggerNNBSP`` rather than
				; ``…trigger``: strip that trailing NNBSP/NBSP so matching sees
				; ``…trigger`` again (EffBody). A bare ``:`` or ``;`` ends a trigger
				; too, as on macOS, Linux and the shared engine (maintainer decision
				; HCD-2, 2026-11-21: the user is responsible for the hotstrings they
				; create, and no shipped catalogue rule misfires).
				IsTypoEndChar := (JustTypedChar == ":" or JustTypedChar == Chr(0x3B))
				EffBody := BodyBuf
				if IsTypoEndChar {
						LastOfBody := SubStr(BodyBuf, -1)
						if (LastOfBody == Chr(0x202F) or LastOfBody == Chr(0xA0)) {
								; Strip the nbsp so the trigger can match the actual body text.
								EffBody := SubStr(BodyBuf, 1, StrLen(BodyBuf) - 1)
								HSE_TypoNbspStripped := true
						}
				}
				; End-char matching is suffix equality just like star matching.
				; Probe the lengths these last characters can close in the
				; full-trigger indexes, rather than walking every same-tail candidate.
				BodyTail := SubStr(EffBody, -3)
				MaxSuffix := Min(StrLen(EffBody), HSE_MAX_BUFFER_LEN)
				if HSE_EndByTriggerCS.Count and Lengths := _HSE_TriggerLengthsAt(HSE_EndByTriggerCS, BodyTail)
						_HSE_ConsiderEndTriggers(HSE_EndByTriggerCS, Lengths, EffBody, EffBody, MaxSuffix, JustTypedChar, &BestMatch, &BestEndChar)
				if HSE_EndByTriggerCI.Count and Lengths := _HSE_TriggerLengthsAt(HSE_EndByTriggerCI, StrLower(BodyTail))
						_HSE_ConsiderEndTriggers(HSE_EndByTriggerCI, Lengths, StrLower(EffBody), EffBody, MaxSuffix, JustTypedChar, &BestMatch, &BestEndChar)
		}

		; The NBSP strip is a property of the END-CHAR candidate that consumed it, but
		; it is recorded above during candidate DISCOVERY — before any winner is known.
		; When the star path wins (BestEndChar stays ""), no NBSP was consumed by the
		; match, yet HSE_DispatchMatch and HSE_ApplyExpansion both add +1 to the
		; BackSpace count for this flag. That extra BackSpace deletes a character the
		; user typed BEFORE the trigger (typing a b Ê Shift+comma emitted "aU," rather
		; than "abU,"), and because both the emit and the buffer apply the same +1 the
		; internal state stayed consistent with the corrupted screen — no desync to
		; raise the alarm. Make the flag describe the WINNER, at the one point where
		; the winner is known.
		if (BestEndChar == "")
				HSE_TypoNbspStripped := false

		; Classify the winner's actual effect after arbitration: an identity rule
		; (`prochaine` > `prochaine`) is a MASK that wins with no edit and blocks
		; every lower entry, on the three OS (maintainer decision 2026-12-04), but
		; can normalize typed casing or consume a delimiter even when its
		; registered strings are identical.
		if _HSE_IsLiteralNoOp(BestMatch, HSE_Buffer, BestEndChar,
				HSE_TypoNbspStripped) {
				HSE_FinalNoOpFound := BestEndChar == ""
						and BestMatch.HasOwnProp("FinalResult") and BestMatch.FinalResult
				BestMatch := ""
				BestEndChar := ""
		}

		HSE_LastEndChar := BestEndChar
		return BestMatch
}

; Whether a final end-character entry of strictly higher priority, of any length
; (priority comes before length), also ends at the caret: it holds the immediate
; Star back. The shared Lua engine and macOS apply the same rule
; (final_end_outranks).
_HSE_FinalEndOutranks(Star) {
		global HSE_Buffer, HSE_MAX_BUFFER_LEN
		global HSE_EndByTriggerCI, HSE_EndByTriggerCS
		StarPriority := _HSE_SpecPriority(Star)
		MaxSuffix := Min(StrLen(HSE_Buffer), HSE_MAX_BUFFER_LEN)
		for Index in [HSE_EndByTriggerCS, HSE_EndByTriggerCI] {
				if !Index.Count
						continue
				Text := A_Index == 1 ? HSE_Buffer : StrLower(HSE_Buffer)
				Lengths := _HSE_TriggerLengthsAt(Index, SubStr(Text, -3))
				if !Lengths
						continue
				for Length in Lengths {
						if Length > MaxSuffix or !Index.Has(Suffix := SubStr(Text, -Length))
								continue
						for _, Spec in Index[Suffix] {
								if (Spec.HasOwnProp("FinalResult") and Spec.FinalResult
										and Spec.HasOwnProp("Priority") and Spec.Priority > StarPriority
										and _HSE_WordBoundaryAllows(HSE_Buffer, Spec)
										and _HSE_CaseConformAllows(HSE_Buffer, Spec))
										return true
						}
				}
		}
		return false
}

; Only a static text replacement can be classified without invoking user code.
; Compare against the actual typed suffix with the dispatcher's case policy;
; removed framing is an observable edit even when the text itself is unchanged.
_HSE_IsLiteralNoOp(Spec, Buffer, EndChar, TypoNbspStripped) {
		global HSE_CONSUMED_DELIMITERS
		if !IsObject(Spec) or !Spec.HasOwnProp("Replacement")
				or !(Spec.Replacement is String) or Spec.Replacement == ""
				or (Spec.HasOwnProp("RawCallback") and Spec.RawCallback)
				or (Spec.HasOwnProp("OnlyText") and !Spec.OnlyText)
				return false
		if TypoNbspStripped or (EndChar != "" and InStr(HSE_CONSUMED_DELIMITERS, EndChar, true))
				return false
		TriggerStart := StrLen(Buffer) - StrLen(EndChar) - Spec.Length + 1
		if TriggerStart < 1
				return false
		Typed := SubStr(Buffer, TriggerStart, Spec.Length)
		Replacement := Spec.Replacement
		if Spec.HasOwnProp("CaseConform") and Spec.CaseConform {
				DoFire := true
				Replacement := _HSE_ConformReplacement(Replacement, Typed, Spec.Trigger,
						Spec.HasOwnProp("ConformOneChar") and Spec.ConformOneChar, &DoFire)
				if !DoFire
						return false
		}
		return Replacement == Typed
}

; Offer the star triggers of Index that end the typed text.
; @param Index {Map} The CS or the CI star index.
; @param Lengths {Array} The lengths to look up (_HSE_TriggerLengthsAt).
; @param Text {String} HSE_Buffer in the case of the index's keys.
; @param MaxSuffix {Integer} The longest suffix that may be a trigger.
_HSE_ConsiderStarTriggers(Index, Lengths, Text, MaxSuffix, &BestMatch) {
		global HSE_Buffer
		for Length in Lengths {
				if Length > MaxSuffix or !Index.Has(Suffix := SubStr(Text, -Length))
						continue
				for _, Spec in Index[Suffix] {
						if (_HSE_CaseConformAllows(HSE_Buffer, Spec) and _HSE_Beats(Spec, BestMatch)
								and _HSE_WordBoundaryAllows(HSE_Buffer, Spec))
								BestMatch := Spec
				}
		}
}

; Offer the end-character triggers of Index that end the trigger body.
; @param Text {String} EffBody in the case of the index's keys.
_HSE_ConsiderEndTriggers(Index, Lengths, Text, EffBody, MaxSuffix, JustTypedChar, &BestMatch, &BestEndChar) {
		for Length in Lengths {
				if Length <= MaxSuffix and Index.Has(Suffix := SubStr(Text, -Length))
						_HSE_ConsiderEndSpecs(Index[Suffix], EffBody, JustTypedChar, &BestMatch, &BestEndChar)
		}
}

_HSE_ConsiderEndSpecs(Specs, EffBody, JustTypedChar, &BestMatch, &BestEndChar) {
		for _, Spec in Specs {
				if !_HSE_WordBoundaryAllows(EffBody, Spec) or !_HSE_CaseConformAllows(EffBody, Spec)
						continue
				if _HSE_StarTriggerCoversBody(EffBody, Spec, JustTypedChar)
						continue
				if _HSE_EndCharBeats(Spec, BestMatch, BestEndChar != "") {
						BestMatch := Spec
						BestEndChar := JustTypedChar
				}
		}
}

; Return true when a registered star trigger would shadow the given end-char
; Spec, taking the typed end character into account. Suppression only happens
; when EndChar itself is the character that would continue Spec.Trigger toward
; the star trigger — i.e. when (Spec.Trigger + EndChar) is a prefix of a
; registered star trigger. If the end char cannot extend the prefix (e.g. the
; user typed space but the star trigger continues with the magic key), the
; end-char match is NOT suppressed.
;
; Example: Spec.Trigger = "ia", star trigger "ia★" (magic key = F20) registered.
;   - EndChar = " " (space): HSE_StarPrefixSetCI["ia"] has no " " entry →
;     suppression is FALSE → "ia " fires and expands to "IA ".   ✓
;   - EndChar = F20 (magic key): HSE_StarPrefixSetCI["ia"] has F20 entry →
;     suppression is TRUE → end-char match yields to the star trigger "ia★". ✓
;
; Prefix and continuation lookups remain bounded; their candidates retain the
; word/case policy needed to prove the longer trigger is still completable.
_HSE_StarTriggerCoversBody(BodyBuf, Spec, EndChar) {
		global HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
		; Arbitration follows the STAR candidate's sensitivity, not the end
		; candidate's. A CI star can continue any cased end match. A CS star can
		; continue a CI end only when the text actually typed has its exact case.
		; Use that typed suffix instead of Spec.Trigger: a CI end's registered case
		; is not evidence of what is present in the buffer.
		TypedTrigger := SubStr(BodyBuf, -Spec.Length)
		LowerTrigger := StrLower(TypedTrigger)
		if _HSE_EligibleStarPrefix(HSE_StarPrefixSetCI, LowerTrigger,
				StrLower(EndChar), BodyBuf, EndChar, Spec.Length) {
				return true
		}
		return _HSE_EligibleStarPrefix(HSE_StarPrefixSetCS, TypedTrigger,
				EndChar, BodyBuf, EndChar, Spec.Length)
}

; A registered continuation is insufficient when its word scope or conform case
; already rejects the observed prefix. Do not invoke callbacks while incomplete.
_HSE_EligibleStarPrefix(Index, Prefix, NextChar, BodyBuf, EndChar, BodyLength) {
		if !Index.Has(Prefix) or !Index[Prefix].Has(NextChar)
				return false
		for _, StarSpec in Index[Prefix][NextChar] {
				if _HSE_WordBoundaryAllows(BodyBuf, StarSpec, BodyLength)
						and _HSE_CaseConformAllows(BodyBuf . EndChar, StarSpec,
								BodyLength + StrLen(EndChar))
						return true
		}
		return false
}

; Populate HSE_StarPrefixSetCI and HSE_StarPrefixSetCS with all strict prefixes
; of the given star-trigger Spec, recording for each prefix which character
; immediately follows it in this star trigger. Multiple star triggers can share
; the same prefix with different continuation characters — each is recorded.
; Called once per registration (cold path only).
_HSE_IndexStarPrefixes(Spec) {
		global HSE_StarPrefixSetCI, HSE_StarPrefixSetCS, HSE_MAX_BUFFER_LEN
		; Only an executable continuation may suppress a shorter end-char match.
		if (Spec.Length <= 1 or Spec.Length > HSE_MAX_BUFFER_LEN) {
				return
		}
		; Pick the target set and (for the case-insensitive path) lowercase the whole
		; trigger ONCE up front instead of StrLower-ing every prefix and next-char
		; inside the loop. Lowercasing commutes with substring for these triggers, so
		; the keys land byte-identical — this is a pure speedup of the magic-key boot
		; registration, which is the single heaviest category at startup (every star
		; trigger walks all its prefixes here). ``Set`` aliases the global Map by
		; reference, so inserts below mutate the real index.
		if Spec.CaseSensitive {
				TriggerText := Spec.Trigger
				Set := HSE_StarPrefixSetCS
		} else {
				TriggerText := StrLower(Spec.Trigger)
				Set := HSE_StarPrefixSetCI
		}
		; Build each successive prefix by appending one char rather than re-slicing
		; from position 1 each iteration (the old SubStr(Trigger, 1, i) was O(len^2)
		; in total characters copied per registration).
		Len := StrLen(TriggerText)
		Prefix := ""
		loop (Len - 1) {
				Prefix .= SubStr(TriggerText, A_Index, 1)
				; END arbitration queries a complete scalar, including a consumed pair.
				NextPosition := A_Index + 1
				NextChar := SubStr(TriggerText, NextPosition, _TextCodepointWidth(TriggerText, NextPosition, Len))
				if !Set.Has(Prefix) {
						Set[Prefix] := Map()
				}
				if !Set[Prefix].Has(NextChar)
						Set[Prefix][NextChar] := []
				Set[Prefix][NextChar].Push(Spec)
		}
}

; What the last characters of a text say about a by-trigger index. LastTwoUnits
; answers most keys; LengthsByTail names, for the last three UTF-16 units, the
; lengths worth a lookup, so a catalogue of any size keeps few of them. A trigger
; shorter than three units is filed under itself. They are properties of the index
; Map, not globals beside it: whoever replaces, saves or restores an index moves
; them too. A length no trigger has any more costs a lookup and hides nothing:
; entries are added, and a removal rebuilds the index from empty.
_HSE_NoteTriggerLength(Index, Key) {
		if !Index.HasOwnProp("LengthsByTail") {
				Index.LengthsByTail := Map()
				Index.LastTwoUnits := Map()
				Index.HasOneUnitTrigger := false
		}
		Length := StrLen(Key)
		if Length == 1
				Index.HasOneUnitTrigger := true
		Index.LastTwoUnits[SubStr(Key, -2)] := true
		Tail := SubStr(Key, -3)
		if !Index.LengthsByTail.Has(Tail) {
				Index.LengthsByTail[Tail] := [Length]
				return
		}
		Lengths := Index.LengthsByTail[Tail]
		for Known in Lengths {
				if Known == Length
						return
		}
		Lengths.Push(Length)
}

; The lengths a trigger of Index can have when the typed text ends in Tail.
; @param Index {Map} One of the four by-trigger indexes, not empty.
; @param Tail {String} The last three UTF-16 units, in the case of the index's keys.
; @returns {Array|String} "" when no trigger ends there.
_HSE_TriggerLengthsAt(Index, Tail) {
		Lengths := Index.LengthsByTail.Get(Tail, "")
		; The shorter tails are the triggers of one and two units.
		loop StrLen(Tail) - 1 {
				if Index.LengthsByTail.Has(SubStr(Tail, -A_Index))
						Lengths := Lengths ? [A_Index, Lengths*] : [A_Index]
		}
		return Lengths
}

; Insert one star Spec into the by-trigger index (incremental, O(1)). Keyed by
; the full trigger so HSE_FindMatchAtEnd can resolve a magic-key match with a
; handful of suffix lookups instead of scanning the whole magic-key bucket.
_HSE_IndexStarTrigger(Spec) {
		global HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_MaxStarTriggerLen
		if (Spec.Length > HSE_MaxStarTriggerLen) {
				HSE_MaxStarTriggerLen := Spec.Length
		}
		if Spec.CaseSensitive {
				Key := Spec.Trigger
				if !HSE_StarByTriggerCS.Has(Key) {
						HSE_StarByTriggerCS[Key] := []
						_HSE_NoteTriggerLength(HSE_StarByTriggerCS, Key)
				}
				HSE_StarByTriggerCS[Key].Push(Spec)
		} else {
				Key := StrLower(Spec.Trigger)
				if !HSE_StarByTriggerCI.Has(Key) {
						HSE_StarByTriggerCI[Key] := []
						_HSE_NoteTriggerLength(HSE_StarByTriggerCI, Key)
				}
				HSE_StarByTriggerCI[Key].Push(Spec)
		}
}

; Add one non-star trigger to its exact or lowercased full-trigger index.
_HSE_IndexEndTrigger(Spec) {
		global HSE_EndByTriggerCI, HSE_EndByTriggerCS, HSE_MaxEndTriggerLen
		if (Spec.Length > HSE_MaxEndTriggerLen)
				HSE_MaxEndTriggerLen := Spec.Length
		if Spec.CaseSensitive {
				if !HSE_EndByTriggerCS.Has(Spec.Trigger) {
						HSE_EndByTriggerCS[Spec.Trigger] := []
						_HSE_NoteTriggerLength(HSE_EndByTriggerCS, Spec.Trigger)
				}
				HSE_EndByTriggerCS[Spec.Trigger].Push(Spec)
		} else {
				Key := StrLower(Spec.Trigger)
				if !HSE_EndByTriggerCI.Has(Key) {
						HSE_EndByTriggerCI[Key] := []
						_HSE_NoteTriggerLength(HSE_EndByTriggerCI, Key)
				}
				HSE_EndByTriggerCI[Key].Push(Spec)
		}
}

; Rebuild the non-star full-trigger indexes from the live last-char registry.
_HSE_RebuildEndTriggerIndex() {
		global HSE_RegistryByLastChar, HSE_EndByTriggerCI, HSE_EndByTriggerCS, HSE_MaxEndTriggerLen
		HSE_EndByTriggerCI := Map()
		HSE_EndByTriggerCS := Map()
		HSE_MaxEndTriggerLen := 0
		for _, Bucket in HSE_RegistryByLastChar {
				for _, Spec in Bucket {
						if !Spec.Star
								_HSE_IndexEndTrigger(Spec)
				}
		}
}

; Rebuild the by-trigger index from the current HSE_StarSpecs. Used after a
; group toggle splices the star set (HSE_DisableGroup), mirroring how the star
; prefix sets are rebuilt there — HSE_StarSpecs is the single source of truth.
_HSE_RebuildStarTriggerIndex() {
		global HSE_StarSpecs, HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_MaxStarTriggerLen
		HSE_StarByTriggerCI := Map()
		HSE_StarByTriggerCS := Map()
		HSE_MaxStarTriggerLen := 0
		for _, S in HSE_StarSpecs {
				_HSE_IndexStarTrigger(S)
		}
}


; Word-boundary gate. The char immediately preceding the matched suffix
; must be either absent (start of buffer — falls back to the
; HSE_StartIsWordBoundary flag) or a word terminator. ``Spec.InWord``
; (the AHK ``?`` flag) bypasses the check entirely.
_HSE_WordBoundaryAllows(Buf, Spec, ObservedLength := 0) {
		global HSE_StartIsWordBoundary
		; « Je tape aussi en »: every candidate of the three paths (firing, preview,
		; cascade) passes this gate, so a language-blocked entry is refused here and
		; a lower one can still win (hotstrings/engine/catalogue/language_conflicts.ahk).
		; hotstrings.personal_only_apps: a pack entry is out there the same way.
		; A language-blocked one passes where the sentence is in another language
		; (sentence_language.ahk).
		MatchedLength := ObservedLength ? ObservedLength : Spec.Length
		if _HSE_BlockedHere(Spec) and !_HSE_SentenceReleases(Buf, Spec, MatchedLength)
				return false
		; HSE_WORD_BOUNDARIES, not HSE_WORD_TERMINATORS. A quote does not terminate
		; a trigger body but it does open a word, and the preview anchors on exactly
		; this set — gating on the narrower terminator set is what made a quote-opened
		; word preview an expansion the engine then refused.
		Boundaries := _HSE_WordBoundarySet()
		if Spec.InWord {
				; Repeat triggers (x★ → xx) require that the char being repeated is at
				; least the 2nd letter of the current word — i.e. the char immediately
				; before it in the buffer must itself be a non-terminator. Without this
				; guard "c★" would fire at the start of a word (buffer = "c★"), where
				; the repeat is meaningless and the user likely intended a text-expansion.
				if (Spec.HasOwnProp("IsRepeat") and Spec.IsRepeat) {
						; Trigger is "x★": body char sits at BeforeLen, its predecessor at BeforeLen-1.
						BeforeLen := StrLen(Buf) - MatchedLength
						if (BeforeLen < 1) {
								return false
						}
						PredStart := _TextCodepointStart(Buf, BeforeLen)
						PredChar := _TextCompleteTailScalar(SubStr(Buf, PredStart, BeforeLen - PredStart + 1))
						; Same set as the expansion branch below, tested in the opposite
						; direction — that is the point. A repeat needs the predecessor to
						; be mid-word; an expansion needs it to be a boundary. Reading two
						; DIFFERENT sets here let one character satisfy both at once, so a
						; quote blocked the expansion and licensed the doubling that
						; replaced it.
						return PredChar != "" && !_HSE_CharOpensWord(PredChar, Boundaries)
				}
				return true
		}
		BeforeLen := StrLen(Buf) - MatchedLength
		if (BeforeLen >= 1) {
				BeforeStart := _TextCodepointStart(Buf, BeforeLen)
				BeforeChar := _TextCompleteTailScalar(SubStr(Buf, BeforeStart, BeforeLen - BeforeStart + 1))
				return _HSE_CharOpensWord(BeforeChar, Boundaries)
		}
		return HSE_StartIsWordBoundary
}

; Whether a word starts right after Ch. A word-only trigger is refused only
; after a word character, the rule macOS and Linux share (HSE_IsWordChar), so
; "=", "-", "(" and every other ASCII symbol open a word; the boundary set
; (terminators, quotes, the user's own delimiters) opens one too. Requiring the
; boundary set alone refused "(teh" and a personal "(" typed after "=" on Windows.
; @param Ch {String} One complete character, "" when unknown.
; @param Boundaries {String} The value of _HSE_WordBoundarySet().
; @returns {Boolean}
_HSE_CharOpensWord(Ch, Boundaries) {
		; Case-sensitive: a boundary letter must not also claim its other case.
		return Ch != "" && (InStr(Boundaries, Ch, true) > 0 || !HSE_IsWordChar(Ch))
}

; One derivation for the matcher and preview, memoized by its exact inputs.
; Comparing the live delimiter string avoids requiring every writer to remember
; a refresh. The catalogue owns stable entry maps: updateMagicKey replaces the
; star entry's chars, so retain that entry, never its old chars array. A new
; catalogue is discovered once; ordinary keystrokes never copy its full list.
; The Unicode magic slot is a completion selector, not punctuation opening
; another word. ASCII magic slots retain their punctuation role.
_HSE_WordBoundarySet() {
		global HSE_WORD_TERMINATORS, HOTSTRINGS_QUOTE_WORD_BOUNDARIES, HSE_Terminators
		static Cache := 0
		Catalogue := IsSet(HSE_Terminators) ? HSE_Terminators : 0
		if Cache is Object && Cache.Catalogue == Catalogue {
				MagicEntry := Cache.MagicEntry
		} else {
				MagicEntry := 0
				if Catalogue is Object {
						for Entry in Catalogue.all() {
								if Entry["key"] == "star" {
										MagicEntry := Entry
										break
								}
						}
				}
		}
		MagicChars := ""
		if MagicEntry is Map
				for Char in MagicEntry["chars"]
						if Ord(Char) > 127
								MagicChars .= Char
		if Cache is Object && Cache.Catalogue == Catalogue
				&& Cache.Words == HSE_WORD_TERMINATORS
				&& Cache.Quotes == HOTSTRINGS_QUOTE_WORD_BOUNDARIES
				&& Cache.MagicChars == MagicChars
				return Cache.Boundaries
		Boundaries := HSE_WORD_TERMINATORS . HOTSTRINGS_QUOTE_WORD_BOUNDARIES
		if MagicEntry is Map
				for Char in MagicEntry["chars"]
						if Ord(Char) > 127
								Boundaries := StrReplace(Boundaries, Char, "", true)
		Cache := { Catalogue: Catalogue, MagicEntry: MagicEntry,
				Words: HSE_WORD_TERMINATORS, Quotes: HOTSTRINGS_QUOTE_WORD_BOUNDARIES,
				MagicChars: MagicChars, Boundaries: Boundaries }
		return Boundaries
}





; =====================================================
; =====================================================
; ======= 2/ Suffix matching =========================
; =====================================================
; =====================================================

; Return true when Trigger is the suffix of Buffer (case-folded if
; CaseSensitive is false). Empty triggers never match.
HSE_SuffixMatches(Buffer, Trigger, CaseSensitive) {
		if (Trigger == "") {
				return false
		}
		BufLen := StrLen(Buffer)
		TrgLen := StrLen(Trigger)
		if (TrgLen > BufLen) {
				return false
		}
		BufSuffix := SubStr(Buffer, BufLen - TrgLen + 1)
		if CaseSensitive {
				return BufSuffix == Trigger
		}
		return StrLower(BufSuffix) == StrLower(Trigger)
}

; Whether a candidate is out in the window in front: its languages are typed
; there, or it is not the user's own where only those run.
; @param Spec {Object}
; @returns {Boolean}
_HSE_BlockedHere(Spec) {
		global HSE_PersonalOnly
		return _HSE_LanguageBlocks(Spec) or (HSE_PersonalOnly and !HotstringSpecIsPersonal(Spec))
}

; Whether a blocked candidate may act all the same: only its languages keep it
; out, and the sentence before it is in another one.
; @param Buf {String} The text that ends with the trigger.
; @param Spec {Object}
; @param MatchedLength {Integer} The trigger's length in Buf.
; @returns {Boolean}
_HSE_SentenceReleases(Buf, Spec, MatchedLength) {
		global HSE_PersonalOnly
		if HSE_PersonalOnly and !HotstringSpecIsPersonal(Spec)
				return false
		return SentenceLanguage_Releases(SubStr(Buf, 1, StrLen(Buf) - MatchedLength), Spec.ConflictMask)
}

; Whether a candidate is out for the languages in force: its ConflictMask (only
; a tagged entry has one) meets the mask of the window in front.
_HSE_LanguageBlocks(Spec) {
		if !Spec.HasOwnProp("ConflictMask")
				return false
		State := LanguageConflicts_MatchState()
		if !State.resolve
				return false
		Hwnd := DllCall("GetForegroundWindow", "Ptr")
		if Hwnd != State.hwnd
				State.mask := State.resolve.Call(Hwnd), State.hwnd := Hwnd
		return (Spec.ConflictMask & State.mask) != 0
}

#Include %A_LineFile%\..\..\expander\sentence_language.ahk
