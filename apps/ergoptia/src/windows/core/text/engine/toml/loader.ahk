; core/text/engine/toml/loader.ahk

; ==============================================================================
; MODULE: TOML Loader
; DESCRIPTION:
; Lightweight TOML reader used by ErgoptiPlus to load hotstring payloads and
; feature metadata from ``..\..\..\..\hotstrings\engine\*.toml`` files, making the TOML the
; single source of truth for hotstrings, menu titles and submenu ordering.
;
; FEATURES & RATIONALE:
; 1. UnescapeTomlString: mirrors the Python generator that writes trigger /
;    output fields with ``\\``, ``\"``, ``\n``, ``\t``, ``\r`` escapes.
; 2. LoadHotstringsSection: replays every ``[[section]]`` entry through the
;    exact same ``CreateHotstring`` / ``CreateCaseSensitiveHotstrings`` calls
;    that were used before the TOML migration, preserving behavior 1:1.
; 3. ParseTomlGroupConfig: reads ``[_meta]`` and ``[_meta.sections.*]`` blocks
;    for per-group delay, tooltip color and description.
; 4. FoldAsciiLower: accent-folding helper that reconciles identifiers
;    containing French letters (e.g. ``IÉ``) with lowercase TOML keys.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\text_forms.ahk
#Include ../../../../hotstrings/engine/catalogue/common_autocorrection_migration.ahk
#Include ../../../../hotstrings/engine/catalogue/language_conflicts.ahk

; Holds the raw UTF-8 content of every TOML file that has been read this
; session, keyed by absolute file path. Large category files (autocorrection.toml,
; magickey.toml) are read at most once even when many sections are loaded.
global _TomlFileCache    := Map()
global _TomlCountCache   := Map()   ; key = CategoryName|SectionName → count

; Map of FilePath → Map(SectionId → Count)
global _TomlFileSectionCounts := Map()

; Pre-compiled regex for a full TOML hotstring entry line. Defined once at
; module level so AHK does not rebuild this pattern for every line scanned by
; LoadHotstringsSection (thousands of iterations at boot).
; The trigger is a quoted key or a bare one (A-Z a-z 0-9 _ -); the branch reset
; keeps it group 1 either way. The editor wrote bare keys (1.0.9) that this
; pattern skipped, so a personal `par` hotstring never loaded and never fired.
; Groups: 1 trigger, 2 output, 3 is_word, 4 auto_expand, 5 is_case_sensitive,
; 6 final_result, 7 is_case_sensitive_strict, 8 priority (built by
; HS_EntryPattern, which HS_PREFIX_ENTRY_PATTERN in hotstring_registry.ahk shares).
; The pattern recognises `template = true|false` so a template entry is seen as
; an entry; HS_EntryApplyAction then admits it (HsTplAdmitEntry) or skips it.
global _HOTSTRING_ENTRY_PATTERN := HS_EntryPattern(["is_word", "auto_expand",
	"is_case_sensitive", "final_result", "is_case_sensitive_strict", "priority"])

; Simple `key = "value"` entry shape that LoadExtTomlFile also registers (as a
; CreateCaseSensitiveHotstrings call) when the full inline-table pattern misses.
; Defined once here so the displayed count helpers can recognise EXACTLY the two
; shapes that actually get registered, never a looser `key =` form that would
; over-count malformed or non-entry lines versus the registered rows.
global _HOTSTRING_SIMPLE_ENTRY_PATTERN :=
	'i)^(?:"((?:[^"\\]++|\\.)*+)"|([A-Za-z0-9_.-]+))\s*=\s*"((?:[^"\\]++|\\.)*+)"\s*$'

; A TOML section header, accepting ONE or MORE brackets — `[snippets]` and
; `[[snippets]]` are both valid and both register hotstrings.
;
; Named and shared because the extension-pack PREVIEW indexer
; (hotstrings/engine/matcher/registry.ahk) parses the same files and used to
; accept double brackets only, resetting its current section on anything else.
; A pack written with single-bracket headers therefore expanded — the engine
; accepted it here — while never being indexed for the tooltip, so it could never
; be previewed. The two sides were unified on the FILE SET first; this is the
; other half, the GRAMMAR, and a shared constant is what stops it drifting again.
global HS_TOML_SECTION_HEADER_PATTERN := "^\[+([^\[\]]+)\]+$"





; Builds the inline-table entry pattern: `output` is required unless the entry
; runs an action (action_entry.ahk), every flag, `priority` and the action
; fields optional and in any order (maintainer decision HSE-002, 2026-11-12:
; the Lua reader defaults a missing flag to false, and an entry the editor or a
; user wrote in another order used to be dropped here). Each lookahead walks the
; table member by member, so a key spelled inside the output text is never read
; as a flag. Group 1 is the trigger, 2 the output (empty when absent), then one
; group per name of CapturedKeys in order (empty when the key is absent).
; @param CapturedKeys {Array} Flag names (or "priority") to capture.
; @returns {String} The case-insensitive pattern, anchored at the line start.
HS_EntryPattern(CapturedKeys) {
	; Possessive: a repetition that can be tried again keeps one level of memory for each
	; character, and a long text then raises « PCRE execution error » and stops the load.
	StrBody := '[^"\\]*+(?:\\.[^"\\]*+)*+'
	Member := '(?:output\s*=\s*"' . StrBody . '"'
		. '|(?:is_word|auto_expand|is_case_sensitive|final_result|is_case_sensitive_strict)\s*=\s*(?:true|false)'
		; A priority of any spelling: one that does not count costs the entry its
		; priority, never the entry (_ParseEntryPriority).
		. '|priority\s*=\s*(?:"' . StrBody . '"|[^\s,{}\[\]"]+)|template\s*=\s*(?:true|false)|enabled\s*=\s*(?:true|false)'
		; The other results of a template entry and how one is taken (results.ahk).
		. '|alternatives\s*=\s*\[\s*(?:"' . StrBody . '"\s*(?:,\s*"' . StrBody . '"\s*)*+,?\s*)?\]|pick\s*=\s*"' . StrBody . '"'
		. '|(?:action|workflow)\s*=\s*"' . StrBody . '"|erase_trigger\s*=\s*(?:true|false)'
		; A bundled entry's language tag ({tools.build}/generators/tag-hotstring-conflicts.cjs),
		; read by HS_EntryLineConflicts.
		. '|conflicts\s*=\s*\[\s*(?:"[a-z]{2}"\s*(?:,\s*"[a-z]{2}"\s*)*)?\])'
	Skip := '\{\s*(?:' . Member . '\s*,\s*)*?'
	; The output when there is one, then the proof the entry types or runs something.
	Pattern := 'i)^(?|"(' . StrBody . ')"|([A-Za-z0-9_\-]+))\s*=\s*'
		. '(?=(?:' . Skip . 'output\s*=\s*"(' . StrBody . ')")?)'
		. '(?=' . Skip . '(?:output|action|workflow|erase_trigger)\s*=)'
	for Key in CapturedKeys {
		Value := (Key == "priority") ? "([0-9]+)(?=\s*[,}])" : "(true|false)"
		Pattern .= '(?=(?:' . Skip . Key . '\s*=\s*' . Value . ')?)'
	}
	return Pattern . '\{\s*' . Member . '(?:\s*,\s*' . Member . ')*\s*\}'
}





/**
 * Decodes the two texts of an entry. TOML forbids some escapes (« \u0000 », half a
 * character): an entry that holds one is left out by its reader, so that a damaged
 * line never costs the user the other hotstrings of the file.
 * @param {String} RawTrigger The trigger as written between its quotes.
 * @param {String} RawOutput The output as written between its quotes.
 * @param {VarRef} Trigger Receives the trigger.
 * @param {VarRef} Output Receives the output.
 * @returns {Boolean} False when one of them is no TOML text.
 */
HS_DecodeEntryTexts(RawTrigger, RawOutput, &Trigger, &Output) {
	try {
		Trigger := UnescapeTomlString(RawTrigger)
		Output := UnescapeTomlString(RawOutput)
		return true
	} catch {
		return false
	}
}

/** Says that one hotstring of a section is left out, never what it holds. */
_HS_ReportLeftOut(Where, Reason) {
	try LoggerError("TomlLoader", "Section [{1}]: one hotstring is left out ({2}); the others load.", Where, Reason)
}

