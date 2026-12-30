; hotstrings/engine/matcher/builder.ahk

; ==============================================================================
; MODULE: Hotstring Engine — Builders & Text Helpers
; DESCRIPTION:
; Public hotstring factory functions (CreateHotstring, CreateCaseSensitiveHotstrings,
; CreateRawCallbackHotstring) and shared text utilities (StrTitle,
; GenerateUppercaseVariants, GetLastSentCharacterAt). What a match sends is decided
; and sent by HSE_DispatchMatch (dispatch.ahk).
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
; cheap across thousands of entries, and always answers a priority. An entry
; without a category is HSE_PRIORITY_COMMON.
; NB: takes Category/Section, NOT the options Map — callers omit ``options`` entirely (declared ``options := unset``), and passing an
; unset variable as an argument throws UnsetError at the call site in AHK v2, so the
; ``IsSet(options)`` guard MUST live in the caller, never in a parameter here.
_HSE_ResolveRegistrationPriority(Category, Section) {
		global HSE_PRIORITY_COMMON
		return Category == "" ? HSE_PRIORITY_COMMON : HotstringsResolve(Category, Section).Priority
}

; Public hotstring factory. The Map-based options API is kept because this
; runs once at startup (cold path); the options become the fields of the Spec,
; which HSE_DispatchMatch reads when the trigger fires.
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

		; A test's recorder reads the assembled ":flags:B0O:abbrev" string; in
		; production (Rec == 0) it is boot-time waste, so the "and" stops before it.
		Rec := _HotstringRegistrar
		EndsWithMagic := InStr(Flags, "*") > 0
		Meta := _MakeHotstringMeta(Replacement, Abbreviation, OnlyText, FinalResult,
				TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate, EndsWithMagic,
				(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
				(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset)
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
		_HSE_WithPreviewOutput(Meta,
				(IsSet(options) and options.Has("PreviewOutput")) ? options["PreviewOutput"] : "", options?)
		_RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags), Abbreviation,
				Rec and (":" Flags "B0O:" Abbreviation),
				0,
				Meta
		)
}

; Register a "raw callback" hotstring: the callback does ALL of its own
; conditional, variable-length sending/backspacing and returns an { Ok, Bs, Ins }
; transaction. Ok is true only after output succeeds; Bs chars are then removed
; from the buffer's right and Ins is appended for HSE resync. See
; _HSE_DispatchRawCallback. Used by the formerly-native E-circumflex
; deadkey so no AHK-native Hotstring() (hence no A_InputLevel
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
		_RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags), Abbreviation,
				Rec and (":" Flags "B0O:" Abbreviation),
				Callback, Meta
		)
}

