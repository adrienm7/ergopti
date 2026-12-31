; hotstrings/engine/matcher/registry.ahk

; ==============================================================================
; MODULE: Hotstring Registry Construction
; DESCRIPTION:
; Builds the auxiliary hotstring catalogue from TOML files and the precompiled
; cache. Exposes _RegisterCategoryTriggers (TOML path) and
; _RegisterCategoryTriggersFromCache (cache fast-path) which populate the
; compatibility index and near-miss trigger set. Tooltip selection does not use
; either structure; it asks the live HSE registry directly.
;
; FEATURES & RATIONALE:
; 1. TOML path — parses each category file directly; always up-to-date but
;    slower on cold boot (disk I/O + regex per entry).
; 2. Cache fast-path (_RegisterCategoryTriggersFromCache) — reads from
;    _HS_CACHE_ROWS (pre-parsed at boot) so the deferred rebuild completes in
;    < 10 ms instead of multi-second disk scans. Personal hotstrings are
;    excluded from the cache as their TOML path is user-relocatable.
; 3. Case-variant expansion (_AddTriggerVariants) keeps catalogue analytics
;    comparable with the live registrations.
;
; Included by hotstrings/engine/matcher/prefix_watcher.ahk.
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\_generated\personal_file_descriptors.ahk
#Include ../catalogue/personal_file_controls.ahk
; ==============================================================================




; ============================================================
; ============================================================
; ======= 1/ Registry construction ==========================
; ============================================================
; ============================================================

; Resolve the on-disk path of a category's TOML file. Personal hotstrings
; honour the user-relocatable path stored in ScriptInformation; everything
; else lives next to the bundled hotstrings directory.
_PrefixWatcherTomlPath(Category) {
	global ScriptInformation, _StaticDir
	LowerCat := StrLower(Category)
	if (LowerCat == "personal"
			and IsSet(ScriptInformation)
			and ScriptInformation.Has("PersonalTomlPath")) {
		return ScriptInformation["PersonalTomlPath"]
	}
	return HotstringsBundledTomlPath(LowerCat)
}

; The user's magic key, which the sources write as the cache marker.
_RegistryMagicKey() {
	global ScriptInformation, HS_CACHE_MARKER
	return ScriptInformation.Get("MagicKey", HS_CACHE_MARKER)
}

; Whether the settings of a category (Sections) hold this section, turned on.
_RegistrySectionIsOn(Sections, Section) {
	if !Sections.Has(Section)
		return false
	Node := Sections[Section]
	return IsObject(Node) && Node.Has("enabled") && Node["enabled"]
}

; Scan a category TOML and add every (trigger, output) pair to the auxiliary
; catalogue. Returns the number of entries registered. Lightweight regex scan —
; we capture trigger, output and the case-sensitivity flags so we can
; pre-compute the exact same case variants the engine registers.
; IndexTarget / SetTarget — optional Maps to populate. When omitted,
; _AddTriggerToIndex takes the live globals; HotstringPrefixWatcherRebuildIndex
; passes fresh locals instead so it can build the whole index off to the side and swap it in atomically.
; One TOML hotstring entry, as written by the generator.
; Capture: 1=trigger, 2=output, 3=is_case_sensitive,
; 4=is_case_sensitive_strict (optional). The individual priority is read by
; _ParseEntryPriority; collision selection is engine-owned.
;
; Hoisted to a single constant because the extension-pack indexer below parses the
; same file shape; two copies of a regex this size drift. The trigger key follows
; _HOTSTRING_ENTRY_PATTERN (toml_loader.ahk): quoted or bare, group 1 either way.
global HS_PREFIX_ENTRY_PATTERN := HS_EntryPattern(["is_case_sensitive",
	"is_case_sensitive_strict"])

