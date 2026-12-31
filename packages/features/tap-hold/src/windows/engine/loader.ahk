; tap_hold/engine/loader.ahk

; ==============================================================================
; MODULE: Tap-Hold Loader
; DESCRIPTION:
; Loads tap-hold configuration into a hierarchical Map. Supports an optional
; defaults overlay: when ``DefaultsFilePath`` is supplied, the shared
; ``common/tap_hold/data/defaults.toml`` is parsed first, then the user file is
; merged on top — user values win, absent user keys inherit the default. This
; means editing ``defaults.toml`` takes effect on every reload even when the
; user file exists, satisfying the cross-driver consistency goal.
;
; FEATURES & RATIONALE:
; 1. Single-pass TOML parser tailored to the tap_hold schema — supports the
;    ``[tap_hold]`` root flag and ``[tap_hold.keys.<id>]`` sections only. The
;    full TOML grammar is intentionally NOT supported here: this is a narrow
;    file format produced by the codegen pipeline. What a held layer DOES is
;    not tap-hold data: it lives in layers.toml (keyboard/engine/layers/loader.ahk).
; 2. Returns a hierarchical Map with the shape:
;        TapHold["keys"]["caps_lock"]["tap_action"]        = "enter"
;        TapHold["keys"]["caps_lock"]["hold_modifier"]     = "ctrl"
;        TapHold["keys"]["caps_lock"]["time_activation_seconds"] = 0.5   (a key's OWN delay)
;        TapHold["time_activation_seconds"] = 0.25                        (the GLOBAL delay)
;    A key follows the global delay until the user gives it one of its own, and
;    the global delay is the timing registry's default until the user sets one:
;    no key ships a delay (TapHoldDuration resolves the three levels).
; 3. Runtime overlay: when DefaultsFilePath is given, defaults are loaded
;    first and user values are merged on top. Absent user keys inherit the
;    default so changes in defaults.toml take effect without requiring a
;    user-file edit.
; 4. Backward-compatible: callers that omit DefaultsFilePath behave exactly
;    as before — only the user file is parsed.
; ==============================================================================

; The loader reads the generated config leaf names (ConfigLeaf); include their
; owner here so a runner that loads this file alone still resolves them.
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\core\lifecycle\engine\value_check.ahk
; The loader reads a file the boot has not migrated as the migration leaves it.
#Include %A_LineFile%\..\migration.ahk

; The global default tap-hold delay (TAPHOLD_DEFAULT_ACTIVATION_SECONDS) is the
; timing registry's tap_hold.default_activation_ms, loaded at boot by
; TapHoldsLoadTimings() (keyboard/engine/keys/constants.ahk) like every other tap-hold
; timing; it is not a literal here.
; Upper sanity bound for a hold threshold read from the user-editable
; tap_hold.toml. A hold longer than this is certainly a typo (a stray unit, a
; misplaced decimal point) rather than an intent, and the value is concatenated
; straight into a KeyWait timeout — so anything past it is rejected at the
; loader boundary instead of stalling a hotkey thread for minutes.
; Declared here for the headless suites; the boot sets it from the timing
; registry's tap_hold.max_activation_ms (TapHoldsLoadTimings), the bound macOS and
; Linux read too, and the same 10 s.
global TAPHOLD_MAX_ACTIVATION_SECONDS := 10
; The PC key at the place of each Mac thumb key (maintainer decision TCL-004,
; « follow the position »): common/tap_hold/data/shared_file.toml [thumb_positions],
; read at this include position like the tables around it.
global TAPHOLD_THUMB_POSITIONS := _TapHoldReadThumbPositions()
; The tap-dance fields and the most taps a dance counts, derived from
; common/tap_hold/data/shared_file.toml [tap_dance]; read at this include
; position too, since the tap-dance #HotIf criteria ask for them.
global TAPHOLD_DANCE := _TapHoldReadDanceSpec()
; The other spellings of a hold modifier (altgr, lctrl...), read here, at this
; file's include position, and never from a #HotIf: those are live before the
; auto-execute section runs, during Bundle_Init's message-pumping RunWait, and
; the hold resolvers they call must not read a file (hotif-globals-boot-safe).
global TAPHOLD_HOLD_MODIFIER_ALIASES := _TapHoldReadHoldModifierAliases()
; The one-shot Shift results, read at the first one-shot (_TapHoldOneShotTable):
; json.ahk is included after this file, so they cannot be read here.
global _TapHoldOneShotCache := ""





; =====================================
; =====================================
; ======= 1. Public entry point =======
; =====================================
; =====================================

; Read ``FilePath`` (user config) and return the hierarchical TapHold Map.
; When ``DefaultsFilePath`` is supplied the shared defaults are loaded first
; and the user file is merged on top — user values take precedence, absent
; user keys inherit the default value.
; On missing or unreadable user file the defaults (if provided) are returned
; as-is so a fresh install still gets working defaults after first boot.
LoadTapHoldToml(FilePath, DefaultsFilePath := "", CapturedSource := unset) {
	try LoggerDebug("TapHoldLoader", "LoadTapHoldToml start: user='{1}', defaults='{2}'.", FilePath, DefaultsFilePath)
	Result := Map("keys", Map())
	InheritDefaults := false

	; Parse the user file once into UserData. Extract inherit_defaults from
	; the result so we do not need a second pre-flight read of the same file.
	; The data is later merged on top of the defaults overlay so the final
	; order is still: defaults → user (user wins per-key).
	UserData := Map("keys", Map())
	Captured := IsSet(CapturedSource)
	if Captured && (!(CapturedSource is Map) || !CapturedSource.Has("source_present")
			|| !(CapturedSource["source_present"] is Integer)
			|| (CapturedSource["source_present"] != 0 && CapturedSource["source_present"] != 1)
			|| !CapturedSource.Has("source_content") || !(CapturedSource["source_content"] is String))
		throw TypeError("A detached tap-hold load requires an exact classified source.")
	Present := Captured ? CapturedSource["source_present"] : !!FileExist(FilePath)
	if Present {
		if Captured
			_TapHold_ParseFileInto(FilePath, UserData, DefaultsFilePath, CapturedSource["source_content"])
		else
			_TapHold_ParseFileInto(FilePath, UserData, DefaultsFilePath)
	}
	else
		try LoggerDebug("TapHoldLoader", "No user tap-hold file found yet at '{1}'.", FilePath)

	if UserData.Has("inherit_defaults") {
		InheritDefaults := !!UserData["inherit_defaults"]
		; Carry the flag into the map we RETURN, not only into this local. The
		; writer gates its ``[tap_hold]`` emit on Data.Has("inherit_defaults")
		; (writer.ahk), and it serializes the live TapHold global — so a
		; loader that keeps the flag to itself makes the opt-out a one-way trip:
		; the next individual tray write drops the line and the following reload
		; re-merges every shipped default, undoing « Tout désactiver ».
		Result["inherit_defaults"] := InheritDefaults
	}
	; The global delay rides in the map we RETURN for the same reason: the writer
	; serializes the live TapHold, so a loader that dropped it would lose it on the
	; next tray write.
	if UserData.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS)
		Result[ConfigLeaf.TIME_ACTIVATION_SECONDS] := UserData[ConfigLeaf.TIME_ACTIVATION_SECONDS]

	try LoggerDebug("TapHoldLoader", "Parsed user tap-hold: {1} key(s), inherit_defaults={2}.",
		UserData["keys"].Count, InheritDefaults)

	; Load shared defaults first when the caller supplies the path. Missing
	; defaults file is non-fatal (logs a debug notice and continues).
	if (DefaultsFilePath != "" and InheritDefaults) {
		if FileExist(DefaultsFilePath) {
			try LoggerDebug("TapHoldLoader", "Loading tap-hold defaults from '{1}'…", DefaultsFilePath)
			_TapHold_ParseFileInto(DefaultsFilePath, Result)
		} else {
			try LoggerDebug("TapHoldLoader", "Shared defaults not found at '{1}' — skipping.", DefaultsFilePath)
		}
	} else if (DefaultsFilePath != "" and !InheritDefaults) {
		try LoggerDebug("TapHoldLoader", "Skipping shared defaults load because inherit_defaults=false in user tap-hold file.")
	}

	if !Present {
		try LoggerDebug("TapHoldLoader", "tap_hold.toml not found at '{1}' — skipping.", FilePath)
		try LoggerSuccess("TapHoldLoader", "Tap-hold config loaded ({1} key(s)) — defaults only.",
			Result["keys"].Count)
		return Result
	}
	try LoggerStart("TapHoldLoader", "Loading tap-hold config from '{1}'…", FilePath)

	; Merge user data (already parsed above) on top of defaults.
	; Per-key fields overwrite default fields individually so a user entry
	; that sets only tap_action still inherits time_activation_seconds from
	; the default for that key.
	; NOTE: must iterate field-by-field, NOT assign the whole user Map, or the
	; defaults-populated Map for that key is replaced entirely and inherited
	; fields (e.g. time_activation_seconds) are lost.
	for k, v in UserData["keys"] {
		if !Result["keys"].Has(k)
			Result["keys"][k] := Map()
		; hold_modifier / hold_layer are mutually exclusive: evict the opposite
		; field that may have come from the defaults overlay.
		_TapHoldDropInheritedDance(Result["keys"][k], v)
		if v.Has("hold_modifier") and Result["keys"][k].Has("hold_layer")
			Result["keys"][k].Delete("hold_layer")
		else if v.Has("hold_layer") and Result["keys"][k].Has("hold_modifier")
			Result["keys"][k].Delete("hold_modifier")
		for field, val in v
			Result["keys"][k][field] := val
	}

	if UserData["keys"].Has("left_ctrl") {
		try LoggerDebug("TapHoldLoader", "User override includes left_ctrl: tap_action='{1}', hold_modifier='{2}', hold_layer='{3}'.",
			UserData["keys"]["left_ctrl"].Has("tap_action") ? (UserData["keys"]["left_ctrl"]["tap_action"] == "" ? "<native>" : UserData["keys"]["left_ctrl"]["tap_action"]) : "<unset>",
			UserData["keys"]["left_ctrl"].Has("hold_modifier") ? UserData["keys"]["left_ctrl"]["hold_modifier"] : "<unset>",
			UserData["keys"]["left_ctrl"].Has("hold_layer") ? UserData["keys"]["left_ctrl"]["hold_layer"] : "<unset>")
	}
	if Result["keys"].Has("left_ctrl") {
		LCfg := Result["keys"]["left_ctrl"]
		try LoggerDebug("TapHoldLoader", "Resolved left_ctrl after merge: tap_action='{1}', hold_modifier='{2}', hold_layer='{3}', inherit_defaults={4}.",
			LCfg.Has("tap_action") ? (LCfg["tap_action"] == "" ? "<native>" : LCfg["tap_action"]) : "<unset>",
			LCfg.Has("hold_modifier") ? LCfg["hold_modifier"] : "<unset>",
			LCfg.Has("hold_layer") ? LCfg["hold_layer"] : "<unset>",
			InheritDefaults ? "true" : "false")
	}
	for KeyId, Entry in Result["keys"] {
		if TapDanceIsRisky(KeyId) && TapDanceEntryHasSlot(Entry) && Entry.Get("enabled", true)
			_TapHoldReportRiskyDance(FilePath, KeyId)
	}

	; Truncated-write sentinel: the user file exists yet the merged config has
	; zero keys AND the user did NOT explicitly opt out via inherit_defaults =
	; false. The only legitimate way to reach an empty keys map is the explicit
	; opt-out (« Tout desactiver »), so an empty config here most likely means a
	; crash/power loss truncated the file mid-write. Surface it loudly instead
	; of silently leaving every tap-hold disabled.
	if (Result["keys"].Count == 0 and InheritDefaults) {
		try LoggerWarn("TapHoldLoader", "tap_hold.toml at '{1}' exists but parsed to 0 key(s) without inherit_defaults=false — possible truncated/corrupt write.",
			FilePath)
	}

	; A user file that EXISTS but could not be READ is not an empty one. The
	; defaults overlay above fills ``keys`` with the shipped mappings, so the
	; truncated-write sentinel cannot fire and the map is indistinguishable from
	; a user who customised nothing. Say so at ERROR rather than asserting a load
	; that never happened — _TH_WriteTapHoldToml consults the same sentinel and
	; refuses to rewrite the file from this map.
	if TOML_UnreadableFile(FilePath) {
		try LoggerError("TapHoldLoader", "Cannot read '{1}': the tap-hold config in memory is the shipped defaults, not the user's. Writes are blocked until the file is readable again.",
			FilePath)
	} else {
		try LoggerSuccess("TapHoldLoader", "Tap-hold config loaded ({1} key(s)).",
			Result["keys"].Count)
	}
	return Result
}