/**
 * Writes a short entry (« trigger = "text" ») as the table it stands for: a whole
 * word, expanded by an end character, any case, never chained, as LoadExtTomlFile
 * registers it.
 * @param {String} Line The entry line.
 * @returns {String} The table entry, or the line itself when it is no short entry.
 */
HS_ShortEntryAsTable(Line) {
	global _HOTSTRING_SIMPLE_ENTRY_PATTERN
	if !RegExMatch(TOML_StripInlineComment(Line), _HOTSTRING_SIMPLE_ENTRY_PATTERN, &Short)
		return Line
	return '"' . (Short[1] != "" ? Short[1] : Short[2]) . '" = { output = "' . Short[3]
		. '", is_word = true, final_result = true }'
}

/**
 * The action fields of an entry whose booleans are AutoHotkey 0/1 or TOML_Bool
 * (the personal model, a decoded TOML row), checked by HSE_ActionEntryFields.
 * @param {Map} Entry The entry.
 * @param {String} Refusal Set to the refusal of HSE_ActionEntryFields, "" otherwise.
 * @returns {Map|Integer} The action fields, or 0 for an entry that runs no action.
 */
HS_EntryActionFields(Entry, &Refusal := "") {
	global JSON_TRUE, JSON_FALSE
	Probe := Map()
	for Key in ["action", "workflow"]
		if Entry.Has(Key)
			Probe[Key] := Entry[Key]
	if Entry.Has("erase_trigger") {
		Erase := Entry["erase_trigger"]
		if Erase is TOML_Bool
			Erase := Erase.Value
		Probe["erase_trigger"] := (Erase is Integer && (Erase == 0 || Erase == 1))
			? (Erase ? JSON_TRUE : JSON_FALSE) : Erase
	}
	return HSE_ActionEntryFields(Probe, &Refusal)
}

/**
 * The language tag of an entry line the entry pattern matched: the languages in
 * which a word fires it (`conflicts = ["de", "en"]`), read through the typed
 * document reader so a `conflicts =` spelled inside the output is never the key.
 * An unknown code is logged and dropped (the CI gate refuses one in the bundled
 * catalogue, so it is a hand edit).
 * @param {String} Line The entry line.
 * @returns {String} The known codes joined by commas ("de,en"), "" when none.
 */
HS_EntryLineConflicts(Line) {
	if !InStr(Line, "conflicts")
		return ""
	Delimiter := _TOML_AssignmentDelimiter(Line)
	if !Delimiter
		return ""
	Value := _TOML_DocumentValue(TOML_StripInlineComment(SubStr(Line, Delimiter + 1)))
	if !(Value is Map) || !Value.Has("conflicts")
		return ""
	Known := LanguageConflicts_CheckTag(Value["conflicts"], &Unknown)
	if Unknown.Length
		try LoggerError("TomlLoader", "Hotstring entry ignores unknown conflicts languages: {1}.", LanguageConflicts_Join(Unknown, ", "))
	return LanguageConflicts_Join(Known, ",")
}

/**
 * Whether an entry line the entry pattern matched is a template entry, read
 * through the typed document reader so a `template =` spelled inside the output
 * is never the key. Fails closed: a line that cannot be read as an inline table
 * after the cheap prefilter counts as a template, so it is never typed.
 * @param {String} Line The entry line.
 * An entry that names several results is one too: admission refuses it without the flag.
 * @returns {Boolean} Whether the entry opts into the output template.
 */
HS_EntryLineTemplate(Line) {
	if !RegExMatch(Line, "i)(?:template|alternatives|pick)\s*=")
		return false
	try {
		Delimiter := _TOML_AssignmentDelimiter(Line)
		if !Delimiter
			return true
		Value := _TOML_DocumentValue(TOML_StripInlineComment(SubStr(Line, Delimiter + 1)))
		if !(Value is Map)
			return true
		for Key, Member in Value {
			Lower := StrLower(Key)
			if (Lower == "alternatives" || Lower == "pick")
				return true
			if (Lower == "template" && (!(Member is TOML_Bool) || Member.Value))
				return true
		}
	} catch {
		return true
	}
	return false
}

/**
 * Whether an entry line the entry pattern matched is a personal entry the user
 * turned off in the editor (`enabled = false`): the file keeps it, the editor
 * shows it, nothing registers it. Read through the typed document reader so an
 * `enabled =` spelled inside the output is never the key. Fails closed, as
 * HS_EntryLineTemplate does: a line that cannot be read after the cheap
 * prefilter counts as turned off, so it is never typed.
 * @param {String} Line The entry line.
 * @returns {Boolean} Whether the entry is turned off.
 */
HS_EntryLineDisabled(Line) {
	if !RegExMatch(Line, "i)enabled\s*=")
		return false
	try {
		Delimiter := _TOML_AssignmentDelimiter(Line)
		if !Delimiter
			return true
		Value := _TOML_DocumentValue(TOML_StripInlineComment(SubStr(Line, Delimiter + 1)))
		if !(Value is Map)
			return true
		for Key, Member in Value {
			if StrLower(Key) == "enabled"
				return !(Member is TOML_Bool) || !Member.Value
		}
	} catch {
		return true
	}
	return false
}

/**
 * Admits a template entry line (HsTplAdmitEntry), read through the typed
 * document reader so its output and flags are the TOML values.
 * @param {String} Line The entry line.
 * @param {Map} Refusal Set to Map(reason, pos, name) when refused.
 * @returns {Map|Integer} The compiled template, or 0.
 */
HS_EntryLineAdmitTemplate(Line, &Refusal := 0) {
	; A line the typed reader cannot read as a table fails closed, refused like a
	; flag that is no boolean (HsTplAdmitEntry names the reason; the loader logs it).
	try {
		Delimiter := _TOML_AssignmentDelimiter(Line)
		Value := Delimiter ? _TOML_DocumentValue(TOML_StripInlineComment(SubStr(Line, Delimiter + 1))) : 0
	} catch {
		Value := 0
	}
	if !(Value is Map)
		return HsTplAdmitEntry("", "", false, &Refusal)
	Template := 0
	Output := ""
	HasAction := false
	Several := Map()
	for Key, Member in Value {
		Lower := StrLower(Key)
		if (Lower == "template")
			Template := (Member is TOML_Bool) ? (Member.Value ? 1 : 0) : ""
		else if (Lower == "output")
			Output := Member
		else if (Lower == "action" || Lower == "workflow")
			HasAction := true
		else if (Lower == "alternatives" || Lower == "pick")
			Several[Lower] := Member
	}
	return HsTplAdmitEntry(Output, Template, HasAction, &Refusal, Several)
}

/**
 * The action fields of an entry line the entry pattern matched, read through
 * the typed document reader so a key spelled inside the output is never one.
 * @param {String} Line The entry line.
 * @param {String} Refusal Set to the refusal of HSE_ActionEntryFields, or
 *   no_output for an entry that neither types nor runs anything.
 * @returns {Map|Integer} The action fields, or 0 for a text entry.
 */
HS_EntryLineAction(Line, &Refusal := "") {
	Refusal := ""
	if !RegExMatch(Line, "i)(?:action|workflow|erase_trigger)\s*=")
		return 0
	Delimiter := _TOML_AssignmentDelimiter(Line)
	if !Delimiter
		throw ValueError("A hotstring entry line has no assignment.")
	Value := _TOML_DocumentValue(TOML_StripInlineComment(SubStr(Line, Delimiter + 1)))
	if !(Value is Map)
		throw ValueError("A hotstring entry is not an inline table.")
	Fields := HS_EntryActionFields(Value, &Refusal)
	if Refusal == "" && !IsObject(Fields) && !Value.Has("output")
		Refusal := "no_output"
	return Refusal == "" ? Fields : 0
}

/**
 * Registers the action fields of one entry line on its options, or says why
 * the entry is skipped; an action entry is a final result, so nothing chains
 * off it (action_entry.ahk).
 * @param {String} Line The entry line.
 * @param {Map} Options The registration options, given "Action" and "FinalResult".
 * @param {String} Where The section, for the log line.
 * @returns {Boolean} Whether the entry is registered.
 */