; OnlySection / PathOverride index one section a layout extension binds from
; its own file (HotstringsBoundSections); without them, the category's file is
; indexed minus those bound sections, as LoadHotstringsSection registers them.
_RegisterCategoryTriggers(Category, IndexTarget := unset, SetTarget := unset, PathOverride := "", OnlySection := "") {
	global Features, HS_PREFIX_ENTRY_PATTERN, HS_CACHE_MARKER
	Admission := HotstringsCommonOverrideAdmitted()
	if StrLower(Category) == "autocorrection" && (Admission is Integer) && Admission == false
		return 0
	; 1. Master gate check — if the hotstrings category is disabled globally,
	;    stop here. The watcher index will be empty for all groups.
	if !IsCategoryGated("Hotstrings") {
		return 0
	}

	Path := (PathOverride != "") ? PathOverride : _PrefixWatcherTomlPath(Category)
	BoundSections := HotstringsBoundSections(Category)
	if !FileExist(Path) {
		if (StrLower(Category) == "personal")
			try LoggerWarn("PrefixWatcher", "Personal TOML not found at configured path: {1}.", Path)
		return 0
	}

	; 2. Category mapping — _PREFIX_WATCHER_CATEGORIES uses lowercase but
	;    Features v2 uses snake_case with underscores.
	V2Cat := Category
	if (V2Cat == "distancesreduction")
		V2Cat := ConfigLeaf.DISTANCES_REDUCTION
	else if (V2Cat == "sfbsreduction")
		V2Cat := ConfigLeaf.SFBS_REDUCTION
	else if (V2Cat == "magickey")
		V2Cat := ConfigLeaf.MAGIC_KEY

	if !Features.Has("hotstrings") or !Features["hotstrings"].Has(V2Cat) {
		return 0
	}

	Sections := Features["hotstrings"][V2Cat]
	MagicKey := _RegistryMagicKey()
	; Whether the lines read belong to a section to index: never before the first.
	Indexed := false
	Count := 0
	FileContent := HotstringsReadableText(Path)
	loop parse, FileContent, "`n`r" {
		Line := Trim(A_LoopField, " `t")
		; Match the runtime loader: header comments cannot erase catalogue rows.
		if RegExMatch(TOML_StripInlineComment(Line), "^\[\[(.+)\]\]$", &SectionMatch) {
			CurrentSection := StrLower(SectionMatch[1])
			; 3. Section check — only the section asked for, else those no extension
			;    binds, and only when it is enabled in the Features Map.
			Indexed := (OnlySection != "" ? CurrentSection == StrLower(OnlySection) : !BoundSections.Has(CurrentSection))
				&& _RegistrySectionIsOn(Sections, CurrentSection)
			continue
		}
		if (SubStr(Line, 1, 1) == "[") {
			Indexed := false
			continue
		}
		if !Indexed
			continue
		if !RegExMatch(Line, HS_PREFIX_ENTRY_PATTERN, &Match) {
			Line := HS_ShortEntryAsTable(Line)
			if !RegExMatch(Line, HS_PREFIX_ENTRY_PATTERN, &Match)
				continue
		}
		; The loader leaves such an entry out and says so: it never fires.
		if !HS_DecodeEntryTexts(Match[1], Match[2], &Trigger, &Output)
			continue
		; Generator semantics: ``is_case_sensitive = not case_sensitive``.
		; When false, the engine runs CreateCaseSensitiveHotstrings which
		; registers all three case variants. When true, only the literal
		; trigger is registered (case-sensitive but with the C0 option, so
		; AHK still uppercases the result if the user types in uppercase).
		; Strict means even the case-folded variants are not registered —
		; the trigger only fires on the exact casing in the TOML.
		IsCaseSensitive := (Match[3] == "true")
		IsStrict := (Match[4] == "true")
		; Individual per-hotstring priority override (top of the cascade), empty
		; when the entry carries no `priority = N` key.
		Individual := _ParseEntryPriority(Line, "")
		; Substitute ★ with the user's configured magic key so the prefix
		; index reflects what the user actually types at runtime.
		Trigger := StrReplace(Trigger, HS_CACHE_MARKER, MagicKey)
		Output  := StrReplace(Output,  HS_CACHE_MARKER, MagicKey)
		_AddTriggerVariants(Trigger, Output, Category, CurrentSection, IsCaseSensitive, IsStrict, Individual, IndexTarget?, SetTarget?)
		Count += 1
	}
	return Count
}