; ========================================
; ========================================
; ======= 2. Internal parse helper =======
; ========================================
; ========================================

; Parse ``FilePath`` and merge its key/value pairs into ``Result`` in-place.
; Existing entries are overwritten field-by-field so a user file that only
; specifies some fields of a key still inherits the rest from a prior pass.
; @param MigrateWith {String} The shared defaults.toml when FilePath is a user
;        file, read as its migration leaves it; "" for the shipped file itself.
_TapHold_ParseFileInto(FilePath, Result, MigrateWith := "", CapturedSource := unset) {
	; Reuse the admitted semantic reader: root dotted assignments, quoted
	; headers and inline key tables must reload the same values the writer owns.
	try Document := TOML_ParseDocument(IsSet(CapturedSource) ? CapturedSource : ReadTomlFile(FilePath), &Records)
	catch as Err {
		try LoggerError("TapHoldLoader", "Cannot read the tap-hold document '{1}': {2}.", FilePath, Err.Message)
		return
	}
	if (MigrateWith != "")
		TapHoldMigrationReadAsCurrent(Document, MigrateWith)
	; The user file is shared by every OS (common/tap_hold/data/SCHEMA.md): [karabiner]
	; is macOS's own and is left alone; a manifest row an older macOS or Linux
	; build kept here lives in config.toml now and is not read from this file.
	if (MigrateWith != "") && Document.Has(ConfigLeaf.MOD_COMBOS)
		_TapHoldReportConfigOwned(FilePath, ConfigLeaf.MOD_COMBOS)
	if !Document.Has("tap_hold")
		return
	Root := Document["tap_hold"]
	if !(Root is Map) {
		try LoggerError("TapHoldLoader", "The tap_hold source namespace must be a table.")
		return
	}
	if (MigrateWith != "") {
		for Field in TapHoldConfigOwnedFields()
			if Root.Has(Field)
				_TapHoldReportConfigOwned(FilePath, "tap_hold." . Field)
	}
	if Root.Has("inherit_defaults") {
		if Root["inherit_defaults"] is TOML_Bool
			Result["inherit_defaults"] := !!Root["inherit_defaults"].Value
		else
			try LoggerError("TapHoldLoader", "Field '[tap_hold].inherit_defaults' must be a TOML boolean; value rejected.")
	}
	if Root.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS) {
		Seconds := _ConfigTomlNativeValue(Root[ConfigLeaf.TIME_ACTIVATION_SECONDS])
		if (_TOML_ValueKind(Root[ConfigLeaf.TIME_ACTIVATION_SECONDS]) == "number") && _TapHoldDurationValid(Seconds)
			Result[ConfigLeaf.TIME_ACTIVATION_SECONDS] := Seconds
		else
			try LoggerError("TapHoldLoader",
				"Field '[tap_hold].time_activation_seconds' must be a number above 0 and at most {1}; the global delay stays {2}.",
				TAPHOLD_MAX_ACTIVATION_SECONDS, TAPHOLD_DEFAULT_ACTIVATION_SECONDS)
	}
	if !Root.Has("keys")
		return
	if !(Root["keys"] is Map) {
		try LoggerError("TapHoldLoader", "The tap_hold.keys source namespace must be a table.")
		return
	}
	InvalidKeys := Map()
	for FileKeyId, Entry in Root["keys"] {
		if !(FileKeyId is String) || !RegExMatch(FileKeyId, "^[A-Za-z0-9_]+$")
			continue
		CurrentPath := "tap_hold.keys." . FileKeyId
		; A Mac thumb key is the PC key at its place (TCL-004); "" when the file
		; names that key too, which wins.
		KeyId := _TapHoldPositionalKey(FileKeyId, Root["keys"])
		if (KeyId == "")
			continue
		if !(Entry is Map) {
			try LoggerError("TapHoldLoader", "Field '[{1}]' must be a key table; key disabled.", CurrentPath)
			InvalidKeys[KeyId] := true
			continue
		}
		for Key, Typed in Entry {
			LiteralKind := _TOML_ValueKind(Typed)
			if LiteralKind == "string" && !_TapHold_FieldStringIsQuoted(Records, FileKeyId, Key)
				LiteralKind := "unknown"
			Value := _ConfigTomlNativeValue(Typed)
			ExpectedKind := TapHoldFieldKinds().Get(Key, "")
			; A field no tap-hold key has (an older build's, a hand edit's) is an
			; outdated entry, not a schema violation of the key: warned, ignored,
			; and the rest of the key still applies (the maintainer's
			; outdated-entry rule, as on Linux). A known field of the wrong type
			; still disables its key below (AHK-134).
			if (ExpectedKind == "" && TapDanceFieldIsPastLimit(Key)) {
				try LoggerError("TapHoldLoader",
					"'{1}': [{2}] {3} is refused — a tap dance counts at most {4} taps, so this file may name {5}.",
					FilePath, CurrentPath, Key, TapDanceMaxCount(), _TapDanceFieldsLabel())
				_TapHoldReportDanceLimit(KeyId, Key)
				continue
			}
			if (ExpectedKind == "") {
				ConfigOutdatedReportInFile(FilePath, CurrentPath . "." . Key,
					Key == "hold_action" ? "a macOS hold action; the key keeps its tap and holds nothing here"
						: "no tap-hold key has this field",
					(Message, Args*) => LoggerWarn("TapHoldLoader", Message, Args*))
				continue
			}
			; A tap-dance slot of the wrong type goes alone, as on Linux: the key
			; keeps its tap and its hold.
			if (LiteralKind != ExpectedKind && TapDanceIsField(Key)) {
				ConfigOutdatedReportInFile(FilePath, CurrentPath . "." . Key,
					"it must be a string; this tap-dance slot is ignored",
					(Message, Args*) => LoggerWarn("TapHoldLoader", Message, Args*))
				continue
			}
			if (LiteralKind != ExpectedKind) {
				try LoggerError("TapHoldLoader",
					"Field '[{1}].{2}' violates tap-hold schema type '{3}'; key disabled.",
					CurrentPath, Key, ExpectedKind)
				InvalidKeys[KeyId] := true
				continue
			}
			; Every hold-layer variant tests only for a non-empty hold_layer, so any
			; other name, a typo included, would hold the navigation layer. Refuse
			; it here; the entry keeps its tap and holds nothing, stored as the
			; hold picker's own "none" (hold_modifier = ""), which also evicts a
			; default hold below: the user chose a layer, not that default.
			if (Key == "hold_layer" and Value != "" and !_TapHoldLayerIsKnown(Value)) {
				try LoggerError("TapHoldLoader",
					"Unknown hold_layer '{1}' for tap-hold key '{2}' in [tap_hold.keys.{2}]; its hold is dropped and its tap kept (expected one of {3}).",
					Value, KeyId, _TapHoldKnownLayersLabel())
				Key := "hold_modifier"
				Value := ""
			}
			if !Result["keys"].Has(KeyId) {
				Result["keys"][KeyId] := Map()
			}
			; hold_modifier and hold_layer are mutually exclusive: writing one
			; must evict the other so a defaults entry with hold_layer is not
			; left in place when the user file overrides with hold_modifier,
			; which would make IsTapHoldVariantActive match both variants.
			if (Key == "hold_modifier") and Result["keys"][KeyId].Has("hold_layer") {
				Result["keys"][KeyId].Delete("hold_layer")
			} else if (Key == "hold_layer") and Result["keys"][KeyId].Has("hold_modifier") {
				Result["keys"][KeyId].Delete("hold_modifier")
			}
			; Every hold-modifier variant tests only for a non-empty hold_modifier,
			; so a value that names no modifier armed the hold branch with nothing
			; to hold and swallowed the key, tap included. Refuse it here, as the
			; Linux loader does: the entry holds the picker's "none" and keeps its
			; tap, and the user's choice still replaces a default hold.
			if (Key == "hold_modifier" and Value != "" and _TapHoldHoldModifierIsMacOnly(Value)) {
				; A Cmd or Fn hold written on macOS: the shared file is right, this
				; keyboard has no such modifier. Warned once; the tap stays.
				ConfigOutdatedReportInFile(FilePath, CurrentPath . "." . Key,
					"'" . Value . "' holds a macOS modifier; the key keeps its tap and holds nothing here",
					(Message, Args*) => LoggerWarn("TapHoldLoader", Message, Args*))
				Value := ""
			} else if (Key == "hold_modifier" and Value != "" and !_TapHoldHoldModifierIsKnown(Value)) {
				try LoggerError("TapHoldLoader",
					"Unknown hold_modifier '{1}' for tap-hold key '{2}' in [tap_hold.keys.{2}]; its hold is dropped and its tap kept (expected ctrl, shift, alt, alt_gr or win, or an alias of the hold picker).",
					Value, KeyId)
				_TapHoldReportUnknownHold(KeyId, Value)
				Value := ""
			}
			Result["keys"][KeyId][Key] := Value
			continue
		}
	}
	for KeyId, _ in InvalidKeys {
		if !Result["keys"].Has(KeyId)
			Result["keys"][KeyId] := Map()
		Result["keys"][KeyId]["enabled"] := false
	}
}
; The generic semantic reader preserves legacy bare strings for unowned data.
; Known Tap-Hold strings retain their existing quoted-literal admission policy.
_TapHold_FieldStringIsQuoted(Records, KeyId, Field) {
	Parts := ["tap_hold", "keys", KeyId, Field]
	try {
		for Record in Records {
			if Record.Path.Length > Parts.Length
				continue
			Matches := true
			for Index, Part in Record.Path {
				if !(Part == Parts[Index]) {
					Matches := false
					break
				}
			}
			if !Matches
				continue
			Raw := Record.Value is Map ? _ConfigTomlRawTree(Record.Value, Record.Raw) : Record.Raw
			loop Parts.Length - Record.Path.Length {
				if !(Raw is Map) || !Raw.Has(Parts[Record.Path.Length + A_Index])
					return false
				Raw := Raw[Parts[Record.Path.Length + A_Index]]
			}
			if !(Raw is String)
				return false
			Raw := Trim(Raw, " " . Chr(9) . Chr(13) . Chr(10))
			First := SubStr(Raw, 1, 1)
			return StrLen(Raw) >= 2 && (First == Chr(34) || First == Chr(39))
				&& SubStr(Raw, -1) == First
		}
	} catch {
		return false
	}
	return false
}






