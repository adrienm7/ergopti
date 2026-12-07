; hotstrings/engine/matcher/builder.ahk

; ==============================================================================
; MODULE: Hotstring Engine — Builders & Text Helpers
; DESCRIPTION:
; Public hotstring factory functions (CreateHotstring, CreateCaseSensitiveHotstrings,
; CreateRawCallbackHotstring), the hot-path dispatcher (_HotstringDispatch),
; and shared text utilities (StrTitle, GenerateUppercaseVariants, GetLastSentCharacterAt).
;
; Included by hotstrings/engine/matcher/engine.ahk after the send primitives section.
; ==============================================================================





; ============================================
; ============================================
; ======= 1/ Hotstring builders & core =======
; ============================================
; ============================================

; Resolve the collision priority to register a hotstring at, for the case where
; the caller did NOT pass an explicit ``Priority`` in its options. The hand loader
; (LoadHotstringsSection) always passes the fully resolved cascade value
; (individual > section > file > source) and never reaches here. The GENERATED-loader
; path only carries Category/Section, so fold in the section/file/source override
; cascade via HotstringsResolve so the ~3000 bundled hotstrings honour a user's
; per-section priority override instead of always landing at the common tier (10).
; HotstringsConfigInit runs long before RegisterAllHotstrings, so the override file
; is loaded here; HotstringsResolve is memoised per (category, section) so this stays
; cheap across thousands of entries. Falls back to HSE_PRIORITY_COMMON when no
; category context is available. NB: takes Category/Section, NOT the options Map —
; callers omit ``options`` entirely (declared ``options := unset``), and passing an
; unset variable as an argument throws UnsetError at the call site in AHK v2, so the
; ``IsSet(options)`` guard MUST live in the caller, never in a parameter here.
_HSE_ResolveRegistrationPriority(Category, Section) {
		global HSE_PRIORITY_COMMON
		if (Category != "") {
				Resolved := HotstringsResolve(Category, Section)
				if (Resolved.HasOwnProp("Priority") and Resolved.Priority != "") {
						return Resolved.Priority
				}
		}
		return HSE_PRIORITY_COMMON
}

; Public hotstring factory. The Map-based options API is kept because this
; runs once at startup (cold path); internally the options are decomposed
; into positional booleans AND the per-firing string ``BackSpaceSeq`` is
; pre-computed so the hot-path dispatcher ``_HotstringDispatch`` never has
; to run ``StrLen`` or concatenate on every keystroke.
CreateHotstring(Flags, Abbreviation, Replacement, options := unset) {
		OnlyText := (IsSet(options) and options.Has("OnlyText")) ? options["OnlyText"] : True
		FinalResult := (IsSet(options) and options.Has("FinalResult")) ? options["FinalResult"] : False
		TimeActivationSeconds := (IsSet(options) and options.Has("TimeActivationSeconds")) ? options[
				"TimeActivationSeconds"] : 0
		IsRepeat := (IsSet(options) and options.Has("IsRepeat")) ? options["IsRepeat"] : False
		Category := (IsSet(options) and options.Has("Category")) ? options["Category"] : ""
		Section  := (IsSet(options) and options.Has("Section"))  ? options["Section"]  : ""
		; Marks a mapping whose trigger AND replacement are the user's own secrets
		; (the personal-info @ family, the phone / SSN / IBAN prefixes). It travels
		; ON the Spec because the fire happens far from here and the metrics sink
		; cannot look the answer up again — see _MakeHotstringMeta.
		IsPrivate := (IsSet(options) and options.Has("IsPrivate")) ? options["IsPrivate"] : False
		; An explicit Priority (passed by the hand loader) always wins; otherwise resolve
		; the override cascade from Category/Section. The IsSet(options) guard MUST be here
		; — passing the unset ``options`` variable into the helper would throw UnsetError.
		Priority := (IsSet(options) and options.Has("Priority"))
				? options["Priority"]
				: _HSE_ResolveRegistrationPriority(Category, Section)

		; HSE_DispatchMatch fires via Spec.Replacement, so the per-spec callback closure
		; is only needed when a test has installed _HotstringRegistrar (it records and may
		; invoke it). In production (Rec == 0) we skip building the closure and the
		; ":flags:B0O:abbrev" string — both pure boot-time waste. The ternaries
		; short-circuit, so neither is constructed unless a recorder is present.
		Rec := _HotstringRegistrar
		EndsWithMagic := InStr(Flags, "*") > 0
		Meta := _MakeHotstringMeta(Replacement, Abbreviation, OnlyText, FinalResult,
				TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate,
				(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
				(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset,
				EndsWithMagic)
		; Personal-info previews must render the value snapshot carried by the
		; registered Spec, not re-read the mutable PersonalInformation Map.  The
		; editor publishes that Map before its terminal Reload, so a second read in
		; the preview otherwise advertises the NEW value while this Spec still emits
		; the OLD one.  Keep this generic: the builder only transports optional
		; display metadata and does not learn which fields are personal.
		if (IsSet(options) and options.Has("PreviewFields")
				and options["PreviewFields"] is Array) {
			Meta.PreviewFields := options["PreviewFields"].Clone()
		}
		if (IsSet(options) and options.Has("PreviewValues")
				and options["PreviewValues"] is Array) {
			Meta.PreviewValues := options["PreviewValues"].Clone()
		}
		_HSE_WithPreviewOutput(Meta, IsSet(options) ? options.Get("PreviewOutput", "") : "",
				IsSet(options) ? options.Get("Action", 0) : 0, IsSet(options) ? options.Get("Template", 0) : 0,
				IsSet(options) ? options.Get("ConflictMask", 0) : 0, IsSet(options) ? options.Get("SourceTrigger", "") : "")
		_RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags), Abbreviation,
				Rec ? (":" Flags "B0O:" Abbreviation) : "",
				Rec ? _MakeHotstringCallback(Replacement, Abbreviation, OnlyText, FinalResult, TimeActivationSeconds, Category, Section, IsPrivate, EndsWithMagic) : 0,
				Meta
		)
}