; Build the dispatch-metadata object HSE_DispatchMatch consumes: every field
; used by the dispatcher has a clear origin in the original options dict. Both
; callers (CreateHotstring / CreateCaseSensitiveHotstrings) read those options and
; own their defaults, so nothing but the owners of the entry is optional here.
;
; ``IsPrivate`` rides on the Spec rather than being recomputed at the sink: the
; fire paths see a matched Spec and a typed buffer, never the personal_info
; field the value came from, so a sink that tried to decide for itself would be
; guessing from the text. HSE_Register copies every Meta field onto the Spec, so
; the flag reaches HSEMatch.IsPrivate at each of the three fire paths.
_MakeHotstringMeta(Replacement, Abbreviation, OnlyText, FinalResult, TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate, EndsWithMagic, Group := unset, PersonalSource := unset) {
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
; @param Options {Map} The entry's options, unset when it has none:
;   "Action" (its action fields), "Template" (its compiled template),
;   "ConflictMask" (the languages in which a word fires the entry,
;   LanguageConflicts_TagMask; an untagged entry has no ConflictMask property and
;   costs _HSE_LanguageBlocks one property test) and "SourceTrigger" (a bundled
;   entry's trigger as written in the catalogue, which names it in
;   hotstrings.disabled_entries).
; @returns {Object} Meta.
_HSE_WithPreviewOutput(Meta, PreviewOutput, Options := unset) {
		if PreviewOutput != ""
				Meta.PreviewOutput := PreviewOutput
		if !IsSet(Options)
				return Meta
		if ConflictMask := Options.Get("ConflictMask", 0)
				Meta.ConflictMask := ConflictMask
		if Options.Has("SourceTrigger")
				Meta.SourceTrigger := Options["SourceTrigger"]
		if Options.Has("Action")
				Meta.EntryAction := Options["Action"]
		if Options.Has("Template")
				Meta.EntryTemplate := Options["Template"]
		return Meta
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
		PreviewOutput := (IsSet(options) and options.Has("PreviewOutput")) ? options["PreviewOutput"] : ""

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
		; Triggers containing "," "." or "'" KEEP the explicit path: their UPPER forms are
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
						FinalResult, TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate, true,
						(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
						(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset)
				ConformMeta.CaseConform := true
				ConformMeta.ConformOneChar := ConformOneChar
				_HSE_WithPreviewOutput(ConformMeta, PreviewOutput, options?)
				_RegisterHotstringFast(
						Rec, _HseFlagSubset(ConformFlags), AbbreviationLowerCase,
						Rec and (":" ConformFlags "B0O:" AbbreviationLowerCase),
						0,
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
		AbbreviationUpperCase := StrUpper(Abbreviation)
		ReplacementTitleCase := _HSE_ReplTitle(Replacement)
		ReplacementUpperCase := StrUpper(Replacement)

		; Helper closure: installs one hotstring variant with its own trigger, text
		; and preview. Must be a fat-arrow lambda so it closes over the outer locals;
		; nested ``f() {}`` functions in AHK v2 do not capture the enclosing scope.
		RegisterVariant := (Abbr, Repl, Preview) => _RegisterHotstringFast(
				Rec, _HseFlagSubset(Flags "C"), Abbr,
				Rec and (FlagsPortion Abbr),
				0,
				_HSE_WithPreviewOutput(_MakeHotstringMeta(Repl, Abbr, OnlyText, FinalResult, TimeActivationSeconds, IsRepeat, Category, Section, Priority, IsPrivate, IsStarTrigger,
						(IsSet(options) and options.Has("Group")) ? options["Group"] : unset,
						(IsSet(options) and options.Has("PersonalSource")) ? options["PersonalSource"] : unset), Preview, options?)
		)
		PreviewTitleCase := _HSE_ReplTitle(PreviewOutput)
		PreviewUpperCase := StrUpper(PreviewOutput)

		RegisterVariant(AbbreviationLowerCase, Replacement, PreviewOutput)

		; When an abbreviation is only one character, titlecase = uppercase. Longer ones
		; register their UPPER forms first. One letter and a sign (« n' ») has the same
		; Title and UPPER form: it types « N’ », not the whole replacement in capitals,
		; as on macOS and Linux.
		if Abbreviation = ""
				return
		OneChar := StrLen(RTrim(Abbreviation, ScriptInformation["MagicKey"])) == 1
		FirstChar := SubStr(Abbreviation, 1, 1)
		if !HasShiftSymbol {
				; Almost every trigger: at most one form of each, so no list is built.
				HasTitle := OneChar || !(StrLower(FirstChar) == StrUpper(FirstChar))
				AbbreviationTitleCase := StrTitle(Abbreviation)
				if !OneChar && StrLen(Abbreviation) >= 2
						&& !(HasTitle && AbbreviationUpperCase == AbbreviationTitleCase)
						RegisterVariant(AbbreviationUpperCase, ReplacementUpperCase, PreviewUpperCase)
				if HasTitle
						RegisterVariant(AbbreviationTitleCase, ReplacementTitleCase, PreviewTitleCase)
				return
		}
		TitleVariants := GenerateTitleVariants(Abbreviation, UppercasedSymbols)
		if !OneChar {
				if !UppercasedSymbols.Has(FirstChar) && StrLower(FirstChar) == StrUpper(FirstChar)
						TitleVariants := [] ; neither a letter nor a sign that Shift changes
				IsTitle := Map()
				IsTitle.CaseSense := "On"
				for _, Variant in TitleVariants
						IsTitle[Variant] := true
				; The magic key alone has no capital: its one entry is above.
				if StrLen(Abbreviation) >= 2 {
						for _, Variant in GenerateUppercaseVariants(AbbreviationUpperCase, UppercasedSymbols) {
								if !IsTitle.Has(Variant)
										RegisterVariant(Variant, ReplacementUpperCase, PreviewUpperCase)
						}
				}
		}
		for _, Variant in TitleVariants
				RegisterVariant(Variant, ReplacementTitleCase, PreviewTitleCase)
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
; CRITICAL — the "uppercase" form of a comma/apostrophe/period is NOT a plain ASCII
; space + punctuation. On the Ergopti Shift layer the comma key emits a NARROW
; no-break space (NNBSP, U+202F) followed by ";" and the period key emits a
; full no-break space (NBSP, U+00A0) followed by ":" — French typography pairs
; ";" with the narrow space and ":" with the full one (the Shift level of the
; Ergopti .keylayout, read by layouts/engine/registry/ergopti.ahk).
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
		m["."] := [NNBSP ":", NBSP ":"]
		return m
}

StrTitle(Text) {
		return StrUpper(SubStr(Text, 1, 1)) StrLower(SubStr(Text, 2))
}

; The Title form of a REPLACEMENT: its first character upper-cased, the rest kept
; as written (the shared text_utils.repl_title). StrTitle lowercases the rest,
; which is right for a trigger variant but turned "PowerPoint" into "Powerpoint".
_HSE_ReplTitle(Text) {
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
		if (Typed == TitleForm) {
				return _HSE_ReplTitle(Repl)
		}
		if (Typed == StrUpper(Canonical)) {
				return OneChar ? _HSE_ReplTitle(Repl) : StrUpper(Repl)
		}
		DoFire := false
		return ""
}

; Every Title form of a trigger: its first letter in capital, or each shifted form
; of a first sign, the rest in small letters.
; @param Abbreviation {String} The trigger as written.
; @param UppercasedSymbols {Map} The shifted forms by sign.
; @returns {Array} The forms; the trigger in small letters for another first character.
GenerateTitleVariants(Abbreviation, UppercasedSymbols) {
		FirstChar := SubStr(Abbreviation, 1, 1)
		if !UppercasedSymbols.Has(FirstChar)
				return [StrTitle(Abbreviation)]
		Variants := []
		for _, UpperSymbol in UppercasedSymbols[FirstChar]
				Variants.Push(UpperSymbol . StrLower(SubStr(Abbreviation, 2)))
		return Variants
}

; Every UPPER form of a trigger: each of its signs as it is (capitals locked, a layout
; without the French Shift level, Shift released for one key) or in any of its shifted
; forms, as text_utils.trig_upper. The forms multiply with each sign, so beyond
; [hotstrings] shifted_signs_per_trigger the signs are taken as they are only.
; @param AbbreviationUpperCase {String} The trigger in capitals.
; @param UppercasedSymbols {Map} The shifted forms by sign.
; @returns {Array} The forms, the one with its signs as they are first.
GenerateUppercaseVariants(AbbreviationUpperCase, UppercasedSymbols) {
		if !(UppercasedSymbols is Map)
				return [AbbreviationUpperCase]
		Chars := StrSplit(AbbreviationUpperCase)
		SignCount := 0
		for Char in Chars
				SignCount += UppercasedSymbols.Has(Char)
		if SignCount > TimingsGet("hotstrings", "shifted_signs_per_trigger")
				return [AbbreviationUpperCase]
		Variants := [""]
		for Char in Chars {
				Longer := []
				for Beginning in Variants {
						Longer.Push(Beginning . Char)
						if UppercasedSymbols.Has(Char)
								for Form in UppercasedSymbols[Char]
										Longer.Push(Beginning . Form)
				}
				Variants := Longer
		}
		return Variants
}

; The character sent Offset characters ago, from the ring of send.ahk.
; @param Offset {Integer} -1 for the newest, -2 for the one before it.
; @returns {String} "" beyond what the ring holds, and for any other Offset.
GetLastSentCharacterAt(Offset) {
		global _LSC_RING, _LSC_CAP, _LSC_CURSOR, _LSC_LEN
		K := -Offset
		if (K < 1 or K > _LSC_LEN) {
				return ""
		}
		Idx := Mod(_LSC_CURSOR - K + _LSC_CAP, _LSC_CAP) + 1
		return _LSC_RING[Idx]
}