; ========================================
; ========================================
; ======= 3. Convenience accessors =======
; ========================================
; ========================================

; Whether LayerId is a hold layer the hold picker offers; the shared
; [tap_hold.hold_picker].layers list is the single source of layer ids.
_TapHoldLayerIsKnown(LayerId) {
	for _, Known in _TH_ReadHoldPickerArray("layers") {
		if (Known == LayerId)
			return true
	}
	return false
}

; The known hold layers, for a log line.
_TapHoldKnownLayersLabel() {
	Label := ""
	for _, Known in _TH_ReadHoldPickerArray("layers")
		Label .= (Label == "" ? "" : ", ") . Known
	return Label == "" ? "<none>" : Label
}

; Return true when an entry has no tap action, maps the key to itself, or names
; an action in the live gesture catalogue. The loader runs before the catalogue
; is initialized, so defer the registry check until its runtime accessors run.
TapHoldEntryHasKnownAction(Entry, KeyId) {
	global GESTURE_ACTIONS
	if !(Entry.Has("tap_action") && Entry["tap_action"] is String)
		return true
	if (Entry["tap_action"] == KeyId)
		return true
	if !IsSet(GESTURE_ACTIONS)
		return false
	return GESTURE_ACTIONS.Has(Entry["tap_action"])
}