HS_EntryApplyAction(Line, Options, Where) {
	Refusal := ""
	if HS_EntryLineTemplate(Line) {
		Compiled := HS_EntryLineAdmitTemplate(Line, &TemplateRefusal)
		if !IsObject(Compiled) {
			try LoggerWarn("TomlLoader", "Section [{1}]: a template entry is skipped ({2} at {3}, {4}); it is never typed with its braces.",
				Where, TemplateRefusal["reason"], TemplateRefusal["pos"], TemplateRefusal["name"] != "" ? TemplateRefusal["name"] : "-")
			return false
		}
		; The template is the output: never parsed as {Key} tokens, never a cascade.
		Options["Template"] := Compiled
		Options["OnlyText"] := true
		Options["FinalResult"] := true
		return true
	}
	try Fields := HS_EntryLineAction(Line, &Refusal)
	catch as Err
		Refusal := Err.Message
	if Refusal != "" {
		try LoggerWarn("TomlLoader", "Section [{1}]: an entry is skipped, its action fields are refused ({2}).",
			Where, Refusal)
		return false
	}
	if IsObject(Fields) {
		Options["Action"] := Fields
		Options["FinalResult"] := true
	}
	return true
}





; ========================================================
; ========================================================
; ======= 1/ TOML string and metadata load helpers =======
; ========================================================
; ========================================================

/**
 * Reads a priority as TOML spells an integer (75, 7_5, 0x10). Anything else, and
 * a number out of the priorities' range, is no priority on any OS.
 * @param {String} Raw The value as written.
 * @param {Integer} Priority Set to the priority, "" when there is none.
 * @returns {Boolean} Whether the value is a priority.
 */