; Register a "raw callback" hotstring: the callback does ALL of its own
; conditional, variable-length sending/backspacing and returns an { Ok, Bs, Ins }
; transaction. Ok is true only after output succeeds; Bs chars are then removed
; from the buffer's right and Ins is appended for HSE resync. See
; _HSE_DispatchRawCallback. Used by the formerly-native E-circumflex
; deadkey + "..." ellipsis so no AHK-native Hotstring() (hence no A_InputLevel
; dependency) remains. The B0O flag suffix matches CreateHotstring: the engine
; never auto-backspaces — the callback owns the screen edit.
CreateRawCallbackHotstring(Flags, Abbreviation, Callback, options := unset) {
		TimeActivationSeconds := (IsSet(options) and options.Has("TimeActivationSeconds")) ? options["TimeActivationSeconds"] : 0
		Category := (IsSet(options) and options.Has("Category")) ? options["Category"] : ""
		Section  := (IsSet(options) and options.Has("Section"))  ? options["Section"]  : ""
		Priority := (IsSet(options) and options.Has("Priority"))
				? options["Priority"]
				: _HSE_ResolveRegistrationPriority(Category, Section)
		; The callback IS the dispatch here (HSE_DispatchMatch routes RawCallback specs
		; to it), so it is always passed; only the recorder string is gated on Rec.
		Rec := _HotstringRegistrar
		Meta := { RawCallback: true, TimeActivationSeconds: TimeActivationSeconds, PrevCharKey: HSE_TimeGateReferenceChar(Abbreviation, InStr(Flags, "*") > 0), Category: Category, Section: Section, Priority: Priority }
		if IsSet(options) && options.Has("SupportsPreparation") {
			SupportsPreparation := options["SupportsPreparation"]
			if !(SupportsPreparation is Integer) || (SupportsPreparation != false && SupportsPreparation != true)
				throw TypeError("Raw callback preparation support must be Boolean.")
			if SupportsPreparation
				Meta.SupportsPreparation := true
		}
		if (IsSet(options) and options.Has("Group"))
				Meta.group := options["Group"]
		if (IsSet(options) and options.Has("PersonalSource"))
				Meta.PersonalSource := PersonalFileDescriptorCopy(options["PersonalSource"])
		_RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags), Abbreviation,
				Rec ? (":" Flags "B0O:" Abbreviation) : "",
				Callback, Meta
		)
}

; Build the dispatch-metadata object HSE_DispatchMatch consumes. Kept next
; to the callback factory so the two stay in lockstep — every field used
; by the dispatcher has a clear origin in the original options dict.
; Priority defaults to 10 here — the literal mirrors HSE_PRIORITY_COMMON, which
; an AHK v2 default-parameter expression cannot reference. Both callers
; (CreateHotstring / CreateCaseSensitiveHotstrings) always pass the resolved
; value, so this default only guards a hypothetical third caller.
;
; ``IsPrivate`` rides on the Spec rather than being recomputed at the sink: the
; fire paths see a matched Spec and a typed buffer, never the personal_info
; field the value came from, so a sink that tried to decide for itself would be
; guessing from the text. HSE_Register copies every Meta field onto the Spec, so
; the flag reaches HSEMatch.IsPrivate at each of the three fire paths.
_MakeHotstringMeta(Replacement, Abbreviation, OnlyText, FinalResult, TimeActivationSeconds, IsRepeat := false, Category := "", Section := "", Priority := 10, IsPrivate := false, Group := unset, PersonalSource := unset, EndsWithMagic := false) {
		Meta := {
				Replacement: Replacement,
				Trigger: Abbreviation,
				Length: StrLen(Abbreviation),
				OnlyText: OnlyText,
				FinalResult: FinalResult,
				TimeActivationSeconds: TimeActivationSeconds,
				PrevCharKey: HSE_TimeGateReferenceChar(Abbreviation, EndsWithMagic),
				IsRepeat: IsRepeat,
				Category: Category,
				Section: Section,
				Priority: Priority,
				IsPrivate: IsPrivate ? true : false
		}
		; Provenance need not change activation ownership: personal packs retain
		; their explicit default group while named/absent owners keep native semantics.
		if IsSet(Group)
				Meta.group := Group
		if IsSet(PersonalSource)
				Meta.PersonalSource := PersonalFileDescriptorCopy(PersonalSource)
		return Meta
}