; Return true only when ``KeyId`` exists, names a live tap action, and its
; optional schema-level ``enabled`` flag is a real enabled value. Missing means
; enabled by default, matching tap_hold.schema.json. Keep this gate shared by
; every accessor: several #HotIf expressions call the action/modifier/layer
; accessors directly instead of consulting TapHoldIsConfigured first.
TapHoldIsEnabled(TapHold, KeyId) {
	if !(TapHold.Has("keys") and TapHold["keys"].Has(KeyId))
		return false
	Entry := TapHold["keys"][KeyId]
	if !TapHoldEntryHasKnownAction(Entry, KeyId)
		return false
	if !Entry.Has("enabled")
		return true
	Enabled := Entry["enabled"]
	return Enabled is Integer && Enabled == 1
}

; Return true when the key ``KeyId`` has a configured tap_action OR hold_layer
; OR hold_modifier OR a tap-dance slot — i.e. when the tap-hold for this key
; should be armed.
TapHoldIsConfigured(TapHold, KeyId) {
	if !(TapHold.Has("keys") and TapHold["keys"].Has(KeyId)) {
		return false
	}
	Entry := TapHold["keys"][KeyId]
	return Entry.Has("tap_action") or Entry.Has("hold_layer") or Entry.Has("hold_modifier")
		or TapDanceEntryHasSlot(Entry)
}

; A game (an application with its own « Touches de jeu » choice) skips every
; tap-hold delay: its keys go out as they are, held for as long as the hand
; holds them. Only the live map the hotkey criteria read answers so; the
; desired map a write or a menu tick reads keeps the stored configuration.
_TapHoldGameSkips(Candidate) {
	global TapHold
	return IsSet(TapHold) && IsObject(Candidate) && ObjPtr(Candidate) == ObjPtr(TapHold)
		&& IsSet(GameKeys_ForegroundIsGame) && GameKeys_ForegroundIsGame()
}

; Runtime hotkey predicate. Keep it distinct from "configured" so the menu and
; shared corpus can still report a disabled entry's stored configuration.
TapHoldIsActive(TapHold, KeyId) {
	if _TapHoldGameSkips(TapHold)
		return false
	return TapHoldIsEnabled(TapHold, KeyId)
		&& TapHoldIsConfigured(TapHold, KeyId)
}

; Return the tap action ``KeyId`` runs now (a string) or "" for the key's native
; tap. Callers compare to known action ids ("enter", "tab", "backspace"…) to
; decide which Send() to emit. An AI action is unarmed while the AI is off: every
; hotkey criterion asks here at each press, so the key is left to the application
; and the switch-on needs no reload.
TapHoldTapAction(TapHold, KeyId) {
	if _TapHoldGameSkips(TapHold)
		return ""
	Action := TapHoldConfiguredTapAction(TapHold, KeyId)
	return AiActionBlocked(Action) ? "" : Action
}

; Return the tap action stored for ``KeyId`` (a string) or "" if absent, whatever
; the AI switch says: what the menu shows and what a write must preserve.
TapHoldConfiguredTapAction(TapHold, KeyId) {
	if !TapHoldIsEnabled(TapHold, KeyId) {
		return ""
	}
	Entry := TapHold["keys"][KeyId]
	return Entry.Has("tap_action") ? Entry["tap_action"] : ""
}

; Whether a delay is a usable threshold: a number above 0 and within the runtime
; limit. The one rule for a key's own delay and for the global one.
_TapHoldDurationValid(Seconds) {
	; The shared value schema owns the bounds (pinned to max_activation_ms); a
	; key's own delay has the same declaration as the global one.
	return ValueCheckValue(ValueCheckEntryFor("tap_hold.time_activation_seconds"), Seconds)["ok"]
}

; A delay in whole milliseconds, still in seconds: macOS and Linux round it so
; when they deploy it. The setting itself stays as the user wrote it.
_TapHoldWholeMilliseconds(Seconds) {
	return Round(Seconds * 1000) / 1000
}

; Return the GLOBAL delay in seconds: the user's ``[tap_hold]
; time_activation_seconds`` when the file sets a usable one, else the timing
; registry's default. It is the delay of every key that has none of its own.
TapHoldGlobalDuration(TapHold) {
	if !(TapHold is Map) || !TapHold.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS)
		return TAPHOLD_DEFAULT_ACTIVATION_SECONDS
	Raw := TapHold[ConfigLeaf.TIME_ACTIVATION_SECONDS]
	; Validated again at the boundary (the parse refuses a bad file value, a
	; test or a caller may not): the value is concatenated into a KeyWait string.
	if !_TapHoldDurationValid(Raw) {
		try LoggerWarn("TapHoldLoader",
			"Invalid global time_activation_seconds '{1}' — falling back to {2}s.",
			Raw, TAPHOLD_DEFAULT_ACTIVATION_SECONDS)
		return TAPHOLD_DEFAULT_ACTIVATION_SECONDS
	}
	return _TapHoldWholeMilliseconds(Raw)
}

; Whether ``KeyId`` carries a delay of its own that this build honours, as
; opposed to following the global one. The tray names it « global (N ms) » when
; false and offers « Use global delay » when true.
TapHoldHasOwnDuration(TapHold, KeyId) {
	if !TapHoldIsEnabled(TapHold, KeyId)
		return false
	Entry := TapHold["keys"][KeyId]
	return Entry.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS) && _TapHoldDurationValid(Entry[ConfigLeaf.TIME_ACTIVATION_SECONDS])
}

