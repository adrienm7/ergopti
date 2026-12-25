; ai/engine/api/option_validation.ahk
; Pure validators for option values crossing config, menu, and engine boundaries.

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\core\lifecycle\engine\value_check.ahk

; Generous but finite admission budgets. These protect boot/config inputs from
; turning canonical signature construction into an unbounded per-request walk.
; Counts are per public option; the character budget includes keys and values.
global LLM_OPTION_MAX_SCALAR_CHARS := 65536
global LLM_OPTION_MAX_COLLECTION_ITEMS := 512
global LLM_OPTION_MAX_PROFILE_ITEMS := 64
global LLM_OPTION_MAX_API_ENTRIES := 64
global LLM_OPTION_MAX_RECORD_FIELDS := 32
global LLM_OPTION_MAX_STOP_SEQUENCES := 64
global LLM_OPTION_MAX_AGGREGATE_CHARS := 1048576
; Canonical built-in profile ids, those of _shared/ai/data/profiles.json in
; menu order. Validation must reject custom records which would shadow
; resolution, while menu hotkeys preserve this exact order: "rewrite", the tone
; ladder and the live translations come last so the Ctrl+1…4 hotkeys of the
; four older built-ins keep their digits.
global LLM_PROFILE_BUILTIN_ORDER := [
	"raw", "basic", "advanced", "batch_advanced", "rewrite",
	"tone_familiar", "tone_neutral", "tone_formal", "tone_very_formal",
	"translate_en", "translate_ja"
]
; Profile-power thresholds used by LLM_RecommendProfileForModel — kept here
; as named constants so the policy is the same as the HS reference (see
; ui/menu/menu_llm/init.lua MODEL_ADVANCED_PARAMS_THRESHOLD_B and
; MODEL_BATCH_PARAMS_THRESHOLD_B).
global LLM_PROFILE_ADVANCED_PARAMS_B := 2.0   ; ≥ 2B → advanced
global LLM_PROFILE_BATCH_PARAMS_B    := 4.0   ; ≥ 4B → batch_advanced

; The built-in translations of the current sentence, run by live mode
; (llm_live_prompt_toggle) or their llm_predict presets rather than as the
; active profile: like the tone ladder, they take no Ctrl+<n> profile hotkey.
global LLM_PROFILE_LIVE_TRANSLATIONS := ["translate_en", "translate_ja"]
; The AI agent's settings (llm.agent_* of the features manifest): the AI menu's
; state carries and persists them like its own options.
global LLM_AGENT_SETTING_KEYS := [ConfigLeaf.AGENT_SYSTEM1, ConfigLeaf.AGENT_SYSTEM2, ConfigLeaf.AGENT_MODE, ConfigLeaf.AGENT_DISABLED_APPS]
; The agent's modes, in menu order: every agent action refuses, the actions
; only, the actions and the detection while typing.
global LLM_AGENT_MODES := ["off", "action", "auto"]
; The llm.trigger.while_hotstring_tooltip value that shows the hotstring rows
; and the prediction together; the manifest owns the full value list.
global LLM_HOTSTRING_TOOLTIP_SHOW_BOTH := "both"

_LLM_Option_TryConsumeString(Value, &AggregateChars, AllowEmpty := true) {
	global LLM_OPTION_MAX_SCALAR_CHARS, LLM_OPTION_MAX_AGGREGATE_CHARS
	if !(Value is String)
		return false
	Length := StrLen(Value)
	if (!AllowEmpty && Length == 0) || Length > LLM_OPTION_MAX_SCALAR_CHARS
		return false
	if AggregateChars > LLM_OPTION_MAX_AGGREGATE_CHARS - Length
		return false
	AggregateChars += Length
	return true
}

/**
 * Returns a detached, normalized string array or false when any element has
 * the wrong type or is empty after trimming. No caller may treat false as an
 * array: AHK's string/false equality rules make an explicit type check
 * mandatory at every boundary.
 */
LLM_Option_NormalizeStringArray(Value, Lowercase := false) {
	global LLM_OPTION_MAX_COLLECTION_ITEMS
	if !(Value is Array)
		return false
	if Value.Length > LLM_OPTION_MAX_COLLECTION_ITEMS
		return false
	Out := []
	Seen := Map()
	AggregateChars := 0
	for Item in Value {
		if !(Item is String)
			return false
		Normalized := Trim(Item)
		if !_LLM_Option_TryConsumeString(Normalized, &AggregateChars, false)
			return false
		if Lowercase
			Normalized := StrLower(Normalized)
		if Seen.Has(Normalized)
			continue
		Seen[Normalized] := true
		Out.Push(Normalized)
	}
	return Out
}