; Enumerates the extension-pack TOMLs: every *.toml under PersonalHotstringsDir
; except the root personal_hotstrings.toml, which is its own category. Sub-folders
; produce hierarchical labels ("work / snippets"), matching what the engine's
; registration already builds.
;
; Extracted so catalogue consumers share one recursive walk. Visible preview no
; longer depends on this filesystem projection.
; @returns {Array} Items of Map("Path", <full path>, "Label", <category label>).
; Both native registration and the menu use the same admitted directory policy.
; Root is depth one. Reparse children never acquire recursive source ownership.
HS_PersonalDirectoryAdmitted(Path, Depth) {
	Attributes := DllCall("GetFileAttributesW", "wstr", Path, "uint")
	return Depth <= PersonalFileScanMaxDepth() && Attributes != 0xffffffff
		&& (Attributes & 0x10) && !(Attributes & 0x400)
}

HS_EnumeratePersonalExtFiles() {
	global ScriptInformation
	Found := []
	if !(IsSet(ScriptInformation) and ScriptInformation.Has("PersonalHotstringsDir"))
		return Found
	Root := RegExReplace(ScriptInformation["PersonalHotstringsDir"], "[/\\]+$")
	if !DirExist(Root)
		return Found

	; Explicit stack rather than a recursive closure: this runs on the index
	; rebuild path, and a closure that captures itself is the shape that already
	; cost this driver a silent nil-binding elsewhere.
	Pending := [Map("Dir", Root, "Prefix", "", "Components", [])]
	while (Pending.Length > 0) {
		Node := Pending.Pop()
		Dir := Node["Dir"]
		Prefix := Node["Prefix"]
		Loop Files Dir . "\*", "DF" {
			; A_LoopFileFullPath expands 8.3 ancestors. Keep the supplied root
			; route consistent with activation and write-lease ownership instead.
			OwnedChildPath := Dir . "\" . A_LoopFileName
			Child := (Prefix == "" ? "" : Prefix . " / ") . A_LoopFileName
			Components := Node["Components"].Clone()
			Components.Push(A_LoopFileName)
			if (A_LoopFileAttrib ~= "D") {
				if !HS_PersonalDirectoryAdmitted(OwnedChildPath, Components.Length + 1) {
					try LoggerWarn("Hotstrings", "Personal pack directory is unavailable or exceeds the admitted depth — skipped.")
					continue
				}
				Pending.Push(Map("Dir", OwnedChildPath, "Prefix", Child, "Components", Components))
				continue
			}
			if !(A_LoopFileName ~= "i)\.toml$")
				continue
			if (Prefix == "" and A_LoopFileName == "personal_hotstrings.toml")
				continue
			; A writer backup duplicates its source's triggers and would itself be
			; backed up by the next scoped reset.
			if PersonalFileIsBackup(A_LoopFileName)
				continue
			SplitPath OwnedChildPath, , , , &Stem
			Found.Push(Map("Path", OwnedChildPath,
				"Label", (Prefix == "" ? "" : Prefix . " / ") . Stem,
				"PersonalSource", PersonalFileDescribe(Components)))
		}
	}
	return Found
}