; Carries the text an output with keys types, for the preview: the Replacement of
; such an output is a Send string the bubble cannot show. An output of keys alone
; types nothing, so it keeps no row. Also carries the action fields of an action
; entry (HSE_ActionEntryFields), which the dispatcher runs after the edit, and
; the compiled template of a template entry (HsTplAdmitEntry), which the
; dispatcher hands to its run instead of typing the Replacement.
; @param Meta {Object} The dispatch metadata.
; @param PreviewOutput {String} The typed text, "" when there is none.
; @param Action {Map|Integer} The entry's action fields, 0 for a text entry.
; @param Template {Map|Integer} The compiled template, 0 for any other entry.
; @param ConflictMask {Integer} The languages in which a word fires the entry
;   (LanguageConflicts_TagMask); 0 for an untagged entry, which then has no
;   ConflictMask property and costs _HSE_LanguageBlocks one property test.
; @param SourceTrigger {String} A bundled entry's trigger as written in the
;   catalogue, which names it in hotstrings.disabled_entries; "" otherwise.
; @returns {Object} Meta.
_HSE_WithPreviewOutput(Meta, PreviewOutput, Action := 0, Template := 0, ConflictMask := 0, SourceTrigger := "") {
		if ConflictMask
				Meta.ConflictMask := ConflictMask
		if SourceTrigger != ""
				Meta.SourceTrigger := SourceTrigger
		if PreviewOutput != ""
				Meta.PreviewOutput := PreviewOutput
		if IsObject(Action)
				Meta.EntryAction := Action
		if IsObject(Template)
				Meta.EntryTemplate := Template
		return Meta
}

; Builds the per-keystroke callback for a single hotstring variant. Computes
; ``BackSpaceSeq`` / ``PrevCharKey`` once at registration time and closes
; over both plus the positional option booleans. Each call produces a fresh
; closure with its own captures — safe to call in a loop over variants.
_MakeHotstringCallback(Replacement, Abbreviation, OnlyText, FinalResult, TimeActivationSeconds, Category := "", Section := "", IsPrivate := false, EndsWithMagic := false) {
		BackSpaceSeq := "{BackSpace " . _TextCodepointLength(Abbreviation) . "}"
		AbbreviationLen := StrLen(Abbreviation)
		PrevCharKey := HSE_TimeGateReferenceChar(Abbreviation, EndsWithMagic)
		return (*) => _HotstringDispatch(Replacement, A_EndChar, BackSpaceSeq, PrevCharKey, OnlyText, FinalResult,
				TimeActivationSeconds, AbbreviationLen, Abbreviation, Category, Section, IsPrivate)
}