/**
 * Canonicalizes a modifier array through the shared chord grammar. The dummy
 * terminal key lets ChordParse validate aliases/order without duplicating its
 * modifier table here.
 */
LLM_Option_NormalizeModifierArray(Value) {
	global CHORD_SEPARATOR
	Items := LLM_Option_NormalizeStringArray(Value)
	if !(Items is Array)
		return false
	if (Items.Length == 0)
		return []
	Chord := ""
	for Index, Item in Items
		Chord .= (Index == 1 ? "" : CHORD_SEPARATOR) . Item
	Parsed := ChordParse(Chord . CHORD_SEPARATOR . "a")
	return Parsed["ok"] ? Parsed["mods"] : false
}

/**
 * Returns the canonical '+'-separated modifier spelling, accepts the retired
 * comma spelling as a migration input, or false for a malformed/non-string
 * value.
 */
LLM_Option_NormalizeModifierString(Value) {
	global CHORD_SEPARATOR
	AggregateChars := 0
	if !_LLM_Option_TryConsumeString(Value, &AggregateChars)
		return false
	Value := Trim(Value)
	; Nothing to read: the settings may ask before the chord grammar is loaded
	if (Value == "")
		return ""
	Parts := StrSplit(StrReplace(Value, ",", CHORD_SEPARATOR), CHORD_SEPARATOR)
	Parts := LLM_Option_NormalizeModifierArray(Parts)
	if !(Parts is Array)
		return false
	Out := ""
	for Index, Item in Parts
		Out .= (Index == 1 ? "" : CHORD_SEPARATOR) . Item
	return Out
}

LLM_Option_IsBuiltinProfileId(Id) {
	global LLM_PROFILE_BUILTIN_ORDER
	for BuiltinId in LLM_PROFILE_BUILTIN_ORDER
		if Id == BuiltinId
			return true
	return false
}

/** Returns a detached, schema-safe custom-profile array or false. */
LLM_Option_NormalizeUserProfiles(Value) {
	return LLM_Option_NormalizeProfileRecords(Value, false)
}

/**
 * Returns a detached, schema-safe profile array or false when any record is
 * malformed. One bad record rejects the whole set: admitting the valid rest
 * would silently change which profile an id resolves to.
 * @param {Array} Value - Parsed profile records.
 * @param {Integer} AllowBuiltinIds - True for the shipped registry, which
 *     defines the built-ins; false for user records, which must not shadow them.
 * @returns {Array|Integer} Detached records, or false.
 */
LLM_Option_NormalizeProfileRecords(Value, AllowBuiltinIds) {
	global LLM_OPTION_MAX_PROFILE_ITEMS, LLM_OPTION_MAX_RECORD_FIELDS,
		LLM_OPTION_MAX_STOP_SEQUENCES, JSON_NULL
	if !(Value is Array)
		return false
	if Value.Length > LLM_OPTION_MAX_PROFILE_ITEMS
		return false
	Out := []
	SeenIds := Map()
	AggregateChars := 0
	for Profile in Value {
		if !(Profile is Map) || !Profile.Has("id")
				|| !(Profile["id"] is String) || Profile["id"] == ""
				|| (!AllowBuiltinIds && LLM_Option_IsBuiltinProfileId(Profile["id"]))
				|| SeenIds.Has(Profile["id"])
			return false
		if Profile.Count > LLM_OPTION_MAX_RECORD_FIELDS
			return false
		Copy := Map()
		for Key, Item in Profile {
			if !_LLM_Option_TryConsumeString(Key, &AggregateChars, false)
				return false
			; The shipped registry spells an unused prompt as null; it means
			; "absent", and keeping the sentinel would hand an object to
			; consumers that expect a string.
			if IsObject(Item) && ObjPtr(Item) == ObjPtr(JSON_NULL)
				continue
			if (Key == "stop_sequences") {
				if !(Item is Array)
						|| Item.Length > LLM_OPTION_MAX_STOP_SEQUENCES
					return false
				Sequences := []
				for Sequence in Item {
					if !_LLM_Option_TryConsumeString(
							Sequence, &AggregateChars, false)
						return false
					Sequences.Push(Sequence)
				}
				Copy[Key] := Sequences
				continue
			}
			if IsObject(Item)
				return false
			if (Item is String)
					&& !_LLM_Option_TryConsumeString(Item, &AggregateChars)
				return false
			Copy[Key] := Item
		}
		for Key in ["label", "system_single", "system_multi",
			"system_multi_template", "raw_prompt"]
			if Copy.Has(Key) && !(Copy[Key] is String)
				return false
		if Copy.Has("batch") {
			Batch := Copy["batch"]
			if !(Batch is Integer) || (Batch != 0 && Batch != 1)
				return false
			Copy["batch"] := Batch == 1
		}
		SeenIds[Copy["id"]] := true
		Out.Push(Copy)
	}
	return Out
}