; Indexes one extension-pack TOML into the auxiliary catalogue.
;
; Deliberately does NOT apply the per-section Features gate _RegisterCategoryTriggers
; applies: an extension pack has no per-section toggle in the menu — the engine loads
; every section of it (LoadExtTomlFile, "all sections enabled") — so applying a
; Features node that cannot exist would erase the pack from analytics.
; The master hotstrings gate still applies, because that one really can silence a pack.
; @param Path        {String} Full path to the pack's TOML.
; @param Label       {String} Category label to attribute previews to.
; @param IndexTarget {Map}    Index being built.
; @param SetTarget   {Map}    Trigger set being built.
; @returns {Integer} Number of triggers indexed.
_RegisterExtPackTriggers(Path, Label, IndexTarget, SetTarget, SelectedSection := "", PersonalSource := unset, AdoptedOwner := unset) {
	if IsSet(AdoptedOwner) && (!IsSet(PersonalSource) || !(AdoptedOwner is PersonalFileAdoptedOwner)
		|| !AdoptedOwner.Authorize(Path, PersonalSource))
		throw Error("The explicit personal-file preview owner is unavailable.")
	if IsSet(PersonalSource) && !PersonalFileDescriptorValid(PersonalSource)
		throw TypeError("Invalid personal preview source descriptor.")
	global HS_PREFIX_ENTRY_PATTERN, HS_CACHE_MARKER
	global HS_TOML_SECTION_HEADER_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN
	global HSE_PRIORITY_PACKAGE
	if !IsCategoryGated("Hotstrings")
		return 0
	if !FileExist(Path)
		return 0

	CurrentSection := ""
	Count := 0
	Content := IsSet(AdoptedOwner) ? AdoptedOwner.parsedContent : HotstringsReadableText(Path)
	MagicKey := _RegistryMagicKey()
	loop parse, Content, "`n`r" {
		Line := Trim(A_LoopField, " `t")
		; The SHARED header pattern, which accepts one OR more brackets. This
		; previously matched `[[section]]` only and reset CurrentSection on any
		; other bracketed line, so every entry under a single-bracket `[section]`
		; header was skipped — while LoadExtTomlFile registered them happily. The
		; pack expanded and could never be previewed.
		; Otherwise commented metadata inherits the previous hotstring section.
		if RegExMatch(TOML_StripInlineComment(Line), HS_TOML_SECTION_HEADER_PATTERN, &SectionMatch) {
			CurrentSection := IsSet(AdoptedOwner) ? PersonalFileControls.SectionName(SectionMatch[1]) : StrLower(Trim(SectionMatch[1]))
			continue
		}
		if (CurrentSection == "")
			continue
		if SelectedSection != "" && CurrentSection != SelectedSection
			continue
		; Metadata blocks describe the file and are not hotstrings. The engine skips
		; them explicitly; here the old single-bracket RESET happened to stand in
		; for that, so accepting single brackets above means the skip has to become
		; explicit too — otherwise a [_meta] description would index as a trigger.
		if TomlIsMetaTable(CurrentSection)
			continue

		if IsSet(AdoptedOwner) && !AdoptedOwner.Enabled(CurrentSection)
			continue

		IsCaseSensitive := false
		IsStrict := false
		Individual := ""
		if RegExMatch(Line, HS_PREFIX_ENTRY_PATTERN, &Match) {
			; A template entry's text is only known when it runs (its values come
			; from the clipboard, the date, the browser...), so it has no preview:
			; the row would show its braces.
			if HS_EntryLineTemplate(Line)
				continue
			; An entry turned off never fires, so it has no preview either.
			if HS_EntryLineDisabled(Line)
				continue
			if !HS_DecodeEntryTexts(Match[1], Match[2], &Trigger, &Output)
				continue
			IsCaseSensitive := (Match[3] == "true")
			IsStrict := (Match[4] == "true")
			Individual := _ParseEntryPriority(Line, "")
		} else if RegExMatch(TOML_StripInlineComment(Line), _HOTSTRING_SIMPLE_ENTRY_PATTERN, &SimpleMatch) {
			; The engine's second accepted shape: a bare `key = "value"` line, which
			; LoadExtTomlFile registers through CreateCaseSensitiveHotstrings. The
			; preview side ignored it entirely, so those entries expanded without
			; ever being previewable.
			if !HS_DecodeEntryTexts((SimpleMatch[1] != "") ? SimpleMatch[1] : SimpleMatch[2], SimpleMatch[3], &Trigger, &Output)
				continue
		} else {
			continue
		}
		if (Trigger == "")
			continue
		Trigger := StrReplace(Trigger, HS_CACHE_MARKER, MagicKey)
		Output := StrReplace(Output, HS_CACHE_MARKER, MagicKey)
		; Rank the preview at the priority the ENGINE fires this pack at.
		; LoadExtTomlFile registers every ext-pack entry at HSE_PRIORITY_PACKAGE
		; (both shapes: _ParseEntryPriority's fallback and the simple-entry
		; Options), while the index's own fallback is HSE_PRIORITY_COMMON — and it
		; is reached here because a pack's Category is its LABEL, which
		; HotstringsResolve knows nothing about. A pack trigger colliding with a
		; bundled one therefore previewed as the LOSER and fired as the winner:
		; the tooltip named one expansion and the user got another
		; (ext-pack-preview-ranked-below-its-fire).
		Category := IsSet(AdoptedOwner) ? AdoptedOwner.id : Label
		Priority := IsSet(AdoptedOwner) ? AdoptedOwner.Resolve(CurrentSection).Priority : HSE_PRIORITY_PACKAGE
		_AddTriggerVariants(Trigger, Output, Category, CurrentSection, IsCaseSensitive, IsStrict,
			Individual, IndexTarget, SetTarget, Priority, PersonalSource?)
		Count += 1
	}
	return Count
}