; Hot path — runs on every hotstring firing. ``BackSpaceSeq`` and
; ``PrevCharKey`` are pre-computed at registration time so this function
; does zero allocation / string work before dispatching the three sends.
_HotstringDispatch(Replacement, EndChar, BackSpaceSeq, PrevCharKey, OnlyText, FinalResult, TimeActivationSeconds, AbbreviationLen := 0, Trigger := "", Category := "", Section := "", IsPrivate := false) {
		if IsTimeActivationExpired(PrevCharKey, TimeActivationSeconds) {
				return false
		}
		; Yield to a longer registered trigger that covers the same suffix.
		; AHK native dispatches the most-recently-registered hotstring when two
		; triggers overlap (e.g. "t★" fires before "dt★" because the repeat
		; section is registered last). HSE_LastMatch holds the longest match
		; found by HSE_FeedChar on the same keystroke — if it is longer than our
		; abbreviation, a better callback will fire (or already fired): abort.
		if (AbbreviationLen > 0 and HSE_LastMatch != ""
				and HSE_LastMatch.HasOwnProp("Length")
				and HSE_LastMatch.Length > AbbreviationLen) {
				return false
		}
		; Allow Replacement to be a zero-argument callable — resolved at fire time
		; so dynamic values (dates, live data) are computed on each keystroke.
		if HasMethod(Replacement)
				Replacement := Replacement()

		; Mute the prefix watcher's InputHook for the duration of the send burst.
		; SendEvent re-injects characters that the hook would otherwise observe
		; in pass-through mode, polluting the buffer with our own replacement
		; (typing ``ct`` then ★ would surface a ``Taïwan`` preview right after
		; the expansion because ``c'était`` ends with ``tai``). The release is
		; deferred via SetTimer so any character still queued in the OS message
		; loop is silently dropped before observation resumes.
		if IsSet(PrefixWatcherSuppress) {
				try PrefixWatcherSuppress(true)
		}

		; Tag the backspace+replacement burst as synthetic so the keystats keeps
		; it out of the manual `chars` count and attributes the resulting n-grams
		; to the hotstring source (esrc). Released on the same deferred timer as
		; the prefix-watcher suppression so it covers the OS message-loop flush.
		;
		; IsPrivate travels with it: the sends below are observed by the
		; keystats's InputHook character by character, so without the flag the
		; typing row keeps the replacement this path redacts from the fire row.
		SyntheticOwner := 0
		try SyntheticOwner := KL_MarkSynthetic("hotstring", IsPrivate)

		Fired := false
		try {
				; Nested so the whole output runs inside _HSE_SendWithAltGrUp, which
				; lifts a Kana-style layout's AltGr for it; returns the send verdict.
				SendOutput() {
						isNotepad := false
						try isNotepad := OutputHostTakesTextByPaste(OutputHostResolve())
						if isNotepad {
								; Windows 11 Notepad mis-handles hotstrings (Windows bug, not AHK),
								; so we route replacement through the clipboard. Keep the erase and
								; Ctrl+V in one SendInput transaction: a separate SendEvent erase lets
								; a physical key interleave before the clipboard paste.
								_HsNotepadCritical := Critical("On")
								try Pasted := SendInstant(Replacement . EndChar, BackSpaceSeq)
								finally Critical(_HsNotepadCritical)
								return Pasted
						} else if FinalResult {
								if !SendFinalResult(BackSpaceSeq, False)
										return false
								if !SendFinalResult(Replacement, OnlyText)
										return false
								return SendFinalResult(EndChar, False)
						}
						if !SendNewResult(BackSpaceSeq, False, false)
								return false
						if !SendNewResult(Replacement, OnlyText)
								return false
						return SendNewResult(EndChar, False)
				}
				Fired := _HSE_SendWithAltGrUp(SendOutput)
		}
		finally {
				; 60 ms is enough margin for the OS to flush the SendEvent bursts
				; into the InputHook before observation resumes. Tested against the
				; longest replacements we ship (~30 chars) and against the Notepad
				; clipboard path which is slower than the direct event injection.
				if IsSet(PrefixWatcherSuppress) {
						if Fired
								SetTimer((*) => PrefixWatcherSuppress(false), -TimingsGet("hotstrings", "synthetic_clear_ms"))
						else
								PrefixWatcherSuppress(false)
				}
				; Release the synthetic flag on the same flush window — clearing it
				; inline would let trailing replacement keystrokes look manual.
				if Fired
						SetTimer((*) => KL_ClearSynthetic(SyntheticOwner), -TimingsGet("hotstrings", "synthetic_clear_ms"))
				else
						KL_ClearSynthetic(SyntheticOwner)
		}
		; Notify the WPM widget for end-char fires only — star (immediate) fires
		; are already logged by the prefix watcher via HSE_DispatchMatch.
		;
		; Queued, not called inline: this is the hot path, it runs on the keystroke
		; thread inside the 60 ms suppress window armed just above, and
		; KL_LogHotstring is a buffer flush plus a JSONL append plus WPM pushes. A
		; disk spike there swallows the next physical keys. The direct call below is
		; kept only as the fallback for contexts where the prefix watcher — which
		; owns the queue — is not loaded (tools/, standalone tests).
		if Fired and (EndChar != "") and (Trigger != "") and (Category != "") {
				repl_str := HasMethod(Replacement) ? "" : Replacement
				if IsSet(_HSE_QueueFireLog) {
						try _HSE_QueueFireLog(Trigger, repl_str, "endchar", Category, Section, IsPrivate)
				} else if IsSet(KL_LogHotstring) {
						try KL_LogHotstring(Trigger, repl_str, "endchar", "", Category, Section, IsPrivate)
				} else if IsSet(WPMWidget_Push) {
						repl_len := HasMethod(Replacement) ? 1 : StrLen(repl_str)
						try WPMWidget_Retract(StrLen(Trigger))
						Loop repl_len
								try WPMWidget_Push(true, false, false, Category, Section)
				}
		}
		return Fired
}

; Optional observed ticks preserve the live default while allowing exact deadline replay.
IsTimeActivationExpired(PreviousCharacter, OptionTimeActivationSeconds, NowTick := unset) {
		; Don't activate the hotstring if taped too slowly
		Now := IsSet(NowTick) ? NowTick : A_TickCount
		if OptionTimeActivationSeconds > 0 {
				if !TickTryDurationMsFromSeconds(
						OptionTimeActivationSeconds, &ActivationDurationMs)
						return True
				; Fail CLOSED: a missing timestamp means we cannot prove the prior char
				; was typed recently (it may have been pruned by LAST_SENT_KEY_TIME_MAX_AGE_MS
				; after a long pause), so the time gate must treat it as expired rather
				; than defaulting to "now" — which would let a deliberately-paused trigger
				; fire as if it had just been typed.
				if !LastSentCharacterKeyTime.Has(PreviousCharacter) {
						return True
				}
				CharacterSentTime := LastSentCharacterKeyTime[PreviousCharacter]
				if (TickElapsed64(CharacterSentTime, Now) > ActivationDurationMs) {
						return True
				}
		}
		return False
}

; SINGLE SOURCE OF TRUTH for the TOML `is_case_sensitive` flag -> registrar
; mapping. Generator semantics (documented at registry.ahk:132):
;   is_case_sensitive = not case_sensitive
;   TRUE  -> register the literal trigger only          -> CreateHotstring
;   FALSE -> register the whole cased family (conform)  -> CreateCaseSensitiveHotstrings
;
; Every loader MUST route through this instead of open-coding the branch. There
; used to be four open-coded copies and two of them (LoadHotstringsSection and
; LoadExtTomlFile) had drifted into the OPPOSITE meaning — so the same personal
; or extension entry registered a different casing family depending on whether it
; came from boot or from a live editor save, and the preview index disagreed with
; the engine in both directions. Bundled categories always short-circuit into the
; cache registrar, so only the two least-covered paths were affected.
HSE_RegisterFromTomlFlags(IsCaseSensitive, Flags, Trigger, Output, Options) {
		; A TOML output is the grammar of send_input_parameter.ahk, which every loader
		; reaches through here: with no answer from them the factories default to
		; OnlyText = true, and {Text} typed {Left} and {U+27C3} as characters. A caller
		; that names OnlyText has already decided what its output is.
		if (!Options.Has("OnlyText") and RegExMatch(Output, "[{`r`n`t]")) {
				Parsed := SendKeysParseOutput(Output)
				if Parsed["has_keys"] {
						Options := Options.Clone()
						Options["OnlyText"] := false
						Options["PreviewOutput"] := Parsed["text"]
						Output := SendKeysOutputPayload(Parsed)
				} else {
						Output := Parsed["text"]
				}
		}
		if IsCaseSensitive {
				CreateHotstring(Flags, Trigger, Output, Options)
				; The literal family gets the same no-break space variants as the cased
				; one (HSE-003, see CreateCaseSensitiveHotstrings).
				for SpaceVariant in HSE_NoBreakSpaceVariants(Trigger)
						CreateHotstring(Flags, SpaceVariant, Output, Options)
				return
		}
		CreateCaseSensitiveHotstrings(Flags, Trigger, Output, Options)
}

; Returns the no-break (U+00A0) and narrow no-break (U+202F) forms of a trigger
; with an inner space, or none for a trigger without one or starting with a space
; (a word-boundary guard keeps its own), as macOS add_with_space_variants.
; @param Trigger {String} The trigger as written.
; @returns {Array} Zero or two variant triggers.
HSE_NoBreakSpaceVariants(Trigger) {
		FirstUnit := SubStr(Trigger, 1, 1)
		if !InStr(Trigger, " ") || FirstUnit == " " || FirstUnit == Chr(0xA0) || FirstUnit == Chr(0x202F)
				return []
		return [StrReplace(Trigger, " ", Chr(0xA0)), StrReplace(Trigger, " ", Chr(0x202F))]
}

CreateCaseSensitiveHotstrings(Flags, Abbreviation, Replacement, options := unset) {
		; A no-break space typed inside a trigger counts as a space (maintainer
		; decision HSE-003, 2026-11-12, as macOS add_with_space_variants and the
		; shared engine): « la » + U+00A0 + « notre » fires « la nôtre ». A trigger
		; starting with a space is a word-boundary guard and keeps its own.
		for SpaceVariant in HSE_NoBreakSpaceVariants(Abbreviation) {
				if IsSet(options)
						CreateCaseSensitiveHotstrings(Flags, SpaceVariant, Replacement, options)
				else
						CreateCaseSensitiveHotstrings(Flags, SpaceVariant, Replacement)
		}
		OnlyText := (IsSet(options) and options.Has("OnlyText")) ? options["OnlyText"] : True
		FinalResult := (IsSet(options) and options.Has("FinalResult")) ? options["FinalResult"] : False
		TimeActivationSeconds := (IsSet(options) and options.Has("TimeActivationSeconds")) ? options[
				"TimeActivationSeconds"] : 0
		IsRepeat := (IsSet(options) and options.Has("IsRepeat")) ? options["IsRepeat"] : False
		Category := (IsSet(options) and options.Has("Category")) ? options["Category"] : ""
		Section  := (IsSet(options) and options.Has("Section"))  ? options["Section"]  : ""
		; Same privacy marker CreateHotstring reads. Honoured here too so a personal
		; value registered through the cased family cannot escape the contract just
		; because it took the other factory — that asymmetry is how one of these two
		; entry points ends up leaking while the other is patched.
		IsPrivate := (IsSet(options) and options.Has("IsPrivate")) ? options["IsPrivate"] : False
		; An explicit Priority (passed by the hand loader) always wins; otherwise resolve
		; the override cascade from Category/Section. The IsSet(options) guard MUST be here
		; — passing the unset ``options`` variable into the helper would throw UnsetError.
		Priority := (IsSet(options) and options.Has("Priority"))
				? options["Priority"]
				: _HSE_ResolveRegistrationPriority(Category, Section)

		Rec := _HotstringRegistrar
		PreviewOutput := IsSet(options) ? options.Get("PreviewOutput", "") : ""
		EntryAction := IsSet(options) ? options.Get("Action", 0) : 0
		EntryTemplate := IsSet(options) ? options.Get("Template", 0) : 0
		EntryConflictMask := IsSet(options) ? options.Get("ConflictMask", 0) : 0
		EntrySourceTrigger := IsSet(options) ? options.Get("SourceTrigger", "") : ""

		; Order matters: nbsp abbreviations must trigger before bare punctuation
		; so the engine can delete the preceding non-breaking space correctly.
		; The apostrophe key uses Chr(0x27) via a helper because AHK v2 parses
		; a bare ' inside Map() as a string delimiter, causing a parse error.
		static UppercasedSymbols := _BuildUppercasedSymbols()

		; Only the lowercase trigger is needed to decide and take the case-conform fast
		; path below; the Title / UPPER forms serve solely the explicit-variant path,
		; so they are computed only after the conform return. The replacement is never
		; lowercased: a lower-case typing emits it as written, so a capitalised output
		; ("ppt" -> "PowerPoint") keeps its capitals, as on macOS and Linux.
		AbbreviationLowerCase := StrLower(Abbreviation)

		; ── Case-conform fast path ──────────────────────────────────────────────
		; For a star trigger with no shift-symbol char (the common case — every
		; magic-key text-expansion entry), register ONE case-INSENSITIVE spec instead
		; of the lower/UPPER/Title explicit variants. HSE_DispatchMatch conforms the
		; replacement casing to how the trigger was typed (see _HSE_ConformReplacement),
		; roughly halving the magic-key registration with no observable change.
		; Triggers containing "," or "'" KEEP the explicit path: their UPPER forms are
		; DIFFERENT characters (shifted nbsp + ;/:/?) a case-insensitive match cannot
		; reproduce — exactly the set _BuildUppercasedSymbols enumerates.
		IsStarTrigger := InStr(Flags, "*") > 0
		HasShiftSymbol := false
		for _, _ConformChar in StrSplit(Abbreviation) {
				if UppercasedSymbols.Has(_ConformChar) {
						HasShiftSymbol := true
						break
				}
		}
		if (IsStarTrigger and !HasShiftSymbol) {
				; A 1-char abbreviation (before the magic key) has no distinct UPPER form.
				ConformOneChar := StrLen(RTrim(Abbreviation, ScriptInformation["MagicKey"])) == 1
				; Drop the "C" flag so any-case typing matches the single registered spec.
				ConformFlags := StrReplace(Flags, "C")
				ConformMeta := _MakeHotstringMeta(Replacement, AbbreviationLowerCase, OnlyText,
						FinalResult, TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate,
						(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
				(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset, true)
				ConformMeta.CaseConform := true
				ConformMeta.ConformOneChar := ConformOneChar
				_HSE_WithPreviewOutput(ConformMeta, PreviewOutput, EntryAction, EntryTemplate, EntryConflictMask, EntrySourceTrigger)
				_RegisterHotstringFast(
						Rec, _HseFlagSubset(ConformFlags), AbbreviationLowerCase,
						Rec ? (":" ConformFlags "B0O:" AbbreviationLowerCase) : "",
						Rec ? _MakeHotstringCallback(Replacement, AbbreviationLowerCase, OnlyText, FinalResult, TimeActivationSeconds, Category, Section, IsPrivate, true) : 0,
						ConformMeta
				)
				return
		}

		; ── Explicit-variant path ───────────────────────────────────────────────
		; Reached only for triggers that cannot use the conform fast path (non-star,
		; or containing a shift-symbol char). The Title / UPPER case forms and the
		; "C"-flag spec string are needed from here on, so they are built now rather
		; than for every conform registration above.
		FlagsPortion := ":" Flags "CB0O:" ; O omits the ending character from the abbreviation
		AbbreviationTitleCase := StrTitle(Abbreviation)
		AbbreviationUpperCase := StrUpper(Abbreviation)
		FirstChar := SubStr(Abbreviation, 1, 1)
		ReplacementTitleCase := _HSE_ReplTitle(Replacement)
		ReplacementUpperCase := StrUpper(Replacement)

		; Helper closure: installs one hotstring variant with positional args
		; baked in, plus the pre-computed ``BackSpaceSeq`` / ``PrevCharKey`` so
		; ``_HotstringDispatch`` skips the StrLen + SubStr work on every firing.
		; Must be a fat-arrow lambda so it closes over the outer locals; nested
		; ``f() {}`` functions in AHK v2 do not capture the enclosing scope.
		RegisterVariant := (Abbr, Repl, Preview) => _RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags "C"), Abbr,
				Rec ? (FlagsPortion Abbr) : "",
				Rec ? _MakeHotstringCallback(Repl, Abbr, OnlyText, FinalResult, TimeActivationSeconds, Category, Section, IsPrivate, InStr(Flags, "*") > 0) : 0,
				_HSE_WithPreviewOutput(_MakeHotstringMeta(Repl, Abbr, OnlyText, FinalResult, TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate,
						(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
				(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset,
				InStr(Flags, "*") > 0), Preview, EntryAction, EntryTemplate, EntryConflictMask, EntrySourceTrigger)
		)
		PreviewTitleCase := _HSE_ReplTitle(PreviewOutput)
		PreviewUpperCase := StrUpper(PreviewOutput)

		RegisterVariant(AbbreviationLowerCase, Replacement, PreviewOutput)

		; When an abbreviation is only one character, titlecase = uppercase
		if StrLen(RTrim(Abbreviation, ScriptInformation["MagicKey"])) == 1 {
				RegisterVariant(AbbreviationTitleCase, ReplacementTitleCase, PreviewTitleCase)
				return
		}

		if (StrLen(Abbreviation) >= 2) {
				for _, variant in GenerateUppercaseVariants(AbbreviationUpperCase, UppercasedSymbols) {
						RegisterVariant(variant, ReplacementUpperCase, PreviewUpperCase)
				}

				; Titlecase: first letter uppercase, rest lowercase
				if !(StrLower(FirstChar) == StrUpper(FirstChar)) {
						RegisterVariant(AbbreviationTitleCase, ReplacementTitleCase, PreviewTitleCase)
				} else if UppercasedSymbols.Has(FirstChar) {
						for _, UppercasedSymbol in UppercasedSymbols[FirstChar] {
								RegisterVariant(UppercasedSymbol . SubStr(AbbreviationLowerCase, 2), ReplacementTitleCase, PreviewTitleCase)
						}
				}
		}
}





; =========================================
; =========================================
; ======= 2/ Text & history helpers =======
; =========================================
; =========================================

; Build the UppercasedSymbols Map used by CreateCaseSensitiveHotstrings.
; Extracted into a function so the apostrophe key can be written as Chr(0x27)
; rather than a literal ' inside Map(), which AHK v2 would misparse as a
; string delimiter.
;
; CRITICAL — the "uppercase" form of a comma/apostrophe is NOT a plain ASCII
; space + punctuation. On the Ergopti Shift layer the comma key emits a NARROW
; no-break space (NNBSP, U+202F) followed by ";" and the period key emits a
; full no-break space (NBSP, U+00A0) followed by ":" — French typography pairs
; ";" with the narrow space and ":" with the full one (the Shift level of the
; Ergopti .keylayout, read by modules/keymap/layout/layout_ergopti.ahk).
; The deadkey path can also emit either no-break space. So a case-sensitive
; hotstring whose trigger contains a comma must generate its shifted variants
; with an nbsp/nnbsp prefix — exactly what the user types via Shift+comma /
; Shift+period. Using a plain ASCII space here was a bug on two counts:
; (1) "nbsp + : + D" never matched the generated trigger (so ",d → ds" never
; produced "DS" in caps), and (2) a plain "<space>:D" emoji typed after a normal
; word DID match and got swallowed into "DS". The variant set below is
; deliberately LENIENT — it pairs both no-break spaces with both ";" and ":" so
; the "DS" expansion fires regardless of which no-break space landed in the
; buffer, while a bare ":D" emoji (plain space) stays untouched.
_BuildUppercasedSymbols() {
		NNBSP := Chr(0x202F)  ; U+202F — narrow no-break space (Shift+comma, before ";")
		NBSP  := Chr(0xA0)    ; U+00A0 — full no-break space (Shift+period, before ":")
		m := Map(",", [NNBSP Chr(0x3B), NNBSP ":", NBSP Chr(0x3B), NBSP ":"])
		m[Chr(0x27)] := [NNBSP "?", NBSP "?"]
		return m
}

StrTitle(Text) {
		if (StrLen(Text) > 0) {
				return StrUpper(SubStr(Text, 1, 1)) StrLower(SubStr(Text, 2))
		} else {
				return Text
		}
}

; The Title form of a REPLACEMENT: its first character upper-cased, the rest kept
; as written (the shared text_utils.repl_title). StrTitle lowercases the rest,
; which is right for a trigger variant but turned "PowerPoint" into "Powerpoint".
_HSE_ReplTitle(Text) {
		if (Text == "")
				return Text
		FirstLen := (Ord(Text) > 0xFFFF) ? 2 : 1
		return StrUpper(SubStr(Text, 1, FirstLen)) . SubStr(Text, FirstLen + 1)
}

; Case-conform a replacement to the way the user actually typed the trigger. This
; replaces the old explicit lower/UPPER/Title variant registrations:
; CreateCaseSensitiveHotstrings now registers ONE case-insensitive spec (for star
; triggers without a shift-symbol char), and HSE_DispatchMatch calls this at fire
; time to pick the output casing — roughly halving the magic-key registration
; (~2119 -> ~1000 specs) with no observable change.
;   - ``Repl``      the registered replacement, in the casing it was written:
;                   a lower-case typing emits it unchanged, Title capitalises
;                   only its first letter, UPPER upper-cases all of it.
;   - ``Typed``     the trigger exactly as typed (the matched buffer suffix).
;   - ``Canonical`` the registered (lowercase) trigger.
;   - ``OneChar``   true when the abbreviation is a single character before the
;                   magic key — such a trigger has no distinct UPPER form (the old
;                   code registered lowercase + Title only, Title == Upper for one
;                   letter), so a typed capital maps to the Title replacement.
; Comparisons use ``==`` (case-SENSITIVE in AHK v2). Sets ``DoFire := false`` and
; returns "" when the typed case is not a clean lower / UPPER / Title form: the old
; code registered no variant for mixed case, so the hotstring must NOT fire then.
_HSE_ConformReplacement(Repl, Typed, Canonical, OneChar, &DoFire) {
		DoFire := true
		if (Typed == Canonical) {
				return Repl
		}
		TitleForm := StrTitle(Canonical)
		; "!==" is case-SENSITIVE inequality — plain "!=" is case-insensitive in AHK v2
		; and would treat "Ab" and "ab" as equal, collapsing the Title branch.
		if (Typed == TitleForm and TitleForm !== Canonical) {
				return _HSE_ReplTitle(Repl)
		}
		if (Typed == StrUpper(Canonical)) {
				return OneChar ? _HSE_ReplTitle(Repl) : StrUpper(Repl)
		}
		DoFire := false
		return ""
}

GenerateUppercaseVariants(AbbreviationUpperCase, UppercasedSymbols) {
		Variants := [AbbreviationUpperCase]
		if !(UppercasedSymbols is Map) {
				return Variants
		}
		for i, Char in StrSplit(AbbreviationUpperCase) {
				if UppercasedSymbols.Has(Char) {
						for UpperSymbol in UppercasedSymbols[Char] {
								AbbreviationUpperCaseVariant :=
										SubStr(AbbreviationUpperCase, 1, i - 1)
										. UpperSymbol
										. SubStr(AbbreviationUpperCase, i + 1)
								Variants.Push(AbbreviationUpperCaseVariant)
						}
				}
		}
		return Variants
}

GetLastSentCharacterAt(Offset) {
		global _LSC_RING, _LSC_CAP, _LSC_CURSOR, _LSC_LEN
		if _LSC_LEN == 0 {
				return ""
		}
		if Offset < 0 {
				K := -Offset
				if K > _LSC_LEN {
						return ""
				}
				Idx := Mod(_LSC_CURSOR - K + _LSC_CAP, _LSC_CAP) + 1
				return _LSC_RING[Idx]
		}
		if Offset > 0 {
				if Offset > _LSC_LEN {
						return ""
				}
				; Oldest slot is cursor + 1 wrapped when the buffer is full, otherwise slot 1.
				OldestIdx := (_LSC_LEN < _LSC_CAP) ? 1 : (Mod(_LSC_CURSOR, _LSC_CAP) + 1)
				Idx := Mod(OldestIdx - 1 + (Offset - 1), _LSC_CAP) + 1
				return _LSC_RING[Idx]
		}
		return ""
}