TomlTrySpelledPriority(Raw, &Priority) {
		; The value is only looked at as an integer: « [ », « { » or a text with a bad
		; escape is no priority, and must not stop the reading of its file.
		_TOML_ReadInteger(Trim(Raw, " `t"), &Value)
		return HotstringsTryPriority(Value, &Priority)
}

; Extract the structural priority member through the shared quote-aware owner.
; Output text and trailing comments cannot participate in the priority cascade.
_ParseEntryPriority(Line, Fallback) {
		if !InStr(Line, "priority", false)
				return Fallback
		Delimiter := _TOML_AssignmentDelimiter(Line)
		if !Delimiter
				return Fallback
		RawTable := Trim(TOML_StripInlineComment(SubStr(Line, Delimiter + 1)))
		; A comma or a word left behind the table: the priority cannot be read, and the
		; entry keeps its section's. An error here lost every hotstring of the file.
		try Fields := TOML_ParseInlineTable(RawTable, (Raw) => Raw)
		catch
				return Fallback
		for Key, Raw in Fields {
				if StrLower(Key) != "priority"
						continue
				; A table (« priority.x = 1 ») is no priority either.
				return Raw is String && TomlTrySpelledPriority(Raw, &Priority) ? Priority : Fallback
		}
		return Fallback
}

; Active raw/derived reads share one admission per file. Nested activity and
; invalidation revoke an older read even when both cache entries are absent.
_TomlLoaderCacheReads() {
	static Reads := Map()
	return Reads
}

_TomlLoaderBeginCacheRead(FilePath) {
	global _TomlFileCache
	Key := _TOML_WriteRefusalKey(FilePath)
	Reads := _TomlLoaderCacheReads()
	PreviousCritical := Critical("On")
	try {
		Owner := {key: Key, raw: _TomlFileCache, readable: false}
		Reads[Key] := Owner
		return Owner
	} finally Critical(PreviousCritical)
}

_TomlLoaderCacheReadCurrent(Owner) {
	global _TomlFileCache
	return _TomlLoaderCacheReads().Get(Owner.key, 0) == Owner && _TomlFileCache == Owner.raw
}

_TomlLoaderEndCacheRead(Owner) {
	Reads := _TomlLoaderCacheReads()
	PreviousCritical := Critical("On")
	try {
		if Reads.Get(Owner.key, 0) == Owner
			Reads.Delete(Owner.key)
	} finally Critical(PreviousCritical)
}

; Also used by the admitted config snapshot's raw-cache publication.
_TomlLoaderInvalidateCacheRead(FilePath) {
	Key := _TOML_WriteRefusalKey(FilePath)
	Reads := _TomlLoaderCacheReads()
	PreviousCritical := Critical("On")
	try {
		if Reads.Has(Key)
			Reads.Delete(Key)
	} finally Critical(PreviousCritical)
}

; Publish only to the same derived Map captured before native reads or logs.
_TomlLoaderPublishCounts(Owner, FilePath, Counts, Cache) {
	global _TomlFileSectionCounts
	PreviousCritical := Critical("On")
	try {
		if _TomlLoaderCacheReadCurrent(Owner) && _TomlFileSectionCounts == Cache
			_TomlFileSectionCounts[FilePath] := Counts
	} finally Critical(PreviousCritical)
}

_TomlLoaderPublishGroup(Owner, CacheKey, Config, Cache) {
	global HotstringGroupConfig
	PreviousCritical := Critical("On")
	try {
		if _TomlLoaderCacheReadCurrent(Owner) && HotstringGroupConfig == Cache
			HotstringGroupConfig[CacheKey] := Config
	} finally Critical(PreviousCritical)
}

; Return cached UTF-8 content, reading on first access. A derived consumer lends
; its exact admission so a failed read cannot borrow a later read's cleared latch.
ReadTomlFile(FilePath, ReadOwner := 0) {
	global _TomlFileCache, _TomlUnreadableFiles
	PreviousCritical := Critical("On")
	try {
		if IsObject(ReadOwner) && !_TomlLoaderCacheReadCurrent(ReadOwner)
			return ""
		if _TomlFileCache.Has(FilePath) {
			if IsObject(ReadOwner)
				ReadOwner.readable := true
			PerfCount("toml.file_cache_hit")
			return _TomlFileCache[FilePath]
		}
	} finally Critical(PreviousCritical)
	PerfCount("toml.file_read")
	OwnsRead := !IsObject(ReadOwner)
	if OwnsRead
		ReadOwner := _TomlLoaderBeginCacheRead(FilePath)
	try {
		try Content := FileRead(FilePath, "UTF-8")
		catch as Err {
			; Existing missing files remain an admitted empty first-use source.
			Exists := FileExist(FilePath)
			LogFailure := false
			PreviousCritical := Critical("On")
			try {
				if Exists && _TomlLoaderCacheReadCurrent(ReadOwner) {
					_TomlUnreadableFiles[FilePath] := true
					LogFailure := true
				}
			} finally Critical(PreviousCritical)
			if LogFailure
				try LoggerError("TomlLoader", "Cannot read '{1}': {2}. Treated as empty for this call; not cached so a later read retries, and flagged unreadable so writers refuse to rebuild from it.", FilePath, Err.Message)
			return ""
		}
		PreviousCritical := Critical("On")
		try {
			if _TomlLoaderCacheReadCurrent(ReadOwner) {
				if _TomlUnreadableFiles.Has(FilePath)
					_TomlUnreadableFiles.Delete(FilePath)
				_TomlFileCache[FilePath] := Content
				ReadOwner.readable := true
			}
		} finally Critical(PreviousCritical)
		return Content
	} finally {
		if OwnsRead
			_TomlLoaderEndCacheRead(ReadOwner)
	}
}

; Helper to warm the section counts cache for a specific file.
_TomlWarmFileCounts(FilePath) {
		global _TomlFileSectionCounts
		PreviousCritical := Critical("On")
		try {
				if _TomlFileSectionCounts.Has(FilePath)
						return _TomlFileSectionCounts[FilePath]
				Cache := _TomlFileSectionCounts
		} finally Critical(PreviousCritical)
		Owner := _TomlLoaderBeginCacheRead(FilePath)
		try {
			; A bundled file the hotstring cache compiled is counted from the rows
			; it admitted at registration: scanning it again cost every bundled
			; catalogue line before the boot could publish the tray menu.
			Admitted := HotstringsCacheSectionCounts(FilePath)
			if Admitted is Map {
					_TomlLoaderPublishCounts(Owner, FilePath, Admitted, Cache)
					return Admitted
			}
			Counts := Map()
			if !FileExist(FilePath) {
					_TomlLoaderPublishCounts(Owner, FilePath, Counts, Cache)
					return Counts
			}

			Counts := TomlCountSectionEntries(HotstringsReadableText(FilePath, Owner))

			; Never memoise a count derived from a read that failed. ReadTomlFile
			; deliberately leaves an unreadable path uncached so the next caller retries;
			; caching the zero it produced here reinstated the very bug that rule removed,
			; one call level up — the menu showed the category as empty for the whole
			; session and no later successful read could reach this consumer again.
			if !Owner.readable || TOML_UnreadableFile(FilePath)
					return Counts
			_TomlLoaderPublishCounts(Owner, FilePath, Counts, Cache)
			return Counts
		} finally _TomlLoaderEndCacheRead(Owner)
}

; Whether a table describes the file, [_meta] or one below it, and holds no
; hotstring. « a_meta.b » is a section of the user's.
TomlIsMetaTable(Name) {
		return Name = "_meta" || InStr(Name, "_meta.") == 1
}

/**
 * Counts the hotstring entries of every section of a TOML text, the way the
 * menu counts a file no cache admitted.
 * @param {string} Content - Whole TOML file.
 * @returns {Map} Lowercase section -> number of entries.
 */
TomlCountSectionEntries(Content) {
		global _HOTSTRING_ENTRY_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN
		PerfCount("toml.section_count_scan")
		Counts := Map()
		CurrentSec := ""
		loop parse, Content, "`n`r" {
			Line := Trim(A_LoopField, " `t")
			if (Line == "" or SubStr(Line, 1, 1) == "#")
					continue

			; [[section]] or [section] header.
			; Stripped like LoadHotstringsSection does. This pattern is ANCHORED, so
			; a header carrying a trailing comment simply fails to match: the line
			; then falls through to the entry parser, fails that too, and continues —
			; leaving CurrentSec on the PREVIOUS section, so every entry below is
			; counted against the wrong one. That is why the menu's hotstring count
			; could disagree with the number of entries actually registered.
			if (SubStr(Line, 1, 1) == "["
			and RegExMatch(TOML_StripInlineComment(Line), "^\[+([^\[\]]+)\]+$", &SectionMatch)) {
					CurrentSec := StrLower(Trim(SectionMatch[1]))
					if !Counts.Has(CurrentSec)
							Counts[CurrentSec] := 0
					continue
			}

			; Match hotstring entry: key = value or key = { ... }
			; Skip every metadata block, not just the two flat forms: equality checks
			; let the dotted per-section form ([_meta.sections.<x>], [_meta.section_delays])
			; written by the config window slip through, so its delay/color/priority lines
			; were miscounted as hotstrings. Mirror _HotstringsCacheBuildRows' convention.
			; Count a line only when it matches one of the two shapes the loaders
			; actually register: the full inline-table entry (LoadHotstringsSection /
			; LoadExtTomlFile) or the simple key="value" entry (LoadExtTomlFile
			; fallback). A looser `key =` test over-counted non-entry lines, so the
			; displayed count could exceed the registered/cached row count.
			if (CurrentSec != "" and !TomlIsMetaTable(CurrentSec)) {
					; An entry turned off in the editor registers nothing, so no menu counts it.
					if ((RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN) and !HS_EntryLineDisabled(Line))
					or RegExMatch(TOML_StripInlineComment(Line), _HOTSTRING_SIMPLE_ENTRY_PATTERN)) {
							Counts[CurrentSec] := Counts[CurrentSec] + 1
					}
			}
		}
		return Counts
}

; Count hotstring entries inside a specific [[section]] of a TOML category file.
; Returns 0 when the file or section does not exist.
; Optimized to parse each file only ONCE and cache all section counts.
CountTomlSection(CategoryName, SectionName, FilePath := "") {
		global ScriptInformation, _SharedDir
		if (FilePath == "") {
				; A section a layout extension binds is counted in the file that
				; LoadHotstringsSection registers it from.
				FilePath := HotstringsBoundTomlPath(CategoryName, SectionName)
		}
		if (FilePath == "") {
				if (StrLower(CategoryName) == "personal"
				and IsSet(ScriptInformation)
				and ScriptInformation.Has("PersonalTomlPath")) {
						FilePath := ScriptInformation["PersonalTomlPath"]
				} else {
						FilePath := HotstringsBundledTomlPath(CategoryName)
				}
		}
		
		Counts := _TomlWarmFileCounts(FilePath)
		SName := StrLower(SectionName)
		return Counts.Has(SName) ? Counts[SName] : 0
}

; Count all hotstring entries across every [[section]] in a TOML category file.
; Returns 0 when the file does not exist or contains no matching entries.
CountTomlHotstrings(CategoryName, FilePath := "") {
		global ScriptInformation, _SharedDir
		BoundSections := Map()
		if (FilePath == "") {
				if (StrLower(CategoryName) == "personal"
				and IsSet(ScriptInformation)
				and ScriptInformation.Has("PersonalTomlPath")) {
						FilePath := ScriptInformation["PersonalTomlPath"]
				} else {
						FilePath := HotstringsBundledTomlPath(CategoryName)
						BoundSections := HotstringsBoundSections(CategoryName)
				}
		}

		Counts := _TomlWarmFileCounts(FilePath)
		Total := 0
		for Section, Count in Counts {
				; A section a layout extension binds is counted from its file below.
				if !BoundSections.Has(Section)
						Total += Count
		}
		for Section, BoundPath in BoundSections {
				BoundCounts := _TomlWarmFileCounts(BoundPath)
				Total += BoundCounts.Has(Section) ? BoundCounts[Section] : 0
		}
		return Total
}

; Resolve the (CategoryName, FilePath) pair ParseTomlGroupConfig was called with
; to the TOML file that actually backs it. Shared with the invalidator below so
; the cache key and the eviction key can never drift apart: the resolver calls
; ParseTomlGroupConfig("personal") while the config window calls it with an
; explicit path, and both must be recognised as the same file.
_ParseTomlGroupConfig_ResolveFile(CategoryName, FilePath := "") {
		global ScriptInformation, _SharedDir
		global _HotstringExtensionPaths
		if (FilePath != "") {
				return FilePath
		}
		LowerCat := StrLower(CategoryName)
		if IsSet(_HotstringExtensionPaths) && _HotstringExtensionPaths.Has(LowerCat)
				return _HotstringExtensionPaths[LowerCat]
		if (LowerCat == "personal"
				and IsSet(ScriptInformation)
				and ScriptInformation.Has("PersonalTomlPath")) {
				return ScriptInformation["PersonalTomlPath"]
		}
		return HotstringsBundledTomlPath(LowerCat)
}

; The name a log line may print for a hotstring category: the category itself when
; the driver ships it, the redaction policy's name placeholder when the user chose
; it (an extension or a personal file wherever it sits, a personal owner backed by
; no shipped file). The logger cannot do this at write time, because a bare name is
; not a path. Only a file of the shared folder proves the driver ships the category.
; @param Category {String} Category identity; may be empty.
; @returns {String} What the line may print.
HotstringCategoryLogName(Category) {
		global _SharedDir
		if (Category == "")
				return Category
		Path := _ParseTomlGroupConfig_ResolveFile(Category)
		if (InStr(Path, _SharedDir . "\") != 1 || !FileExist(Path))
				return LoggerMaskUserName(Category)
		return Category
}

; Evict all cache entries for a given file path so that the next call to
; ParseTomlGroupConfig or ReadTomlFile re-reads from disk. Called after
; _HCW_PatchTomlMeta writes changes to a personal TOML file.
_ParseTomlGroupConfig_InvalidatePath(FilePath) {
		global _TomlFileCache, HotstringGroupConfig, _TomlCountCache, _TomlFileSectionCounts
		PreviousCritical := Critical("On")
		try {
				_TomlLoaderInvalidateCacheRead(FilePath)
				if _TomlFileCache.Has(FilePath)
						_TomlFileCache.Delete(FilePath)
				if _TomlFileSectionCounts.Has(FilePath)
						_TomlFileSectionCounts.Delete(FilePath)
		} finally Critical(PreviousCritical)
		; One file is cached under more than one key: the engine/tooltip resolver
		; reaches personal_hotstrings.toml as the bare category "personal" while the
		; config window reaches it by absolute path. Deleting only the path left the
		; category-keyed entry alive, so a personal delay/priority edit re-registered
		; the engine from the PRE-edit [_meta] while the window displayed the new
		; value — with every signal saying the write had landed. Evict every key that
		; resolves to this file, not just the one the caller happened to name.
		for Key, _ in HotstringGroupConfig.Clone() {
				if (Key == FilePath) {
						HotstringGroupConfig.Delete(Key)
						continue
				}
				Resolved := ""
				try Resolved := _ParseTomlGroupConfig_ResolveFile(Key)
				if (Resolved != "" and Resolved == FilePath) {
						HotstringGroupConfig.Delete(Key)
				}
		}
		; The resolved hotstring delay/color for this group may now differ, so drop
		; the memoised HotstringsResolve results too (defined in hotstrings_config.ahk).
		try HotstringsResolveBumpGen()
		; Legacy count cache invalidation
		for Key, _ in _TomlCountCache.Clone() {
				if InStr(Key, FilePath) {
						_TomlCountCache.Delete(Key)
				}
		}
}

; Unescapes TOML basic-string contents through the shared complete codec.
; The generator at static/hotstrings/0_generate_hotstrings.py writes
; trigger/output with these escapes, so we mirror the inverse transform here.
UnescapeTomlString(s) {
		return TOML_UnescapeBasicStringContents(s)
}





; =======================================================
; =======================================================
; ======= 2/ High-level hotstring section loading =======
; =======================================================
; =======================================================

; The rows of a section served by the bundled cache, with the registrar that
; registers any run of them exactly as LoadHotstringsSection would, so a deferred
; caller can register the section in slices. 0 when the section takes another
; path (a layout-bound file, a cache miss): the caller loads it whole.
; @return {Object|Integer} { Rows: Array, Register: Func(Rows) } or 0.
HotstringsSectionCachedRows(CategoryName, SectionName, FeatureConfig, ExtraOptions := Map()) {
		global _HS_CACHE_ROWS
		Admitted := _HotstringsSectionAdmit(CategoryName, SectionName, FeatureConfig)
		if !Admitted.Cached or !_HS_CACHE_ROWS.Has(Admitted.LoaderKey)
				return 0
		LoaderKey := Admitted.LoaderKey, Config := Admitted.Config, Priority := Admitted.Priority
		return { Rows: _HS_CACHE_ROWS[LoaderKey],
			Register: (Rows) => _HsCacheRegisterRows(LoaderKey, Rows, Config, ExtraOptions, Priority) }
}

; The admission, delay and priority cascade every section load shares, and the
; path it takes: the bundled cache, or a TOML file.
; @return {Object} { Config, Priority, LoaderKey, BoundPath, Cached }
_HotstringsSectionAdmit(CategoryName, SectionName, FeatureConfig) {
		global _GENERATED_HOTSTRINGS

		; Accept either shape transparently
		if (IsObject(FeatureConfig) and Type(FeatureConfig) == "Map") {
				_V1Compat := { Enabled: false }
				if FeatureConfig.Has("enabled") {
						_V1Compat.Enabled := FeatureConfig["enabled"]
				}
				if FeatureConfig.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS) {
						_V1Compat.TimeActivationSeconds := FeatureConfig[ConfigLeaf.TIME_ACTIVATION_SECONDS]
				}
				FeatureConfig := _V1Compat
		}

		HotstringsCommonRequireAdmission(CategoryName, FeatureConfig.HasOwnProp("Enabled") ? FeatureConfig.Enabled : false)

		; Delay and the section/file/source priority both come from the same override
		; cascade as color (HotstringsResolve). The resolved priority already folds in
		; the source-default fallback (personal 50 > package 30 > common 10); the
		; individual per-hotstring level overrides it per entry below. _HSE_SourcePriority
		; is the pre-resolve default in case HotstringsResolve throws.
		ResolvedPriority := _HSE_SourcePriority(CategoryName)
		try {
				Resolved := HotstringsResolve(CategoryName, SectionName)
				if (Resolved.Delay != "") {
						FeatureConfig.TimeActivationSeconds := Resolved.Delay
				}
				if (Resolved.HasOwnProp("Priority") and Resolved.Priority != "") {
						ResolvedPriority := Resolved.Priority
				}
		}

		; Fast path — bundled categories served from the self-healing .tsv cache.
		; HotstringsCacheEnsure (hotstrings/engine/catalogue/cache.ahk) loads the cache
		; once and populates _GENERATED_HOTSTRINGS with a registrar per cached section;
		; a cache miss leaves the map empty so we fall through to the TOML parse below.
		HotstringsCacheEnsure()
		LoaderKey := StrLower(CategoryName) . "." . StrLower(SectionName)
		; A category or section a layout extension binds (SFB reduction, rolls, the
		; magic key's repeat corrections on Ergopti) loads from the extension's file
		; and never from the cache, which only compiles the bundled folder.
		BoundPath := HotstringsBoundTomlPath(CategoryName, SectionName)
		Cached := (BoundPath == ""
			and IsSet(_GENERATED_HOTSTRINGS)
			and StrLower(CategoryName) != "personal"
			and _GENERATED_HOTSTRINGS.Has(LoaderKey))
		return { Config: FeatureConfig, Priority: ResolvedPriority, LoaderKey: LoaderKey,
			BoundPath: BoundPath, Cached: Cached }
}

; Register every hotstring of a given [[section]] defined inside a TOML file
; located under ..\..\..\..\hotstrings\engine\<CategoryName>.toml (relative to the script).
; Hotstrings flagged as commented-out in TOML (line starting with "#") are
; skipped, mirroring AHK source lines starting with ";".
LoadHotstringsSection(CategoryName, SectionName, FeatureConfig, ExtraOptions := Map()) {
		global ScriptInformation, _GENERATED_HOTSTRINGS, _SharedDir

		Admitted := _HotstringsSectionAdmit(CategoryName, SectionName, FeatureConfig)
		FeatureConfig := Admitted.Config
		ResolvedPriority := Admitted.Priority
		LoaderKey := Admitted.LoaderKey
		BoundPath := Admitted.BoundPath
		if Admitted.Cached {
				try LoggerTrace("TomlLoader", "Using generated loader for [{1}.{2}].",
						HotstringCategoryLogName(CategoryName), SectionName)
				GeneratedFn := _GENERATED_HOTSTRINGS[LoaderKey]
				; Thread the section/file/source-resolved priority into the cache registrar
				; so a cached entry with no individual override registers at the SAME
				; priority the TOML fallback would compute via _ParseEntryPriority(Line,
				; ResolvedPriority). Without this the fast/cached path and the fallback
				; could resolve different collision priorities for the same TOML.
				GeneratedFn(FeatureConfig, ExtraOptions, ResolvedPriority)
				try LoggerDone("TomlLoader", "Generated section [{1}.{2}] loaded.",
						HotstringCategoryLogName(CategoryName), SectionName)
				return
		}
		if (BoundPath != "") {
				FilePath := BoundPath
		} else if (StrLower(CategoryName) == "personal"
		and IsSet(ScriptInformation)
		and ScriptInformation.Has("PersonalTomlPath")) {
				FilePath := ScriptInformation["PersonalTomlPath"]
		} else {
				FilePath := HotstringsBundledTomlPath(CategoryName)
		}
		if !FileExist(FilePath) {
				try LoggerWarn("TomlLoader", "Section [{1}.{2}]: file {3} not found.",
						HotstringCategoryLogName(CategoryName), SectionName, LoggerMaskUserName(FilePath))
				return
		}
		try LoggerTrace("TomlLoader", "Loading section [{1}.{2}]…", HotstringCategoryLogName(CategoryName), SectionName)
		Loaded := 0
		Where := HotstringCategoryLogName(CategoryName) . "." . SectionName

		TimeActivationSeconds := FeatureConfig.HasOwnProp("TimeActivationSeconds") ? FeatureConfig.TimeActivationSeconds : 0
		TargetSection := StrLower(SectionName)

		FileContent := HotstringsReadableText(FilePath)
		for Entry in HotstringsSectionEntries(FilePath, FileContent, TargetSection) {
				Line := Entry.Line
				Match := Entry.Match
				if !HS_DecodeEntryTexts(Match[1], Match[2], &Trigger, &Output) {
						_HS_ReportLeftOut(Where, "a text TOML refuses")
						continue
				}
				Trigger := StrReplace(Trigger, "★", ScriptInformation["MagicKey"])
				; The REPLACEMENT carries the marker too — the bundled corpus ships
				; entries whose output is the magic key itself. Substituting only the
				; trigger emitted a literal U+2605 the user cannot type, while the
				; preview index (hotstring_registry.ahk) substitutes both sides, so the
				; tooltip promised one string and the engine typed another.
				Output := StrReplace(Output, "★", ScriptInformation["MagicKey"])
				IsWord := (Match[3] == "true")
				AutoExpand := (Match[4] == "true")
				IsCaseSens := (Match[5] == "true")
				FinalResult := (Match[6] == "true")
				StrictCase := (Match[7] == "true")

				Flags := ""
				if AutoExpand
						Flags .= "*"
				if !IsWord
						Flags .= "?"
				if StrictCase
						Flags .= "C"

				; Individual per-hotstring priority — the top of the cascade
				; (individual > section > file > source default). Falls back to the
				; resolved section/source value when the entry has no `priority` key.
				EntryPriority := _ParseEntryPriority(Line, ResolvedPriority)

				; The caller's options first, the per-entry values on top. Naming the
				; single key worth forwarding is what let the cache path silently drop
				; IsPrivate; this path is the one the cache reproduces 1:1, so the two
				; forward the same way or the fallback quietly means something else.
				Options := ExtraOptions.Clone()
				Options["TimeActivationSeconds"] := TimeActivationSeconds
				Options["FinalResult"] := FinalResult
				Options["Category"] := CategoryName
				Options["Section"] := SectionName
				Options["Priority"] := EntryPriority
				if !HS_EntryApplyAction(Line, Options, Where)
						continue
				; « Ne plus jamais corriger ce mot », and the entry's language tag: the
				; same two steps as the cache registrar (_HsCacheRegisterRows).
				if LanguageConflicts_IsDisabled(CategoryName, SectionName, UnescapeTomlString(Match[1]))
						continue
				try Conflicts := HS_EntryLineConflicts(Line)
				catch {
						_HS_ReportLeftOut(Where, "a line TOML refuses")
						continue
				}
				if Conflicts != ""
						Options["ConflictMask"] := LanguageConflicts_TagMask(StrSplit(Conflicts, ","))
				if StrLower(CategoryName) != "personal"
						Options["SourceTrigger"] := UnescapeTomlString(Match[1])

				HSE_RegisterFromTomlFlags(IsCaseSens, Flags, Trigger, Output, Options)
				Loaded += 1
		}
		try LoggerDone("TomlLoader", "Section [{1}.{2}]: {3} entry(ies) loaded.",
				HotstringCategoryLogName(CategoryName), SectionName, Loaded)
}

/**
 * The entry lines of one section of a hotstring file, from an index of every
 * section built in one pass while the text read is unchanged. A layout extension
 * binds about sixteen sections to its files and the personal file has several,
 * and each section load scanned the whole file again, about 120 ms of the
 * hotstring stage on the maintainer's PC (perf-hotstring-section-index-2026-11-17).
 * An edited text is indexed again on its next read.
 * @param {String} FilePath The file's path, the identity of its index.
 * @param {String} FileContent The file's text, as the caller just read it.
 * @param {String} Section The lowercase section name.
 * @returns {Array} { Line, Match } per entry, in file order; empty for an absent section.
 */
HotstringsSectionEntries(FilePath, FileContent, Section) {
		global _HOTSTRING_ENTRY_PATTERN
		static Known := Map()
		if !Known.Has(FilePath) || !(Known[FilePath].Text == FileContent) {
				Sections := Map()
				CurrentSection := ""
				loop parse, FileContent, "`n`r" {
						Line := Trim(A_LoopField, " `t")
						if (Line == "" or SubStr(Line, 1, 1) == "#")
								continue
						; Comment cut first — this pattern is anchored, so a commented header
						; would not match, would fall through as a non-key line, and would leave
						; CurrentSection pointing at the PREVIOUS section.
						if RegExMatch(TOML_StripInlineComment(Line), "^\[+([^\[\]]+)\]+$", &SectionMatch) {
								CurrentSection := StrLower(Trim(SectionMatch[1]))
								continue
						}
						; A table that describes the file holds no hotstring, as the counter says.
						if TomlIsMetaTable(CurrentSection)
								continue
						if !RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN, &Match) {
								Line := HS_ShortEntryAsTable(Line)
								if !RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN, &Match)
										continue
						}
						; Turned off in the editor: kept in the file, never registered.
						if HS_EntryLineDisabled(Line)
								continue
						if !Sections.Has(CurrentSection)
								Sections[CurrentSection] := []
						Sections[CurrentSection].Push({ Line: Line, Match: Match })
				}
				Known[FilePath] := { Text: FileContent, Sections: Sections }
		}
		return Known[FilePath].Sections.Get(Section, [])
}

; Register admitted sections together so physical TOML order survives boundaries.
; Callers own the admission map; unknown and disabled sections do not register.
LoadHotstringsCategory(CategoryName, Sections, ExtraOptions := Map()) {
	Step := HotstringsCategoryCachedRows(CategoryName, Sections, ExtraOptions)
	if Step {
		Step.Register.Call(Step.Rows)
		return
	}
	; Bound sources keep their native section owner and its existing order policy.
	for Section, Config in Sections {
		if (Config is Map) && Config.Get("enabled", false)
			LoadHotstringsSection(CategoryName, Section, Config, ExtraOptions)
	}
}

; The cached rows of a category's enabled sections in the catalogue's source
; order, with the registrar that registers any run of them exactly as
; LoadHotstringsCategory does, so a deferred caller can register them in slices.
; 0 when a layout extension binds the category: a missing bound file never grants
; permission to use the bundled cache, and the caller loads it section by section.
; @return {Object|Integer} { Rows: Array, Register: Func(Rows) } or 0.
HotstringsCategoryCachedRows(CategoryName, Sections, ExtraOptions := Map()) {
	global _HS_CACHE_ROWS
	for Section, Config in Sections
		HotstringsCommonRequireAdmission(CategoryName, (Config is Map) ? Config.Get("enabled", false) : false)
	if HotstringsBoundTomlPath(CategoryName) != "" || HotstringsBoundSections(CategoryName).Count
		return 0
	HotstringsCacheEnsure()
	Category := StrLower(CategoryName)
	Configs := Map(), Priorities := Map()
	for Section, Config in Sections {
		if !(Config is Map) || !Config.Get("enabled", false)
			continue
		Resolved := HotstringsResolve(CategoryName, Section)
		Configs[Section] := { Enabled: true, TimeActivationSeconds: Resolved.Delay }
		Priorities[Section] := Resolved.Priority
	}
	if !_HS_CACHE_ROWS.HasOwnProp("SourceOrder")
		throw Error("Hotstring source order is unavailable.")
	Records := []
	for Record in _HS_CACHE_ROWS.SourceOrder {
		Parts := StrSplit(Record[1], ".",, 2)
		if Parts[1] != Category || Parts.Length != 2 || !Configs.Has(Parts[2])
			continue
		Records.Push(Record)
	}
	return { Rows: Records, Register: (Run) => _HsCacheRegisterSourceRecords(Run, Configs, Priorities, ExtraOptions) }
}

; Registers source-ordered cache records, one [LoaderKey, Row] pair each.
_HsCacheRegisterSourceRecords(Records, Configs, Priorities, ExtraOptions) {
	for Record in Records {
		Parts := StrSplit(Record[1], ".",, 2)
		_HsCacheRegisterRows(Record[1], [Record[2]], Configs[Parts[2]], ExtraOptions, Priorities[Parts[2]])
	}
}

; Load all hotstring entries from every [[section]] in an arbitrary TOML file.
LoadExtTomlFile(FilePath, CategoryLabel, SelectedSection := "", PersonalSource := unset, AdoptedOwner := unset) {
		if IsSet(AdoptedOwner) && (!IsSet(PersonalSource) || !(AdoptedOwner is PersonalFileAdoptedOwner)
				|| !AdoptedOwner.Authorize(FilePath, PersonalSource))
				throw Error("The explicit personal-file activation owner is unavailable.")
		if IsSet(PersonalSource) && !PersonalFileDescriptorValid(PersonalSource)
				throw TypeError("Invalid personal hotstring source descriptor.")
		global ScriptInformation, _HOTSTRING_ENTRY_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN, HSE_PRIORITY_PACKAGE
		global HS_TOML_SECTION_HEADER_PATTERN
		if !FileExist(FilePath) {
				if SelectedSection != ""
						throw Error("The selected extension source is unavailable: " . FilePath)
				try LoggerWarn("TomlLoader", "Extension TOML '{1}' not found — skipped.", LoggerMaskUserName(FilePath))
				return
		}
		try LoggerStart("TomlLoader", "Loading extension TOML '{1}'…", LoggerMaskUserName(FilePath))
		TotalLoaded := 0
		CurrentSection := ""
		SplitPath FilePath, , , , &CategoryName
		FileContent := IsSet(AdoptedOwner) ? AdoptedOwner.parsedContent : HotstringsReadableText(FilePath)
		if SelectedSection != "" && TOML_UnreadableFile(FilePath)
				throw Error("The selected extension source could not be read: " . FilePath)
		SelectedFound := false
		loop parse, FileContent, "`n`r" {
				Line := Trim(A_LoopField, " `t")
				if (Line == "" or SubStr(Line, 1, 1) == "#") {
						continue
				}
				; Stripped for the same reason as the counter above and
				; LoadHotstringsSection: an anchored pattern silently mis-attributes
				; every following entry when a header carries a trailing comment.
				if RegExMatch(TOML_StripInlineComment(Line), HS_TOML_SECTION_HEADER_PATTERN, &SecM) {
						CurrentSection := IsSet(AdoptedOwner) ? PersonalFileControls.SectionName(SecM[1]) : StrLower(Trim(SecM[1]))
						if CurrentSection == SelectedSection
								SelectedFound := true
						continue
				}
				if (CurrentSection == "") {
						continue
				}
				if SelectedSection != "" && CurrentSection != SelectedSection
						continue
				; Metadata blocks ([_meta], [_meta.sections], [_meta.sections.<x>]) describe
				; the file — they are NOT hotstrings. Skip them so a key like
				; description="Hotstrings personnels" or a section label never registers as
				; an expandable trigger (mirrors CountTomlSection and _HotstringsCacheBuildRows).
				if TomlIsMetaTable(CurrentSection) {
						continue
				}
				if IsSet(AdoptedOwner) && !AdoptedOwner.Enabled(CurrentSection)
						continue
				if !RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN, &Match) {
						if RegExMatch(TOML_StripInlineComment(Line), _HOTSTRING_SIMPLE_ENTRY_PATTERN, &SimpleM) {
								if !HS_DecodeEntryTexts((SimpleM[1] != "") ? SimpleM[1] : SimpleM[2], SimpleM[3], &Trigger, &Output) {
										_HS_ReportLeftOut(CurrentSection, "a text TOML refuses")
										continue
								}
								Trigger := StrReplace(Trigger, "★", ScriptInformation["MagicKey"])
								; Same marker substitution on the replacement as on the trigger:
								; an extension pack whose output is the magic key must emit the
								; user's key, not the corpus placeholder.
								Output  := StrReplace(Output, "★", ScriptInformation["MagicKey"])
								Options := Map("TimeActivationSeconds", 0, "FinalResult", true, "Priority", HSE_PRIORITY_PACKAGE)
								Options["Category"] := IsSet(AdoptedOwner) ? AdoptedOwner.id : CategoryLabel
								Options["Section"] := CurrentSection
								if IsSet(PersonalSource)
									Options["PersonalSource"] := PersonalSource
								; Provenance must not adopt a new activation owner for whole-file packs.
								if SelectedSection == "" && !IsSet(AdoptedOwner)
										Options["Group"] := "default"
								if SelectedSection != "" {
										Resolved := HotstringsResolve(CategoryLabel, CurrentSection)
										Options["Priority"] := Resolved.Priority
										Options["TimeActivationSeconds"] := Resolved.Delay
								}
								if IsSet(AdoptedOwner) {
									Resolved := AdoptedOwner.Resolve(CurrentSection)
									Options["Group"] := AdoptedOwner.id . "." . CurrentSection
									Options["Priority"] := Resolved.Priority
									Options["TimeActivationSeconds"] := Resolved.Delay
								}
								CreateCaseSensitiveHotstrings("", Trigger, Output, Options)
								TotalLoaded += 1
						}
						continue
				}
				; A personal entry turned off in the editor: kept, never registered.
				if HS_EntryLineDisabled(Line)
						continue
				if !HS_DecodeEntryTexts(Match[1], Match[2], &Trigger, &Output) {
						_HS_ReportLeftOut(CurrentSection, "a text TOML refuses")
						continue
				}
				Trigger    := StrReplace(Trigger, "★", ScriptInformation["MagicKey"])
				Output     := StrReplace(Output, "★", ScriptInformation["MagicKey"])
				IsWord     := (Match[3] == "true")
				AutoExpand := (Match[4] == "true")
				IsCaseSens := (Match[5] == "true")
				FinalResult := (Match[6] == "true")
				StrictCase := (Match[7] == "true")
				Flags := ""
				if AutoExpand
						Flags .= "*"
				if !IsWord
						Flags .= "?"
				if StrictCase
						Flags .= "C"

				SectionName := CurrentSection
				IsRepeat := (StrLower(CategoryName) == "magickey" and SectionName == "repeatcorrections"
						and InStr(Trigger, ScriptInformation["MagicKey"]) > 0)
				EntryPriority := _ParseEntryPriority(Line, HSE_PRIORITY_PACKAGE)
				Options := Map("TimeActivationSeconds", 0, "FinalResult", FinalResult, "IsRepeat", IsRepeat, "Priority", EntryPriority)
				Options["Category"] := IsSet(AdoptedOwner) ? AdoptedOwner.id : CategoryLabel
				Options["Section"] := CurrentSection
				if IsSet(PersonalSource)
					Options["PersonalSource"] := PersonalSource
				; Provenance must not adopt a new activation owner for whole-file packs.
				if SelectedSection == "" && !IsSet(AdoptedOwner)
						Options["Group"] := "default"
				if SelectedSection != "" {
						Resolved := HotstringsResolve(CategoryLabel, CurrentSection)
						Options["Priority"] := _ParseEntryPriority(Line, Resolved.Priority)
						Options["TimeActivationSeconds"] := Resolved.Delay
				}
				if IsSet(AdoptedOwner) {
					Resolved := AdoptedOwner.Resolve(CurrentSection)
					Options["Group"] := AdoptedOwner.id . "." . CurrentSection
					Options["Priority"] := _ParseEntryPriority(Line, Resolved.Priority)
					Options["TimeActivationSeconds"] := Resolved.Delay
				}
				if !HS_EntryApplyAction(Line, Options, CurrentSection)
						continue
				HSE_RegisterFromTomlFlags(IsCaseSens, Flags, Trigger, Output, Options)
				TotalLoaded += 1
		}
		if SelectedSection != "" && !SelectedFound
				throw Error("The selected extension section is unavailable: " . SelectedSection)
		; Neither the label nor the file: both carry a name the user chose, and the
		; redactor only masks a path under the configuration directory.
		try LoggerSuccess("TomlLoader", "Extension TOML '{1}': {2} entry(ies) loaded.", LoggerMaskUserName(FilePath), TotalLoaded)
		return TotalLoaded
}