; True when a category's hotstrings live in the precompiled in-memory cache
; (HS_BUNDLED_CATEGORIES, loaded once at boot via HotstringsCacheEnsure). Personal
; is deliberately NOT bundled — its TOML can live outside the repo — so it always
; takes the TOML rebuild path. Returns false until the cache is loaded so an early
; rebuild (before HotstringsCacheEnsure ran) safely falls back to the TOML scan.
_PrefixWatcherCategoryIsCached(Category) {
	global HS_BUNDLED_CATEGORIES, _HS_CACHE_LOADED
	if (!IsSet(_HS_CACHE_LOADED) or !_HS_CACHE_LOADED or !IsSet(HS_BUNDLED_CATEGORIES))
		return false
	LowerCat := StrLower(Category)
	for Cat in HotstringsBundledCategories() {
		if (StrLower(Cat) == LowerCat)
			return true
	}
	return false
}

; Build a bundled category's prefix entries from the in-memory _HS_CACHE_ROWS
; instead of re-reading + regex-parsing its TOML from disk. The bundled hotstrings
; are already parsed into _HS_CACHE_ROWS at boot (for the HSE fast path), so the
; index rebuild reuses that work: no FileRead, no per-line regex — the optimisation
; that collapses the deferred rebuild from a cold-disk multi-second rescan to a few
; ms. Mirrors _RegisterCategoryTriggers' gating (master gate, V2 category remap,
; per-section Features "enabled" flag) and feeds the SAME _AddTriggerVariants
; pipeline so the resulting entries are byte-identical (pinned by
; test_prefix_index_cache_equiv). Returns the number of entries registered.
_RegisterCategoryTriggersFromCache(Category, IndexTarget := unset, SetTarget := unset) {
	global Features, _HS_CACHE_ROWS, HS_CACHE_MARKER, HSE_PRIORITY_COMMON
	Admission := HotstringsCommonOverrideAdmitted()
	if StrLower(Category) == "autocorrection" && (Admission is Integer) && Admission == false
		return 0
	; 1. Master gate — a globally disabled Hotstrings category yields an empty
	;    index through this path exactly as through the TOML path.
	if !IsCategoryGated("Hotstrings") {
		return 0
	}
	; 2. Category mapping — the cache keys (and _PREFIX_WATCHER_CATEGORIES) use
	;    lowercase but Features v2 uses snake_case (same remap as the TOML path).
	V2Cat := Category
	if (V2Cat == "distancesreduction")
		V2Cat := ConfigLeaf.DISTANCES_REDUCTION
	else if (V2Cat == "sfbsreduction")
		V2Cat := ConfigLeaf.SFBS_REDUCTION
	else if (V2Cat == "magickey")
		V2Cat := ConfigLeaf.MAGIC_KEY
	if !Features.Has("hotstrings") or !Features["hotstrings"].Has(V2Cat) {
		return 0
	}
	Sections := Features["hotstrings"][V2Cat]
	MagicKey := _RegistryMagicKey()
	CatPrefix := StrLower(Category) . "."
	CatPrefixLen := StrLen(CatPrefix)
	Count := 0
	for Key, RowList in _HS_CACHE_ROWS {
		if (SubStr(Key, 1, CatPrefixLen) != CatPrefix) {
			continue
		}
		; Section is the key remainder after the first dot, so a section name that
		; itself contains a dot survives — matches _HsCacheRegisterSection.
		SecId := SubStr(Key, CatPrefixLen + 1)
		; A bound section is indexed from its extension file by the caller.
		if HotstringsBoundSections(Category).Has(SecId) {
			continue
		}
		; 3. Section-enabled gate — only index sections whose Features flag is set,
		;    identical to the TOML path so a live toggle adds/removes them in lockstep.
		if !_RegistrySectionIsOn(Sections, SecId) {
			continue
		}
		; Every variant in this section shares the same priority cascade. Resolve
		; it once per build; individual row overrides still win in the indexer.
		Resolved := HotstringsResolve(Category, SecId)
		SectionPriority := Resolved.Priority != "" ? Resolved.Priority : HSE_PRIORITY_COMMON
		for Row in RowList {
			; Row layout (../catalogue/cache.ahk): [flags, trigger(★ preserved),
			; output, finalResult, isRepeat, isCaseSens, priorityOverride]. The
			; watcher index only needs case-sensitivity, strictness (the "C" flag
			; == is_case_sensitive_strict) and the per-entry priority override;
			; finalResult/isRepeat/is_word/auto_expand do not affect the index.
			IsCaseSensitive := Row[6]
			IsStrict := InStr(Row[1], "C") > 0
			Individual := Row.Length >= 7 ? Row[7] : ""
			; ★ marker → the user's configured magic key, exactly as the TOML path
			; substitutes it before indexing so the index reflects real keystrokes.
			Trigger := StrReplace(Row[2], HS_CACHE_MARKER, MagicKey)
			Output := StrReplace(Row[3], HS_CACHE_MARKER, MagicKey)
			_AddTriggerVariants(Trigger, Output, Category, SecId, IsCaseSensitive, IsStrict,
				Individual, IndexTarget?, SetTarget?, SectionPriority)
			Count += 1
		}
	}
	return Count
}