/** Returns detached API-entry records whose consumer-visible fields are typed. */
LLM_Option_NormalizeApiEntries(Value) {
	global LLM_OPTION_MAX_API_ENTRIES, LLM_OPTION_MAX_RECORD_FIELDS
	if !(Value is Array)
		return false
	if Value.Length > LLM_OPTION_MAX_API_ENTRIES
		return false
	Out := []
	SeenIds := Map()
	AggregateChars := 0
	for Entry in Value {
		if (Entry is Map) {
			if !Entry.Has("Id")
				return false
			EntryId := Entry["Id"]
			Properties := Entry
		} else if (Type(Entry) == "Object") {
			if !Entry.HasOwnProp("Id")
				return false
			EntryId := Entry.Id
			Properties := Entry.OwnProps()
		} else
			return false
		if !(EntryId is String) || EntryId == "" || SeenIds.Has(EntryId)
			return false
		Copy := Map()
		FieldCount := 0
		for Key, Item in Properties {
			FieldCount += 1
			if FieldCount > LLM_OPTION_MAX_RECORD_FIELDS
				return false
			if !_LLM_Option_TryConsumeString(Key, &AggregateChars, false)
					|| IsObject(Item)
				return false
			if (Item is String)
					&& !_LLM_Option_TryConsumeString(Item, &AggregateChars)
				return false
			Copy[Key] := Item
		}
		for Key in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]
			if Copy.Has(Key) && !(Copy[Key] is String)
				return false
		SeenIds[EntryId] := true
		Out.Push(Copy)
	}
	return Out
}

/**
 * The key an application is stored and looked up under, the twin of
 * _shared/ai/engine/policy/app_identity.lua `normalize`.
 * @param {Any} App The identifier a driver reports, or a user typed.
 * @returns {String} Lower-cased, trimmed, without ".exe"; "" when unusable.
 */
LLM_AppIdentity_Normalize(App) {
	if !(App is String)
		return ""
	Key := RegExReplace(StrLower(Trim(App, " `t`r`n")), "\.exe$", "")
	return (Key == "" || StrLen(Key) > 256 || RegExMatch(Key, "[\x00-\x1F\x7F]")) ? "" : Key
}

/** Returns a detached app -> profile-id map or false for any invalid pair. */
LLM_Option_NormalizeAppProfileOverrides(Value) {
	global LLM_OPTION_MAX_COLLECTION_ITEMS
	if !(Value is Map)
		return false
	if Value.Count > LLM_OPTION_MAX_COLLECTION_ITEMS
		return false
	Out := Map()
	Out.CaseSense := Value.CaseSense
	AggregateChars := 0
	for AppName, ProfileId in Value {
		if !_LLM_Option_TryConsumeString(AppName, &AggregateChars, false)
				|| !_LLM_Option_TryConsumeString(
					ProfileId, &AggregateChars, false)
			return false
		Out[AppName] := ProfileId
	}
	return Out
}

global LLM_OLLAMA_PORT_MIN := 1024
global LLM_OLLAMA_PORT_MAX := 65535

/**
 * Tells whether a port is the stock one (llm_ollama_port) a user's own Ollama keeps.
 * False while the shared defaults are not loaded, since they name that port.
 */
LLM_Option_IsStockOllamaPort(Value) {
	global LLM_Defaults
	return IsSet(LLM_Defaults) && LLM_Defaults is Map && LLM_Defaults.Has("llm_ollama_port")
		&& Value == LLM_Defaults["llm_ollama_port"]
}