; Return the hold-time threshold for ``KeyId`` in seconds: the key's own delay
; when the user set one, else the global delay (TapHoldGlobalDuration). No key
; ships a delay, so a change of the global moves every key without its own and
; none that has one.
TapHoldDuration(TapHold, KeyId) {
	if !TapHoldIsEnabled(TapHold, KeyId) {
		return TapHoldGlobalDuration(TapHold)
	}
	Entry := TapHold["keys"][KeyId]
	if !Entry.Has(ConfigLeaf.TIME_ACTIVATION_SECONDS)
		return TapHoldGlobalDuration(TapHold)
	Raw := Entry[ConfigLeaf.TIME_ACTIVATION_SECONDS]
	; Validate at the boundary (fail fast, copilot-instructions 5.3). This value
	; comes verbatim from the user-editable tap_hold.toml and is concatenated into
	; a KeyWait option string ("T" . value) at ~11 call sites. A non-numeric entry
	; produced "Tabc", and KeyWait then THREW on the hook thread — after
	; TapHoldSyntheticKeyDown had already armed a synthetic modifier and before its
	; release, which is what made the modifier-latch window reachable at all. The
	; throw was absorbed by the global error net, so the user only saw a tap-hold
	; that intermittently did nothing, never a config error.
	if !_TapHoldDurationValid(Raw) {
		GlobalSeconds := TapHoldGlobalDuration(TapHold)
		try LoggerWarn("TapHoldLoader",
			"Invalid time_activation_seconds '{1}' for tap-hold key '{2}' — falling back to the global delay {3}s.",
			Raw, KeyId, GlobalSeconds)
		return GlobalSeconds
	}
	return _TapHoldWholeMilliseconds(Raw)
}

; Return the configured hold modifier for ``KeyId`` (e.g. "ctrl", "shift",
; "alt", "alt_gr") or "" if the variant doesn't activate a modifier on
; hold (e.g. plain tap-only variants like CapsLock-BackSpace or LAlt-BackSpace
; key-repeat where the held key simply repeats the tap action).
TapHoldHoldModifier(TapHold, KeyId) {
	if _TapHoldGameSkips(TapHold) || !TapHoldIsEnabled(TapHold, KeyId) {
		return ""
	}
	Entry := TapHold["keys"][KeyId]
	return Entry.Has("hold_modifier") ? Entry["hold_modifier"] : ""
}

; Return the configured hold layer for ``KeyId`` (e.g. "nav") or "" if
; the variant doesn't activate a remap layer on hold. Used to distinguish
; Layer-on-hold variants from modifier-on-hold variants (e.g. LAlt-BackSpace
; vs LAlt-BackSpaceLayer share tap_action "backspace" but only the latter
; arms the navigation layer).
TapHoldHoldLayer(TapHold, KeyId) {
	if _TapHoldGameSkips(TapHold) || !TapHoldIsEnabled(TapHold, KeyId) {
		return ""
	}
	Entry := TapHold["keys"][KeyId]
	return Entry.Has("hold_layer") ? Entry["hold_layer"] : ""
}





; ===========================================
; ===========================================
; ======= 4. Hold-modifier resolution =======
; ===========================================
; ===========================================

; AHK key name of a generic modifier token held by tap-hold key KeyId. Only the
; right-side modifier keys differ from the left-side default: they hold their
; own side, which is what lets their identity gates pass the physical key
; through. A function-local static keeps the table readable from a #HotIf that
; may be evaluated before this file's include position runs.
; @param KeyId {String} Tap-hold key id, e.g. "right_ctrl".
; @param Token {String} One of "ctrl", "shift", "alt", "win".
; @returns {String} The AHK key name to hold.
_TapHoldOwnSideModifier(KeyId, Token) {
	static OwnSide := Map(
		"right_ctrl", Map("ctrl", "RCtrl"),
		"right_shift", Map("shift", "RShift"))
	static LeftSide := Map("ctrl", "LCtrl", "shift", "LShift", "alt", "LAlt", "win", "LWin")
	if (OwnSide.Has(KeyId) && OwnSide[KeyId].Has(Token))
		return OwnSide[KeyId][Token]
	return LeftSide[Token]
}

; The other spellings of a hold modifier (altgr, lctrl...), from the two alias
; tables of [tap_hold.hold_picker] in the shared defaults. The Linux loader
; reads the same tables (common/tap_hold/engine/hold_options.lua): they were two
; hand-kept lists, here as case labels, that agreed only by care. Called once,
; for TAPHOLD_HOLD_MODIFIER_ALIASES; a table the file cannot give is logged
; there, once, and its spellings are refused.
; @returns {Map} "modifier_aliases" and "left_modifier_aliases", each a Map of
;          lower-case alias -> modifier id.
_TapHoldReadHoldModifierAliases() {
	global _SharedDir
	Path := _SharedDir . "\tap_hold\data\defaults.toml"
	Sections := ParseTomlFile(Path)
	Picker := Sections.Has("tap_hold.hold_picker") ? Sections["tap_hold.hold_picker"] : Map()
	Tables := Map()
	for Name in ["modifier_aliases", "left_modifier_aliases"] {
		Table := Picker.Has(Name) ? Picker[Name] : ""
		Aliases := Map()
		if (Table is Map) {
			for Alias, Id in Table
				Aliases[StrLower(Alias)] := Id
		} else {
			try LoggerError("TapHoldLoader", "'{1}' declares no [tap_hold.hold_picker] {2} — those spellings of a hold are refused.",
				Path, Name)
		}
		Tables[Name] := Aliases
	}
	return Tables
}

; The modifiers a hold_modifier value names. "ctrl", "Ctrl + Shift", "AltGr"
; and "lctrl" are read without regard to case, with "+" or blanks between the
; modifiers, and through the aliases of the shared hold picker.
; @param ModifierValue {String} Raw hold_modifier value.
; @param Invalid {VarRef} Receives the tokens that name no modifier.
; @returns {Array} One [Id, LeftAlias] pair per modifier: its hold-picker id,
;          and whether a left_ alias ("lctrl") named it.
_TapHoldHoldModifierParts(ModifierValue, &Invalid) {
	global TAPHOLD_HOLD_MODIFIER_ALIASES
	Invalid := []
	if !IsSet(TAPHOLD_HOLD_MODIFIER_ALIASES) {
		; Only a #HotIf evaluated before this file's include position ran gets
		; here, while TapHold is still the empty boot seed: say so, resolve none.
		try LoggerError("TapHoldLoader", "Hold modifier '{1}' read before the hold aliases were loaded.",
			ModifierValue)
		Invalid.Push(ModifierValue)
		return []
	}
	Normalized := StrReplace(Trim(String(ModifierValue)), " ", "+")
	while (InStr(Normalized, "++") > 0)
		Normalized := StrReplace(Normalized, "++", "+")
	Parts := []
	for _, Token in StrSplit(Trim(Normalized, "+"), "+") {
		Lower := StrLower(Trim(Token))
		if (Lower == "")
			continue
		if TAPHOLD_HOLD_MODIFIER_ALIASES["left_modifier_aliases"].Has(Lower) {
			Parts.Push([TAPHOLD_HOLD_MODIFIER_ALIASES["left_modifier_aliases"][Lower], true])
			continue
		}
		Id := TAPHOLD_HOLD_MODIFIER_ALIASES["modifier_aliases"].Get(Lower, Lower)
		switch Id {
			case "ctrl", "shift", "alt", "win", "alt_gr":
				Parts.Push([Id, false])
			default:
				Invalid.Push(Token)
		}
	}
	return Parts
}

; Tells the user, once per key and value, that a hold_modifier names no
; modifier. The log alone hid it: a tester who wrote the menu's French label
; ("Maj") for AltGr's hold saw the hold do nothing and no reason anywhere. A
; global holding a function so tests can stand in for the notifier.
global _TapHoldUnknownHoldNotify := (Text) => NotifierSend(Text, Map("level", "warning"))