; Mirror what CreateCaseSensitiveHotstrings registers in the live engine: for
; non-strict, non-case-sensitive triggers it emits three variants (lowercase
; + titlecase + uppercase) each paired with its own pre-cased output. We
; index every variant so the runtime lookup never has to transform anything
; — what the user types either matches a variant exactly (exact preview) or
; matches none (no tooltip, in line with the engine not firing either).
;
; ── Single-character body special case ──
; When the trigger body is a single character (e.g. ``e★``, or a plain ``e``),
; ``StrTitle`` and ``StrUpper`` produce the SAME string (``E★`` / ``E``). The
; engine's ``CreateCaseSensitiveHotstrings`` handles this at lines 438-441 of
; engine.ahk: it registers only Lower + Title and skips Upper.
; The prefix watcher has to mirror that — otherwise we would push two entries
; (title + upper) into the same prefix bucket with identical triggers but
; different replacements (``Est`` for title, ``EST`` for upper), and the
; tooltip would surface the upper variant as a dimmed strikethrough alternative
; that the engine could never actually fire.
;
; ⚠ The dedup MUST gate on body length (mirroring the engine's exact
; ``StrLen(RTrim(Abbreviation, MagicKey)) == 1`` check), NOT on
; ``UpperTrig != TitleTrig``. AHK v2's ``!=`` operator is case-INSENSITIVE,
; so comparing ``IA★`` against ``Ia★`` with ``!=`` returns false for every
; letter-only trigger of any length — which used to suppress the UPPER
; variant globally and leave typings like ``IA`` without a tooltip even
; though the engine still fires on the upper variant.
_AddTriggerVariants(Trigger, Output, Category, Section, IsCaseSensitive, IsStrict, Individual, IndexTarget := unset, SetTarget := unset, SourceDefault := unset, PersonalSource := unset) {
	if IsStrict || IsCaseSensitive {
		; A strict trigger only matches the exact casing in the TOML, and a plain
		; CreateHotstring registration (no auto-folding) only its literal form.
		_AddTriggerToIndex(Trigger, Output, Category, Section, Individual, IndexTarget?, SetTarget?, SourceDefault?, PersonalSource?)
		return
	}
	LowerTrig := StrLower(Trigger)
	TitleTrig := StrTitle(Trigger)
	UpperTrig := StrUpper(Trigger)
	; The replacement keeps its own capitals, as CreateCaseSensitiveHotstrings fires it.
	_AddTriggerToIndex(LowerTrig, Output, Category, Section, Individual, IndexTarget?, SetTarget?, SourceDefault?, PersonalSource?)
	_AddTriggerToIndex(TitleTrig, _HSE_ReplTitle(Output), Category, Section, Individual, IndexTarget?, SetTarget?, SourceDefault?, PersonalSource?)
	BodyLen := StrLen(RTrim(Trigger, _RegistryMagicKey()))
	if (BodyLen != 1) {
		_AddTriggerToIndex(UpperTrig, StrUpper(Output), Category, Section, Individual, IndexTarget?, SetTarget?, SourceDefault?, PersonalSource?)
	}
}