/**
 * Normalizes the one Ollama port domain shared by menu, engine and client. The
 * stock port (llm_ollama_port) is refused: a user's own Ollama keeps it, and
 * Ergopti's daemon must never meet that Ollama.
 */
LLM_Option_TryNormalizeOllamaPort(Value, &Normalized) {
	global LLM_OLLAMA_PORT_MIN, LLM_OLLAMA_PORT_MAX
	Normalized := false
	if !IsInteger(Value)
		return false
	try Candidate := Integer(Value)
	catch
		return false
	if Candidate < LLM_OLLAMA_PORT_MIN || Candidate > LLM_OLLAMA_PORT_MAX
		return false
	if LLM_Option_IsStockOllamaPort(Candidate)
		return false
	Normalized := Candidate
	return true
}

LLM_Option_TryNormalizeTemperature(Value, &Normalized) {
	Normalized := false
	if Value is String {
		; Only unsigned ordinary decimal notation is a stable configuration
		; image. IsNumber also accepts hexadecimal, exponent, sign and surrounding
		; whitespace, which changes meaning when persistence rewrites the value.
		if !RegExMatch(Value, "^(?:0|1|2)(?:\.\d{1,2})?$")
			return false
		try Candidate := Float(Value)
		catch
			return false
	} else if (Value is Integer) || (Value is Float) {
		try Candidate := Value + 0.0
		catch
			return false
	} else {
		return false
	}
	; The shared value schema's declaration (0 to the inference canon's maximum
	; temperature); it also refuses non-finite and NaN candidates.
	if !ValueCheckValue(ValueCheckEntryFor(ConfigKey.LLM_GENERATION_TEMPERATURE), Candidate)["ok"]
		return false
	Rounded := Round(Candidate, 2)
	if Abs(Candidate - Rounded) > 0.0000000001
		return false
	Normalized := Format("{:.2f}", Rounded)
	return true
}

/**
 * Each whole-number LLM option's declaration in the shared value schema, which
 * owns its bounds and special values (the debounce's -1 = never).
 * @returns {Map} Option key to its value schema key.
 */
LLM_Option_IntegerDeclarations() {
	static Declarations := Map(
		"n_predictions", ConfigKey.LLM_PROFILES_NUM_PREDICTIONS,
		ConfigLeaf.MIN_WORDS, ConfigKey.LLM_GENERATION_MIN_WORDS,
		ConfigLeaf.MAX_WORDS, ConfigKey.LLM_GENERATION_MAX_WORDS,
		ConfigLeaf.DEBOUNCE_MS, ConfigKey.LLM_TRIGGER_DEBOUNCE_MS,
		ConfigLeaf.MIN_REQUEST_INTERVAL_MS, ConfigKey.LLM_TRIGGER_MIN_REQUEST_INTERVAL_MS,
		"ctx_chars", ConfigKey.LLM_GENERATION_CONTEXT_LENGTH)
	return Declarations
}

/**
 * Validates and normalizes one public LLM option. Unknown keys fail closed so
 * every caller must consciously extend this schema when it adds a new option.
 */