; @param KeyId {String} Tap-hold key id, e.g. "alt_gr".
; @param Value {String} The refused hold_modifier value, as written.
; @returns {Boolean} True when the notice was sent now, false when already told.
_TapHoldReportUnknownHold(KeyId, Value) {
	global _TapHoldUnknownHoldNotify
	static Told := Map()
	Id := KeyId . "|" . Value
	if Told.Has(Id)
		return false
	Told[Id] := true
	KeyLabel := KeyId
	try KeyLabel := KeyNameLabel(KeyId)
	try _TapHoldUnknownHoldNotify.Call(Format(t("notify.tap_hold_unknown_hold_modifier"), KeyLabel, Value))
	catch as Err
		try LoggerError("TapHoldLoader", "The unknown hold notice for '{1}' could not be shown: {2}.", KeyId, Err.Message)
	return true
}

; Tells the user, once per key and field, that a tap-dance field of their file
; counts more taps than a dance can (common/tap_hold/engine/tap_dance_notice.lua).
; @param KeyId {String} Tap-hold key id.
; @param Field {String} The refused field, as written.
; @returns {Boolean} True when the notice was sent now, false when already told.
_TapHoldReportDanceLimit(KeyId, Field) {
	global _TapHoldUnknownHoldNotify
	static Told := Map()
	Id := KeyId . "|" . Field
	if Told.Has(Id)
		return false
	Told[Id] := true
	KeyLabel := KeyId
	try KeyLabel := KeyNameLabel(KeyId)
	try _TapHoldUnknownHoldNotify.Call(Format(t("notify.tap_dance_too_many_taps"), KeyLabel, Field, TapDanceMaxCount()))
	catch as Err
		try LoggerError("TapHoldLoader", "The tap-dance limit notice for '{1}' could not be shown: {2}.", KeyId, Err.Message)
	return true
}

; Warns that a tap dance is set on a key often pressed several times in a row:
; the log at every load, the notice once per run.
; @param FilePath {String} The user's tap_hold.toml.
; @param KeyId {String} Tap-hold key id.
; @returns {Boolean} True when the notice was sent now, false when already told.
_TapHoldReportRiskyDance(FilePath, KeyId) {
	global _TapHoldUnknownHoldNotify
	static Told := Map()
	try LoggerWarn("TapHoldLoader", "'{1}': the tap dance of '{2}' can run by accident — that key is often pressed several times in a row.",
		FilePath, KeyId)
	if Told.Has(KeyId)
		return false
	Told[KeyId] := true
	KeyLabel := KeyId
	try KeyLabel := KeyNameLabel(KeyId)
	try _TapHoldUnknownHoldNotify.Call(Format(t("notify.tap_dance_risky_key"), KeyLabel))
	catch as Err
		try LoggerError("TapHoldLoader", "The risky tap-dance notice for '{1}' could not be shown: {2}.", KeyId, Err.Message)
	return true
}

; Drops the shipped tap dance of a key whose tap or hold the user changed: it was
; chosen for the shipped ones (tap_hold/engine/loader.lua on Linux).
; @param Shipped {Map} The shipped fields of the key, edited in place.
; @param Chosen {Map} The user's fields.
_TapHoldDropInheritedDance(Shipped, Chosen) {
	Changed := false
	for Field in ["tap_action", "hold_modifier", "hold_layer"] {
		if Chosen.Has(Field) && Chosen[Field] != Shipped.Get(Field, "")
			Changed := true
	}
	if !Changed
		return
	for Fields in [TapDanceTapFields(), TapDanceHoldFields()]
		for Field in Fields
			if Shipped.Has(Field)
				Shipped.Delete(Field)
}

; Whether a hold_modifier value names at least one modifier and nothing else.
; @param ModifierValue {String}
; @returns {Boolean}
_TapHoldHoldModifierIsKnown(ModifierValue) {
	Parts := _TapHoldHoldModifierParts(ModifierValue, &Invalid)
	return Invalid.Length == 0 && Parts.Length > 0
}

; Central hold_modifier -> AHK key-name resolver shared by every tap-holds
; module's per-key XxxHoldModKey() wrapper. Centralizing the switch means a
; typo'd hold_modifier value (e.g. "contrl") is caught and logged in exactly
; one place instead of silently degrading to an empty ModKey in 9 separate
; copies of this switch, each fed unguarded into TextPressKey. The loader
; already refuses such a value (_TapHold_ParseFileInto), since it would pass
; the #HotIf non-empty gates; this is the last line for a map built otherwise.
; A generic token ("ctrl", "shift", ...) names the key's OWN side when the
; tap-hold key is that very modifier, so right_ctrl + "ctrl" is RCtrl and the
; identity gates can pass the physical key through. Any other key keeps the
; left-side default: left_shift + "ctrl" is LCtrl, never LShift. The left_
; aliases of the shared hold picker ("lctrl", "lshift", ...) always name the
; left key.
; @param ModifierValue {String} Raw hold_modifier value, typically read via
;        TapHoldHoldModifier(TapHold, FieldLabel).
; @param FieldLabel {String} The tap-hold key id (e.g. "backspace"): selects
;        the key's own modifier side and names the tap_hold.toml row in logs.
; @returns {String|Array} An AHK key name, or array of AHK key names for
;        hold modifier combinations, or "" when ModifierValue is invalid.
ResolveHoldModifierKey(ModifierValue, FieldLabel) {
	if (Trim(String(ModifierValue)) == "") {
		return ""
	}

	Parts := _TapHoldHoldModifierParts(ModifierValue, &Invalid)
	if (Invalid.Length > 0) {
		try LoggerWarn("TapHoldLoader", "Unrecognized hold_modifier '{1}' for tap-hold key '{2}' — check tap_hold.toml for a typo; no modifier will be armed (expected one of ctrl/shift/alt/alt_gr/win).",
			ModifierValue, FieldLabel)
		return ""
	}
	if (Parts.Length == 0) {
		try LoggerWarn("TapHoldLoader", "No recognized hold_modifier in '{1}' for tap-hold key '{2}'.",
			ModifierValue, FieldLabel)
		return ""
	}
	Resolved := []
	for _, Part in Parts {
		if (Part[1] == "alt_gr")
			Resolved.Push(KS_AltGrKeyName())
		else ; A left_ alias names the left key even on right_ctrl or right_shift.
			Resolved.Push(_TapHoldOwnSideModifier(Part[2] ? "" : FieldLabel, Part[1]))
	}
	if (Resolved.Length == 1) {
		try LoggerDebug("TapHoldLoader", "Resolved hold_modifier '{1}' for tap-hold key '{2}' as '{3}'.",
			ModifierValue, FieldLabel, Resolved[1])
		return Resolved[1]
	}

	Label := ""
    for _, ResolvedModifier in Resolved {
        Label .= (Label == "" ? "" : ",") . ResolvedModifier
	}
	try LoggerDebug("TapHoldLoader", "Resolved hold_modifier '{1}' for tap-hold key '{2}' as [{3}].",
		ModifierValue, FieldLabel, Label)
	return Resolved
}





; =========================================
; =========================================
; ======= 5. One-shot Shift results =======
; =========================================
; =========================================