; Add at most ONE prefix entry per trigger so the tooltip only surfaces
; at a moment that genuinely reflects « what is about to be output ».
; Mirror of the Hammerspoon split (modules/keymap/llm_bridge.lua):
;
;   - Magic-key triggers (last char(s) == the user's magic key, e.g.
;     « c★ », « gt★ »): the user types the body then ★ to fire.
;     Index « trigger minus magic key » — the tooltip surfaces while
;     the body is on screen and pressing ★ completes the expansion.
;
;   - Every other trigger (autocorrects fired on word terminators,
;     full-word matches, …): index the FULL trigger. The tooltip
;     surfaces when the body is fully typed — pressing space / tab /
;     enter / punctuation completes the expansion. This is the
;     subtlety the magic-key path differs from: those tooltips
;     preview « one keystroke » away (the ★), end-char-gated ones
;     preview « one terminator » away.
;
; Triggers below _MIN_PREFIX_LEN-1 (magic) or _MIN_PREFIX_LEN
; (everything else) are not indexed at all — their previews would
; fire on a single-letter typed buffer, which is too noisy to be
; useful.
_AddTriggerToIndex(Trigger, Output, Category, Section, Individual := "", IndexTarget := unset, SetTarget := unset, SourceDefault := unset, PersonalSource := unset) {
	global _PrefixIndex, _TriggerSet, _MIN_PREFIX_LEN
	; Default to the live globals so existing direct callers (and the test
	; suite) keep populating _PrefixIndex / _TriggerSet exactly as before.
	Index := IsSet(IndexTarget) ? IndexTarget : _PrefixIndex
	KnownTriggers := IsSet(SetTarget) ? SetTarget : _TriggerSet

	MagicKey := _RegistryMagicKey()
	MkLen := StrLen(MagicKey)
	Len := StrLen(Trigger)
	HasMagic := (MkLen > 0 and Len > MkLen and SubStr(Trigger, -MkLen) == MagicKey)

	; Resolve the collision priority exactly as the engine registers it: an
	; individual `priority = N` wins, otherwise the section/file/source override
	; cascade via HotstringsResolve. Stored on the entry so _LookupAndRender can
	; rank colliding candidates so the non-dimmed preview = the engine's fire winner.
	;
	; SourceDefault carries either an already-resolved bundled section cascade,
	; or the extension-pack source priority. It bypasses repeated resolution;
	; LoadExtTomlFile
	; applies _ParseEntryPriority(Line, HSE_PRIORITY_PACKAGE) — an individual
	; `priority = N`, else the package default — and never consults
	; HotstringsResolve, because a pack is not in the hotstrings config and has no
	; section or category override to find.
	;
	; Asking the cascade anyway is what broke this: HotstringsResolve ends in
	; _HSE_SourcePriority(CategoryName), whose package branch tests for an "ext."
	; prefix that nothing in the driver ever produces, so a pack's LABEL fell
	; through to HSE_PRIORITY_COMMON. A pack trigger colliding with a bundled one
	; was previewed as the loser and fired as the winner: the tooltip named one
	; expansion and the user got another (ext-pack-preview-ranked-below-its-fire).
	if (Individual != "") {
		Priority := Individual
	} else if IsSet(SourceDefault) {
		Priority := SourceDefault
	} else {
		Priority := HotstringsResolve(Category, Section).Priority
	}

	Entry := { Trigger:  Trigger,
	           Output:   Output,
	           Category: Category,
	           Section:  Section,
	           Length:   Len,
	           Priority: Priority }
	if IsSet(PersonalSource)
		Entry.PersonalSource := PersonalFileDescriptorCopy(PersonalSource)

	KeyLen := HasMagic ? (Len - MkLen) : Len
	; Magic-key triggers with a 1-char body (e.g. "c★") are allowed through
	; with KeyLen = 1: the ★ itself is the final discriminant, so a single
	; body character is enough signal to show a useful tooltip. Non-magic
	; triggers still require _MIN_PREFIX_LEN to avoid per-keystroke noise.
	MinLen := HasMagic ? 1 : _MIN_PREFIX_LEN
	if (KeyLen < MinLen) {
		return
	}
	Prefix := SubStr(Trigger, 1, KeyLen)
	if (!Index.Has(Prefix) or Type(Index[Prefix]) != "Array") {
		Index[Prefix] := []
	}
	Index[Prefix].Push(Entry)
	; Register exact trigger in the flat set for near-miss lookups
	KnownTriggers[StrLower(Trigger)] := Entry
}