LLM_Option_TryNormalize(Key, Value, &Normalized) {
	global LLM_AGENT_MODES
	static StringKeys := Map(
		"model", true, "profile_id", true, "language", true,
		"backend", true, "api_entry_id", true,
		ConfigLeaf.AGENT_SYSTEM1, true, ConfigLeaf.AGENT_SYSTEM2, true)
	; These are semantic consumer bounds, not merely storage types. Keep every
	; public integer in this one table so boot restore, menu persistence, runtime
	; publication and interactive setters cannot disagree. max_words=0 is the
	; documented unlimited sentinel; the finite ceiling bounds token arithmetic.
	static IntegerRanges := LLM_Option_IntegerDeclarations()
	static BooleanKeys := Map(
		"enabled", true, ConfigLeaf.AUTO_PROFILE_FOR_MODEL, true,
		ConfigLeaf.INSTANT_ON_WORD_END, true, ConfigLeaf.AFTER_HOTSTRING, true,
		ConfigLeaf.RESET_ON_NAV, true, "disable_url_bars", true,
		"disable_password_fields", true, ConfigLeaf.SHOW_INFO_BAR, true,
		"streaming", true, "show_all_at_once", true,
		ConfigLeaf.AUTO_RAISE_TEMP, true, ConfigLeaf.ONBOARDING_SEEN, true,
		ConfigLeaf.INLINE_AUTOTYPE, true)
	Normalized := false
	if StringKeys.Has(Key) {
		AggregateChars := 0
		if !_LLM_Option_TryConsumeString(Value, &AggregateChars)
			return false
		Normalized := Value
		return true
	}
	if (Key == "temperature")
		return LLM_Option_TryNormalizeTemperature(Value, &Normalized)
	if (Key == ConfigLeaf.NAV_MODIFIERS || Key == ConfigLeaf.VAL_MODIFIERS) {
		Normalized := LLM_Option_NormalizeModifierString(Value)
		return Normalized is String
	}
	if (Key == "ollama_port")
		return LLM_Option_TryNormalizeOllamaPort(Value, &Normalized)
	if (Key == ConfigLeaf.PRED_INDENT) {
		if !(Value is Integer) && !(Value is Float)
			return false
		for Accepted in LLM_DisplayIndentValues(ManifestFindEntryByPath(ConfigKey.LLM_DISPLAY_PRED_INDENT)) {
			if Value == Accepted {
				Normalized := Accepted
				return true
			}
		}
		return false
	}
	if IntegerRanges.Has(Key) {
		if !(Value is Integer) && !(Value is Float)
			return false
		try Candidate := Integer(Value)
		catch
			return false
		if (Candidate != Value)
			return false
		if !ValueCheckValue(ValueCheckEntryFor(IntegerRanges[Key]), Candidate)["ok"]
			return false
		Normalized := Candidate
		return true
	}
	if BooleanKeys.Has(Key) {
		if !(Value is Integer) || (Value != 0 && Value != 1)
			return false
		Normalized := Value == 1
		return true
	}
	if (Key == ConfigLeaf.DISABLED_APPS || Key == ConfigLeaf.AGENT_DISABLED_APPS) {
		Normalized := LLM_Option_NormalizeStringArray(Value, true)
		return Normalized is Array
	}
	if (Key == ConfigLeaf.AGENT_MODE) {
		for Mode in LLM_AGENT_MODES {
			if (Value is String) && Value == Mode {
				Normalized := Value
				return true
			}
		}
		return false
	}
	; The features manifest owns the accepted values of this enum.
	if (Key == ConfigLeaf.WHILE_HOTSTRING_TOOLTIP) {
		Entry := ManifestFindEntryByPath(ConfigKey.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
		if !(Entry is Map) || !Entry.Has("enum_values")
			return false
		for Mode in Entry["enum_values"] {
			if (Value is String) && Value == Mode {
				Normalized := Value
				return true
			}
		}
		return false
	}
	if (Key == ConfigLeaf.USER_PROFILES) {
		Normalized := LLM_Option_NormalizeUserProfiles(Value)
		return Normalized is Array
	}
	if (Key == "api_entries") {
		Normalized := LLM_Option_NormalizeApiEntries(Value)
		return Normalized is Array
	}
	if (Key == ConfigLeaf.APP_PROFILE_OVERRIDES) {
		Normalized := LLM_Option_NormalizeAppProfileOverrides(Value)
		return Normalized is Map
	}
	return false
}

/**
 * Converts a validated debounce delay into AutoHotkey's one-shot SetTimer
 * period. A negative configured value must never be negated into a repeating
 * timer; reject any value outside the same public option boundary first.
 */
LLM_Option_DebounceTimerPeriod(Value) {
	if !LLM_Option_TryNormalize(ConfigLeaf.DEBOUNCE_MS, Value, &Normalized) || Normalized < 0
		throw ValueError("Invalid LLM debounce delay.")
	return -Normalized
}

/** Parses a persisted Boolean without comparing an object to scalar sentinels. */
LLM_Option_TryParseConfigBoolean(Value, &Normalized) {
	Normalized := false
	if (Value is Integer) {
		if (Value != 0 && Value != 1)
			return false
		Normalized := Value == 1
		return true
	}
	if !(Value is String)
		return false
	Value := StrLower(Trim(Value))
	if (Value == "1" || Value == "true") {
		Normalized := true
		return true
	}
	if (Value == "0" || Value == "false") {
		Normalized := false
		return true
	}
	return false
}