; What the one-shot Shift makes of the next character, read once from
; common/tap_hold/data/one_shot_shift.json, which the Linux driver reads too. The
; results were an if/else chain in ../../keyboard/engine/one_shot_shift.ahk, so Linux had none of
; them. A file that cannot be read is logged once and the failure kept: the
; one-shot only capitalises until the next start, rather than reading the file
; again, and logging again, at every tap.
; @returns {Map} "results" -> Map(character -> result) and "magic_key_result";
;          both empty when the file cannot be read.
_TapHoldOneShotTable() {
	global _SharedDir, _TapHoldOneShotCache
	if (_TapHoldOneShotCache is Map)
		return _TapHoldOneShotCache
	Path := (IsSet(_SharedDir) ? _SharedDir : "") . "\tap_hold\data\one_shot_shift.json"
	try {
		Root := JsonParse(FileRead(Path, "UTF-8"))
		Results := Map()
		for Entry in Root["results"]
			Results[Entry["char"]] := Entry["result"]
		Table := Map("results", Results, "magic_key_result", Root["magic_key_result"])
	} catch as Err {
		try LoggerError("TapHoldLoader", "Cannot read the one-shot Shift results from '{1}': {2} — the one-shot only capitalises until the next start.",
			Path, Err.Message)
		Table := Map("results", Map(), "magic_key_result", "")
	}
	_TapHoldOneShotCache := Table
	return Table
}

; The result the one-shot Shift types for the character typed after it, or ""
; when it has none and the character is typed in title case.
; @param EndKey {String} The character typed after the one-shot Shift.
; @param MagicKey {String} The magic key's character.
; @returns {String}
TapHoldOneShotResult(EndKey, MagicKey) {
	Table := _TapHoldOneShotTable()
	; The magic key is the user's choice: it keeps its meaning on a character
	; the table has a result for (the old chain checked it before "," "'" " ").
	if (MagicKey != "" && EndKey == MagicKey)
		return Table["magic_key_result"]
	if Table["results"].Has(EndKey)
		return Table["results"][EndKey]
	return ""
}

; The characters that end the one-shot Shift's InputHook: every one that has a
; result, and the magic key.
; @param MagicKey {String} The magic key's character.
; @returns {String}
TapHoldOneShotEndKeys(MagicKey) {
	Keys := ""
	for Char in _TapHoldOneShotTable()["results"]
		Keys .= Char
	return Keys . MagicKey
}

; The [tap_hold] fields an older macOS or Linux build kept in tap_hold.toml and
; config.toml holds since schema v22 (common/settings/data/config_schema/migrations.toml):
; Windows always read them from config.toml [tap_holds].
TapHoldConfigOwnedFields() {
	static Fields := ["enabled", ConfigLeaf.LONE_MODIFIER_TAP_MAX_MS, ConfigLeaf.STICKY_TIMEOUT_MS]
	return Fields
}

; Warns once that a leaf of the shared tap_hold.toml is kept in config.toml.
_TapHoldReportConfigOwned(FilePath, EntryPath) {
	ConfigOutdatedReportInFile(FilePath, EntryPath,
		"kept in config.toml since schema v22; this copy is not read",
		(Message, Args*) => LoggerWarn("TapHoldLoader", Message, Args*))
}

; The Mac thumb keys of the shared file and the PC key at the place of each.
; @returns {Map} Mac catalogue id -> PC catalogue id.
_TapHoldReadThumbPositions() {
	global _SharedDir
	Spec := ParseTomlFile(_SharedDir . "\tap_hold\data\shared_file.toml")
	Positions := Spec.Get("thumb_positions", "")
	Out := Map()
	if !(Positions is Map) {
		try LoggerError("TapHoldLoader", "'shared_file.toml' declares no [thumb_positions] — a Mac thumb key is not read.")
		return Out
	}
	for MacId, PcId in Positions
		Out[MacId] := PcId
	return Out
}

; The key a shared-file entry configures here: a Mac thumb id is the PC key at
; its place unless the file names that key too, which wins ("" then).
; @param FileKeyId {String} The entry's id in the file.
; @param Keys {Map} Every entry of [tap_hold.keys].
; @returns {String} The key id, or "" when the entry is superseded.
_TapHoldPositionalKey(FileKeyId, Keys) {
	global TAPHOLD_THUMB_POSITIONS
	if !TAPHOLD_THUMB_POSITIONS.Has(FileKeyId)
		return FileKeyId
	Positional := TAPHOLD_THUMB_POSITIONS[FileKeyId]
	return Keys.Has(Positional) ? "" : Positional
}

; The modifiers of the shared file that no Windows key holds (cmd, fn), lower case:
; the names of common/tap_hold/data/shared_file.toml [modifiers] order that the hold
; picker does not offer. A file carrying them keeps them; this driver warns once
; and holds nothing.
; @returns {Map} Name -> true.
_TapHoldReadMacOnlyModifiers() {
	global _SharedDir
	Spec := ParseTomlFile(_SharedDir . "\tap_hold\data\shared_file.toml")
	Order := Spec.Has("modifiers") ? Spec["modifiers"].Get("order", "") : ""
	Names := Map()
	if !(Order is Array) {
		try LoggerError("TapHoldLoader", "'shared_file.toml' declares no [modifiers] order — a macOS hold is refused as unknown.")
		return Names
	}
	; Read here, not through the writer's picker reader: a harness may include the
	; loader without writer.ahk.
	Picker := ParseTomlFile(_SharedDir . "\tap_hold\data\defaults.toml").Get("tap_hold.hold_picker", Map())
	Modifiers := (Picker is Map) ? Picker.Get("modifiers", "") : ""
	if !(Modifiers is Array) {
		try LoggerError("TapHoldLoader", "'defaults.toml' declares no [tap_hold.hold_picker] modifiers — a macOS hold is refused as unknown.")
		return Names
	}
	Offered := Map()
	for _, Id in Modifiers
		Offered[Id] := true
	for _, Name in Order {
		if !Offered.Has(Name)
			Names[StrLower(Name)] := true
	}
	return Names
}

; Whether a hold_modifier names only modifiers macOS has and this keyboard has
; not, and at least one of them.
_TapHoldHoldModifierIsMacOnly(ModifierValue) {
	; Two files are read for this set, and only a modifier this keyboard has not
	; asks for it: read once, at that first question, never by an ordinary start.
	static MacOnly := 0
	Parts := _TapHoldHoldModifierParts(ModifierValue, &Invalid)
	if (Invalid.Length == 0)
		return false
	if !IsObject(MacOnly)
		MacOnly := _TapHoldReadMacOnlyModifiers()
	for _, Token in Invalid {
		if !MacOnly.Has(StrLower(Trim(Token)))
			return false
	}
	return true
}

/** Returns the per-key fields consumed by the tap-hold loader and preset owner. */
TapHoldFieldKinds() {
	Kinds := Map("enabled", "boolean", ConfigLeaf.TIME_ACTIVATION_SECONDS, "number",
		"tap_action", "string", "hold_modifier", "string", "hold_layer", "string")
	for _, Field in TapDanceTapFields()
		Kinds[Field] := "string"
	for _, Field in TapDanceHoldFields()
		Kinds[Field] := "string"
	return Kinds
}

; The tap-dance spec of common/tap_hold/data/shared_file.toml [tap_dance], as
; common/tap_hold/engine/tap_dance_fields.lua derives it: the maximum is
; written in that file only. Throws on an unusable spec, shipped data.
; @returns {Map} "max", "taps" and "holds" (the field of each press from the
;          second, in order), "tap_prefix" and "hold_prefix", and "at_once", the
;          set of the key ids whose taps never wait, and "risky", the set of
;          those often pressed several times in a row, and "superseded_by",
;          for an action the set of the later ones that leave no trace of it.
_TapHoldReadDanceSpec() {
	global _SharedDir
	Sections := ParseTomlFile(_SharedDir . "\tap_hold\data\shared_file.toml")
	Section := Sections.Get("tap_dance", "")
	if (Section is Map) {
		; The parser keeps a dotted section under its full name; its cache stays as read.
		Section := Section.Clone()
		Section["superseded_by"] := Sections.Get("tap_dance.superseded_by", "")
	}
	return TapDanceDeriveSpec(Section)
}