; Fold common French accented characters to their ASCII equivalent.
FoldAsciiLower(Str) {
		Result := StrLower(Str)
		Result := StrReplace(Result, "à", "a")
		Result := StrReplace(Result, "â", "a")
		Result := StrReplace(Result, "ä", "a")
		Result := StrReplace(Result, "é", "e")
		Result := StrReplace(Result, "è", "e")
		Result := StrReplace(Result, "ê", "e")
		Result := StrReplace(Result, "ë", "e")
		Result := StrReplace(Result, "î", "i")
		Result := StrReplace(Result, "ï", "i")
		Result := StrReplace(Result, "ô", "o")
		Result := StrReplace(Result, "ö", "o")
		Result := StrReplace(Result, "ù", "u")
		Result := StrReplace(Result, "û", "u")
		Result := StrReplace(Result, "ü", "u")
		Result := StrReplace(Result, "ç", "c")
		return Result
}



; Parse the ``[_meta]`` and ``[_meta.sections.<name>]`` blocks of a category TOML.
global HotstringGroupConfig := Map()

ParseTomlGroupConfig(CategoryName, FilePath := "") {
		global ScriptInformation, HotstringGroupConfig, _SharedDir
		LowerCat := StrLower(CategoryName)
		CacheKey := (FilePath != "") ? FilePath : LowerCat
		PreviousCritical := Critical("On")
		try {
				if HotstringGroupConfig.Has(CacheKey) {
						PerfCount("toml.group_config_hit")
						return HotstringGroupConfig[CacheKey]
				}
				Cache := HotstringGroupConfig
		} finally Critical(PreviousCritical)
		PerfCount("toml.group_config_parse")

		; Resolved through the shared helper so _ParseTomlGroupConfig_InvalidatePath
		; recognises exactly the same file for a bare-category key as for a path one.
		FilePath := _ParseTomlGroupConfig_ResolveFile(CategoryName, FilePath)

		Owner := _TomlLoaderBeginCacheRead(FilePath)
		try {
			Config := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Sections: Map() }
			if !FileExist(FilePath) {
					; Cache the missing-file result under CacheKey (the same key the lookup at
					; the top of this function checks and that _ParseTomlGroupConfig_InvalidatePath
					; deletes). Keying it under LowerCat instead made explicit-path calls never
					; cache-hit and left a stale empty Config unreachable by invalidation.
					_TomlLoaderPublishGroup(Owner, CacheKey, Config, Cache)
					return Config
			}

			Mode := ""
			CurrentSec := ""

			FileContent := HotstringsFileText(FilePath, Owner)
			loop parse, FileContent, "`n`r" {
					Line := Trim(A_LoopField, " `t")
					if (Line == "" or SubStr(Line, 1, 1) == "#") {
							continue
					}
					Line := Trim(TOML_StripInlineComment(Line), " `t")
					if (Line == "")
							continue
					if (SubStr(Line, 1, 2) == "[[") {
							; Settings may follow the hotstrings, as the personal editor writes them.
							; A bundled file has none there, and its thousands of lines are not read.
							if (InStr(FileContent, "[_meta", true, -1) < InStr(FileContent, "[[", true))
									break
							Mode := ""
							CurrentSec := ""
							continue
					}
					if RegExMatch(Line, "^\[_meta\.sections\.([A-Za-z0-9_\-]+)\]$", &SecMatch) {
							Mode := "meta_section"
							CurrentSec := StrLower(SecMatch[1])
							if !Config.Sections.Has(CurrentSec) {
									Config.Sections[CurrentSec] := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Description: "" }
							}
							continue
					}
					if RegExMatch(Line, "^\[_meta\.section_delays\]$") {
							Mode := "meta_section_delays"
							CurrentSec := ""
							continue
					}
					if (Line == "[_meta]") {
							Mode := "meta"
							continue
					}
					if RegExMatch(Line, "^\[([^\[\]]+)\]$", &HeaderMatch) {
							Mode := ""
							CurrentSec := ""
							continue
					}

					if (Mode == "meta") {
							if RegExMatch(Line, "^delay\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*$", &NumMatch) {
							if TOML_TryParseNumber(NumMatch[1], &Delay)
									and TickTryDurationMsFromSeconds(Delay, &DelayMs)
									Config.Delay := Delay
							} else if RegExMatch(Line, '^color\s*=\s*"((?:[^"\\]++|\\.)*+)"$', &ColMatch) {
									; Nor does a text that TOML refuses.
									try Config.Color := UnescapeTomlString(ColMatch[1])
							} else if RegExMatch(Line, "^show_tooltip\s*=\s*(true|false)\s*$", &BoolMatch) {
									Config.ShowTooltip := (BoolMatch[1] == "true")
							} else if RegExMatch(Line, "^priority\s*=\s*(\S+)$", &PrioMatch) {
							if TomlTrySpelledPriority(PrioMatch[1], &Priority)
									Config.Priority := Priority
							} else if RegExMatch(Line, "^(glyph|glyph_name_key)\s*=\s*(.+)$", &GlyphMatch) {
									; Kept as typed, an own property only when declared: the
									; resolver (category_glyph.ahk) refuses what is not one symbol.
									GlyphProp := (GlyphMatch[1] == "glyph") ? "Glyph" : "GlyphNameKey"
									; Nor does a value that TOML refuses stop the reading of the file.
									try Config.%GlyphProp% := TOML_CoerceValue(GlyphMatch[2], true)
									catch
											Config.%GlyphProp% := ""
							}
					} else if (Mode == "meta_section" and CurrentSec != "") {
							Sec := Config.Sections[CurrentSec]
							if RegExMatch(Line, "^delay\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*$", &NumMatch) {
									if TOML_TryParseNumber(NumMatch[1], &Delay)
											and TickTryDurationMsFromSeconds(Delay, &DelayMs)
											Sec.Delay := Delay
							} else if RegExMatch(Line, '^color\s*=\s*"((?:[^"\\]++|\\.)*+)"$', &ColMatch) {
									try Sec.Color := UnescapeTomlString(ColMatch[1])
							} else if RegExMatch(Line, "^show_tooltip\s*=\s*(true|false)\s*$", &BoolMatch) {
									Sec.ShowTooltip := (BoolMatch[1] == "true")
							} else if RegExMatch(Line, "^priority\s*=\s*(\S+)$", &PrioMatch) {
									if TomlTrySpelledPriority(PrioMatch[1], &Priority)
											Sec.Priority := Priority
							} else if RegExMatch(Line, '^description\s*=\s*"((?:[^"\\]++|\\.)*+)"$', &DescMatch) {
									try Sec.Description := UnescapeTomlString(DescMatch[1])
							}
					} else if (Mode == "meta_section_delays") {
							if RegExMatch(Line, "^([A-Za-z0-9_\-]+)\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*$", &SDMatch) {
									SDKey := StrLower(SDMatch[1])
									if !Config.Sections.Has(SDKey) {
											Config.Sections[SDKey] := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Description: "" }
									}
									if TOML_TryParseNumber(SDMatch[2], &Delay)
											and TickTryDurationMsFromSeconds(Delay, &DelayMs)
											Config.Sections[SDKey].Delay := Delay
							}
					}
			}

			; Same rule as _TomlWarmFileCounts: an all-empty Config produced by a read
			; that never saw the file must not become permanent. Memoising it froze the
			; group's [_meta] delay/colour/priority at the global fallback for the whole
			; session, and the cache hit precedes the read so no retry could correct it.
			if !Owner.readable || TOML_UnreadableFile(FilePath)
					return Config
			_TomlLoaderPublishGroup(Owner, CacheKey, Config, Cache)
			return Config
		} finally _TomlLoaderEndCacheRead(Owner)
}

; Read sections_order array from [_meta] block.
ReadTomlSectionsOrder(CategoryName, FilePath := "") {
		global _SharedDir
		if (FilePath == "") {
				FilePath := HotstringsBundledTomlPath(CategoryName)
		}
		if !FileExist(FilePath) {
				return []
		}
		InMeta := false
		loop parse, HotstringsFileText(FilePath), "`n`r" {
				Line := Trim(A_LoopField, " `t")
				if (Line == "" or SubStr(Line, 1, 1) == "#") {
						continue
				}
				Line := Trim(TOML_StripInlineComment(Line), " `t")
				if (Line == "")
						continue
				if (Line == "[_meta]") {
						InMeta := true
						continue
				}
				if (InMeta and SubStr(Line, 1, 1) == "[") {
						break
				}
				if !InMeta {
						continue
				}
				if !RegExMatch(Line, "^sections_order\s*=\s*\[(.+)\]", &M) {
						continue
				}
				; Decode only this metadata value; category payloads can be huge.
				; Commas and escapes inside quoted names belong to the name itself.
				Out := []
				for Token in TOML_CoerceValue("[" . M[1] . "]") {
						if Token is String && Token != ""
								Out.Push(Token)
				}
				return Out
		}
		return []
}

; Coerce raw TOML literal into appropriate AHK type.
TomlCoerceValue(Raw) {
		Trimmed := Trim(Raw, " `t")
		Lower := StrLower(Trimmed)
		if (Lower == "true")
				return 1
		if (Lower == "false")
				return 0
		if TOML_TryParseInteger(Trimmed, &IntegerValue)
				return IntegerValue
		if TOML_TryParseFloat(Trimmed, &FloatValue)
				return FloatValue
		Q := Chr(34)
		if (StrLen(Trimmed) >= 2 and SubStr(Trimmed, 1, 1) == Q
		and SubStr(Trimmed, StrLen(Trimmed), 1) == Q) {
				return UnescapeTomlString(SubStr(Trimmed, 2, StrLen(Trimmed) - 2))
		}
		return Trimmed
}