; Derives the spec of a decoded [tap_dance].
; @param Section {Map} max_tap_count, tap_field and hold_field.
; @returns {Map} See _TapHoldReadDanceSpec.
TapDanceDeriveSpec(Section) {
	if !(Section is Map)
		throw ValueError("'shared_file.toml' declares no [tap_dance].", -1)
	Maximum := Section.Get("max_tap_count", "")
	if !(Maximum is Integer) || Maximum < 2
		throw ValueError("[tap_dance] max_tap_count is a whole number from 2.", -1, Maximum)
	Spec := Map("max", Maximum, "taps", [], "holds", [])
	for Name in ["at_once", "risky"] {
		KeyIds := Section.Get(Name . "_keys", "")
		if !(KeyIds is Array)
			throw ValueError("[tap_dance] " . Name . "_keys is a list of key ids.", -1)
		Spec[Name] := Map()
		for KeyId in KeyIds
			Spec[Name][KeyId] := true
	}
	Superseded := Section.Get("superseded_by", "")
	if !(Superseded is Map)
		throw ValueError("[tap_dance] superseded_by is a table of actions.", -1)
	Spec["superseded_by"] := Map()
	for ActionId, Later in Superseded {
		if !(Later is Array)
			throw ValueError("[tap_dance.superseded_by] lists the later actions of each.", -1, ActionId)
		Spec["superseded_by"][ActionId] := Map()
		for LaterId in Later
			Spec["superseded_by"][ActionId][LaterId] := true
	}
	for Kind in ["tap", "hold"] {
		Template := Section.Get(Kind . "_field", "")
		if !(Template is String) || !RegExMatch(Template, "^([a-z][a-z_]*_)\{n\}$", &Found)
			throw ValueError("[tap_dance] " . Kind . "_field needs a field name ending in {n}.", -1)
		Spec[Kind . "_prefix"] := Found[1]
	}
	Loop Maximum - 1 {
		Spec["taps"].Push(Spec["tap_prefix"] . (A_Index + 1))
		Spec["holds"].Push(Spec["hold_prefix"] . A_Index)
	}
	return Spec
}

; The tap-dance fields of each press from the second, in order. A tap field
; takes what tap_action takes; a hold field a hold-picker id or an action. A
; hotkey criterion can ask before the spec is read, during the boot pump, when no
; key is configured yet: it has no field then.
TapDanceTapFields() {
	global TAPHOLD_DANCE
	return IsSet(TAPHOLD_DANCE) ? TAPHOLD_DANCE["taps"] : []
}
TapDanceHoldFields() {
	global TAPHOLD_DANCE
	return IsSet(TAPHOLD_DANCE) ? TAPHOLD_DANCE["holds"] : []
}

; Whether Field is one of them.
TapDanceIsField(Field) {
	for Fields in [TapDanceTapFields(), TapDanceHoldFields()]
		for Name in Fields
			if (Name == Field)
				return true
	return false
}

; What a tap-dance field of a key entry holds, "" for an empty slot.
TapDanceSlotValue(Entry, Field) => Entry.Has(Field) && Entry[Field] is String ? Trim(Entry[Field]) : ""

; Whether a key entry has a tap-dance slot.
TapDanceEntryHasSlot(Entry) {
	for Fields in [TapDanceTapFields(), TapDanceHoldFields()]
		for Field in Fields
			if (TapDanceSlotValue(Entry, Field) != "")
				return true
	return false
}

; Whether the taps of KeyId run as they are made instead of waiting for the count.
TapDanceIsAtOnce(KeyId) {
	global TAPHOLD_DANCE
	return TAPHOLD_DANCE["at_once"].Has(KeyId)
}

; The counts whose tap runs as soon as it is made: every later count of the dance
; has a tap that supersedes it. A hold that is not the key's ordinary one takes the
; place of the taps before it, so a dance with one has none (early_taps of
; common/tap_hold/engine/tap_dance_fields.lua).
; @param Taps {Map} The action of each count that has one, the single tap's at 1.
; @param Holds {Map} The hold id of each count that has one, the ordinary one's at 1.
; @returns {Map} A set of counts.
TapDanceEarlyTaps(Taps, Holds) {
	global TAPHOLD_DANCE
	Early := Map(), Last := 1
	for Count, Hold in Holds {
		if (Hold != Holds.Get(1, ""))
			return Early
		Last := Max(Last, Count)
	}
	for Count in Taps
		Last := Max(Last, Count)
	for Count, ActionId in Taps {
		Superseders := TAPHOLD_DANCE["superseded_by"].Get(ActionId, "")
		Superseded := Count < Last && Superseders is Map
		Later := Count + 1
		while (Superseded && Later <= Last) {
			Superseded := Superseders.Has(Taps.Get(Later, ""))
			Later += 1
		}
		if Superseded
			Early[Count] := true
	}
	return Early
}

; Whether KeyId is often pressed several times in a row, so an action of several
; taps there can run by accident.
TapDanceIsRisky(KeyId) {
	global TAPHOLD_DANCE
	return TAPHOLD_DANCE["risky"].Has(KeyId)
}

; The most taps a dance counts.
TapDanceMaxCount() {
	global TAPHOLD_DANCE
	return TAPHOLD_DANCE["max"]
}

; Whether Field has the form of a tap-dance field of a number of taps no dance
; counts. The caller has already found that it is no known field.
; @returns {Boolean}
TapDanceFieldIsPastLimit(Field) {
	global TAPHOLD_DANCE
	for Kind in ["tap", "hold"] {
		if RegExMatch(Field, "^" . TAPHOLD_DANCE[Kind . "_prefix"] . "[0-9]+$")
			return true
	}
	return false
}

; Every tap-dance field, for a message.
_TapDanceFieldsLabel() {
	Text := ""
	for Fields in [TapDanceTapFields(), TapDanceHoldFields()]
		for Field in Fields
			Text .= (Text == "" ? "" : ", ") . Field
	return Text
}

; The per-key delays the shared defaults used to ship, in seconds, by key id
; (``[tap_hold.retired_delays]``). They are not defaults: they identify the delay
; values a rewrite of an older tap_hold.toml copied into the file, which the
; migration (common/tap_hold/data/migrations.toml) must not mistake for a choice of
; the user.
; @param DefaultsFilePath {String} The shared tap_hold/data/defaults.toml.
; @returns {Map} Key id -> seconds.
; Throws when the table is unusable: stamping a file without its cleanup would
; freeze the copied delays as the user's own.
TapHoldRetiredDelays(DefaultsFilePath) {
	Retired := Map()
	Document := TOML_ParseDocument(ReadTomlFile(DefaultsFilePath))
	Root := Document.Get("tap_hold", Map())
	Table := (Root is Map) ? Root.Get("retired_delays", "") : ""
	if !(Table is Map)
		throw Error("'" . DefaultsFilePath . "' declares no [tap_hold.retired_delays]")
	for KeyId, Typed in Table {
		Seconds := _ConfigTomlNativeValue(Typed)
		if (_TOML_ValueKind(Typed) != "number") || !_TapHoldDurationValid(Seconds)
			throw Error("[tap_hold.retired_delays] " . KeyId . " must be a number of seconds above 0")
		Retired[KeyId] := Seconds
	}
	return Retired
}
